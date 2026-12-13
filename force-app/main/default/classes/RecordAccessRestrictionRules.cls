/**
 * Reads the org's restriction rules and checks them against one user and one record.
 *
 * Salesforce exposes restriction rules through the Tooling and Metadata APIs only, not SOQL, so
 * reading them needs a Named Credential called Access_Explainer_Tooling that points at the org
 * itself (docs/restriction-rules.md). Without it, rulesFor returns null and the explanation says
 * restriction rules weren't checked. Checking a rule runs its own criteria as SOQL: the user
 * criteria against the user, the record filter against the record (ADR 018).
 */
public without sharing class RecordAccessRestrictionRules {
  public static final String NAMED_CREDENTIAL = 'Access_Explainer_Tooling';

  private static final String TOOLING_QUERY = 'SELECT MasterLabel, TargetEntity, UserCriteria, RecordFilter, IsActive, EnforcementType FROM RestrictionRule';
  private static final Pattern USER_FIELD = Pattern.compile('\\$User\\.([A-Za-z0-9_.]+)');
  private static final Pattern PERMISSION_TEST = Pattern.compile(
    '(?i)\\$Permission\\.([A-Za-z0-9_]+)\\s*=\\s*(true|false)'
  );

  /** One restriction rule as Salesforce stores it. */
  public class Definition {
    public String label;
    public String targetEntity;
    public String userCriteria;
    public String recordFilter;
    public Boolean isActive = true;
    /** Restrict for restriction rules; Scoping for scoping rules, which don't change access. */
    public String enforcementType = 'Restrict';
  }

  /**
   * Rule definitions read some other way, such as by a script through the Salesforce CLI. When set,
   * the Tooling API isn't called.
   */
  public static List<Definition> definitionsOverride;

  private Boolean loaded = false;
  private List<Definition> definitions;
  /** Whether a user matches a rule's user criteria, by user Id and criteria. */
  private Map<String, Boolean> userMatchCache = new Map<String, Boolean>();

  /**
   * The active restriction rules on the object whose user criteria match the user, each checked
   * against the record; null when the rules can't be read.
   */
  public List<RecordAccessFactTypes.RestrictionRuleFact> rulesFor(Id userId, String objectApiName, Id recordId) {
    List<Definition> all = loadDefinitions();
    if (all == null) {
      return null;
    }
    List<RecordAccessFactTypes.RestrictionRuleFact> applying = new List<RecordAccessFactTypes.RestrictionRuleFact>();
    for (Definition rule : all) {
      if (rule.isActive != true || rule.enforcementType != 'Restrict' || rule.targetEntity != objectApiName) {
        continue;
      }
      RecordAccessFactTypes.RestrictionRuleFact fact = new RecordAccessFactTypes.RestrictionRuleFact();
      fact.label = rule.label;
      fact.recordFilter = rule.recordFilter;
      try {
        String key = userId + ':' + rule.userCriteria;
        if (!userMatchCache.containsKey(key)) {
          userMatchCache.put(key, userMatches(rule.userCriteria, userId));
        }
        if (!userMatchCache.get(key)) {
          continue;
        }
      } catch (Exception e) {
        fact.problem = 'its user criteria (' + rule.userCriteria + ') couldn\'t be checked: ' + e.getMessage();
        applying.add(fact);
        continue;
      }
      try {
        fact.recordMatches = recordMatches(rule.recordFilter, objectApiName, recordId, userId);
      } catch (Exception e) {
        fact.problem = e.getMessage();
      }
      applying.add(fact);
    }
    return applying;
  }

  /** Whether the user matches the rule's user criteria, such as "$User.UserRoleId = '00E...'". */
  @TestVisible
  private static Boolean userMatches(String criteria, Id userId) {
    if (String.isBlank(criteria)) {
      return true;
    }
    String condition = replacePermissionTests(criteria, userId).replace('$User.', '');
    // The criteria are the org's own restriction rule, written by an administrator, and the query
    // only reads: it adds a condition on a bound user Id.
    String soql = 'SELECT Id FROM User WHERE Id = :userId AND (' + condition + ') LIMIT 1';
    return !Database.queryWithBinds(soql, new Map<String, Object>{ 'userId' => userId }, AccessLevel.SYSTEM_MODE)
      .isEmpty();
  }

  /** Whether the record matches the rule's record filter, such as "OwnerId = $User.Id". */
  @TestVisible
  private static Boolean recordMatches(String filter, String objectApiName, Id recordId, Id userId) {
    if (String.isBlank(filter)) {
      return true;
    }
    Schema.SObjectType objectType = Schema.getGlobalDescribe().get(objectApiName);
    if (objectType == null) {
      throw new IllegalArgumentException('unknown object ' + objectApiName);
    }
    String condition = replaceUserFields(filter, userId);
    // The filter is the org's own restriction rule, written by an administrator; the object name
    // comes from the describe, and the record Id is a bind variable.
    String soql =
      'SELECT Id FROM ' +
      String.escapeSingleQuotes(objectType.getDescribe().getName()) +
      ' WHERE Id = :recordId AND (' +
      condition +
      ') LIMIT 1';
    return !Database.queryWithBinds(soql, new Map<String, Object>{ 'recordId' => recordId }, AccessLevel.SYSTEM_MODE)
      .isEmpty();
  }

  /** Replaces each $User.Field in a record filter with the user's value, as a SOQL literal. */
  private static String replaceUserFields(String filter, Id userId) {
    Set<String> paths = new Set<String>();
    Matcher finder = USER_FIELD.matcher(filter);
    while (finder.find()) {
      paths.add(finder.group(1));
    }
    if (paths.isEmpty()) {
      return filter;
    }
    List<String> selected = new List<String>();
    for (String path : paths) {
      selected.add(String.escapeSingleQuotes(path));
    }
    SObject user = Database.queryWithBinds(
      'SELECT ' + String.join(selected, ', ') + ' FROM User WHERE Id = :userId LIMIT 1',
      new Map<String, Object>{ 'userId' => userId },
      AccessLevel.SYSTEM_MODE
    )[0];
    String result = filter;
    for (String path : paths) {
      result = result.replace('$User.' + path, literal(valueAt(user, path)));
    }
    return result;
  }

  private static Object valueAt(SObject row, String path) {
    List<String> parts = path.split('\\.');
    SObject current = row;
    for (Integer i = 0; i < parts.size() - 1; i++) {
      current = current == null ? null : current.getSObject(parts[i]);
    }
    return current == null ? null : current.get(parts[parts.size() - 1]);
  }

  @TestVisible
  private static String literal(Object value) {
    if (value == null) {
      return 'null';
    }
    if (value instanceof Boolean || value instanceof Decimal || value instanceof Integer) {
      return String.valueOf(value);
    }
    if (value instanceof Date) {
      Date day = (Date) value;
      return String.valueOf(day.year()) +
        '-' +
        String.valueOf(day.month()).leftPad(2, '0') +
        '-' +
        String.valueOf(day.day()).leftPad(2, '0');
    }
    if (value instanceof Datetime) {
      return ((Datetime) value).formatGmt('yyyy-MM-dd\'T\'HH:mm:ss\'Z\'');
    }
    return '\'' + String.escapeSingleQuotes(String.valueOf(value)) + '\'';
  }

  /** Replaces each "$Permission.Name = true" with a condition that is true when the test holds. */
  private static String replacePermissionTests(String criteria, Id userId) {
    Matcher finder = PERMISSION_TEST.matcher(criteria);
    String result = criteria;
    while (finder.find()) {
      Boolean expected = finder.group(2).toLowerCase() == 'true';
      Boolean holds = hasCustomPermission(userId, finder.group(1)) == expected;
      result = result.replace(finder.group(0), holds ? 'Id != null' : 'Id = null');
    }
    return result;
  }

  private static Boolean hasCustomPermission(Id userId, String developerName) {
    return [
        SELECT COUNT()
        FROM SetupEntityAccess
        WHERE
          SetupEntityId IN (SELECT Id FROM CustomPermission WHERE DeveloperName = :developerName)
          AND ParentId IN (SELECT PermissionSetId FROM PermissionSetAssignment WHERE AssigneeId = :userId)
        WITH SYSTEM_MODE
      ] > 0;
  }

  // ---------------------------------------------------------------------------------------------
  // Reading the rules.

  private List<Definition> loadDefinitions() {
    if (definitionsOverride != null) {
      return definitionsOverride;
    }
    if (!loaded) {
      loaded = true;
      definitions = readThroughTooling();
    }
    return definitions;
  }

  /** Tests can't create a Named Credential, so they say whether one exists. */
  @TestVisible
  private static Boolean namedCredentialExists;

  private static List<Definition> readThroughTooling() {
    Boolean connected = namedCredentialExists != null
      ? namedCredentialExists
      : [SELECT COUNT() FROM NamedCredential WHERE DeveloperName = :NAMED_CREDENTIAL WITH SYSTEM_MODE] > 0;
    if (!connected) {
      return null;
    }
    List<Definition> found = new List<Definition>();
    String path = '/services/data/v67.0/tooling/query/?q=' + EncodingUtil.urlEncode(TOOLING_QUERY, 'UTF-8');
    try {
      // Restriction rules are few (Salesforce allows a handful per object), but follow paging anyway.
      for (Integer page = 0; path != null && page < 10; page++) {
        HttpRequest request = new HttpRequest();
        request.setEndpoint('callout:' + NAMED_CREDENTIAL + path);
        request.setMethod('GET');
        request.setTimeout(20000);
        HttpResponse response = new Http().send(request);
        if (response.getStatusCode() != 200) {
          return null;
        }
        Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(response.getBody());
        for (Object row : (List<Object>) body.get('records')) {
          found.add(definitionFrom((Map<String, Object>) row));
        }
        path = body.get('done') == true ? null : (String) body.get('nextRecordsUrl');
      }
    } catch (CalloutException e) {
      return null;
    }
    return found;
  }

  private static Definition definitionFrom(Map<String, Object> row) {
    Definition rule = new Definition();
    rule.label = (String) row.get('MasterLabel');
    rule.targetEntity = (String) row.get('TargetEntity');
    rule.userCriteria = (String) row.get('UserCriteria');
    rule.recordFilter = (String) row.get('RecordFilter');
    rule.isActive = row.get('IsActive') == true;
    rule.enforcementType = (String) row.get('EnforcementType');
    return rule;
  }
}
