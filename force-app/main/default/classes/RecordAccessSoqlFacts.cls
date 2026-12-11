/**
 * Reads access facts from the org.
 *
 * Runs without sharing on purpose: explaining another user's access means reading share rows,
 * group memberships and permission assignments the viewer may not see. RecordAccessExplainerService
 * guards who may call it, and nothing here returns record data, only names of users, groups, roles
 * and permissions (see ADR 003).
 *
 * Results that don't depend on the record (roles, org-wide defaults, a user's groups and
 * permissions) are cached per instance, so explaining many records for one user stays within
 * the SOQL limit.
 */
public without sharing class RecordAccessSoqlFacts implements RecordAccessFacts {
  /** Objects whose org-wide default lives on Organization; EntityDefinition reports them wrongly. */
  private static final Map<String, String> ORGANIZATION_DEFAULT_FIELDS = new Map<String, String>{
    'Account' => 'DefaultAccountAccess',
    'Case' => 'DefaultCaseAccess',
    'Contact' => 'DefaultContactAccess',
    'Opportunity' => 'DefaultOpportunityAccess',
    'Lead' => 'DefaultLeadAccess',
    'Campaign' => 'DefaultCampaignAccess'
  };
  /** Child objects whose access an Account share can grant, and the AccountShare field that holds it. */
  private static final Map<String, String> ACCOUNT_CHILD_LEVEL_FIELDS = new Map<String, String>{
    'Case' => 'CaseAccessLevel',
    'Contact' => 'ContactAccessLevel',
    'Opportunity' => 'OpportunityAccessLevel'
  };
  private static final Set<String> ROLE_GROUP_TYPES = new Set<String>{
    'Role',
    'RoleAndSubordinates',
    'RoleAndSubordinatesInternal'
  };
  private static final Set<String> MANAGER_GROUP_TYPES = new Set<String>{ 'Manager', 'ManagerAndSubordinatesInternal' };
  private static final Set<String> ACTIVITY_OBJECTS = new Set<String>{ 'Task', 'Event' };
  /** User types that hold an external (partner or customer) licence and get the external default. */
  @TestVisible
  private static final Set<String> PARTNER_USER_TYPES = new Set<String>{ 'PowerPartner' };
  @TestVisible
  private static final Set<String> CUSTOMER_USER_TYPES = new Set<String>{
    'PowerCustomerSuccess',
    'CustomerSuccess',
    'CspLitePortal'
  };
  /** Public groups can nest; Salesforce allows deep nesting, but real orgs rarely pass a few levels. */
  private static final Integer MAX_GROUP_NESTING = 10;
  private static final Integer MAX_MANAGER_DEPTH = 20;

  private Map<Id, RecordAccessFactTypes.RoleFact> roles;
  private Organization organizationDefaults;
  private Map<String, String> sharingModels = new Map<String, String>();
  private Map<String, String> externalSharingModels = new Map<String, String>();
  private Map<Id, List<Id>> managerChains = new Map<Id, List<Id>>();
  private Map<Id, Map<Id, RecordAccessFactTypes.GroupFact>> groupsByUser = new Map<Id, Map<Id, RecordAccessFactTypes.GroupFact>>();
  private Map<Id, List<PermissionSetAssignment>> assignmentsByUser = new Map<Id, List<PermissionSetAssignment>>();
  private Map<String, RecordAccessFactTypes.PermissionFact> permissionsByUserAndObject = new Map<String, RecordAccessFactTypes.PermissionFact>();

  public RecordAccessFactTypes.UserFact getUser(Id userId) {
    List<User> users = [
      SELECT Id, Name, UserRoleId, IsActive, UserType, UserPermissionsMarketingUser
      FROM User
      WHERE Id = :userId
      WITH SYSTEM_MODE
      LIMIT 1
    ];
    if (users.isEmpty()) {
      return null;
    }
    RecordAccessFactTypes.UserFact fact = new RecordAccessFactTypes.UserFact();
    fact.id = users[0].Id;
    fact.name = users[0].Name;
    fact.roleId = users[0].UserRoleId;
    fact.isActive = users[0].IsActive;
    fact.userType = users[0].UserType;
    fact.isMarketingUser = users[0].UserPermissionsMarketingUser;
    return fact;
  }

  public RecordAccessFactTypes.RecordFact getRecord(Id recordId) {
    Schema.DescribeSObjectResult objectDescribe = recordId.getSObjectType().getDescribe();
    Map<String, Schema.SObjectField> fields = objectDescribe.fields.getMap();
    String objectApiName = objectDescribe.getName();

    List<String> selected = new List<String>{ 'Id' };
    Boolean hasOwner = fields.containsKey('ownerid');
    if (hasOwner) {
      selected.add('OwnerId');
    }
    Boolean hasAccount = ACCOUNT_CHILD_LEVEL_FIELDS.containsKey(objectApiName) && fields.containsKey('accountid');
    if (hasAccount) {
      selected.add('AccountId');
    }
    Schema.DescribeFieldResult masterField = hasOwner ? null : findMasterDetailField(fields);
    if (masterField != null) {
      selected.add(masterField.getName());
    }
    Boolean isActivity = ACTIVITY_OBJECTS.contains(objectApiName);
    if (isActivity) {
      selected.add('WhatId');
      selected.add('WhoId');
    }
    Boolean isLead = objectApiName == 'Lead';
    if (isLead) {
      selected.add('IsConverted');
    }

    // Field and object names come from the describe, never from input, and the Id is a bind variable.
    String soql =
      'SELECT ' +
      String.escapeSingleQuotes(String.join(selected, ', ')) +
      ' FROM ' +
      String.escapeSingleQuotes(objectApiName) +
      ' WHERE Id = :recordId LIMIT 1';
    List<SObject> rows = Database.queryWithBinds(
      soql,
      new Map<String, Object>{ 'recordId' => recordId },
      AccessLevel.SYSTEM_MODE
    );
    if (rows.isEmpty()) {
      return null;
    }
    SObject row = rows[0];

    RecordAccessFactTypes.RecordFact fact = new RecordAccessFactTypes.RecordFact();
    fact.id = row.Id;
    fact.objectApiName = objectApiName;
    fact.objectLabel = objectDescribe.getLabel();
    if (hasOwner) {
      fact.ownerId = (Id) row.get('OwnerId');
      describeOwner(fact);
    }
    if (hasAccount) {
      fact.accountId = (Id) row.get('AccountId');
    }
    if (masterField != null) {
      fact.masterId = (Id) row.get(masterField.getName());
      fact.writeRequiresMasterRead = masterField.isWriteRequiresMasterRead();
    }
    if (isActivity) {
      fact.whatId = (Id) row.get('WhatId');
      fact.whoId = (Id) row.get('WhoId');
    }
    if (isLead) {
      fact.isConvertedLead = row.get('IsConverted') == true;
    }
    return fact;
  }

  public String getInternalSharingModel(String objectApiName) {
    if (sharingModels.containsKey(objectApiName)) {
      return sharingModels.get(objectApiName);
    }
    String model;
    if (ORGANIZATION_DEFAULT_FIELDS.containsKey(objectApiName)) {
      model = normaliseSharingModel(
        (String) loadOrganizationDefaults().get(ORGANIZATION_DEFAULT_FIELDS.get(objectApiName))
      );
    } else {
      List<EntityDefinition> definitions = [
        SELECT InternalSharingModel
        FROM EntityDefinition
        WHERE QualifiedApiName = :objectApiName
        WITH SYSTEM_MODE
        LIMIT 1
      ];
      model = definitions.isEmpty() ? 'Private' : normaliseSharingModel(definitions[0].InternalSharingModel);
    }
    sharingModels.put(objectApiName, model);
    return model;
  }

  public String getExternalSharingModel(String objectApiName) {
    if (!externalSharingModels.containsKey(objectApiName)) {
      String model = 'Private';
      for (EntityDefinition definition : [
        SELECT ExternalSharingModel
        FROM EntityDefinition
        WHERE QualifiedApiName = :objectApiName
        WITH SYSTEM_MODE
        LIMIT 1
      ]) {
        model = normaliseSharingModel(definition.ExternalSharingModel);
      }
      externalSharingModels.put(objectApiName, model);
    }
    return externalSharingModels.get(objectApiName);
  }

  public List<Id> getManagerChain(Id userId) {
    if (!managerChains.containsKey(userId)) {
      List<Id> chain = new List<Id>();
      Id current = userId;
      for (Integer i = 0; i < MAX_MANAGER_DEPTH && current != null; i++) {
        Id manager;
        for (User u : [SELECT ManagerId FROM User WHERE Id = :current WITH SYSTEM_MODE LIMIT 1]) {
          manager = u.ManagerId;
        }
        if (manager == null || chain.contains(manager)) {
          break;
        }
        chain.add(manager);
        current = manager;
      }
      managerChains.put(userId, chain);
    }
    return managerChains.get(userId);
  }

  /**
   * Organization uses None, Read, Edit, ReadEditTransfer and All; EntityDefinition uses Private,
   * Read, ReadWrite, ReadWriteTransfer and FullAccess. Both map to the EntityDefinition names.
   */
  @TestVisible
  private static String normaliseSharingModel(String value) {
    switch on value {
      when 'None', 'Private' {
        return 'Private';
      }
      when 'Read' {
        return 'Read';
      }
      when 'Edit', 'ReadWrite' {
        return 'ReadWrite';
      }
      when 'ReadEditTransfer', 'ReadWriteTransfer' {
        return 'ReadWriteTransfer';
      }
      when 'All', 'FullAccess' {
        return 'FullAccess';
      }
      when 'ControlledByParent', 'ControlledByCampaign', 'ControlledByLeadOrContact' {
        return RecordAccessLevels.CONTROLLED_BY_PARENT;
      }
      when else {
        return 'Private';
      }
    }
  }

  public Map<Id, RecordAccessFactTypes.RoleFact> getRoles() {
    if (roles == null) {
      roles = new Map<Id, RecordAccessFactTypes.RoleFact>();
      for (UserRole role : [SELECT Id, Name, ParentRoleId FROM UserRole WITH SYSTEM_MODE LIMIT 50000]) {
        roles.put(role.Id, new RecordAccessFactTypes.RoleFact(role.Id, role.Name, role.ParentRoleId));
      }
    }
    return roles;
  }

  public Map<Id, RecordAccessFactTypes.GroupFact> getGroupsContainingUser(RecordAccessFactTypes.UserFact user) {
    if (groupsByUser.containsKey(user.id)) {
      return groupsByUser.get(user.id);
    }
    Map<Id, RecordAccessFactTypes.GroupFact> found = new Map<Id, RecordAccessFactTypes.GroupFact>();

    // 1. Groups and queues the user is a direct member of.
    for (GroupMember membership : [
      SELECT GroupId, Group.Name, Group.Type
      FROM GroupMember
      WHERE UserOrGroupId = :user.id
      WITH SYSTEM_MODE
    ]) {
      found.put(
        membership.GroupId,
        new RecordAccessFactTypes.GroupFact(
          membership.GroupId,
          groupLabel(membership.Group.Type, membership.Group.Name, null),
          'a direct member'
        )
      );
    }

    // 2. Role groups: the user's own role, and "role and subordinates" of that role and every role above it.
    if (user.roleId != null) {
      Map<Id, RecordAccessFactTypes.RoleFact> allRoles = getRoles();
      List<Id> chain = roleAndAncestors(user.roleId, allRoles);
      for (Group roleGroup : [
        SELECT Id, Type, RelatedId
        FROM Group
        WHERE RelatedId IN :chain AND Type IN :ROLE_GROUP_TYPES
        WITH SYSTEM_MODE
      ]) {
        Boolean ownRole = roleGroup.RelatedId == user.roleId;
        if (roleGroup.Type == 'Role' && !ownRole) {
          continue; // A plain Role group holds only users in that exact role.
        }
        if (roleGroup.Type == 'RoleAndSubordinatesInternal' && user.userType != 'Standard') {
          continue; // "Role and internal subordinates" leaves out partner and customer users.
        }
        String roleName = allRoles.containsKey(roleGroup.RelatedId) ? allRoles.get(roleGroup.RelatedId).name : 'a role';
        found.put(
          roleGroup.Id,
          new RecordAccessFactTypes.GroupFact(
            roleGroup.Id,
            groupLabel(roleGroup.Type, null, roleName),
            ownRole ? 'their role is ' + roleName : 'their role is below ' + roleName
          )
        );
      }
    }

    // 3. All Internal Users.
    if (user.userType == 'Standard') {
      for (Group everyone : [SELECT Id FROM Group WHERE Type = 'Organization' WITH SYSTEM_MODE LIMIT 1]) {
        found.put(
          everyone.Id,
          new RecordAccessFactTypes.GroupFact(everyone.Id, 'All Internal Users', 'an internal user')
        );
      }
    }

    // 3b. All Partner Users and All Customer Portal Users.
    String everyoneType = PARTNER_USER_TYPES.contains(user.userType)
      ? 'PRMOrganization'
      : (CUSTOMER_USER_TYPES.contains(user.userType) ? 'AllCustomerPortal' : null);
    if (everyoneType != null) {
      for (Group everyone : [SELECT Id, Type FROM Group WHERE Type = :everyoneType WITH SYSTEM_MODE LIMIT 1]) {
        found.put(
          everyone.Id,
          new RecordAccessFactTypes.GroupFact(
            everyone.Id,
            groupLabel(everyone.Type, null, null),
            everyoneType == 'PRMOrganization' ? 'a partner user' : 'a customer user'
          )
        );
      }
    }

    // 4. Public groups that contain any group found so far, level by level.
    Set<Id> frontier = new Set<Id>(found.keySet());
    for (Integer depth = 0; depth < MAX_GROUP_NESTING && !frontier.isEmpty(); depth++) {
      Set<Id> next = new Set<Id>();
      for (GroupMember membership : [
        SELECT GroupId, Group.Name, Group.Type, UserOrGroupId
        FROM GroupMember
        WHERE UserOrGroupId IN :frontier
        WITH SYSTEM_MODE
      ]) {
        if (found.containsKey(membership.GroupId)) {
          continue;
        }
        RecordAccessFactTypes.GroupFact child = found.get(membership.UserOrGroupId);
        found.put(
          membership.GroupId,
          new RecordAccessFactTypes.GroupFact(
            membership.GroupId,
            groupLabel(membership.Group.Type, membership.Group.Name, null),
            'it contains ' + child.label
          )
        );
        next.add(membership.GroupId);
      }
      frontier = next;
    }

    groupsByUser.put(user.id, found);
    return found;
  }

  public List<RecordAccessFactTypes.ShareFact> getShares(String objectApiName, Id recordId) {
    ShareObject share = shareObjectFor(objectApiName, null);
    if (share == null) {
      return new List<RecordAccessFactTypes.ShareFact>();
    }
    return readShares(share, recordId);
  }

  public List<RecordAccessFactTypes.ShareFact> getAccountChildShares(Id accountId, String childObjectApiName) {
    if (accountId == null || !ACCOUNT_CHILD_LEVEL_FIELDS.containsKey(childObjectApiName)) {
      return new List<RecordAccessFactTypes.ShareFact>();
    }
    ShareObject share = shareObjectFor('Account', ACCOUNT_CHILD_LEVEL_FIELDS.get(childObjectApiName));
    return readShares(share, accountId);
  }

  public Map<Id, RecordAccessFactTypes.PrincipalFact> describePrincipals(Set<Id> userOrGroupIds) {
    Map<Id, RecordAccessFactTypes.PrincipalFact> principals = new Map<Id, RecordAccessFactTypes.PrincipalFact>();
    if (userOrGroupIds == null || userOrGroupIds.isEmpty()) {
      return principals;
    }
    for (User u : [SELECT Id, Name, UserRoleId FROM User WHERE Id IN :userOrGroupIds WITH SYSTEM_MODE]) {
      RecordAccessFactTypes.PrincipalFact principal = new RecordAccessFactTypes.PrincipalFact();
      principal.id = u.Id;
      principal.label = u.Name;
      principal.isGroup = false;
      principal.roleId = u.UserRoleId;
      principals.put(u.Id, principal);
    }
    Map<Id, RecordAccessFactTypes.RoleFact> allRoles;
    for (Group g : [SELECT Id, Name, Type, RelatedId FROM Group WHERE Id IN :userOrGroupIds WITH SYSTEM_MODE]) {
      RecordAccessFactTypes.PrincipalFact principal = new RecordAccessFactTypes.PrincipalFact();
      principal.id = g.Id;
      principal.isGroup = true;
      principal.groupType = g.Type;
      String roleName;
      if (ROLE_GROUP_TYPES.contains(g.Type)) {
        allRoles = allRoles == null ? getRoles() : allRoles;
        principal.roleId = g.RelatedId;
        roleName = allRoles.containsKey(g.RelatedId) ? allRoles.get(g.RelatedId).name : 'a role';
      }
      if (MANAGER_GROUP_TYPES.contains(g.Type)) {
        principal.relatedUserId = g.RelatedId;
      }
      principal.label = groupLabel(g.Type, g.Name, roleName);
      principals.put(g.Id, principal);
    }
    nameManagerGroups(principals);
    return principals;
  }

  public RecordAccessFactTypes.PermissionFact getPermissions(Id userId, String objectApiName) {
    String key = userId + ':' + objectApiName;
    if (permissionsByUserAndObject.containsKey(key)) {
      return permissionsByUserAndObject.get(key);
    }
    List<PermissionSetAssignment> assignments = loadAssignments(userId);
    Map<Id, String> sourceByPermissionSet = new Map<Id, String>();
    RecordAccessFactTypes.PermissionFact fact = new RecordAccessFactTypes.PermissionFact();
    for (PermissionSetAssignment assignment : assignments) {
      String source = sourceName(assignment);
      sourceByPermissionSet.put(assignment.PermissionSetId, source);
      fact.assigned.add(source);
      if (assignment.PermissionSet.PermissionsViewAllData) {
        fact.viewAllData = true;
        fact.grant('ViewAllData', source);
      }
      if (assignment.PermissionSet.PermissionsModifyAllData) {
        fact.modifyAllData = true;
        fact.grant('ModifyAllData', source);
      }
      if (assignment.PermissionSet.PermissionsAllowViewEditConvertedLeads) {
        fact.viewEditConvertedLeads = true;
        fact.grant('ViewEditConvertedLeads', source);
      }
    }
    for (ObjectPermissions permissions : [
      SELECT
        ParentId,
        PermissionsRead,
        PermissionsEdit,
        PermissionsDelete,
        PermissionsViewAllRecords,
        PermissionsModifyAllRecords
      FROM ObjectPermissions
      WHERE ParentId IN :sourceByPermissionSet.keySet() AND SobjectType = :objectApiName
      WITH SYSTEM_MODE
    ]) {
      String source = sourceByPermissionSet.get(permissions.ParentId);
      if (permissions.PermissionsRead) {
        fact.canRead = true;
        fact.grant('Read', source);
      }
      if (permissions.PermissionsEdit) {
        fact.canEdit = true;
        fact.grant('Edit', source);
      }
      if (permissions.PermissionsDelete) {
        fact.canDelete = true;
        fact.grant('Delete', source);
      }
      if (permissions.PermissionsViewAllRecords) {
        fact.viewAll = true;
        fact.grant('ViewAll', source);
      }
      if (permissions.PermissionsModifyAllRecords) {
        fact.modifyAll = true;
        fact.grant('ModifyAll', source);
      }
    }
    if (ACTIVITY_OBJECTS.contains(objectApiName)) {
      addActivityPermissions(fact, assignments, objectApiName);
    }
    permissionsByUserAndObject.put(key, fact);
    return fact;
  }

  /**
   * Tasks and Events have no ObjectPermissions rows. Every user may read the activities that reach
   * them; editing and deleting them needs the Edit Tasks or Edit Events user permission.
   */
  private static void addActivityPermissions(
    RecordAccessFactTypes.PermissionFact fact,
    List<PermissionSetAssignment> assignments,
    String objectApiName
  ) {
    fact.canRead = true;
    fact.grant(
      'Read',
      'the platform for every user (activities need no object permission to read; sharing decides which ones a user sees)'
    );
    String permission = objectApiName == 'Task' ? 'PermissionsEditTask' : 'PermissionsEditEvent';
    String permissionLabel = objectApiName == 'Task' ? 'Edit Tasks' : 'Edit Events';
    for (PermissionSetAssignment assignment : assignments) {
      if ((Boolean) assignment.PermissionSet.get(permission)) {
        String source = permissionLabel + ' in ' + sourceName(assignment);
        fact.canEdit = true;
        fact.canDelete = true;
        fact.grant('Edit', source);
        fact.grant('Delete', source);
      }
    }
  }

  public RecordAccessFactTypes.FieldPermissionFact getFieldPermissions(
    Id userId,
    String objectApiName,
    String fieldApiName
  ) {
    RecordAccessFactTypes.FieldPermissionFact fact = new RecordAccessFactTypes.FieldPermissionFact();
    Schema.SObjectField field = Schema.getGlobalDescribe()
      .get(objectApiName)
      .getDescribe()
      .fields.getMap()
      .get(fieldApiName);
    Schema.DescribeFieldResult fieldDescribe = field.getDescribe();
    fact.fieldApiName = fieldDescribe.getName();
    fact.fieldLabel = fieldDescribe.getLabel();
    fact.isPermissionable = fieldDescribe.isPermissionable();
    if (!fact.isPermissionable) {
      return fact; // Required and system fields aren't controlled by field-level security.
    }
    Map<Id, String> sourceByPermissionSet = new Map<Id, String>();
    for (PermissionSetAssignment assignment : loadAssignments(userId)) {
      sourceByPermissionSet.put(assignment.PermissionSetId, sourceName(assignment));
    }
    String qualifiedField = objectApiName + '.' + fact.fieldApiName;
    for (FieldPermissions permissions : [
      SELECT ParentId, PermissionsRead, PermissionsEdit
      FROM FieldPermissions
      WHERE ParentId IN :sourceByPermissionSet.keySet() AND SobjectType = :objectApiName AND Field = :qualifiedField
      WITH SYSTEM_MODE
    ]) {
      String source = sourceByPermissionSet.get(permissions.ParentId);
      if (permissions.PermissionsRead) {
        fact.canRead = true;
        fact.readSources.add(source);
      }
      if (permissions.PermissionsEdit) {
        fact.canEdit = true;
        fact.editSources.add(source);
      }
    }
    return fact;
  }

  public RecordAccessFactTypes.SalesforceVerdict getSalesforceVerdict(Id userId, Id recordId) {
    RecordAccessFactTypes.SalesforceVerdict verdict = new RecordAccessFactTypes.SalesforceVerdict();
    for (UserRecordAccess access : [
      SELECT RecordId, HasReadAccess, HasEditAccess, HasDeleteAccess, MaxAccessLevel
      FROM UserRecordAccess
      WHERE UserId = :userId AND RecordId = :recordId
      WITH SYSTEM_MODE
    ]) {
      verdict.canRead = access.HasReadAccess;
      verdict.canEdit = access.HasEditAccess;
      verdict.canDelete = access.HasDeleteAccess;
      verdict.maxAccessLevel = access.MaxAccessLevel;
    }
    return verdict;
  }

  public RecordAccessFactTypes.SalesforceFieldVerdict getSalesforceFieldVerdict(
    Id userId,
    String objectApiName,
    String fieldApiName
  ) {
    // UserFieldAccess answers only lookups by DurableId; filtered queries fail with
    // QUERY_TOO_COMPLICATED. The DurableId is the field's FieldDefinition.DurableId plus the user
    // Id: "Account.Industry" for standard fields, but "01I….00N…" (object and field Ids) for
    // custom ones, so it's looked up rather than built from the API names.
    String fieldDurableId = objectApiName + '.' + fieldApiName;
    for (FieldDefinition definition : [
      SELECT DurableId
      FROM FieldDefinition
      WHERE EntityDefinition.QualifiedApiName = :objectApiName AND QualifiedApiName = :fieldApiName
      WITH SYSTEM_MODE
      LIMIT 1
    ]) {
      fieldDurableId = definition.DurableId;
    }
    String durableId = fieldDurableId + '.' + userId;
    RecordAccessFactTypes.SalesforceFieldVerdict verdict = new RecordAccessFactTypes.SalesforceFieldVerdict();
    for (UserFieldAccess access : [
      SELECT DurableId, IsAccessible, IsUpdatable
      FROM UserFieldAccess
      WHERE DurableId = :durableId
      WITH SYSTEM_MODE
    ]) {
      verdict.canRead = access.IsAccessible;
      verdict.canEdit = access.IsUpdatable;
    }
    return verdict;
  }

  // ---------------------------------------------------------------------------------------------

  private class ShareObject {
    String name;
    String parentField;
    String levelField;
  }

  /**
   * Standard objects use <Object>Share with <Object>Id and <Object>AccessLevel; custom objects use
   * <Object>__Share with ParentId and AccessLevel. Returns null for objects without a share object
   * (their sharing is public, or controlled by a parent).
   */
  private static ShareObject shareObjectFor(String objectApiName, String levelFieldOverride) {
    Boolean isCustom = objectApiName.endsWith('__c');
    String shareName = isCustom ? objectApiName.removeEnd('__c') + '__Share' : objectApiName + 'Share';
    Schema.SObjectType shareType = Schema.getGlobalDescribe().get(shareName);
    if (shareType == null) {
      return null;
    }
    ShareObject share = new ShareObject();
    share.name = shareType.getDescribe().getName();
    share.parentField = isCustom ? 'ParentId' : objectApiName + 'Id';
    share.levelField = levelFieldOverride != null
      ? levelFieldOverride
      : (isCustom ? 'AccessLevel' : objectApiName + 'AccessLevel');
    return share;
  }

  private static List<RecordAccessFactTypes.ShareFact> readShares(ShareObject share, Id recordId) {
    // Names come from the describe and fixed maps, never from input; the Id is a bind variable.
    String soql =
      'SELECT UserOrGroupId, RowCause, ' +
      String.escapeSingleQuotes(share.levelField) +
      ' FROM ' +
      String.escapeSingleQuotes(share.name) +
      ' WHERE ' +
      String.escapeSingleQuotes(share.parentField) +
      ' = :recordId';
    List<RecordAccessFactTypes.ShareFact> shares = new List<RecordAccessFactTypes.ShareFact>();
    Map<String, Object> binds = new Map<String, Object>{ 'recordId' => recordId };
    for (SObject row : Database.queryWithBinds(soql, binds, AccessLevel.SYSTEM_MODE)) {
      shares.add(
        new RecordAccessFactTypes.ShareFact(
          (Id) row.get('UserOrGroupId'),
          (String) row.get('RowCause'),
          RecordAccessLevels.fromShareLevel((String) row.get(share.levelField))
        )
      );
    }
    return shares;
  }

  /** Manager groups are named after the user they're built around. */
  private static void nameManagerGroups(Map<Id, RecordAccessFactTypes.PrincipalFact> principals) {
    Set<Id> userIds = new Set<Id>();
    for (RecordAccessFactTypes.PrincipalFact principal : principals.values()) {
      if (principal.relatedUserId != null) {
        userIds.add(principal.relatedUserId);
      }
    }
    if (userIds.isEmpty()) {
      return;
    }
    Map<Id, User> users = new Map<Id, User>([SELECT Id, Name FROM User WHERE Id IN :userIds WITH SYSTEM_MODE]);
    for (RecordAccessFactTypes.PrincipalFact principal : principals.values()) {
      if (principal.relatedUserId != null && users.containsKey(principal.relatedUserId)) {
        String name = users.get(principal.relatedUserId).Name;
        principal.label = principal.groupType == 'Manager'
          ? 'managers of ' + name
          : name + ' and their internal subordinates';
      }
    }
  }

  private void describeOwner(RecordAccessFactTypes.RecordFact fact) {
    if (fact.ownerId == null) {
      return;
    }
    if (fact.isOwnedByGroup()) {
      for (Group owner : [SELECT Name FROM Group WHERE Id = :fact.ownerId WITH SYSTEM_MODE LIMIT 1]) {
        fact.ownerName = owner.Name;
      }
    } else {
      for (User owner : [SELECT Name, UserRoleId FROM User WHERE Id = :fact.ownerId WITH SYSTEM_MODE LIMIT 1]) {
        fact.ownerName = owner.Name;
        fact.ownerRoleId = owner.UserRoleId;
      }
    }
  }

  private static Schema.DescribeFieldResult findMasterDetailField(Map<String, Schema.SObjectField> fields) {
    for (Schema.SObjectField field : fields.values()) {
      Schema.DescribeFieldResult describe = field.getDescribe();
      if (describe.getType() == Schema.DisplayType.REFERENCE && describe.getRelationshipOrder() == 0) {
        return describe; // The primary master of a master-detail relationship.
      }
    }
    return null;
  }

  private Organization loadOrganizationDefaults() {
    if (organizationDefaults == null) {
      organizationDefaults = [
        SELECT
          DefaultAccountAccess,
          DefaultCaseAccess,
          DefaultContactAccess,
          DefaultOpportunityAccess,
          DefaultLeadAccess,
          DefaultCampaignAccess
        FROM Organization
        WITH SYSTEM_MODE
        LIMIT 1
      ];
    }
    return organizationDefaults;
  }

  private List<PermissionSetAssignment> loadAssignments(Id userId) {
    if (!assignmentsByUser.containsKey(userId)) {
      assignmentsByUser.put(
        userId,
        [
          SELECT
            PermissionSetId,
            PermissionSetGroupId,
            PermissionSetGroup.MasterLabel,
            PermissionSet.Label,
            PermissionSet.IsOwnedByProfile,
            PermissionSet.Profile.Name,
            PermissionSet.PermissionsViewAllData,
            PermissionSet.PermissionsModifyAllData,
            PermissionSet.PermissionsAllowViewEditConvertedLeads,
            PermissionSet.PermissionsEditTask,
            PermissionSet.PermissionsEditEvent
          FROM PermissionSetAssignment
          WHERE AssigneeId = :userId AND IsActive = TRUE
          WITH SYSTEM_MODE
        ]
      );
    }
    return assignmentsByUser.get(userId);
  }

  private static String sourceName(PermissionSetAssignment assignment) {
    if (assignment.PermissionSet.IsOwnedByProfile) {
      return 'profile ' + assignment.PermissionSet.Profile.Name;
    }
    if (assignment.PermissionSetGroupId != null) {
      return 'permission set group ' + assignment.PermissionSetGroup.MasterLabel;
    }
    return 'permission set ' + assignment.PermissionSet.Label;
  }

  private static List<Id> roleAndAncestors(Id roleId, Map<Id, RecordAccessFactTypes.RoleFact> allRoles) {
    List<Id> chain = new List<Id>();
    Id current = roleId;
    while (current != null && !chain.contains(current) && chain.size() < 1000) {
      chain.add(current);
      current = allRoles.containsKey(current) ? allRoles.get(current).parentRoleId : null;
    }
    return chain;
  }

  @TestVisible
  private static String groupLabel(String groupType, String groupName, String roleName) {
    switch on groupType {
      when 'Queue' {
        return 'queue ' + groupName;
      }
      when 'Role' {
        return 'role ' + roleName;
      }
      when 'RoleAndSubordinates' {
        return 'role ' + roleName + ' and subordinates';
      }
      when 'RoleAndSubordinatesInternal' {
        return 'role ' + roleName + ' and internal subordinates';
      }
      when 'Organization' {
        return 'All Internal Users';
      }
      when 'PRMOrganization' {
        return 'All Partner Users';
      }
      when 'AllCustomerPortal' {
        return 'All Customer Portal Users';
      }
      when 'Manager' {
        return 'manager group';
      }
      when 'ManagerAndSubordinatesInternal' {
        return 'manager and subordinates group';
      }
      when else {
        return 'public group ' + groupName;
      }
    }
  }
}
