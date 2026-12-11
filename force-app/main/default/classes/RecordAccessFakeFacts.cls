/**
 * In-memory RecordAccessFacts for tests: describe an org's sharing setup in a few lines, including
 * sharing-rule and territory shares that Apex tests can't create for real (see ADR 002).
 */
@IsTest
public class RecordAccessFakeFacts implements RecordAccessFacts {
  private static Integer idCounter = 0;

  public Map<Id, RecordAccessFactTypes.UserFact> users = new Map<Id, RecordAccessFactTypes.UserFact>();
  public Map<Id, RecordAccessFactTypes.RecordFact> records = new Map<Id, RecordAccessFactTypes.RecordFact>();
  public Map<String, String> sharingModels = new Map<String, String>();
  public Map<String, String> externalSharingModels = new Map<String, String>();
  public Map<Id, List<Id>> managerChains = new Map<Id, List<Id>>();
  public Map<Id, RecordAccessFactTypes.RoleFact> roles = new Map<Id, RecordAccessFactTypes.RoleFact>();
  public Map<Id, Map<Id, RecordAccessFactTypes.GroupFact>> groupsByUser = new Map<Id, Map<Id, RecordAccessFactTypes.GroupFact>>();
  public Map<Id, List<RecordAccessFactTypes.ShareFact>> shares = new Map<Id, List<RecordAccessFactTypes.ShareFact>>();
  public Map<String, List<RecordAccessFactTypes.ShareFact>> accountChildShares = new Map<String, List<RecordAccessFactTypes.ShareFact>>();
  public Map<Id, RecordAccessFactTypes.PrincipalFact> principals = new Map<Id, RecordAccessFactTypes.PrincipalFact>();
  public Map<String, RecordAccessFactTypes.PermissionFact> permissions = new Map<String, RecordAccessFactTypes.PermissionFact>();
  public Map<String, RecordAccessFactTypes.FieldPermissionFact> fieldPermissions = new Map<String, RecordAccessFactTypes.FieldPermissionFact>();
  public Map<String, RecordAccessFactTypes.SalesforceVerdict> verdicts = new Map<String, RecordAccessFactTypes.SalesforceVerdict>();
  public Map<String, RecordAccessFactTypes.SalesforceFieldVerdict> fieldVerdicts = new Map<String, RecordAccessFactTypes.SalesforceFieldVerdict>();

  // --- Builders ------------------------------------------------------------------------------

  public static Id fakeId(Schema.SObjectType type) {
    idCounter++;
    String suffix = String.valueOf(idCounter).leftPad(12, '0');
    return Id.valueOf(type.getDescribe().getKeyPrefix() + suffix);
  }

  public Id addRole(String name, Id parentRoleId) {
    Id roleId = fakeId(Schema.UserRole.SObjectType);
    roles.put(roleId, new RecordAccessFactTypes.RoleFact(roleId, name, parentRoleId));
    return roleId;
  }

  public Id addUser(String name, Id roleId) {
    RecordAccessFactTypes.UserFact user = new RecordAccessFactTypes.UserFact();
    user.id = fakeId(Schema.User.SObjectType);
    user.name = name;
    user.roleId = roleId;
    users.put(user.id, user);
    groupsByUser.put(user.id, new Map<Id, RecordAccessFactTypes.GroupFact>());
    RecordAccessFactTypes.PrincipalFact principal = new RecordAccessFactTypes.PrincipalFact();
    principal.id = user.id;
    principal.label = name;
    principal.isGroup = false;
    principal.roleId = roleId;
    principals.put(user.id, principal);
    return user.id;
  }

  /** A group the given user belongs to. */
  public Id addGroupMembership(Id userId, String label, String via) {
    Id groupId = fakeId(Schema.Group.SObjectType);
    putMembership(userId, groupId, label, via);
    return groupId;
  }

  public void putMembership(Id userId, Id groupId, String label, String via) {
    groupsByUser.get(userId).put(groupId, new RecordAccessFactTypes.GroupFact(groupId, label, via));
  }

  /** A group nobody in the test belongs to, optionally tied to a role (Role and RoleAndSubordinates groups). */
  public Id addGroup(String label, String groupType, Id roleId) {
    Id groupId = fakeId(Schema.Group.SObjectType);
    RecordAccessFactTypes.PrincipalFact principal = new RecordAccessFactTypes.PrincipalFact();
    principal.id = groupId;
    principal.label = label;
    principal.isGroup = true;
    principal.groupType = groupType;
    principal.roleId = roleId;
    principals.put(groupId, principal);
    return groupId;
  }

  public Id addRecord(Schema.SObjectType type, Id ownerId) {
    RecordAccessFactTypes.RecordFact record = new RecordAccessFactTypes.RecordFact();
    record.id = fakeId(type);
    record.objectApiName = type.getDescribe().getName();
    record.objectLabel = type.getDescribe().getLabel();
    record.ownerId = ownerId;
    if (ownerId != null && users.containsKey(ownerId)) {
      record.ownerName = users.get(ownerId).name;
      record.ownerRoleId = users.get(ownerId).roleId;
    } else if (ownerId != null) {
      record.ownerName = 'Owning Queue';
    }
    records.put(record.id, record);
    return record.id;
  }

  public void share(Id recordId, Id userOrGroupId, String rowCause, Integer level) {
    if (!shares.containsKey(recordId)) {
      shares.put(recordId, new List<RecordAccessFactTypes.ShareFact>());
    }
    shares.get(recordId).add(new RecordAccessFactTypes.ShareFact(userOrGroupId, rowCause, level));
  }

  public void shareAccountChild(Id accountId, String childObject, Id userOrGroupId, String rowCause, Integer level) {
    String key = accountId + ':' + childObject;
    if (!accountChildShares.containsKey(key)) {
      accountChildShares.put(key, new List<RecordAccessFactTypes.ShareFact>());
    }
    accountChildShares.get(key).add(new RecordAccessFactTypes.ShareFact(userOrGroupId, rowCause, level));
  }

  /** Object permissions for a user, all from one source. */
  public RecordAccessFactTypes.PermissionFact grantObject(
    Id userId,
    String objectApiName,
    String source,
    List<String> perms
  ) {
    String key = userId + ':' + objectApiName;
    RecordAccessFactTypes.PermissionFact fact = permissions.containsKey(key)
      ? permissions.get(key)
      : new RecordAccessFactTypes.PermissionFact();
    fact.assigned.add(source);
    for (String perm : perms) {
      fact.grant(perm, source);
      switch on perm {
        when 'Read' {
          fact.canRead = true;
        }
        when 'Edit' {
          fact.canEdit = true;
        }
        when 'Delete' {
          fact.canDelete = true;
        }
        when 'ViewAll' {
          fact.viewAll = true;
        }
        when 'ModifyAll' {
          fact.modifyAll = true;
        }
        when 'ViewAllData' {
          fact.viewAllData = true;
        }
        when 'ModifyAllData' {
          fact.modifyAllData = true;
        }
        when 'ViewEditConvertedLeads' {
          fact.viewEditConvertedLeads = true;
        }
      }
    }
    permissions.put(key, fact);
    return fact;
  }

  /** Salesforce's own answer for a user and record (what UserRecordAccess would return). */
  public void salesforceSays(Id userId, Id recordId, Boolean canRead, Boolean canEdit, Boolean canDelete) {
    RecordAccessFactTypes.SalesforceVerdict verdict = new RecordAccessFactTypes.SalesforceVerdict();
    verdict.canRead = canRead;
    verdict.canEdit = canEdit;
    verdict.canDelete = canDelete;
    verdict.maxAccessLevel = canDelete ? 'All' : (canEdit ? 'Edit' : (canRead ? 'Read' : 'None'));
    verdicts.put(userId + ':' + recordId, verdict);
  }

  // --- RecordAccessFacts ---------------------------------------------------------------------

  public RecordAccessFactTypes.UserFact getUser(Id userId) {
    return users.get(userId);
  }

  public RecordAccessFactTypes.RecordFact getRecord(Id recordId) {
    return records.get(recordId);
  }

  public String getInternalSharingModel(String objectApiName) {
    return sharingModels.containsKey(objectApiName) ? sharingModels.get(objectApiName) : 'Private';
  }

  public String getExternalSharingModel(String objectApiName) {
    return externalSharingModels.containsKey(objectApiName) ? externalSharingModels.get(objectApiName) : 'Private';
  }

  public List<Id> getManagerChain(Id userId) {
    return managerChains.containsKey(userId) ? managerChains.get(userId) : new List<Id>();
  }

  public Map<Id, RecordAccessFactTypes.RoleFact> getRoles() {
    return roles;
  }

  public Map<Id, RecordAccessFactTypes.GroupFact> getGroupsContainingUser(RecordAccessFactTypes.UserFact user) {
    return groupsByUser.get(user.id);
  }

  public List<RecordAccessFactTypes.ShareFact> getShares(String objectApiName, Id recordId) {
    return shares.containsKey(recordId) ? shares.get(recordId) : new List<RecordAccessFactTypes.ShareFact>();
  }

  public List<RecordAccessFactTypes.ShareFact> getAccountChildShares(Id accountId, String childObjectApiName) {
    String key = accountId + ':' + childObjectApiName;
    return accountChildShares.containsKey(key)
      ? accountChildShares.get(key)
      : new List<RecordAccessFactTypes.ShareFact>();
  }

  public Map<Id, RecordAccessFactTypes.PrincipalFact> describePrincipals(Set<Id> userOrGroupIds) {
    Map<Id, RecordAccessFactTypes.PrincipalFact> found = new Map<Id, RecordAccessFactTypes.PrincipalFact>();
    for (Id principalId : userOrGroupIds) {
      if (principals.containsKey(principalId)) {
        found.put(principalId, principals.get(principalId));
      }
    }
    return found;
  }

  public RecordAccessFactTypes.PermissionFact getPermissions(Id userId, String objectApiName) {
    String key = userId + ':' + objectApiName;
    return permissions.containsKey(key) ? permissions.get(key) : new RecordAccessFactTypes.PermissionFact();
  }

  public RecordAccessFactTypes.FieldPermissionFact getFieldPermissions(
    Id userId,
    String objectApiName,
    String fieldApiName
  ) {
    String key = userId + ':' + objectApiName + '.' + fieldApiName;
    if (fieldPermissions.containsKey(key)) {
      return fieldPermissions.get(key);
    }
    RecordAccessFactTypes.FieldPermissionFact fact = new RecordAccessFactTypes.FieldPermissionFact();
    fact.fieldApiName = fieldApiName;
    fact.fieldLabel = fieldApiName;
    return fact;
  }

  public RecordAccessFactTypes.SalesforceVerdict getSalesforceVerdict(Id userId, Id recordId) {
    String key = userId + ':' + recordId;
    return verdicts.containsKey(key) ? verdicts.get(key) : new RecordAccessFactTypes.SalesforceVerdict();
  }

  public RecordAccessFactTypes.SalesforceFieldVerdict getSalesforceFieldVerdict(
    Id userId,
    String objectApiName,
    String fieldApiName
  ) {
    String key = userId + ':' + objectApiName + '.' + fieldApiName;
    return fieldVerdicts.containsKey(key) ? fieldVerdicts.get(key) : new RecordAccessFactTypes.SalesforceFieldVerdict();
  }
}
