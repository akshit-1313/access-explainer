/**
 * The one entry point the UI and the Agentforce action call. It decides who may run an explanation
 * and makes sure the result never shows the viewer record data they can't see themselves.
 *
 * - Callers need the Access_Explainer_User custom permission. The analysis reads every user's
 *   sharing and permissions, which is setup knowledge, so it's opt-in.
 * - The analysis runs in system mode (RecordAccessSoqlFacts), but the record's name is read here
 *   in user mode: if the viewer can't read the record, the explanation shows its Id only.
 *   See ADR 003.
 */
public with sharing class RecordAccessExplainerService {
  public static final String CUSTOM_PERMISSION = 'Access_Explainer_User';

  @TestVisible
  private static RecordAccessFacts factsOverride;

  public class AccessExplainerException extends Exception {
  }

  /** Setup objects have no record sharing; explaining them would only produce made-up defaults. */
  @TestVisible
  private static final Set<String> SETUP_OBJECTS = new Set<String>{
    'User',
    'Group',
    'GroupMember',
    'UserRole',
    'Profile',
    'PermissionSet',
    'PermissionSetGroup',
    'PermissionSetAssignment',
    'RecordType',
    'Organization',
    'CustomPermission',
    'QueueSobject'
  };

  public static RecordAccessExplanation explain(Id userId, Id recordId, String fieldApiName) {
    return explain(userId, recordId, fieldApiName, facts());
  }

  /**
   * Same, with facts supplied by the caller: the invocable action passes one instance for all its
   * requests, so a user's roles, groups and permissions are read once.
   */
  public static RecordAccessExplanation explain(Id userId, Id recordId, String fieldApiName, RecordAccessFacts facts) {
    if (!FeatureManagement.checkPermission(CUSTOM_PERMISSION)) {
      throw new AccessExplainerException(
        'You need the Access Explainer User permission set to see why other users can or can\'t access records.'
      );
    }
    if (userId == null || userId.getSObjectType() != Schema.User.SObjectType) {
      throw new AccessExplainerException('Choose a user to explain access for.');
    }
    if (recordId == null) {
      throw new AccessExplainerException('Choose a record to explain access to.');
    }
    if (!isExplainable(recordId.getSObjectType())) {
      throw new AccessExplainerException(
        recordId.getSObjectType().getDescribe().getLabel() +
        ' is a setup object without record sharing. Access Explainer explains records of objects that have an owner, a parent record or an org-wide default.'
      );
    }
    String field = String.isBlank(fieldApiName) ? null : fieldApiName.trim();
    if (field != null && !fieldExists(recordId, field)) {
      throw new AccessExplainerException(
        'The ' + recordId.getSObjectType().getDescribe().getLabel() + ' object has no field named ' + field + '.'
      );
    }

    RecordAccessExplanation explanation;
    try {
      explanation = new RecordAccessExplainer(facts).explain(userId, recordId, field);
    } catch (IllegalArgumentException e) {
      throw new AccessExplainerException(e.getMessage());
    }
    explanation.recordLabel = viewerSafeLabel(recordId);
    return explanation;
  }

  /** A new facts instance; callers that explain several records can reuse it. */
  public static RecordAccessFacts facts() {
    return factsOverride != null ? factsOverride : new RecordAccessSoqlFacts();
  }

  /** Objects with sharing: an owner, a master-detail parent, or a sharing model of their own. */
  @TestVisible
  private static Boolean isExplainable(Schema.SObjectType type) {
    Schema.DescribeSObjectResult describe = type.getDescribe();
    String name = describe.getName();
    if (SETUP_OBJECTS.contains(name) || describe.isCustomSetting() || name.endsWith('__mdt')) {
      return false;
    }
    Map<String, Schema.SObjectField> fields = describe.fields.getMap();
    if (fields.containsKey('ownerid')) {
      return true;
    }
    for (Schema.SObjectField field : fields.values()) {
      if (field.getDescribe().getRelationshipOrder() == 0) {
        return true; // a master-detail child
      }
    }
    return false;
  }

  private static Boolean fieldExists(Id recordId, String fieldApiName) {
    return recordId.getSObjectType().getDescribe().fields.getMap().containsKey(fieldApiName.toLowerCase());
  }

  /** The record's name if the viewer may read it, otherwise null (the UI then shows the Id). */
  @TestVisible
  private static String viewerSafeLabel(Id recordId) {
    Schema.DescribeSObjectResult objectDescribe = recordId.getSObjectType().getDescribe();
    String nameField;
    for (Schema.SObjectField field : objectDescribe.fields.getMap().values()) {
      if (field.getDescribe().isNameField()) {
        nameField = field.getDescribe().getName();
        break;
      }
    }
    if (nameField == null) {
      return null;
    }
    // The object and field names come from the describe; the Id is a bind variable. USER_MODE
    // applies the viewer's sharing, object and field permissions.
    String soql =
      'SELECT ' +
      String.escapeSingleQuotes(nameField) +
      ' FROM ' +
      String.escapeSingleQuotes(objectDescribe.getName()) +
      ' WHERE Id = :recordId LIMIT 1';
    try {
      List<SObject> rows = Database.queryWithBinds(
        soql,
        new Map<String, Object>{ 'recordId' => recordId },
        AccessLevel.USER_MODE
      );
      return rows.isEmpty() ? null : String.valueOf(rows[0].get(nameField));
    } catch (QueryException e) {
      return null; // No object or field access for the viewer.
    }
  }
}
