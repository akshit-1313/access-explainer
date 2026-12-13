/**
 * Real-data tests: builds a role hierarchy, users, groups, a queue and records in the org, then
 * checks that the engine's verdict agrees with Salesforce's own (UserRecordAccess) for every user
 * and record. Org-wide defaults differ between orgs, so these tests assert agreement, not fixed
 * answers; the fixed-answer scenarios live in RecordAccessExplainerTest.
 */
@IsTest
private class RecordAccessSoqlFactsTest {
  private class World {
    UserRole managerRole;
    UserRole repRole;
    User manager;
    User owner;
    User peer;
    User outsider;
    Group team;
    Group parentTeam;
    Group queue;
    Account account;
    Contact contact;
    Case accountCase;
    Case queueCase;
  }

  private static World build() {
    World w = new World();
    String suffix = String.valueOf(Crypto.getRandomInteger()).replace('-', 'n');
    User admin = [SELECT Id FROM User WHERE Id = :UserInfo.getUserId()];
    System.runAs(admin) {
      w.managerRole = new UserRole(Name = 'AE Test Manager', DeveloperName = 'AE_Test_Manager_' + suffix);
      insert w.managerRole;
      w.repRole = new UserRole(
        Name = 'AE Test Rep',
        DeveloperName = 'AE_Test_Rep_' + suffix,
        ParentRoleId = w.managerRole.Id
      );
      insert w.repRole;
      Profile standard = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
      w.manager = newUser('aemgr', suffix, standard.Id, w.managerRole.Id);
      w.owner = newUser('aeown', suffix, standard.Id, w.repRole.Id);
      w.peer = newUser('aepeer', suffix, standard.Id, w.repRole.Id);
      w.outsider = newUser('aeout', suffix, standard.Id, null);
      insert new List<User>{ w.manager, w.owner, w.peer, w.outsider };

      w.team = new Group(Name = 'AE Test Team', DeveloperName = 'AE_Test_Team_' + suffix, Type = 'Regular');
      w.parentTeam = new Group(
        Name = 'AE Test Parent Team',
        DeveloperName = 'AE_Test_Parent_' + suffix,
        Type = 'Regular'
      );
      w.queue = new Group(Name = 'AE Test Queue', DeveloperName = 'AE_Test_Queue_' + suffix, Type = 'Queue');
      insert new List<Group>{ w.team, w.parentTeam, w.queue };
      insert new QueueSobject(QueueId = w.queue.Id, SobjectType = 'Case');
      insert new List<GroupMember>{
        new GroupMember(GroupId = w.team.Id, UserOrGroupId = w.peer.Id),
        new GroupMember(GroupId = w.parentTeam.Id, UserOrGroupId = w.team.Id),
        new GroupMember(GroupId = w.queue.Id, UserOrGroupId = w.peer.Id)
      };
    }
    // Inserted by the admin and assigned to their owners, so the test users' field-level security
    // doesn't matter for setup. What's tested is access, which follows OwnerId.
    System.runAs(admin) {
      w.account = new Account(Name = 'AE Test Account', OwnerId = w.owner.Id);
      insert w.account;
      w.contact = new Contact(LastName = 'AE Test', AccountId = w.account.Id, OwnerId = w.owner.Id);
      w.accountCase = new Case(Subject = 'AE Test Case', AccountId = w.account.Id, OwnerId = w.owner.Id);
      w.queueCase = new Case(Subject = 'AE Queue Case', OwnerId = w.queue.Id);
      insert new List<SObject>{ w.contact, w.accountCase, w.queueCase };
    }
    return w;
  }

  private static User newUser(String alias, String suffix, Id profileId, Id roleId) {
    String username = alias + suffix + '@access-explainer.test';
    return new User(
      Alias = alias,
      Email = username,
      Username = username,
      LastName = alias,
      ProfileId = profileId,
      UserRoleId = roleId,
      TimeZoneSidKey = 'GMT',
      LocaleSidKey = 'en_US',
      EmailEncodingKey = 'UTF-8',
      LanguageLocaleKey = 'en_US'
    );
  }

  /** Explains every pair and returns a line for each level where the engine and Salesforce disagree. */
  private static List<String> disagreements(List<User> users, List<Id> recordIds) {
    RecordAccessExplainer explainer = new RecordAccessExplainer(new RecordAccessSoqlFacts());
    List<String> gaps = new List<String>();
    for (User u : users) {
      for (Id recordId : recordIds) {
        RecordAccessExplanation explanation = explainer.explain(u.Id, recordId, null);
        for (RecordAccessExplanation.LevelVerdict level : explanation.levels) {
          if (level.status != RecordAccessExplanation.EXPLAINED) {
            gaps.add(
              explanation.userName +
                ' / ' +
                explanation.objectApiName +
                ' / ' +
                level.name +
                ': ' +
                level.status +
                ' (Salesforce ' +
                level.hasAccess +
                ', engine ' +
                level.engineHasAccess +
                '; grants: ' +
                explanation.sharingGrants.size() +
                ')'
            );
          }
        }
      }
    }
    return gaps;
  }

  @IsTest
  static void agreesWithSalesforceForManagerAndOwner() {
    World w = build();
    Test.startTest();
    List<String> gaps = disagreements(
      new List<User>{ w.manager, w.owner },
      new List<Id>{ w.account.Id, w.contact.Id, w.accountCase.Id }
    );
    Test.stopTest();
    Assert.areEqual(0, gaps.size(), 'Engine and Salesforce should agree:\n' + String.join(gaps, '\n'));
  }

  @IsTest
  static void agreesWithSalesforceForPeerAndOutsider() {
    World w = build();
    Test.startTest();
    List<String> gaps = disagreements(
      new List<User>{ w.peer, w.outsider },
      new List<Id>{ w.account.Id, w.contact.Id, w.accountCase.Id }
    );
    Test.stopTest();
    Assert.areEqual(0, gaps.size(), 'Engine and Salesforce should agree:\n' + String.join(gaps, '\n'));
  }

  @IsTest
  static void agreesWithSalesforceForQueueAndAdmin() {
    World w = build();
    User admin = [SELECT Id FROM User WHERE Id = :UserInfo.getUserId()];
    Test.startTest();
    List<String> gaps = disagreements(new List<User>{ w.peer, w.outsider, admin }, new List<Id>{ w.queueCase.Id });
    Test.stopTest();
    Assert.areEqual(0, gaps.size(), 'Engine and Salesforce should agree:\n' + String.join(gaps, '\n'));
  }

  @IsTest
  static void managerAccessIsExplainedByTheRoleHierarchy() {
    World w = build();
    Test.startTest();
    RecordAccessExplanation explanation = new RecordAccessExplainer(new RecordAccessSoqlFacts())
      .explain(w.manager.Id, w.account.Id, null);
    Test.stopTest();
    Boolean found = false;
    for (RecordAccessReason reason : explanation.sharingGrants) {
      found |= reason.kind == RecordAccessReason.ROLE_HIERARCHY && reason.summary.contains('AE Test Manager');
    }
    Assert.isTrue(found, 'The manager\'s access comes from being above the owner');
    Assert.isTrue(explanation.level(RecordAccessExplainer.DELETE_LEVEL).hasAccess, 'Above the owner means full access');
  }

  @IsTest
  static void queueMemberAccessIsExplainedByTheQueue() {
    World w = build();
    Test.startTest();
    RecordAccessExplanation explanation = new RecordAccessExplainer(new RecordAccessSoqlFacts())
      .explain(w.peer.Id, w.queueCase.Id, null);
    Test.stopTest();
    Boolean found = false;
    for (RecordAccessReason reason : explanation.sharingGrants) {
      found |= reason.kind == RecordAccessReason.QUEUE_OWNER && reason.summary.contains('AE Test Queue');
    }
    Assert.isTrue(found, 'The peer is in the owning queue: ' + explanation.sharingGrants.size() + ' grants');
  }

  @IsTest
  static void manualShareIsExplainedWhenTheDefaultAllowsIt() {
    World w = build();
    RecordAccessSoqlFacts facts = new RecordAccessSoqlFacts();
    String model = facts.getInternalSharingModel('Account');
    if (model != 'Private' && model != 'Read') {
      // Manual shares can't be created when the default is already Public Read/Write.
      Assert.isTrue(true, 'Skipped: Account default is ' + model);
      return;
    }
    insert new AccountShare(
      AccountId = w.account.Id,
      UserOrGroupId = w.outsider.Id,
      AccountAccessLevel = 'Edit',
      OpportunityAccessLevel = 'None',
      CaseAccessLevel = 'None'
    );
    Test.startTest();
    RecordAccessExplanation explanation = new RecordAccessExplainer(facts).explain(w.outsider.Id, w.account.Id, null);
    Test.stopTest();
    Assert.areEqual(
      RecordAccessExplanation.EXPLAINED,
      explanation.level(RecordAccessExplainer.EDIT).status,
      'Manual share is explained'
    );
  }

  @IsTest
  static void groupMembershipIncludesRolesNestingAndAllInternalUsers() {
    World w = build();
    RecordAccessSoqlFacts facts = new RecordAccessSoqlFacts();
    Test.startTest();
    Map<Id, RecordAccessFactTypes.GroupFact> groups = facts.getGroupsContainingUser(facts.getUser(w.peer.Id));
    Map<Id, RecordAccessFactTypes.GroupFact> cached = facts.getGroupsContainingUser(facts.getUser(w.peer.Id));
    Test.stopTest();

    Assert.isTrue(groups.containsKey(w.team.Id), 'Direct public group membership');
    Assert.isTrue(groups.containsKey(w.parentTeam.Id), 'Nested group membership');
    Assert.isTrue(groups.get(w.parentTeam.Id).via.contains('AE Test Team'), 'Nesting path is explained');
    Assert.isTrue(groups.containsKey(w.queue.Id), 'Queue membership');
    Boolean hasRoleGroup = false;
    Boolean hasEveryone = false;
    for (RecordAccessFactTypes.GroupFact g : groups.values()) {
      hasRoleGroup |= g.label == 'role AE Test Rep';
      hasEveryone |= g.label == 'All Internal Users';
    }
    Assert.isTrue(hasRoleGroup, 'The user\'s own role group');
    Assert.isTrue(hasEveryone, 'All Internal Users');
    Assert.areEqual(groups.size(), cached.size(), 'Second call is served from the cache');
  }

  @IsTest
  static void describesUsersAndGroupsNamedInShares() {
    World w = build();
    Group roleGroup = [SELECT Id FROM Group WHERE RelatedId = :w.repRole.Id AND Type = 'Role' LIMIT 1];
    Test.startTest();
    Map<Id, RecordAccessFactTypes.PrincipalFact> principals = new RecordAccessSoqlFacts()
      .describePrincipals(new Set<Id>{ w.peer.Id, w.team.Id, roleGroup.Id });
    Map<Id, RecordAccessFactTypes.PrincipalFact> none = new RecordAccessSoqlFacts().describePrincipals(new Set<Id>());
    Test.stopTest();

    Assert.isFalse(principals.get(w.peer.Id).isGroup, 'A user');
    Assert.areEqual(w.repRole.Id, principals.get(w.peer.Id).roleId, 'User role is read');
    Assert.areEqual('public group AE Test Team', principals.get(w.team.Id).label, 'Public group label');
    Assert.areEqual(w.repRole.Id, principals.get(roleGroup.Id).roleId, 'Role group is tied to its role');
    Assert.areEqual('role AE Test Rep', principals.get(roleGroup.Id).label, 'Role group label');
    Assert.isTrue(none.isEmpty(), 'Nothing asked, nothing returned');
  }

  @IsTest
  static void findsGroupMembersInRolesThroughNesting() {
    World w = build();
    Group roleGroup = [SELECT Id FROM Group WHERE RelatedId = :w.repRole.Id AND Type = 'Role' LIMIT 1];
    Group roleTeam = new Group(Name = 'AE Role Team', DeveloperName = 'AE_Role_Team_' + w.repRole.Id, Type = 'Regular');
    System.runAs(new User(Id = UserInfo.getUserId())) {
      insert roleTeam;
      insert new GroupMember(GroupId = roleTeam.Id, UserOrGroupId = roleGroup.Id);
    }
    RecordAccessSoqlFacts facts = new RecordAccessSoqlFacts();
    Set<Id> reps = new Set<Id>{ w.repRole.Id };

    Test.startTest();
    RecordAccessFactTypes.PrincipalFact nested = facts.findMemberInRoles(w.parentTeam.Id, reps);
    RecordAccessFactTypes.PrincipalFact cached = facts.findMemberInRoles(w.parentTeam.Id, reps);
    RecordAccessFactTypes.PrincipalFact role = facts.findMemberInRoles(roleTeam.Id, reps);
    RecordAccessFactTypes.PrincipalFact nobody = facts.findMemberInRoles(
      w.parentTeam.Id,
      new Set<Id>{ w.managerRole.Id }
    );
    RecordAccessFactTypes.PrincipalFact noGroup = facts.findMemberInRoles(null, reps);
    Test.stopTest();

    Assert.areEqual(w.peer.Id, nested.id, 'The peer is in the team, which is in the parent team');
    Assert.isTrue(nested === cached, 'Served from the cache');
    Assert.areEqual('role AE Test Rep', role.label, 'A role group member');
    Assert.isNull(nobody, 'Nobody in the team has the manager role');
    Assert.isNull(noGroup, 'No group');
  }

  @IsTest
  static void readsGroupHierarchySettingAndLookups() {
    World w = build();
    Group team = [SELECT DoesIncludeBosses FROM Group WHERE Id = :w.team.Id];
    RecordAccessSoqlFacts facts = new RecordAccessSoqlFacts();

    Test.startTest();
    RecordAccessFactTypes.PrincipalFact principal = facts.describePrincipals(new Set<Id>{ w.team.Id }).get(w.team.Id);
    List<String> lookups = facts.getLookupsTo(w.accountCase.Id, new Set<Id>{ w.account.Id });
    List<String> none = facts.getLookupsTo(w.accountCase.Id, new Set<Id>{ w.owner.Id });
    List<String> nothingAsked = facts.getLookupsTo(w.accountCase.Id, new Set<Id>());
    RecordAccessFactTypes.UserFact owner = facts.getUser(w.owner.Id);
    Test.stopTest();

    Assert.areEqual(team.DoesIncludeBosses, principal.includesBosses, 'Grant Access Using Hierarchies is read');
    Assert.isTrue(lookups.contains('Account ID field'), String.valueOf(lookups));
    Assert.isFalse(none.contains('Account ID field'), 'The owner is not the Account');
    Assert.isTrue(nothingAsked.isEmpty(), 'Nothing asked');
    Assert.isNull(owner.accountId, 'An internal user has no Account of their own');
  }

  @IsTest
  static void territoryGroupsCoverTheTerritoryTree() {
    World w = build();
    RecordAccessSoqlFacts facts = new RecordAccessSoqlFacts();
    // Territories can't be created in a test, and orgs without them have no Territory2 object, so the
    // tree is given directly. Ids only need the right shape here.
    Id north = Id.valueOf('00G000000000001');
    Id northEast = Id.valueOf('00G000000000002');
    Id south = Id.valueOf('00G000000000003');
    facts.territories = new Map<Id, RecordAccessSoqlFacts.Territory>{
      north => new RecordAccessSoqlFacts.Territory(north, 'North', null),
      northEast => new RecordAccessSoqlFacts.Territory(northEast, 'North East', north),
      south => new RecordAccessSoqlFacts.Territory(south, 'South', null)
    };
    facts.assignedTerritoriesOverride = new Set<Id>{ north };

    Test.startTest();
    List<Id> ancestors = facts.territoryAndAncestors(northEast);
    Set<Id> descendants = facts.territoryAndDescendants(north);
    String label = facts.territoryLabel('TerritoryAndSubordinates', north);
    String unknown = facts.territoryLabel('Territory', Id.valueOf('00G000000000009'));
    Map<Id, RecordAccessFactTypes.GroupFact> found = new Map<Id, RecordAccessFactTypes.GroupFact>();
    facts.addTerritoryGroups(facts.getUser(w.peer.Id), found);
    Test.stopTest();

    Assert.areEqual(new List<Id>{ northEast, north }, ancestors, 'North East, then North');
    Assert.areEqual(new Set<Id>{ north, northEast }, descendants, 'North and North East, not South');
    Assert.areEqual('territory North and below', label, 'Territory-and-subordinates label');
    Assert.areEqual('territory a territory', unknown, 'A territory outside the active model');
    Assert.isTrue(found.isEmpty(), 'No territory groups exist in a test org');
  }

  @IsTest
  static void readsRecordsSharesAndOrgDefaults() {
    World w = build();
    RecordAccessSoqlFacts facts = new RecordAccessSoqlFacts();
    Test.startTest();
    RecordAccessFactTypes.RecordFact caseFact = facts.getRecord(w.accountCase.Id);
    RecordAccessFactTypes.RecordFact queueCaseFact = facts.getRecord(w.queueCase.Id);
    List<RecordAccessFactTypes.ShareFact> accountShares = facts.getShares('Account', w.account.Id);
    List<RecordAccessFactTypes.ShareFact> childShares = facts.getAccountChildShares(w.account.Id, 'Case');
    List<RecordAccessFactTypes.ShareFact> noChildShares = facts.getAccountChildShares(w.account.Id, 'Lead');
    List<RecordAccessFactTypes.ShareFact> noShareObject = facts.getShares('User', w.peer.Id);
    String customDefault = facts.getInternalSharingModel('Asset');
    Test.stopTest();

    Assert.areEqual('Case', caseFact.objectApiName, 'Object is read from the Id');
    Assert.areEqual(w.account.Id, caseFact.accountId, 'Parent Account is read');
    Assert.areEqual(w.owner.Id, caseFact.ownerId, 'Owner is read');
    Assert.areEqual(w.repRole.Id, caseFact.ownerRoleId, 'Owner role is read');
    Assert.isTrue(queueCaseFact.isOwnedByGroup(), 'A queue owner is a group');
    Assert.areEqual('AE Test Queue', queueCaseFact.ownerName, 'Queue name is read');
    Assert.isNotNull(accountShares, 'Share rows are read (empty when the default is public)');
    Assert.isNotNull(childShares, 'Account child shares are read');
    Assert.isTrue(noChildShares.isEmpty(), 'Lead is not an Account child');
    Assert.isTrue(noShareObject.isEmpty(), 'Objects without a share object have no share rows');
    Assert.isNotNull(customDefault, 'Objects outside Organization read their default from EntityDefinition');
    Assert.isNull(facts.getUser(RecordAccessFakeFacts.fakeId(Schema.User.SObjectType)), 'Unknown user returns null');
  }

  @IsTest
  static void readsPermissionsAndFieldSecurity() {
    World w = build();
    RecordAccessSoqlFacts facts = new RecordAccessSoqlFacts();
    Test.startTest();
    RecordAccessFactTypes.PermissionFact perms = facts.getPermissions(w.peer.Id, 'Account');
    RecordAccessFactTypes.PermissionFact cachedPerms = facts.getPermissions(w.peer.Id, 'Account');
    RecordAccessFactTypes.FieldPermissionFact industry = facts.getFieldPermissions(w.peer.Id, 'Account', 'Industry');
    RecordAccessFactTypes.FieldPermissionFact name = facts.getFieldPermissions(w.peer.Id, 'Account', 'Name');
    RecordAccessFactTypes.SalesforceFieldVerdict industryVerdict = facts.getSalesforceFieldVerdict(
      w.peer.Id,
      'Account',
      'Industry'
    );
    Test.stopTest();

    Assert.isTrue(perms.canRead, 'Standard User reads Accounts');
    Assert.isTrue(perms.sourcesOf('Read')[0].startsWith('profile '), 'The profile is named as the source');
    Assert.areEqual(perms, cachedPerms, 'Permissions are cached per user and object');
    Assert.isTrue(industry.isPermissionable, 'Industry is under field-level security');
    Assert.areEqual(industry.canRead, industryVerdict.canRead, 'Field reasons agree with Salesforce');
    Assert.isFalse(name.isPermissionable, 'The Name field is always visible');
  }

  @IsTest
  static void explainsFieldsAgainstSalesforce() {
    World w = build();
    Test.startTest();
    RecordAccessExplanation explanation = new RecordAccessExplainer(new RecordAccessSoqlFacts())
      .explain(w.peer.Id, w.account.Id, 'Industry');
    Test.stopTest();
    Assert.areEqual(
      RecordAccessExplanation.EXPLAINED,
      explanation.field.status,
      'Field-level security agrees with UserFieldAccess'
    );
  }

  @IsTest
  static void readsActivitiesManagersAndExternalDefaults() {
    World w = build();
    User admin = [SELECT Id FROM User WHERE Id = :UserInfo.getUserId()];
    Task task;
    Lead lead;
    System.runAs(admin) {
      w.owner.ManagerId = w.manager.Id;
      update w.owner;
      task = new Task(Subject = 'AE Test Task', WhatId = w.account.Id, OwnerId = w.owner.Id);
      lead = new Lead(LastName = 'AE Test', Company = 'AE Test Co', OwnerId = w.owner.Id);
      insert new List<SObject>{ task, lead };
    }
    RecordAccessSoqlFacts facts = new RecordAccessSoqlFacts();
    Test.startTest();
    RecordAccessFactTypes.RecordFact taskFact = facts.getRecord(task.Id);
    RecordAccessFactTypes.PermissionFact taskPerms = facts.getPermissions(w.peer.Id, 'Task');
    List<Id> chain = facts.getManagerChain(w.owner.Id);
    String external = facts.getExternalSharingModel('Account');
    String externalAgain = facts.getExternalSharingModel('Account');
    List<String> gaps = disagreements(
      new List<User>{ w.owner, w.manager, w.peer, w.outsider },
      new List<Id>{ task.Id, lead.Id }
    );
    Test.stopTest();

    Assert.isTrue(taskFact.isActivity(), 'A Task is an activity');
    Assert.areEqual(w.account.Id, taskFact.whatId, 'The related record is read');
    Assert.isTrue(taskPerms.canRead, 'Every user can read activities they can reach');
    Assert.isTrue(chain.contains(w.manager.Id), 'The manager chain is read from User.ManagerId');
    Assert.isNotNull(external, 'The external default is read');
    Assert.areEqual(external, externalAgain, 'and cached');
    Assert.areEqual(0, gaps.size(), 'Engine and Salesforce should agree:\n' + String.join(gaps, '\n'));
  }

  @IsTest
  static void inactiveUsersAgreeWithSalesforce() {
    World w = build();
    System.runAs(new User(Id = UserInfo.getUserId())) {
      w.peer.IsActive = false;
      update w.peer;
    }
    Test.startTest();
    RecordAccessExplanation explanation = new RecordAccessExplainer(new RecordAccessSoqlFacts())
      .explain(w.peer.Id, w.account.Id, null);
    Test.stopTest();
    Assert.isFalse(explanation.userIsActive, 'Inactive');
    Assert.isFalse(explanation.level(RecordAccessExplainer.READ).engineHasAccess, 'No access for inactive users');
  }

  @IsTest
  static void labelsGroupsForExternalUsers() {
    Assert.areEqual(
      'role R and internal subordinates',
      RecordAccessSoqlFacts.groupLabel('RoleAndSubordinatesInternal', null, 'R'),
      'Internal subordinates'
    );
    Assert.areEqual('All Partner Users', RecordAccessSoqlFacts.groupLabel('PRMOrganization', null, null), 'Partners');
    Assert.areEqual(
      'All Customer Portal Users',
      RecordAccessSoqlFacts.groupLabel('AllCustomerPortal', null, null),
      'Customers'
    );
  }

  @IsTest
  static void normalisesEveryOrgWideDefaultSpelling() {
    Assert.areEqual('Private', RecordAccessSoqlFacts.normaliseSharingModel('None'), 'None');
    Assert.areEqual('Read', RecordAccessSoqlFacts.normaliseSharingModel('Read'), 'Read');
    Assert.areEqual('ReadWrite', RecordAccessSoqlFacts.normaliseSharingModel('Edit'), 'Edit');
    Assert.areEqual('ReadWriteTransfer', RecordAccessSoqlFacts.normaliseSharingModel('ReadEditTransfer'), 'Transfer');
    Assert.areEqual('FullAccess', RecordAccessSoqlFacts.normaliseSharingModel('All'), 'All');
    Assert.areEqual(
      'ControlledByParent',
      RecordAccessSoqlFacts.normaliseSharingModel('ControlledByCampaign'),
      'Campaign members'
    );
    Assert.areEqual(
      'Private',
      RecordAccessSoqlFacts.normaliseSharingModel('Unexpected'),
      'Unknown values are treated as Private'
    );
    Assert.areEqual('queue Q', RecordAccessSoqlFacts.groupLabel('Queue', 'Q', null), 'Queue label');
    Assert.areEqual(
      'role R and subordinates',
      RecordAccessSoqlFacts.groupLabel('RoleAndSubordinates', null, 'R'),
      'Role and subordinates'
    );
    Assert.areEqual('All Internal Users', RecordAccessSoqlFacts.groupLabel('Organization', null, null), 'Everyone');
  }
}
