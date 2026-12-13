/**
 * Scenario matrix for the explainer's logic, against an in-memory org (RecordAccessFakeFacts).
 * Each test sets up one sharing situation, states Salesforce's verdict, and checks the reasons.
 */
@IsTest
private class RecordAccessExplainerTest {
  private static final List<String> CRUD = new List<String>{ 'Read', 'Edit', 'Delete' };
  private static final List<String> READ_ONLY = new List<String>{ 'Read' };

  private static RecordAccessFakeFacts org;
  private static Id managerRole;
  private static Id repRole;
  private static Id owner;
  private static Id viewer;

  /** A manager role above a rep role; an owner and a viewer, both reps, both with full CRUD on Account. */
  private static void standardOrg() {
    org = new RecordAccessFakeFacts();
    managerRole = org.addRole('Sales Manager', null);
    repRole = org.addRole('Sales Rep', managerRole);
    owner = org.addUser('Olivia Owner', repRole);
    viewer = org.addUser('Priya Viewer', repRole);
    org.grantObject(owner, 'Account', 'profile Standard User', CRUD);
    org.grantObject(viewer, 'Account', 'profile Standard User', CRUD);
  }

  private static RecordAccessExplanation explain(Id userId, Id recordId) {
    return new RecordAccessExplainer(org).explain(userId, recordId, null);
  }

  private static RecordAccessExplanation.LevelVerdict level(RecordAccessExplanation explanation, String name) {
    return explanation.level(name);
  }

  private static Boolean hasReasonKind(List<RecordAccessReason> reasons, String kind) {
    for (RecordAccessReason reason : reasons) {
      if (reason.kind == kind) {
        return true;
      }
    }
    return false;
  }

  private static String allText(List<RecordAccessReason> reasons) {
    List<String> texts = new List<String>();
    for (RecordAccessReason reason : reasons) {
      texts.add(reason.summary);
    }
    return String.join(texts, ' | ');
  }

  private static void assertAllExplained(RecordAccessExplanation explanation) {
    for (RecordAccessExplanation.LevelVerdict verdict : explanation.levels) {
      Assert.areEqual(
        RecordAccessExplanation.EXPLAINED,
        verdict.status,
        verdict.name +
          ' should be explained; reasons: ' +
          allText(verdict.reasons) +
          '; blockers: ' +
          allText(verdict.blockers)
      );
    }
    Assert.isTrue(explanation.fullyExplained, 'Every level agrees with Salesforce, so the explanation is complete');
  }

  // --- Ownership and org-wide defaults --------------------------------------------------------

  @IsTest
  static void ownerHasFullAccess() {
    standardOrg();
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    org.salesforceSays(owner, account, true, true, true);

    RecordAccessExplanation explanation = explain(owner, account);

    assertAllExplained(explanation);
    Assert.isTrue(
      hasReasonKind(level(explanation, 'Delete').reasons, RecordAccessReason.OWNER),
      'Owning the record allows deleting it'
    );
    Assert.areEqual('Olivia Owner', explanation.ownerName, 'Owner name comes from the record');
  }

  @IsTest
  static void privateDefaultBlocksOtherUsers() {
    standardOrg();
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    org.salesforceSays(viewer, account, false, false, false);

    RecordAccessExplanation explanation = explain(viewer, account);

    assertAllExplained(explanation);
    Assert.isTrue(
      hasReasonKind(level(explanation, 'Read').blockers, RecordAccessReason.INSUFFICIENT_SHARING),
      'With a Private default and no shares, sharing is what blocks reading'
    );
    Assert.areEqual('Private', explanation.orgWideDefault, 'The default is reported as Setup names it');
  }

  @IsTest
  static void publicReadOnlyAllowsReadingOnly() {
    standardOrg();
    org.sharingModels.put('Account', 'Read');
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    org.salesforceSays(viewer, account, true, false, false);

    RecordAccessExplanation explanation = explain(viewer, account);

    assertAllExplained(explanation);
    Assert.isTrue(
      hasReasonKind(level(explanation, 'Read').reasons, RecordAccessReason.ORG_WIDE_DEFAULT),
      'Public Read Only opens reading'
    );
    Assert.isTrue(
      allText(level(explanation, 'Edit').blockers).contains('Sharing gives only Read access'),
      'Editing is blocked because sharing gives only Read'
    );
  }

  @IsTest
  static void publicReadWriteStillNeedsFullAccessToDelete() {
    standardOrg();
    org.sharingModels.put('Account', 'ReadWrite');
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    org.salesforceSays(viewer, account, true, true, false);

    RecordAccessExplanation explanation = explain(viewer, account);

    assertAllExplained(explanation);
    Assert.isTrue(
      allText(level(explanation, 'Delete').blockers).contains('needs full access'),
      'Deleting needs full access even when the default is Public Read/Write'
    );
  }

  @IsTest
  static void externalUsersDontGetTheInternalDefault() {
    standardOrg();
    org.sharingModels.put('Account', 'ReadWrite');
    org.users.get(viewer).userType = 'PowerPartner';
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    org.salesforceSays(viewer, account, false, false, false);

    RecordAccessExplanation explanation = explain(viewer, account);

    assertAllExplained(explanation);
    Assert.isFalse(
      hasReasonKind(explanation.sharingGrants, RecordAccessReason.ORG_WIDE_DEFAULT),
      'Partner users fall under the external default'
    );
  }

  // --- Role hierarchy ---------------------------------------------------------------------------

  @IsTest
  static void managerAboveOwnerHasFullAccess() {
    standardOrg();
    Id manager = org.addUser('Maya Manager', managerRole);
    org.grantObject(manager, 'Account', 'profile Standard User', CRUD);
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    org.salesforceSays(manager, account, true, true, true);

    RecordAccessExplanation explanation = explain(manager, account);

    assertAllExplained(explanation);
    Assert.isTrue(
      hasReasonKind(level(explanation, 'Delete').reasons, RecordAccessReason.ROLE_HIERARCHY),
      'Above the owner means full access'
    );
    Assert.isTrue(allText(explanation.sharingGrants).contains('Sales Manager'), 'The reason names the manager role');
  }

  @IsTest
  static void peerInSameRoleGetsNothingFromHierarchy() {
    standardOrg();
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    org.salesforceSays(viewer, account, false, false, false);

    RecordAccessExplanation explanation = explain(viewer, account);

    Assert.isFalse(
      hasReasonKind(explanation.sharingGrants, RecordAccessReason.ROLE_HIERARCHY),
      'A peer is not above the owner'
    );
    assertAllExplained(explanation);
  }

  @IsTest
  static void subordinateGetsNothingFromHierarchy() {
    standardOrg();
    Id manager = org.addUser('Maya Manager', managerRole);
    org.grantObject(manager, 'Account', 'profile Standard User', CRUD);
    Id account = org.addRecord(Schema.Account.SObjectType, manager);
    org.salesforceSays(viewer, account, false, false, false);

    RecordAccessExplanation explanation = explain(viewer, account);

    Assert.isTrue(explanation.sharingGrants.isEmpty(), 'Access never flows down the hierarchy');
    assertAllExplained(explanation);
  }

  @IsTest
  static void managerInheritsShareGivenToSubordinate() {
    standardOrg();
    Id manager = org.addUser('Maya Manager', managerRole);
    org.grantObject(manager, 'Account', 'profile Standard User', CRUD);
    Id otherOwner = org.addUser('Omar Other', null);
    Id account = org.addRecord(Schema.Account.SObjectType, otherOwner);
    org.share(account, viewer, 'Manual', RecordAccessLevels.EDIT);
    org.salesforceSays(manager, account, true, true, false);

    RecordAccessExplanation explanation = explain(manager, account);

    assertAllExplained(explanation);
    Assert.isTrue(
      hasReasonKind(level(explanation, 'Edit').reasons, RecordAccessReason.ROLE_HIERARCHY),
      'Shares to a subordinate reach the manager'
    );
    Assert.isTrue(
      allText(level(explanation, 'Edit').reasons).contains('Priya Viewer'),
      'The reason names the subordinate'
    );
  }

  @IsTest
  static void managerInheritsShareGivenToRoleBelow() {
    standardOrg();
    Id manager = org.addUser('Maya Manager', managerRole);
    org.grantObject(manager, 'Account', 'profile Standard User', CRUD);
    Id otherOwner = org.addUser('Omar Other', null);
    Id account = org.addRecord(Schema.Account.SObjectType, otherOwner);
    Id repGroup = org.addGroup('role Sales Rep', 'Role', repRole);
    org.share(account, repGroup, 'Rule', RecordAccessLevels.READ);
    org.salesforceSays(manager, account, true, false, false);

    RecordAccessExplanation explanation = explain(manager, account);

    assertAllExplained(explanation);
    Assert.isTrue(
      allText(level(explanation, 'Read').reasons).contains('above that role'),
      'Shares to a role reach the roles above it'
    );
  }

  // --- Share rows --------------------------------------------------------------------------------

  @IsTest
  static void manualShareToUser() {
    standardOrg();
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    org.share(account, viewer, 'Manual', RecordAccessLevels.READ);
    org.salesforceSays(viewer, account, true, false, false);

    RecordAccessExplanation explanation = explain(viewer, account);

    assertAllExplained(explanation);
    Assert.isTrue(
      allText(level(explanation, 'Read').reasons).contains('A manual share gives Priya Viewer Read access directly'),
      'Manual share is named'
    );
  }

  @IsTest
  static void sharingRuleThroughPublicGroup() {
    standardOrg();
    Id support = org.addGroupMembership(viewer, 'public group Support', 'you are a member');
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    org.share(account, support, 'Rule', RecordAccessLevels.EDIT);
    org.salesforceSays(viewer, account, true, true, false);

    RecordAccessExplanation explanation = explain(viewer, account);

    assertAllExplained(explanation);
    String editReasons = allText(level(explanation, 'Edit').reasons);
    Assert.isTrue(
      editReasons.contains('A sharing rule gives the public group Support Edit access'),
      'Rule and group are named: ' + editReasons
    );
    Assert.isTrue(editReasons.contains('you are a member'), 'How the user is in the group is shown');
  }

  @IsTest
  static void sharingRuleThroughRoleAndSubordinates() {
    standardOrg();
    Id roleGroup = org.addGroupMembership(
      viewer,
      'role Sales Manager and subordinates',
      'your role is below Sales Manager'
    );
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    org.share(account, roleGroup, 'Rule', RecordAccessLevels.READ);
    org.salesforceSays(viewer, account, true, false, false);

    RecordAccessExplanation explanation = explain(viewer, account);

    assertAllExplained(explanation);
    Assert.isTrue(
      allText(level(explanation, 'Read').reasons).contains('your role is below Sales Manager'),
      'Role-group membership path is shown'
    );
  }

  @IsTest
  static void teamAndCustomShareReasonsAreNamed() {
    standardOrg();
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    org.share(account, viewer, 'Team', RecordAccessLevels.READ);
    org.share(account, viewer, 'Project_Access__c', RecordAccessLevels.EDIT);
    org.salesforceSays(viewer, account, true, true, false);

    RecordAccessExplanation explanation = explain(viewer, account);

    String reasons = allText(explanation.sharingGrants);
    Assert.isTrue(reasons.contains('Team membership'), 'Team shares are named: ' + reasons);
    Assert.isTrue(
      reasons.contains('A share with reason Project_Access__c'),
      'Apex sharing reasons are shown by name: ' + reasons
    );
    Assert.areEqual(RecordAccessLevels.EDIT, explanation.sharingGrants[0].level, 'Grants are sorted strongest first');
  }

  @IsTest
  static void ownerShareRowsAreNotDoubleCounted() {
    standardOrg();
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    org.share(account, owner, 'Owner', RecordAccessLevels.ALL);
    org.salesforceSays(owner, account, true, true, true);

    RecordAccessExplanation explanation = explain(owner, account);

    Assert.areEqual(
      1,
      explanation.sharingGrants.size(),
      'Ownership appears once, from OwnerId: ' + allText(explanation.sharingGrants)
    );
  }

  @IsTest
  static void sharesWithNoAccessAreIgnored() {
    standardOrg();
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    org.share(account, viewer, 'Manual', RecordAccessLevels.NONE);
    org.salesforceSays(viewer, account, false, false, false);

    Assert.isTrue(explain(viewer, account).sharingGrants.isEmpty(), 'A None-level share grants nothing');
  }

  @IsTest
  static void shareToUnrelatedPublicGroupGivesNothing() {
    standardOrg();
    Id strangers = org.addGroup('public group Strangers', 'Regular', null);
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    org.share(account, strangers, 'Rule', RecordAccessLevels.EDIT);
    org.salesforceSays(viewer, account, false, false, false);

    RecordAccessExplanation explanation = explain(viewer, account);

    Assert.isTrue(explanation.sharingGrants.isEmpty(), 'Not a member and no role link, so no access');
    assertAllExplained(explanation);
  }

  // --- Queues --------------------------------------------------------------------------------------

  @IsTest
  static void queueMemberHasFullAccess() {
    standardOrg();
    Id queue = org.addGroupMembership(viewer, 'queue Tier 2', 'you are a member');
    Id caseId = org.addRecord(Schema.Case.SObjectType, queue);
    org.grantObject(viewer, 'Case', 'profile Standard User', CRUD);
    org.salesforceSays(viewer, caseId, true, true, true);

    RecordAccessExplanation explanation = explain(viewer, caseId);

    assertAllExplained(explanation);
    Assert.isTrue(
      hasReasonKind(level(explanation, 'Delete').reasons, RecordAccessReason.QUEUE_OWNER),
      'Queue members get full access'
    );
  }

  @IsTest
  static void queueOwnedRecordIsClosedToNonMembers() {
    standardOrg();
    Id queue = org.addGroup('queue Tier 2', 'Queue', null);
    Id caseId = org.addRecord(Schema.Case.SObjectType, queue);
    org.grantObject(viewer, 'Case', 'profile Standard User', CRUD);
    org.salesforceSays(viewer, caseId, false, false, false);

    RecordAccessExplanation explanation = explain(viewer, caseId);

    Assert.isTrue(explanation.sharingGrants.isEmpty(), 'Not in the queue, so no ownership access');
    assertAllExplained(explanation);
  }

  // --- Object permissions and overrides --------------------------------------------------------

  @IsTest
  static void sharingWithoutObjectPermissionIsNotEnough() {
    standardOrg();
    Id reader = org.addUser('Nina NoAccess', repRole);
    org.grantObject(reader, 'Account', 'profile Minimum Access', new List<String>());
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    org.share(account, reader, 'Manual', RecordAccessLevels.EDIT);
    org.salesforceSays(reader, account, false, false, false);

    RecordAccessExplanation explanation = explain(reader, account);

    assertAllExplained(explanation);
    String blockers = allText(level(explanation, 'Read').blockers);
    Assert.isTrue(
      blockers.contains('No Read permission on Account'),
      'Missing object permission is the blocker: ' + blockers
    );
    Assert.isTrue(blockers.contains('profile Minimum Access'), 'The blocker lists what is assigned');
  }

  @IsTest
  static void viewAllOnObjectOpensReadingOnly() {
    standardOrg();
    org.grantObject(viewer, 'Account', 'permission set Account Auditor', new List<String>{ 'ViewAll' });
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    org.salesforceSays(viewer, account, true, false, false);

    RecordAccessExplanation explanation = explain(viewer, account);

    assertAllExplained(explanation);
    Assert.isTrue(
      hasReasonKind(level(explanation, 'Read').reasons, RecordAccessReason.VIEW_ALL),
      'View All opens every record of the object'
    );
    Assert.isTrue(
      allText(level(explanation, 'Read').reasons).contains('permission set Account Auditor'),
      'The source is named'
    );
  }

  @IsTest
  static void modifyAllOnObjectOpensEverything() {
    standardOrg();
    org.grantObject(viewer, 'Account', 'permission set Account Admin', new List<String>{ 'ModifyAll' });
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    org.salesforceSays(viewer, account, true, true, true);

    RecordAccessExplanation explanation = explain(viewer, account);

    assertAllExplained(explanation);
    Assert.isTrue(
      hasReasonKind(level(explanation, 'Delete').reasons, RecordAccessReason.MODIFY_ALL),
      'Modify All allows deleting'
    );
  }

  @IsTest
  static void viewAllDataOpensReadingEverywhere() {
    standardOrg();
    org.grantObject(viewer, 'Account', 'profile Auditor', new List<String>{ 'ViewAllData' });
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    org.salesforceSays(viewer, account, true, false, false);

    RecordAccessExplanation explanation = explain(viewer, account);

    assertAllExplained(explanation);
    Assert.isTrue(
      hasReasonKind(level(explanation, 'Read').reasons, RecordAccessReason.VIEW_ALL_DATA),
      'View All Data is named'
    );
  }

  @IsTest
  static void modifyAllDataOpensEverything() {
    standardOrg();
    org.grantObject(viewer, 'Account', 'profile System Administrator', new List<String>{ 'ModifyAllData' });
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    org.salesforceSays(viewer, account, true, true, true);

    RecordAccessExplanation explanation = explain(viewer, account);

    assertAllExplained(explanation);
    Assert.isTrue(
      hasReasonKind(level(explanation, 'Edit').reasons, RecordAccessReason.MODIFY_ALL_DATA),
      'Modify All Data is named'
    );
  }

  // --- Parents and accounts ------------------------------------------------------------------

  @IsTest
  static void contactControlledByParentAccount() {
    standardOrg();
    org.sharingModels.put('Contact', RecordAccessLevels.CONTROLLED_BY_PARENT);
    org.grantObject(viewer, 'Contact', 'profile Standard User', CRUD);
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    org.share(account, viewer, 'Manual', RecordAccessLevels.READ);
    Id contact = org.addRecord(Schema.Contact.SObjectType, owner);
    org.records.get(contact).accountId = account;
    org.salesforceSays(viewer, contact, true, false, false);

    RecordAccessExplanation explanation = explain(viewer, contact);

    assertAllExplained(explanation);
    Assert.isTrue(
      hasReasonKind(level(explanation, 'Read').reasons, RecordAccessReason.PARENT_RECORD),
      'Access comes from the parent Account'
    );
    Assert.areEqual('Controlled by Parent', explanation.orgWideDefault, 'The default is reported');
  }

  @IsTest
  static void masterDetailChildFollowsMaster() {
    standardOrg();
    org.sharingModels.put('Opportunity', RecordAccessLevels.CONTROLLED_BY_PARENT);
    org.grantObject(viewer, 'Opportunity', 'profile Standard User', CRUD);
    Id master = org.addRecord(Schema.Account.SObjectType, viewer);
    Id child = org.addRecord(Schema.Opportunity.SObjectType, null); // a detail record has no owner
    org.records.get(child).masterId = master;
    org.salesforceSays(viewer, child, true, true, true);

    RecordAccessExplanation explanation = explain(viewer, child);

    assertAllExplained(explanation);
    Assert.isTrue(
      allText(level(explanation, 'Delete').reasons).contains('owns this Account'),
      'Owning the master gives full access to the detail'
    );
  }

  @IsTest
  static void accountShareGrantsCaseAccess() {
    standardOrg();
    org.grantObject(viewer, 'Case', 'profile Standard User', CRUD);
    Id support = org.addGroupMembership(viewer, 'public group Support', 'you are a member');
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    Id caseId = org.addRecord(Schema.Case.SObjectType, owner);
    org.records.get(caseId).accountId = account;
    org.shareAccountChild(account, 'Case', support, 'Rule', RecordAccessLevels.EDIT);
    org.salesforceSays(viewer, caseId, true, true, false);

    RecordAccessExplanation explanation = explain(viewer, caseId);

    assertAllExplained(explanation);
    String reasons = allText(level(explanation, 'Edit').reasons);
    Assert.isTrue(
      hasReasonKind(level(explanation, 'Edit').reasons, RecordAccessReason.ACCOUNT_SHARE),
      'The Account share is the reason'
    );
    Assert.isTrue(
      reasons.contains('On the parent Account, a sharing rule'),
      'The reason says where it comes from: ' + reasons
    );
  }

  // --- Disagreement with Salesforce ----------------------------------------------------------

  @IsTest
  static void grantWithoutReasonIsReportedNotInvented() {
    standardOrg();
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    org.salesforceSays(viewer, account, true, false, false); // e.g. a territory the engine doesn't read

    RecordAccessExplanation explanation = explain(viewer, account);

    RecordAccessExplanation.LevelVerdict read = level(explanation, 'Read');
    Assert.isTrue(read.hasAccess, 'Salesforce\'s verdict is the answer');
    Assert.isFalse(read.engineHasAccess, 'The engine found no reason');
    Assert.areEqual(RecordAccessExplanation.UNEXPLAINED_GRANT, read.status, 'The gap is reported');
    Assert.isFalse(explanation.fullyExplained, 'The explanation is marked incomplete');
  }

  @IsTest
  static void denialDespiteReasonsIsReported() {
    standardOrg();
    org.sharingModels.put('Account', 'ReadWrite');
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    org.salesforceSays(viewer, account, false, false, false); // e.g. a restriction rule

    RecordAccessExplanation.LevelVerdict read = level(explain(viewer, account), 'Read');

    Assert.isFalse(read.hasAccess, 'Salesforce denies it');
    Assert.areEqual(RecordAccessExplanation.UNEXPLAINED_DENIAL, read.status, 'The contradiction is reported');
  }

  // --- Fields -------------------------------------------------------------------------------------

  @IsTest
  static void fieldReadableButNotEditable() {
    standardOrg();
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    org.salesforceSays(viewer, account, true, true, false);
    RecordAccessFactTypes.FieldPermissionFact fieldFact = new RecordAccessFactTypes.FieldPermissionFact();
    fieldFact.fieldApiName = 'Industry';
    fieldFact.fieldLabel = 'Industry';
    fieldFact.canRead = true;
    fieldFact.readSources.add('profile Standard User');
    org.fieldPermissions.put(viewer + ':Account.Industry', fieldFact);
    RecordAccessFactTypes.SalesforceFieldVerdict fieldVerdict = new RecordAccessFactTypes.SalesforceFieldVerdict();
    fieldVerdict.canRead = true;
    org.fieldVerdicts.put(viewer + ':Account.Industry', fieldVerdict);

    RecordAccessExplanation.FieldVerdict field = new RecordAccessExplainer(org)
      .explain(viewer, account, 'Industry')
      .field;

    Assert.areEqual(RecordAccessExplanation.EXPLAINED, field.status, 'Engine and Salesforce agree on the field');
    Assert.isTrue(field.canRead, 'Readable');
    Assert.isFalse(field.canEdit, 'Not editable');
    Assert.areEqual('profile Standard User', field.readSources[0], 'Read source is named');
  }

  @IsTest
  static void fieldOutsideFieldLevelSecurityIsAlwaysReadable() {
    standardOrg();
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    RecordAccessFactTypes.FieldPermissionFact fieldFact = new RecordAccessFactTypes.FieldPermissionFact();
    fieldFact.fieldApiName = 'Name';
    fieldFact.fieldLabel = 'Account Name';
    fieldFact.isPermissionable = false;
    org.fieldPermissions.put(viewer + ':Account.Name', fieldFact);
    RecordAccessFactTypes.SalesforceFieldVerdict fieldVerdict = new RecordAccessFactTypes.SalesforceFieldVerdict();
    fieldVerdict.canRead = true;
    fieldVerdict.canEdit = true;
    org.fieldVerdicts.put(viewer + ':Account.Name', fieldVerdict);

    RecordAccessExplanation.FieldVerdict field = new RecordAccessExplainer(org).explain(viewer, account, 'Name').field;

    Assert.areEqual(RecordAccessExplanation.EXPLAINED, field.status, 'Non-permissionable fields are always readable');
    Assert.isFalse(field.isPermissionable, 'Flagged as outside field-level security');
  }

  @IsTest
  static void fieldDisagreementIsReported() {
    standardOrg();
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    org.salesforceSays(viewer, account, false, false, false);
    RecordAccessFactTypes.SalesforceFieldVerdict fieldVerdict = new RecordAccessFactTypes.SalesforceFieldVerdict();
    fieldVerdict.canRead = true;
    org.fieldVerdicts.put(viewer + ':Account.Rating', fieldVerdict);

    RecordAccessExplanation explanation = new RecordAccessExplainer(org).explain(viewer, account, 'Rating');

    Assert.areEqual(
      RecordAccessExplanation.UNEXPLAINED_GRANT,
      explanation.field.status,
      'Salesforce allows it but no permission set does'
    );
    Assert.isFalse(explanation.fullyExplained, 'A field gap makes the explanation incomplete');
  }

  // --- Input and helpers ---------------------------------------------------------------------

  @IsTest
  static void unknownUserOrRecordIsRejected() {
    standardOrg();
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    Id missingUser = RecordAccessFakeFacts.fakeId(Schema.User.SObjectType);
    Id missingRecord = RecordAccessFakeFacts.fakeId(Schema.Account.SObjectType);

    try {
      explain(missingUser, account);
      Assert.fail('An unknown user should be rejected');
    } catch (IllegalArgumentException e) {
      Assert.isTrue(e.getMessage().contains('No user found'), 'Message says what is wrong');
    }
    try {
      explain(viewer, missingRecord);
      Assert.fail('An unknown record should be rejected');
    } catch (IllegalArgumentException e) {
      Assert.isTrue(e.getMessage().contains('No record found'), 'Message says what is wrong');
    }
  }

  @IsTest
  static void inactiveUserIsFlagged() {
    standardOrg();
    org.users.get(viewer).isActive = false;
    Id account = org.addRecord(Schema.Account.SObjectType, owner);

    Assert.isFalse(explain(viewer, account).userIsActive, 'Inactive users are flagged');
  }

  @IsTest
  static void isAboveHandlesMissingAndEqualRoles() {
    standardOrg();
    Map<Id, RecordAccessFactTypes.RoleFact> roles = org.getRoles();

    Assert.isTrue(RecordAccessExplainer.isAbove(managerRole, repRole, roles), 'Manager is above rep');
    Assert.isFalse(RecordAccessExplainer.isAbove(repRole, managerRole, roles), 'Rep is not above manager');
    Assert.isFalse(RecordAccessExplainer.isAbove(repRole, repRole, roles), 'A role is not above itself');
    Assert.isFalse(RecordAccessExplainer.isAbove(null, repRole, roles), 'No role is above nothing');
  }

  // --- Partner, customer and guest users: the external default -----------------------------

  @IsTest
  static void externalUsersGetTheExternalDefaultNotTheInternalOne() {
    standardOrg();
    org.sharingModels.put('Account', 'Read');
    Id partner = org.addUser('Pat Partner', null);
    org.users.get(partner).userType = 'PowerPartner';
    org.grantObject(partner, 'Account', 'profile Partner Community User', CRUD);
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    org.salesforceSays(partner, account, false, false, false);

    RecordAccessExplanation explanation = explain(partner, account);

    assertAllExplained(explanation);
    Assert.areEqual('External: Private', explanation.orgWideDefault, 'The external default is the one that applies');
    Assert.isFalse(
      hasReasonKind(explanation.sharingGrants, RecordAccessReason.ORG_WIDE_DEFAULT),
      'The internal Public Read Only default must not open the record to a partner user'
    );
  }

  @IsTest
  static void externalDefaultOpensRecordsToExternalUsers() {
    standardOrg();
    org.externalSharingModels.put('Account', 'Read');
    Id customer = org.addUser('Cara Customer', null);
    org.users.get(customer).userType = 'PowerCustomerSuccess';
    org.grantObject(customer, 'Account', 'profile Customer Community Plus User', CRUD);
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    org.salesforceSays(customer, account, true, false, false);

    RecordAccessExplanation explanation = explain(customer, account);

    assertAllExplained(explanation);
    Assert.isTrue(
      allText(level(explanation, 'Read').reasons).contains('external org-wide default'),
      'The reason names the external default: ' + allText(level(explanation, 'Read').reasons)
    );
  }

  @IsTest
  static void guestUsersGetNoDefaultAccess() {
    standardOrg();
    org.sharingModels.put('Account', 'Read');
    Id guest = org.addUser('Site Guest User', null);
    org.users.get(guest).userType = 'Guest';
    org.grantObject(guest, 'Account', 'profile Guest', READ_ONLY);
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    org.salesforceSays(guest, account, false, false, false);

    RecordAccessExplanation explanation = explain(guest, account);

    assertAllExplained(explanation);
    Assert.areEqual('None for guest users', explanation.orgWideDefault, 'Guests get no org-wide default');
  }

  // --- Activities --------------------------------------------------------------------------

  @IsTest
  static void taskOwnerHasFullAccess() {
    standardOrg();
    org.grantObject(viewer, 'Task', 'every user', CRUD);
    Id task = org.addRecord(Schema.Task.SObjectType, viewer);
    org.salesforceSays(viewer, task, true, true, true);

    RecordAccessExplanation explanation = explain(viewer, task);

    assertAllExplained(explanation);
    Assert.areEqual('Controlled by the related record', explanation.orgWideDefault, 'Activities have no default');
    Assert.isTrue(hasReasonKind(level(explanation, 'Edit').reasons, RecordAccessReason.OWNER), 'Owning the task');
  }

  @IsTest
  static void taskIsReachedThroughItsRelatedRecord() {
    standardOrg();
    org.grantObject(viewer, 'Task', 'every user', CRUD);
    Id account = org.addRecord(Schema.Account.SObjectType, viewer);
    Id task = org.addRecord(Schema.Task.SObjectType, owner);
    org.records.get(task).whatId = account;
    org.salesforceSays(viewer, task, true, false, false);

    RecordAccessExplanation explanation = explain(viewer, task);

    assertAllExplained(explanation);
    Assert.isTrue(
      hasReasonKind(level(explanation, 'Read').reasons, RecordAccessReason.PARENT_RECORD),
      'Access to the related Account reaches the task'
    );
    Assert.isTrue(
      allText(level(explanation, 'Read').reasons).contains('related record Account'),
      'The reason names the relation: ' + allText(level(explanation, 'Read').reasons)
    );
    Assert.isTrue(
      allText(level(explanation, 'Edit').blockers).contains('someone else owns'),
      'Owning the Account doesn\'t make someone else\'s task editable: ' + allText(level(explanation, 'Edit').blockers)
    );
  }

  @IsTest
  // ADR 010 said Modify All on the related object lets a user edit someone else's Task. Real-world
  // orgs and the Developer Edition showed Read only (ADR 015).
  static void modifyAllOnTheRelatedObjectOpensSomeoneElsesTaskForReadingOnly() {
    standardOrg();
    org.grantObject(viewer, 'Task', 'every user', CRUD);
    org.grantObject(viewer, 'Account', 'permission set Account Admin', new List<String>{ 'ModifyAll' });
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    Id task = org.addRecord(Schema.Task.SObjectType, owner);
    org.records.get(task).whatId = account;
    org.salesforceSays(viewer, task, true, false, false);

    RecordAccessExplanation explanation = explain(viewer, task);

    assertAllExplained(explanation);
    String why = allText(level(explanation, 'Read').reasons);
    Assert.isTrue(why.contains('Modify All on Account') && why.contains('reading only'), why);
    String editWhy = allText(level(explanation, 'Edit').blockers);
    Assert.isFalse(editWhy.contains('Modify All'), 'The blocker no longer offers Modify All: ' + editWhy);
  }

  // Found in real-world orgs: View All or Modify All on Account was passed to Contacts controlled
  // by their Account, which Salesforce doesn't do (ADR 015).
  @IsTest
  static void contactsDontInheritTheAccountsModifyAll() {
    standardOrg();
    org.sharingModels.put('Contact', 'ControlledByParent');
    org.grantObject(viewer, 'Account', 'permission set Account Admin', new List<String>{ 'ModifyAll' });
    org.grantObject(viewer, 'Contact', 'profile Standard User', CRUD);
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    Id contact = org.addRecord(Schema.Contact.SObjectType, owner);
    org.records.get(contact).accountId = account;
    org.salesforceSays(viewer, contact, false, false, false);

    RecordAccessExplanation explanation = explain(viewer, contact);

    assertAllExplained(explanation);
    Assert.isFalse(
      allText(explanation.sharingGrants).contains('Modify All on Account'),
      'No grant from the Account\'s Modify All: ' + allText(explanation.sharingGrants)
    );
  }

  // --- Object-specific rules ---------------------------------------------------------------

  @IsTest
  static void convertedLeadsNeedViewAndEditConvertedLeads() {
    standardOrg();
    org.grantObject(
      viewer,
      'Lead',
      'profile System Administrator',
      new List<String>{ 'Read', 'Edit', 'Delete', 'ModifyAllData' }
    );
    Id lead = org.addRecord(Schema.Lead.SObjectType, owner);
    org.records.get(lead).isConvertedLead = true;
    org.salesforceSays(viewer, lead, false, false, true);

    RecordAccessExplanation explanation = explain(viewer, lead);

    assertAllExplained(explanation);
    String why = allText(level(explanation, 'Read').blockers);
    Assert.isTrue(why.contains('View and Edit Converted Leads'), why);
    Assert.isTrue(level(explanation, 'Delete').hasAccess, 'Deleting follows the usual rules');
  }

  // Found in a scratch org: Salesforce keeps converted Leads from its Automated Process users too.
  @IsTest
  static void automatedProcessUsersCantReadConvertedLeads() {
    standardOrg();
    Id automation = org.addUser('Automated Process', null);
    org.users.get(automation).userType = 'AutomatedProcess';
    Id lead = org.addRecord(Schema.Lead.SObjectType, owner);
    org.records.get(lead).isConvertedLead = true;
    org.salesforceSays(automation, lead, false, false, true);

    RecordAccessExplanation explanation = explain(automation, lead);

    assertAllExplained(explanation);
    String why = allText(level(explanation, 'Read').blockers);
    Assert.isTrue(why.contains('no profile or permission set that grants it'), why);
  }

  @IsTest
  static void viewAndEditConvertedLeadsOpensAConvertedLead() {
    standardOrg();
    org.grantObject(
      viewer,
      'Lead',
      'profile System Administrator',
      new List<String>{ 'Read', 'Edit', 'Delete', 'ModifyAllData', 'ViewEditConvertedLeads' }
    );
    Id lead = org.addRecord(Schema.Lead.SObjectType, owner);
    org.records.get(lead).isConvertedLead = true;
    org.salesforceSays(viewer, lead, true, true, true);

    assertAllExplained(explain(viewer, lead));
  }

  // Found in four real-world orgs, and confirmed in a Developer Edition: admins with Modify All Data
  // could only read Campaigns, because they weren't Marketing Users (ADR 016).
  @IsTest
  static void campaignsNeedAMarketingUser() {
    standardOrg();
    org.sharingModels.put('Campaign', 'FullAccess');
    org.grantObject(
      viewer,
      'Campaign',
      'profile System Administrator',
      new List<String>{ 'Read', 'Edit', 'Delete', 'ModifyAllData' }
    );
    Id campaign = org.addRecord(Schema.Campaign.SObjectType, owner);
    org.salesforceSays(viewer, campaign, true, false, false);

    RecordAccessExplanation explanation = explain(viewer, campaign);

    assertAllExplained(explanation);
    String why = allText(level(explanation, 'Edit').blockers);
    Assert.isTrue(why.contains('isn\'t a Marketing User'), why);
    Assert.isTrue(
      allText(level(explanation, 'Read').reasons).contains('gets full access.'),
      'No "Full access access": ' + allText(level(explanation, 'Read').reasons)
    );
  }

  // Found in a scratch org: the Marketing User rule applies to Automated Process users as well.
  @IsTest
  static void automatedProcessUsersFollowTheMarketingUserRule() {
    standardOrg();
    Id automation = org.addUser('Automated Process', null);
    org.users.get(automation).userType = 'AutomatedProcess';
    Id campaign = org.addRecord(Schema.Campaign.SObjectType, owner);
    org.salesforceSays(automation, campaign, true, false, false);

    RecordAccessExplanation explanation = explain(automation, campaign);

    assertAllExplained(explanation);
    Assert.isTrue(hasReasonKind(level(explanation, 'Edit').blockers, RecordAccessReason.MARKETING_USER), 'Blocked');
  }

  @IsTest
  static void campaignsAreLeftAloneWhereSalesforceAllowsThem() {
    standardOrg();
    org.sharingModels.put('Campaign', 'FullAccess');
    org.grantObject(
      viewer,
      'Campaign',
      'profile System Administrator',
      new List<String>{ 'Read', 'Edit', 'Delete', 'ModifyAllData' }
    );
    Id campaign = org.addRecord(Schema.Campaign.SObjectType, owner);
    org.salesforceSays(viewer, campaign, true, true, true);

    RecordAccessExplanation explanation = explain(viewer, campaign);

    assertAllExplained(explanation);
    Assert.isFalse(hasReasonKind(level(explanation, 'Edit').blockers, RecordAccessReason.MARKETING_USER), 'No blocker');
  }

  @IsTest
  static void onlyLeadsAndCasesOfferTheTransferDefault() {
    standardOrg();
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    org.salesforceSays(viewer, account, false, false, false);
    String accountWhy = allText(level(explain(viewer, account), 'Delete').blockers);
    Assert.isFalse(accountWhy.contains('Transfer'), accountWhy);

    org.grantObject(viewer, 'Lead', 'profile Standard User', CRUD);
    Id lead = org.addRecord(Schema.Lead.SObjectType, owner);
    org.salesforceSays(viewer, lead, false, false, false);
    String leadWhy = allText(level(explain(viewer, lead), 'Delete').blockers);
    Assert.isTrue(leadWhy.contains('a Public Read/Write/Transfer default'), leadWhy);
  }

  @IsTest
  static void managerAboveTheTaskOwnerCanEditIt() {
    standardOrg();
    Id manager = org.addUser('Mia Manager', managerRole);
    org.grantObject(manager, 'Task', 'every user', CRUD);
    Id task = org.addRecord(Schema.Task.SObjectType, owner);
    org.salesforceSays(manager, task, true, true, true);

    assertAllExplained(explain(manager, task));
  }

  @IsTest
  static void taskWithoutAReachableRelatedRecordIsBlocked() {
    standardOrg();
    org.grantObject(viewer, 'Task', 'every user', CRUD);
    Id contact = org.addRecord(Schema.Contact.SObjectType, owner);
    Id task = org.addRecord(Schema.Task.SObjectType, owner);
    org.records.get(task).whoId = contact;
    org.salesforceSays(viewer, task, false, false, false);

    RecordAccessExplanation explanation = explain(viewer, task);

    assertAllExplained(explanation);
  }

  // Found in a Developer Edition (2026-12-10): a readable contact doesn't open a Task whose related
  // Opportunity the user has no permission on, and a readable account doesn't open one whose contact
  // is private. Salesforce needs every related record readable.
  private static Id taskOn(Id whatId, Id whoId) {
    Id task = org.addRecord(Schema.Task.SObjectType, owner);
    org.records.get(task).whatId = whatId;
    org.records.get(task).whoId = whoId;
    return task;
  }

  @IsTest
  static void taskNeedsReadPermissionOnEveryRelatedObject() {
    standardOrg();
    org.sharingModels.put('Account', 'ReadWrite');
    org.sharingModels.put('Contact', 'ControlledByParent');
    org.sharingModels.put('Opportunity', 'ReadWrite');
    org.grantObject(viewer, 'Task', 'every user', CRUD);
    org.grantObject(viewer, 'Contact', 'profile Standard Platform User', CRUD);
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    Id contact = org.addRecord(Schema.Contact.SObjectType, owner);
    org.records.get(contact).accountId = account;
    Id task = taskOn(org.addRecord(Schema.Opportunity.SObjectType, owner), contact);
    org.salesforceSays(viewer, task, false, false, false);

    RecordAccessExplanation explanation = explain(viewer, task);

    assertAllExplained(explanation);
    String why = allText(level(explanation, 'Read').blockers);
    Assert.isTrue(why.contains('every one of them'), why);
    Assert.isTrue(why.contains('related record (Opportunity): no Read permission on Opportunity'), why);
    String editWhy = allText(level(explanation, 'Edit').blockers);
    Assert.isTrue(editWhy.contains('its related records don\'t open it'), editWhy);
    Assert.isFalse(editWhy.contains('org-wide default'), 'Activities have no org-wide default: ' + editWhy);
  }

  @IsTest
  static void taskNeedsSharingOnEveryRelatedRecord() {
    standardOrg();
    org.sharingModels.put('Account', 'ReadWrite');
    org.sharingModels.put('Contact', 'ControlledByParent');
    org.grantObject(viewer, 'Task', 'every user', CRUD);
    org.grantObject(viewer, 'Contact', 'profile Standard User', CRUD);
    Id privateContact = org.addRecord(Schema.Contact.SObjectType, owner);
    Id task = taskOn(org.addRecord(Schema.Account.SObjectType, owner), privateContact);
    org.salesforceSays(viewer, task, false, false, false);

    RecordAccessExplanation explanation = explain(viewer, task);

    assertAllExplained(explanation);
    String why = allText(level(explanation, 'Read').blockers);
    Assert.isTrue(why.contains('related person (Contact): no sharing reaches it'), why);
  }

  @IsTest
  static void taskOpensWhenEveryRelatedRecordIsReadable() {
    standardOrg();
    org.sharingModels.put('Account', 'ReadWrite');
    org.sharingModels.put('Contact', 'ControlledByParent');
    org.grantObject(viewer, 'Task', 'every user', CRUD);
    org.grantObject(viewer, 'Contact', 'profile Standard User', CRUD);
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    Id contact = org.addRecord(Schema.Contact.SObjectType, owner);
    org.records.get(contact).accountId = account;
    Id task = taskOn(account, contact);
    org.salesforceSays(viewer, task, true, false, false);

    RecordAccessExplanation explanation = explain(viewer, task);

    assertAllExplained(explanation);
    Assert.isTrue(
      allText(level(explanation, 'Read').reasons).contains('related person Contact'),
      'Both relations count'
    );
  }

  @IsTest
  static void managerAboveTheTaskOwnerNeedsNoRelatedRecord() {
    standardOrg();
    Id manager = org.addUser('Mia Manager', managerRole);
    org.grantObject(manager, 'Task', 'every user', CRUD);
    Id task = taskOn(org.addRecord(Schema.Opportunity.SObjectType, owner), null);
    org.salesforceSays(manager, task, true, true, true);

    assertAllExplained(explain(manager, task));
  }

  // --- Salesforce's own users -------------------------------------------------------------

  @IsTest
  static void automatedProcessUsersHaveFullAccess() {
    standardOrg();
    Id automation = org.addUser('Automated Process', null);
    org.users.get(automation).userType = 'AutomatedProcess';
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    org.salesforceSays(automation, account, true, true, true);

    RecordAccessExplanation explanation = explain(automation, account);

    assertAllExplained(explanation);
    Assert.isTrue(hasReasonKind(level(explanation, 'Delete').reasons, RecordAccessReason.SYSTEM_USER), 'System user');
    Assert.isTrue(level(explanation, 'Delete').blockers.isEmpty(), 'No blockers for a user with full access');
  }

  @IsTest
  static void labelsTakeTheRightArticle() {
    Assert.areEqual('an Account', RecordAccessExplainer.withArticle('Account'));
    Assert.areEqual('an Event', RecordAccessExplainer.withArticle('Event'));
    Assert.areEqual('an Opportunity', RecordAccessExplainer.withArticle('Opportunity'));
    Assert.areEqual('a Task', RecordAccessExplainer.withArticle('Task'));
    Assert.areEqual('a Demo Project', RecordAccessExplainer.withArticle('Demo Project'));
  }

  // --- Master-detail children --------------------------------------------------------------

  private static Id detailOf(Id masterId) {
    Id detail = org.addRecord(Schema.OpportunityLineItem.SObjectType, null);
    org.records.get(detail).masterId = masterId;
    org.grantObject(viewer, 'OpportunityLineItem', 'profile Standard User', CRUD);
    return detail;
  }

  @IsTest
  static void detailIsEditedAndDeletedWithEditOnTheMaster() {
    standardOrg();
    Id opportunity = org.addRecord(Schema.Opportunity.SObjectType, owner);
    org.share(opportunity, viewer, 'Manual', RecordAccessLevels.EDIT);
    Id detail = detailOf(opportunity);
    org.salesforceSays(viewer, detail, true, true, true);

    RecordAccessExplanation explanation = explain(viewer, detail);

    assertAllExplained(explanation);
    Assert.isTrue(
      hasReasonKind(level(explanation, 'Delete').reasons, RecordAccessReason.PARENT_RECORD),
      'Deleting a detail needs Edit on the master, not ownership'
    );
  }

  @IsTest
  static void detailEditNeedsEditOnTheMaster() {
    standardOrg();
    Id opportunity = org.addRecord(Schema.Opportunity.SObjectType, owner);
    org.share(opportunity, viewer, 'Manual', RecordAccessLevels.READ);
    Id detail = detailOf(opportunity);
    org.salesforceSays(viewer, detail, true, false, false);

    RecordAccessExplanation explanation = explain(viewer, detail);

    assertAllExplained(explanation);
    Assert.isTrue(
      allText(level(explanation, 'Edit').blockers).contains('needs Edit access to its master record'),
      'The blocker names the master: ' + allText(level(explanation, 'Edit').blockers)
    );
  }

  @IsTest
  static void detailAllowingWritesWithReadOnTheMaster() {
    standardOrg();
    Id opportunity = org.addRecord(Schema.Opportunity.SObjectType, owner);
    org.share(opportunity, viewer, 'Manual', RecordAccessLevels.READ);
    Id detail = detailOf(opportunity);
    org.records.get(detail).writeRequiresMasterRead = true;
    org.salesforceSays(viewer, detail, true, true, true);

    RecordAccessExplanation explanation = explain(viewer, detail);

    assertAllExplained(explanation);
  }

  @IsTest
  static void viewAllOnTheMasterOpensTheDetail() {
    standardOrg();
    Id opportunity = org.addRecord(Schema.Opportunity.SObjectType, owner);
    org.grantObject(viewer, 'Opportunity', 'permission set Deal Desk', new List<String>{ 'Read', 'ViewAll' });
    Id detail = detailOf(opportunity);
    org.salesforceSays(viewer, detail, true, false, false);

    RecordAccessExplanation explanation = explain(viewer, detail);

    assertAllExplained(explanation);
    Assert.isTrue(
      allText(level(explanation, 'Read').reasons).contains('View All on Opportunity'),
      'The master\'s View All is the reason: ' + allText(level(explanation, 'Read').reasons)
    );
  }

  @IsTest
  static void modifyAllOnTheMasterOpensTheDetailFully() {
    standardOrg();
    Id opportunity = org.addRecord(Schema.Opportunity.SObjectType, owner);
    org.grantObject(viewer, 'Opportunity', 'permission set Deal Desk', new List<String>{ 'Read', 'ModifyAll' });
    Id detail = detailOf(opportunity);
    org.salesforceSays(viewer, detail, true, true, true);

    RecordAccessExplanation explanation = explain(viewer, detail);

    assertAllExplained(explanation);
  }

  // --- Transfer, delete and inactive users -------------------------------------------------

  @IsTest
  static void readWriteTransferDefaultAllowsDeleting() {
    standardOrg();
    org.sharingModels.put('Case', 'ReadWriteTransfer');
    org.grantObject(viewer, 'Case', 'profile Standard User', CRUD);
    Id caseId = org.addRecord(Schema.Case.SObjectType, owner);
    org.salesforceSays(viewer, caseId, true, true, true);
    org.verdicts.get(viewer + ':' + caseId).maxAccessLevel = 'Transfer';

    RecordAccessExplanation explanation = explain(viewer, caseId);

    assertAllExplained(explanation);
    Assert.areEqual(
      'Read, edit, delete and transfer',
      explanation.salesforceMaxAccess,
      'Salesforce\'s maximum access is reported in words'
    );
  }

  @IsTest
  static void readWriteDefaultDoesNotAllowDeleting() {
    standardOrg();
    org.sharingModels.put('Account', 'ReadWrite');
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    org.salesforceSays(viewer, account, true, true, false);

    RecordAccessExplanation explanation = explain(viewer, account);

    assertAllExplained(explanation);
    Assert.isTrue(
      allText(level(explanation, 'Delete').blockers).contains('needs full access'),
      'The blocker says what deleting needs: ' + allText(level(explanation, 'Delete').blockers)
    );
  }

  @IsTest
  static void inactiveUsersHaveNoAccess() {
    standardOrg();
    org.users.get(viewer).isActive = false;
    Id account = org.addRecord(Schema.Account.SObjectType, viewer);
    org.salesforceSays(viewer, account, false, false, false);

    RecordAccessExplanation explanation = explain(viewer, account);

    assertAllExplained(explanation);
    Assert.isFalse(explanation.userIsActive, 'Reported as inactive');
    for (RecordAccessExplanation.LevelVerdict verdict : explanation.levels) {
      Assert.isTrue(hasReasonKind(verdict.blockers, RecordAccessReason.INACTIVE_USER), verdict.name + ' blocker');
      Assert.isTrue(verdict.reasons.isEmpty(), 'Ownership is no reason for an inactive user');
    }
  }

  // --- Field-level security needs the object permission ------------------------------------

  private static void fieldSecurity(Id userId, Boolean canRead, Boolean canEdit) {
    RecordAccessFactTypes.FieldPermissionFact field = new RecordAccessFactTypes.FieldPermissionFact();
    field.fieldApiName = 'Industry';
    field.fieldLabel = 'Industry';
    field.canRead = canRead;
    field.canEdit = canEdit;
    org.fieldPermissions.put(userId + ':Account.Industry', field);
  }

  @IsTest
  static void fieldIsHiddenWithoutReadOnTheObject() {
    standardOrg();
    Id outsider = org.addUser('Nina Nopermission', repRole);
    fieldSecurity(outsider, true, true);
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    org.salesforceSays(outsider, account, false, false, false);

    RecordAccessExplanation explanation = new RecordAccessExplainer(org).explain(outsider, account, 'Industry');

    Assert.areEqual(RecordAccessExplanation.EXPLAINED, explanation.field.status, 'Agrees with Salesforce');
    Assert.isTrue(explanation.field.blocker.contains('No Read permission on Account'), explanation.field.blocker);
  }

  @IsTest
  static void fieldIsReadOnlyWithoutEditOnTheObject() {
    standardOrg();
    Id reader = org.addUser('Rita Reader', repRole);
    org.grantObject(reader, 'Account', 'profile Read Only', READ_ONLY);
    fieldSecurity(reader, true, true);
    RecordAccessFactTypes.SalesforceFieldVerdict verdict = new RecordAccessFactTypes.SalesforceFieldVerdict();
    verdict.canRead = true;
    org.fieldVerdicts.put(reader + ':Account.Industry', verdict);
    Id account = org.addRecord(Schema.Account.SObjectType, owner);

    RecordAccessExplanation explanation = new RecordAccessExplainer(org).explain(reader, account, 'Industry');

    Assert.areEqual(RecordAccessExplanation.EXPLAINED, explanation.field.status, 'Agrees with Salesforce');
    Assert.isTrue(explanation.field.blocker.contains('No Edit permission on Account'), explanation.field.blocker);
  }

  // --- Disagreements are reported truthfully ------------------------------------------------

  @IsTest
  static void accessTheEngineCantFindIsNeverDescribedAsNoSharing() {
    standardOrg();
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    org.salesforceSays(viewer, account, true, false, false); // e.g. a sharing set the engine doesn't read

    RecordAccessExplanation explanation = explain(viewer, account);

    Assert.areEqual(RecordAccessExplanation.UNEXPLAINED_GRANT, level(explanation, 'Read').status, 'Read');
    Assert.isTrue(hasReasonKind(level(explanation, 'Read').blockers, RecordAccessReason.NOT_FOUND), 'Says so');
    Assert.areEqual(RecordAccessExplanation.EXPLAINED, level(explanation, 'Edit').status, 'Edit is denied');
    Assert.isFalse(
      allText(level(explanation, 'Edit').blockers).contains('No sharing reaches'),
      'Salesforce shows that some sharing reaches the user: ' + allText(level(explanation, 'Edit').blockers)
    );
    Assert.isFalse(explanation.fullyExplained, 'Not fully explained');
  }

  @IsTest
  static void hierarchyReasonSalesforceDoesntHonourGetsAHint() {
    standardOrg();
    Id manager = org.addUser('Mia Manager', managerRole);
    Id project = org.addRecord(Schema.Account.SObjectType, owner);
    org.records.get(project).objectApiName = 'Demo_Project__c';
    org.records.get(project).objectLabel = 'Demo Project';
    org.grantObject(manager, 'Demo_Project__c', 'permission set Projects', CRUD);
    org.salesforceSays(manager, project, false, false, false);

    RecordAccessExplanation explanation = explain(manager, project);

    Assert.areEqual(RecordAccessExplanation.UNEXPLAINED_DENIAL, level(explanation, 'Read').status, 'Disagrees');
    Assert.isTrue(
      hasReasonKind(level(explanation, 'Read').blockers, RecordAccessReason.HIERARCHY_OFF),
      'Names the likely cause: Grant Access Using Hierarchies is off'
    );
  }

  // --- Manager groups ----------------------------------------------------------------------

  @IsTest
  static void managerGroupReachesTheOwnersManagers() {
    standardOrg();
    Id boss = org.addUser('Bea Boss', null);
    org.grantObject(boss, 'Account', 'profile Standard User', CRUD);
    org.managerChains.put(owner, new List<Id>{ boss });
    Id managers = org.addGroup('managers of Olivia Owner', 'Manager', null);
    org.principals.get(managers).relatedUserId = owner;
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    org.share(account, managers, 'Rule', RecordAccessLevels.READ);
    org.salesforceSays(boss, account, true, false, false);

    RecordAccessExplanation explanation = explain(boss, account);

    assertAllExplained(explanation);
    Assert.isTrue(
      allText(level(explanation, 'Read').reasons).contains('Bea Boss is one of them'),
      allText(level(explanation, 'Read').reasons)
    );
  }

  @IsTest
  static void managerAndSubordinatesGroupReachesSubordinates() {
    standardOrg();
    Id boss = org.addUser('Bea Boss', null);
    org.managerChains.put(viewer, new List<Id>{ boss });
    Id team = org.addGroup('Bea Boss and their internal subordinates', 'ManagerAndSubordinatesInternal', null);
    org.principals.get(team).relatedUserId = boss;
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    org.share(account, team, 'Rule', RecordAccessLevels.EDIT);
    org.salesforceSays(viewer, account, true, true, false);

    RecordAccessExplanation explanation = explain(viewer, account);

    assertAllExplained(explanation);
    Assert.isTrue(
      allText(level(explanation, 'Edit').reasons).contains('Priya Viewer is in it'),
      allText(level(explanation, 'Edit').reasons)
    );
  }

  // --- Groups, queues and territories that pass access up the role hierarchy (ADR 017) --------

  /** A manager above the rep role, and an account owned by someone outside the hierarchy. */
  private static Id managerWithOutsideAccount() {
    standardOrg();
    Id outsider = org.addUser('Nora Outsider', null);
    return org.addRecord(Schema.Account.SObjectType, outsider);
  }

  @IsTest
  static void groupWithHierarchyAccessReachesUsersAboveAMember() {
    Id account = managerWithOutsideAccount();
    Id manager = org.addUser('Mia Manager', managerRole);
    org.grantObject(manager, 'Account', 'profile Standard User', CRUD);
    Id team = org.addGroup('public group Field Team', 'Regular', null);
    org.addBossesMember(team, viewer);
    org.share(account, team, 'Rule', RecordAccessLevels.EDIT);
    org.salesforceSays(manager, account, true, true, false);

    RecordAccessExplanation explanation = explain(manager, account);

    assertAllExplained(explanation);
    String text = allText(level(explanation, 'Edit').reasons);
    Assert.isTrue(text.contains('"Grant Access Using Hierarchies" turned on'), text);
    Assert.isTrue(text.contains('Sales Manager is above Priya Viewer (role Sales Rep)'), text);
  }

  @IsTest
  static void groupWithoutHierarchyAccessDoesNotReachUsersAbove() {
    Id account = managerWithOutsideAccount();
    Id manager = org.addUser('Mia Manager', managerRole);
    org.grantObject(manager, 'Account', 'profile Standard User', CRUD);
    Id team = org.addGroup('public group Field Team', 'Regular', null);
    org.addBossesMember(team, viewer);
    org.principals.get(team).includesBosses = false;
    org.share(account, team, 'Rule', RecordAccessLevels.EDIT);
    org.salesforceSays(manager, account, false, false, false);

    RecordAccessExplanation explanation = explain(manager, account);

    assertAllExplained(explanation);
    Assert.isFalse(level(explanation, 'Read').hasAccess, 'The setting is off, so the share stops at the members');
  }

  @IsTest
  static void roleInAGroupWithHierarchyAccessReachesUsersAboveTheRole() {
    Id account = managerWithOutsideAccount();
    Id manager = org.addUser('Mia Manager', managerRole);
    org.grantObject(manager, 'Account', 'profile Standard User', CRUD);
    Id team = org.addGroup('public group Field Team', 'Regular', null);
    Id reps = org.addGroup('role Sales Rep', 'Role', repRole);
    org.addBossesMember(team, reps);
    org.share(account, team, 'Manual', RecordAccessLevels.READ);
    org.salesforceSays(manager, account, true, false, false);

    RecordAccessExplanation explanation = explain(manager, account);

    assertAllExplained(explanation);
    String text = allText(level(explanation, 'Read').reasons);
    Assert.isTrue(text.contains('is above the role Sales Rep, a member'), text);
  }

  @IsTest
  static void queueWithHierarchyAccessGivesUsersAboveAMemberFullAccess() {
    standardOrg();
    Id manager = org.addUser('Mia Manager', managerRole);
    org.grantObject(manager, 'Account', 'profile Standard User', CRUD);
    Id queue = org.addGroup('queue Review', 'Queue', null);
    org.addBossesMember(queue, viewer);
    Id account = org.addRecord(Schema.Account.SObjectType, queue);
    org.salesforceSays(manager, account, true, true, true);

    RecordAccessExplanation explanation = explain(manager, account);

    assertAllExplained(explanation);
    String text = allText(level(explanation, 'Delete').reasons);
    Assert.isTrue(text.contains('The queue Review owns this Account'), text);
    Assert.isTrue(text.contains('the queue has "Grant Access Using Hierarchies" turned on'), text);
  }

  @IsTest
  static void territoryReachesItsMembersAndUsersAboveThem() {
    Id account = managerWithOutsideAccount();
    Id manager = org.addUser('Mia Manager', managerRole);
    org.grantObject(manager, 'Account', 'profile Standard User', CRUD);
    Id territory = org.addGroup('territory North East', 'Territory', null);
    org.putMembership(viewer, territory, 'territory North East', 'assigned to territory North East');
    org.addBossesMember(territory, viewer);
    org.share(account, territory, 'Territory2AssociationManual', RecordAccessLevels.READ);
    org.salesforceSays(viewer, account, true, false, false);
    org.salesforceSays(manager, account, true, false, false);

    RecordAccessExplanation member = explain(viewer, account);
    RecordAccessExplanation above = explain(manager, account);

    assertAllExplained(member);
    assertAllExplained(above);
    Assert.isTrue(
      allText(level(member, 'Read').reasons)
        .contains('A manual territory association gives the territory North East Read access'),
      allText(level(member, 'Read').reasons)
    );
    Assert.isTrue(
      allText(level(above, 'Read').reasons).contains('a territory\'s access reaches users above its members'),
      allText(level(above, 'Read').reasons)
    );
  }

  // --- Partner and customer users (ADR 019) ---------------------------------------------------

  private static Id customer(Id accountId) {
    Id cara = org.addUser('Cara Customer', null);
    org.users.get(cara).userType = 'CspLitePortal';
    org.users.get(cara).accountId = accountId;
    return cara;
  }

  @IsTest
  static void customerUsersReadTheirOwnAccount() {
    standardOrg();
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    Id cara = customer(account);
    org.grantObject(cara, 'Account', 'profile Customer Community User', READ_ONLY);
    org.salesforceSays(cara, account, true, false, false);

    RecordAccessExplanation explanation = explain(cara, account);

    assertAllExplained(explanation);
    Assert.isTrue(hasReasonKind(level(explanation, 'Read').reasons, RecordAccessReason.OWN_ACCOUNT), 'Own Account');
  }

  @IsTest
  static void customerUsersDontGetTasksThroughTheirOwnAccount() {
    standardOrg();
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    Id cara = customer(account);
    org.grantObject(cara, 'Account', 'profile Customer Community User', READ_ONLY);
    Id task = org.addRecord(Schema.Task.SObjectType, owner);
    org.records.get(task).whatId = account;
    org.grantObject(cara, 'Task', 'the platform', READ_ONLY);
    org.salesforceSays(cara, task, false, false, false);

    RecordAccessExplanation explanation = explain(cara, task);

    assertAllExplained(explanation);
    Assert.isTrue(
      allText(level(explanation, 'Read').blockers).contains('doesn\'t open to partner and customer users'),
      allText(level(explanation, 'Read').blockers)
    );
  }

  @IsTest
  static void sharingSetIsNamedAsTheLikelyCause() {
    standardOrg();
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    Id cara = customer(account);
    Id support = org.addRecord(Schema.Case.SObjectType, owner);
    org.grantObject(cara, 'Case', 'profile Customer Community User', CRUD);
    org.addLookup(support, account, 'Account ID field');
    org.salesforceSays(cara, support, true, true, false);

    RecordAccessExplanation explanation = explain(cara, support);

    Assert.areEqual(RecordAccessExplanation.UNEXPLAINED_GRANT, level(explanation, 'Read').status, 'Not confirmed');
    List<RecordAccessReason> blockers = level(explanation, 'Read').blockers;
    Assert.isTrue(hasReasonKind(blockers, RecordAccessReason.SHARING_SET_LIKELY), allText(blockers));
    Assert.isTrue(
      allText(blockers).contains('Case\'s Account ID field points to their own Account'),
      allText(blockers)
    );
  }

  @IsTest
  static void customerAccessWithoutAPointerIsNotBlamedOnASharingSet() {
    standardOrg();
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    Id cara = customer(account);
    Id support = org.addRecord(Schema.Case.SObjectType, owner);
    org.grantObject(cara, 'Case', 'profile Customer Community User', CRUD);
    org.salesforceSays(cara, support, true, false, false);

    RecordAccessExplanation explanation = explain(cara, support);

    Assert.isTrue(hasReasonKind(level(explanation, 'Read').blockers, RecordAccessReason.NOT_FOUND), 'Generic');
  }

  // --- Restriction rules (ADR 018) -------------------------------------------------------------

  /** An account shared with the viewer for reading, which Salesforce's verdict says they can read. */
  private static Id sharedAccount() {
    standardOrg();
    Id account = org.addRecord(Schema.Account.SObjectType, owner);
    org.share(account, viewer, 'Manual', RecordAccessLevels.READ);
    org.salesforceSays(viewer, account, true, false, false);
    return account;
  }

  @IsTest
  static void restrictionRuleHidesARecordSalesforceCallsReadable() {
    Id account = sharedAccount();
    org.addRestrictionRule('Account', 'Own accounts only', 'OwnerId = $User.Id', false);

    RecordAccessExplanation explanation = explain(viewer, account);

    RecordAccessExplanation.LevelVerdict read = level(explanation, 'Read');
    Assert.isFalse(read.hasAccess, 'The rule hides the record, whatever UserRecordAccess says');
    Assert.isTrue(read.hiddenByRestrictionRule, 'Flagged');
    Assert.areEqual(RecordAccessExplanation.EXPLAINED, read.status, 'The rule explains it');
    Assert.isTrue(
      allText(read.blockers).contains('match OwnerId = $User.Id, and this one doesn\'t'),
      allText(read.blockers)
    );
    Assert.isTrue(explanation.restrictionRulesChecked, 'Checked');
    Assert.isTrue(String.join(explanation.notes, ' ').contains('ignores restriction rules'), 'Says why');
  }

  @IsTest
  static void restrictionRuleLeavesAMatchingRecordVisible() {
    Id account = sharedAccount();
    org.addRestrictionRule('Account', 'Own accounts only', 'OwnerId = $User.Id', true);

    RecordAccessExplanation explanation = explain(viewer, account);

    assertAllExplained(explanation);
    Assert.isTrue(level(explanation, 'Read').hasAccess, 'Matches the filter');
    Assert.isTrue(String.join(explanation.notes, ' ').contains('stays visible'), 'Notes the rule');
  }

  @IsTest
  static void twoRestrictionRulesHideEveryRecord() {
    Id account = sharedAccount();
    org.addRestrictionRule('Account', 'Own accounts', 'OwnerId = $User.Id', true);
    org.addRestrictionRule('Account', 'Big accounts', 'NumberOfEmployees > 100', true);

    RecordAccessExplanation explanation = explain(viewer, account);

    Assert.isFalse(level(explanation, 'Read').hasAccess, 'Hidden although it matches both');
    Assert.isTrue(allText(level(explanation, 'Read').blockers).contains('2 restriction rules apply'), 'Says why');
  }

  @IsTest
  static void restrictionRuleThatCantBeCheckedIsReported() {
    Id account = sharedAccount();
    org.addRestrictionRule('Account', 'Odd rule', 'Mystery__c = 1', null);

    RecordAccessExplanation explanation = explain(viewer, account);

    Assert.isTrue(level(explanation, 'Read').hasAccess, 'Not overridden on a guess');
    Assert.isTrue(String.join(explanation.notes, ' ').contains('couldn\'t check this record'), 'Says so');
  }

  @IsTest
  static void viewAllExemptsUsersFromRestrictionRules() {
    Id account = sharedAccount();
    org.grantObject(viewer, 'Account', 'permission set Auditor', new List<String>{ 'ViewAll' });
    org.addRestrictionRule('Account', 'Own accounts only', 'OwnerId = $User.Id', false);

    RecordAccessExplanation explanation = explain(viewer, account);

    Assert.isTrue(level(explanation, 'Read').hasAccess, 'View All exempts the user');
    Assert.isTrue(explanation.restrictionRulesChecked, 'Nothing left to check');
  }

  @IsTest
  static void restrictionRulesAreUncheckedWhenTheyCantBeRead() {
    Id account = sharedAccount();

    RecordAccessExplanation explanation = explain(viewer, account);

    Assert.isFalse(explanation.restrictionRulesChecked, 'No connection to the Tooling API');
    Assert.isTrue(level(explanation, 'Read').hasAccess, 'Salesforce\'s verdict stands');
  }

  @IsTest
  static void rowCausesHaveReadableLabels() {
    Assert.areEqual('a guest user sharing rule', RecordAccessExplainer.rowCauseLabel('GuestRule'), 'Guest rule');
    Assert.areEqual(
      'the link to the record\'s portal user',
      RecordAccessExplainer.rowCauseLabel('RelatedPortalUser'),
      'Portal user'
    );
    Assert.areEqual(
      'a manual territory association',
      RecordAccessExplainer.rowCauseLabel('Territory2AssociationManual'),
      'Territory'
    );
    Assert.areEqual(
      'a share with reason Project_Lead__c',
      RecordAccessExplainer.rowCauseLabel('Project_Lead__c'),
      'Apex sharing reasons are named as they are'
    );
  }

  @IsTest
  static void levelHelpersMapEveryValue() {
    Assert.areEqual(RecordAccessLevels.ALL, RecordAccessLevels.fromShareLevel('All'), 'All');
    Assert.areEqual(RecordAccessLevels.NONE, RecordAccessLevels.fromShareLevel('None'), 'None');
    Assert.areEqual(RecordAccessLevels.ALL, RecordAccessLevels.fromSharingModel('FullAccess'), 'Full access default');
    Assert.areEqual(
      RecordAccessLevels.TRANSFER,
      RecordAccessLevels.fromSharingModel('ReadWriteTransfer'),
      'Read/write/transfer is its own level, above Edit'
    );
    Assert.areEqual('Read/Write/Transfer', RecordAccessLevels.label(RecordAccessLevels.TRANSFER), 'Label');
    Assert.areEqual('Full access', RecordAccessLevels.maxAccessLabel('All'), 'Max access label');
    Assert.areEqual('Read, edit, delete and transfer', RecordAccessLevels.maxAccessLabel('Transfer'), 'Max');
    Assert.areEqual('Read, edit and delete', RecordAccessLevels.maxAccessLabel('Delete'), 'Max');
    Assert.areEqual('Read and edit', RecordAccessLevels.maxAccessLabel('Edit'), 'Max');
    Assert.areEqual('Read only', RecordAccessLevels.maxAccessLabel('Read'), 'Max');
    Assert.areEqual('No access', RecordAccessLevels.maxAccessLabel('None'), 'Max');
    Assert.areEqual('No access', RecordAccessLevels.maxAccessLabel(null), 'Max');
    Assert.isNull(
      RecordAccessLevels.fromSharingModel(RecordAccessLevels.CONTROLLED_BY_PARENT),
      'Parent-controlled has no level'
    );
    Assert.areEqual('Public Full Access', RecordAccessLevels.sharingModelLabel('FullAccess'), 'Label');
    Assert.areEqual('Public Read/Write/Transfer', RecordAccessLevels.sharingModelLabel('ReadWriteTransfer'), 'Label');
    Assert.areEqual('Something', RecordAccessLevels.sharingModelLabel('Something'), 'Unknown values pass through');
    Assert.areEqual('Full access', RecordAccessLevels.label(RecordAccessLevels.ALL), 'Label');
    Assert.areEqual('None', RecordAccessLevels.label(null), 'Label');
  }
}
