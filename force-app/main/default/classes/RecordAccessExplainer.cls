/**
 * Explains why a user can or can't read, edit or delete a record, and see or edit a field.
 *
 * Record access in Salesforce is two layers that must both allow an action:
 * - object permissions (profile, permission sets): may the user read, edit or delete records of
 *   this object at all? View All, Modify All and the View All Data / Modify All Data system
 *   permissions skip the second layer.
 * - record sharing: does this record reach the user, through ownership, the org-wide default
 *   (the external one for partner and customer users), the role hierarchy, a share row (manual,
 *   sharing rule, team, territory), an Account share, a parent record, or for activities the
 *   related record? Groups, queues and territories can pass their access up the role hierarchy.
 *
 * Restriction rules then hide records from the users they apply to. Salesforce's verdict
 * (UserRecordAccess) ignores them, so the engine applies them itself (ADR 018).
 *
 * The engine computes both layers from RecordAccessFacts and compares its result with Salesforce's
 * own verdict (UserRecordAccess). The verdict is always Salesforce's; a disagreement is reported as
 * UNEXPLAINED_GRANT or UNEXPLAINED_DENIAL, never papered over (see ADR 001).
 */
public inherited sharing class RecordAccessExplainer {
  public static final String READ = 'Read';
  public static final String EDIT = 'Edit';
  public static final String DELETE_LEVEL = 'Delete';

  /** A Contact controlled by its Account, or a detail controlled by its master, can nest. */
  private static final Integer MAX_PARENT_DEPTH = 3;

  private static final Map<String, String> ROW_CAUSE_LABELS = new Map<String, String>{
    'Manual' => 'a manual share',
    'Rule' => 'a sharing rule',
    'GuestRule' => 'a guest user sharing rule',
    'Team' => 'team membership',
    'ImplicitChild' => 'implicit sharing from the parent account',
    'ImplicitParent' => 'implicit sharing from a child record',
    'RelatedPortalUser' => 'the link to the record\'s portal user',
    'Territory' => 'a territory assignment',
    'TerritoryRule' => 'a territory assignment rule',
    'TerritoryManual' => 'a manual territory assignment',
    'Territory2AssociationManual' => 'a manual territory association',
    'Owner' => 'ownership'
  };

  /** The user type Salesforce gives its own automation user, which has full access to every record. */
  @TestVisible
  private static final String AUTOMATED_PROCESS = 'AutomatedProcess';

  /** The only objects whose org-wide default can be Public Read/Write/Transfer. */
  private static final Set<String> TRANSFER_OBJECTS = new Set<String>{ 'Lead', 'Case' };

  private final RecordAccessFacts facts;

  /** Why an activity's related records don't open it, set while explaining an activity. */
  private String activityBlocker;

  /** Roles strictly below each role, computed once per role. */
  private Map<Id, Set<Id>> rolesBelowCache = new Map<Id, Set<Id>>();

  public RecordAccessExplainer(RecordAccessFacts facts) {
    this.facts = facts;
  }

  public RecordAccessExplanation explain(Id userId, Id recordId, String fieldApiName) {
    RecordAccessFactTypes.UserFact user = facts.getUser(userId);
    if (user == null) {
      throw new IllegalArgumentException('No user found with Id ' + userId + '.');
    }
    RecordAccessFactTypes.RecordFact record = facts.getRecord(recordId);
    if (record == null) {
      throw new IllegalArgumentException('No record found with Id ' + recordId + '.');
    }

    RecordAccessExplanation explanation = new RecordAccessExplanation();
    explanation.userId = user.id;
    explanation.userName = user.name;
    explanation.userIsActive = user.isActive;
    explanation.recordId = record.id;
    explanation.objectApiName = record.objectApiName;
    explanation.objectLabel = record.objectLabel;
    explanation.ownerName = record.ownerName;
    explanation.orgWideDefault = defaultLabel(user, record);

    RecordAccessFactTypes.PermissionFact permissions = facts.getPermissions(user.id, record.objectApiName);
    RecordAccessFactTypes.SalesforceVerdict verdict = facts.getSalesforceVerdict(user.id, record.id);
    explanation.salesforceMaxAccess = RecordAccessLevels.maxAccessLabel(verdict.maxAccessLevel);

    activityBlocker = null;
    List<RecordAccessReason> grants = sharingGrants(user, record, 0);
    grants.sort(new StrongestFirst());
    explanation.sharingGrants = grants;
    Integer sharingLevel = highestLevel(grants);

    // A master-detail child is edited and deleted through its master: Edit on the master is
    // enough, or Read when the relationship allows writes with Read access on the master.
    Integer editNeeds = RecordAccessLevels.EDIT;
    Integer deleteNeeds = RecordAccessLevels.TRANSFER;
    if (record.isDetail()) {
      editNeeds = record.writeRequiresMasterRead ? RecordAccessLevels.READ : RecordAccessLevels.EDIT;
      deleteNeeds = editNeeds;
    }

    explanation.levels.add(
      levelVerdict(READ, permissions, grants, sharingLevel, RecordAccessLevels.READ, verdict.canRead, record)
    );
    explanation.levels.add(levelVerdict(EDIT, permissions, grants, sharingLevel, editNeeds, verdict.canEdit, record));
    explanation.levels.add(
      levelVerdict(DELETE_LEVEL, permissions, grants, sharingLevel, deleteNeeds, verdict.canDelete, record)
    );

    if (activityBlocker != null) {
      explainUnreadableRelated(explanation, activityBlocker);
    }
    if (user.isActive == false) {
      blockInactiveUser(explanation);
    } else {
      if (user.userType == AUTOMATED_PROCESS) {
        grantAutomatedProcess(explanation, record);
      }
      // After the Automated Process grant: Salesforce applies these two rules to those users too.
      if (record.isConvertedLead && !permissions.viewEditConvertedLeads) {
        blockConvertedLead(explanation, permissions);
      }
      if (record.objectApiName == 'Campaign' && user.isMarketingUser != true) {
        blockNonMarketingUser(explanation);
      }
      applyRestrictionRules(explanation, user, record, permissions);
    }
    reconcileWithSalesforce(explanation, user, record);

    if (String.isNotBlank(fieldApiName)) {
      explanation.field = fieldVerdict(user, record, permissions, fieldApiName);
    }

    explanation.fullyExplained = true;
    for (RecordAccessExplanation.LevelVerdict level : explanation.levels) {
      if (level.status != RecordAccessExplanation.EXPLAINED) {
        explanation.fullyExplained = false;
      }
    }
    if (explanation.field != null && explanation.field.status != RecordAccessExplanation.EXPLAINED) {
      explanation.fullyExplained = false;
    }
    return explanation;
  }

  // ---------------------------------------------------------------------------------------------
  // Who gets which org-wide default.

  /** Partner and customer users get the external default; guests get none; everyone else the internal one. */
  private static Boolean usesExternalDefault(RecordAccessFactTypes.UserFact user) {
    return user.userType != 'Standard' && user.userType != 'Guest';
  }

  private String sharingModelFor(RecordAccessFactTypes.UserFact user, String objectApiName) {
    return usesExternalDefault(user)
      ? facts.getExternalSharingModel(objectApiName)
      : facts.getInternalSharingModel(objectApiName);
  }

  private String defaultLabel(RecordAccessFactTypes.UserFact user, RecordAccessFactTypes.RecordFact record) {
    if (record.isActivity()) {
      return 'Controlled by the related record';
    }
    if (user.userType == 'Guest') {
      return 'None for guest users';
    }
    String label = RecordAccessLevels.sharingModelLabel(sharingModelFor(user, record.objectApiName));
    return usesExternalDefault(user) ? 'External: ' + label : label;
  }

  // ---------------------------------------------------------------------------------------------
  // Sharing: every way the record reaches the user, with the level each one grants.

  private List<RecordAccessReason> sharingGrants(
    RecordAccessFactTypes.UserFact user,
    RecordAccessFactTypes.RecordFact record,
    Integer depth
  ) {
    List<RecordAccessReason> grants = new List<RecordAccessReason>();
    String sharingModel = sharingModelFor(user, record.objectApiName);

    if (record.isActivity() && usesExternalDefault(user)) {
      // Measured: a Customer Community user who can read an Account can't read its Tasks. Salesforce
      // shows partner and customer users only some activities, so none are credited through related
      // records; any it does grant shows as unexplained (ADR 019).
      if (depth == 0) {
        activityBlocker =
          sentence(withArticle(record.objectLabel)) +
          ' doesn\'t open to partner and customer users through its related records the way it does for internal users, so Access Explainer credits no access from them.';
      }
    } else if (record.isActivity()) {
      // Tasks and Events are reached through the record (WhatId) and person (WhoId) they relate to,
      // and only when the user can read every one of them (ADR 013).
      List<RecordAccessReason> related = new List<RecordAccessReason>();
      String unreadable = addParentGrants(related, user, record, record.whatId, 'related record', depth);
      if (unreadable == null) {
        unreadable = addParentGrants(related, user, record, record.whoId, 'related person', depth);
      }
      if (unreadable == null) {
        grants.addAll(related);
      } else if (depth == 0) {
        activityBlocker = unreadable;
      }
    } else if (sharingModel == RecordAccessLevels.CONTROLLED_BY_PARENT || record.isDetail()) {
      Id parentId = record.objectApiName == 'Contact' ? record.accountId : record.masterId;
      addParentGrants(grants, user, record, parentId, 'parent', depth);
      // Master-detail children have no owner; a Contact still does, so keep going for Contacts.
      if (record.ownerId == null) {
        return grants;
      }
    } else {
      Integer defaultLevel = RecordAccessLevels.fromSharingModel(sharingModel);
      if (defaultLevel != null && defaultLevel > RecordAccessLevels.NONE && user.userType != 'Guest') {
        Boolean external = usesExternalDefault(user);
        grants.add(
          new RecordAccessReason(
            RecordAccessReason.ORG_WIDE_DEFAULT,
            defaultLevel,
            'The ' +
              (external ? 'external ' : '') +
              'org-wide default for ' +
              record.objectLabel +
              ' is ' +
              RecordAccessLevels.sharingModelLabel(sharingModel) +
              ', so every ' +
              (external ? 'partner and customer' : 'internal') +
              ' user gets ' +
              RecordAccessLevels.accessPhrase(defaultLevel) +
              '.'
          )
        );
      }
    }

    if (usesExternalDefault(user) && (record.id == user.accountId || record.id == user.contactId)) {
      grants.add(
        new RecordAccessReason(
          RecordAccessReason.OWN_ACCOUNT,
          RecordAccessLevels.READ,
          user.name +
            ' is a partner or customer user, and this is their own ' +
            record.objectLabel +
            ', which Salesforce always lets them read.'
        )
      );
    }

    Map<Id, RecordAccessFactTypes.GroupFact> groups = facts.getGroupsContainingUser(user);
    Map<Id, RecordAccessFactTypes.RoleFact> roles = facts.getRoles();
    addOwnershipGrants(grants, user, record, groups, roles);

    List<RecordAccessFactTypes.ShareFact> shares = facts.getShares(record.objectApiName, record.id);
    addShareGrants(grants, user, shares, groups, roles, RecordAccessReason.SHARE, null);

    if (record.accountId != null && sharingModel != RecordAccessLevels.CONTROLLED_BY_PARENT) {
      List<RecordAccessFactTypes.ShareFact> accountShares = facts.getAccountChildShares(
        record.accountId,
        record.objectApiName
      );
      addShareGrants(
        grants,
        user,
        accountShares,
        groups,
        roles,
        RecordAccessReason.ACCOUNT_SHARE,
        'On the parent Account, '
      );
    }
    return grants;
  }

  /**
   * Access to a parent passes to the child, including View All or Modify All on the parent's object.
   * For an activity, returns why the user can't read the related record (no grants are added then),
   * or null when they can.
   */
  private String addParentGrants(
    List<RecordAccessReason> grants,
    RecordAccessFactTypes.UserFact user,
    RecordAccessFactTypes.RecordFact record,
    Id parentId,
    String relation,
    Integer depth
  ) {
    if (parentId == null || depth >= MAX_PARENT_DEPTH) {
      return null;
    }
    RecordAccessFactTypes.RecordFact parent = facts.getRecord(parentId);
    if (parent == null) {
      return null;
    }
    List<RecordAccessReason> parentGrants = sharingGrants(user, parent, depth + 1);
    RecordAccessFactTypes.PermissionFact parentPermissions = facts.getPermissions(user.id, parent.objectApiName);
    if (record.isActivity()) {
      String unreadable = unreadableRelated(record, parent, relation, parentPermissions, parentGrants);
      if (unreadable != null) {
        return unreadable;
      }
    }
    String lead =
      record.objectLabel +
      ' access follows its ' +
      relation +
      ' ' +
      parent.objectLabel +
      (record.isActivity() ? '' : ' (sharing is controlled by the parent)') +
      ', and on the ' +
      parent.objectLabel +
      ': ';
    for (RecordAccessReason parentGrant : parentGrants) {
      if (record.isActivity() && parentGrant.level > RecordAccessLevels.READ) {
        // Access to the related record opens an activity for reading only; editing or deleting
        // someone else's activity needs a role above its owner (ADR 015).
        grants.add(
          new RecordAccessReason(
            RecordAccessReason.PARENT_RECORD,
            RecordAccessLevels.READ,
            lead + parentGrant.summary + ' For ' + withArticle(record.objectLabel) + ', that opens reading only.'
          )
        );
        continue;
      }
      grants.add(
        new RecordAccessReason(RecordAccessReason.PARENT_RECORD, parentGrant.level, lead + parentGrant.summary)
      );
    }
    // View All and Modify All on the parent's object reach a master-detail child (ADR 011), and open
    // an activity for reading only. They don't reach a Contact through its Account (ADR 015).
    if (!record.isDetail() && !record.isActivity()) {
      return null;
    }
    if (record.isActivity() && (parentPermissions.modifyAll || parentPermissions.viewAll)) {
      String permission = parentPermissions.modifyAll ? 'ModifyAll' : 'ViewAll';
      grants.add(
        new RecordAccessReason(
          RecordAccessReason.PARENT_RECORD,
          RecordAccessLevels.READ,
          lead +
            (parentPermissions.modifyAll ? 'Modify All' : 'View All') +
            ' on ' +
            parent.objectLabel +
            ' (from ' +
            joinSources(parentPermissions.sourcesOf(permission)) +
            ') opens every ' +
            parent.objectLabel +
            '. For ' +
            withArticle(record.objectLabel) +
            ', that opens reading only.'
        )
      );
      return null;
    }
    if (parentPermissions.modifyAll) {
      grants.add(
        new RecordAccessReason(
          RecordAccessReason.PARENT_RECORD,
          RecordAccessLevels.ALL,
          lead +
            'Modify All on ' +
            parent.objectLabel +
            ' (from ' +
            joinSources(parentPermissions.sourcesOf('ModifyAll')) +
            ') gives full access to every ' +
            parent.objectLabel +
            '.'
        )
      );
    } else if (parentPermissions.viewAll) {
      grants.add(
        new RecordAccessReason(
          RecordAccessReason.PARENT_RECORD,
          RecordAccessLevels.READ,
          lead +
            'View All on ' +
            parent.objectLabel +
            ' (from ' +
            joinSources(parentPermissions.sourcesOf('ViewAll')) +
            ') opens every ' +
            parent.objectLabel +
            ' for reading.'
        )
      );
    }
    return null;
  }

  /**
   * Why the user can't read an activity's related record, or null when they can. Salesforce opens an
   * activity through its related records only when every one of them is readable: object Read
   * permission plus sharing, View All or Modify All (ADR 013).
   */
  private static String unreadableRelated(
    RecordAccessFactTypes.RecordFact record,
    RecordAccessFactTypes.RecordFact parent,
    String relation,
    RecordAccessFactTypes.PermissionFact parentPermissions,
    List<RecordAccessReason> parentGrants
  ) {
    if (parentPermissions.viewAllData || parentPermissions.modifyAllData) {
      return null;
    }
    String lead =
      sentence(withArticle(record.objectLabel)) +
      ' opens through its related records only when the user can read every one of them, and they can\'t read the ' +
      relation +
      ' (' +
      parent.objectLabel +
      '): ';
    if (!parentPermissions.canRead) {
      return lead + 'no Read permission on ' + parent.objectLabel + '.';
    }
    if (
      parentPermissions.viewAll ||
      parentPermissions.modifyAll ||
      highestLevel(parentGrants) >= RecordAccessLevels.READ
    ) {
      return null;
    }
    return lead + 'no sharing reaches it.';
  }

  private void addOwnershipGrants(
    List<RecordAccessReason> grants,
    RecordAccessFactTypes.UserFact user,
    RecordAccessFactTypes.RecordFact record,
    Map<Id, RecordAccessFactTypes.GroupFact> groups,
    Map<Id, RecordAccessFactTypes.RoleFact> roles
  ) {
    if (record.ownerId == null) {
      return;
    }
    if (record.ownerId == user.id) {
      grants.add(
        new RecordAccessReason(
          RecordAccessReason.OWNER,
          RecordAccessLevels.ALL,
          user.name + ' owns this ' + record.objectLabel + ', which gives full access.'
        )
      );
      return;
    }
    if (record.isOwnedByGroup() && groups.containsKey(record.ownerId)) {
      RecordAccessFactTypes.GroupFact queue = groups.get(record.ownerId);
      grants.add(
        new RecordAccessReason(
          RecordAccessReason.QUEUE_OWNER,
          RecordAccessLevels.ALL,
          'The ' +
            queue.label +
            ' owns this ' +
            record.objectLabel +
            ', and ' +
            user.name +
            ' is in it (' +
            queue.via +
            ').'
        )
      );
      return;
    }
    if (record.isOwnedByGroup()) {
      RecordAccessFactTypes.PrincipalFact queue = facts.describePrincipals(new Set<Id>{ record.ownerId })
        .get(record.ownerId);
      String reach = bossesReach(user, queue, roles);
      if (reach != null) {
        grants.add(
          new RecordAccessReason(
            RecordAccessReason.ROLE_HIERARCHY,
            RecordAccessLevels.ALL,
            'The ' + queue.label + ' owns this ' + record.objectLabel + ', and ' + reach + '.'
          )
        );
      }
      return;
    }
    if (isAbove(user.roleId, record.ownerRoleId, roles)) {
      grants.add(
        new RecordAccessReason(
          RecordAccessReason.ROLE_HIERARCHY,
          RecordAccessLevels.ALL,
          user.name +
            '\'s role ' +
            roleName(user.roleId, roles) +
            ' is above the owner ' +
            record.ownerName +
            ' (role ' +
            roleName(record.ownerRoleId, roles) +
            ') in the role hierarchy, which gives the owner\'s full access.'
        )
      );
    }
  }

  private void addShareGrants(
    List<RecordAccessReason> grants,
    RecordAccessFactTypes.UserFact user,
    List<RecordAccessFactTypes.ShareFact> shares,
    Map<Id, RecordAccessFactTypes.GroupFact> groups,
    Map<Id, RecordAccessFactTypes.RoleFact> roles,
    String kind,
    String prefix
  ) {
    String lead = prefix == null ? '' : prefix;
    Set<Id> otherPrincipals = new Set<Id>();
    List<RecordAccessFactTypes.ShareFact> forOthers = new List<RecordAccessFactTypes.ShareFact>();

    for (RecordAccessFactTypes.ShareFact share : shares) {
      if (share.level == null || share.level <= RecordAccessLevels.NONE) {
        continue;
      }
      // Ownership is explained from OwnerId above; Owner rows on the record's own share object
      // repeat it. On an Account they matter: the Account owner's row grants child access.
      if (share.rowCause == 'Owner' && kind == RecordAccessReason.SHARE) {
        continue;
      }
      String cause = rowCauseLabel(share.rowCause);
      if (share.userOrGroupId == user.id) {
        grants.add(
          new RecordAccessReason(
            kind,
            share.level,
            sentence(
              lead + cause + ' gives ' + user.name + ' ' + RecordAccessLevels.accessPhrase(share.level) + ' directly.'
            )
          )
        );
      } else if (groups.containsKey(share.userOrGroupId)) {
        RecordAccessFactTypes.GroupFact grantee = groups.get(share.userOrGroupId);
        grants.add(
          new RecordAccessReason(
            kind,
            share.level,
            sentence(
              lead +
                cause +
                ' gives the ' +
                grantee.label +
                ' ' +
                RecordAccessLevels.accessPhrase(share.level) +
                ', and ' +
                user.name +
                ' is in it (' +
                grantee.via +
                ').'
            )
          )
        );
      } else {
        otherPrincipals.add(share.userOrGroupId);
        forOthers.add(share);
      }
    }

    if (forOthers.isEmpty()) {
      return;
    }
    Map<Id, RecordAccessFactTypes.PrincipalFact> principals = facts.describePrincipals(otherPrincipals);
    for (RecordAccessFactTypes.ShareFact share : forOthers) {
      RecordAccessFactTypes.PrincipalFact grantee = principals.get(share.userOrGroupId);
      if (grantee == null) {
        continue;
      }
      String reach = managerGroupReach(user, grantee);
      if (reach == null) {
        reach = hierarchyReach(user, grantee, roles);
      }
      if (reach == null) {
        String bosses = bossesReach(user, grantee, roles);
        reach = bosses == null ? null : 'bosses:' + bosses;
      }
      if (reach != null) {
        grants.add(
          new RecordAccessReason(
            reach.startsWith('manager') ? kind : RecordAccessReason.ROLE_HIERARCHY,
            share.level,
            sentence(
              lead +
                rowCauseLabel(share.rowCause) +
                ' gives ' +
                (grantee.isGroup ? 'the ' : '') +
                grantee.label +
                ' ' +
                RecordAccessLevels.accessPhrase(share.level) +
                ', and ' +
                reach.substringAfter(':') +
                '.'
            )
          )
        );
      }
    }
  }

  /** Access shared with someone or a role below the user reaches the user through the hierarchy. */
  private static String hierarchyReach(
    RecordAccessFactTypes.UserFact user,
    RecordAccessFactTypes.PrincipalFact grantee,
    Map<Id, RecordAccessFactTypes.RoleFact> roles
  ) {
    if (grantee.roleId == null || user.roleId == null || grantee.roleId == user.roleId) {
      return null;
    }
    if (!isAbove(user.roleId, grantee.roleId, roles)) {
      return null;
    }
    return 'hierarchy:' +
      user.name +
      '\'s role ' +
      roleName(user.roleId, roles) +
      ' is above ' +
      (grantee.isGroup ? 'that role' : grantee.label) +
      ' in the role hierarchy';
  }

  /**
   * A group, queue or territory whose access passes up the role hierarchy: the user's role is above
   * one of its members (ADR 017). Returns the reason's second half, or null.
   */
  private String bossesReach(
    RecordAccessFactTypes.UserFact user,
    RecordAccessFactTypes.PrincipalFact grantee,
    Map<Id, RecordAccessFactTypes.RoleFact> roles
  ) {
    if (grantee == null || grantee.isGroup != true || grantee.includesBosses != true || user.roleId == null) {
      return null;
    }
    Set<Id> below = rolesBelow(user.roleId, roles);
    if (below.isEmpty()) {
      return null;
    }
    RecordAccessFactTypes.PrincipalFact member = facts.findMemberInRoles(grantee.id, below);
    if (member == null) {
      return null;
    }
    Boolean territory = grantee.groupType != null && grantee.groupType.startsWith('Territory');
    String passes = territory
      ? 'a territory\'s access reaches users above its members in the role hierarchy'
      : 'the ' + (grantee.groupType == 'Queue' ? 'queue' : 'group') + ' has "Grant Access Using Hierarchies" turned on';
    String memberText = member.isGroup == true
      ? 'the ' + member.label + ', a member'
      : member.label + ' (role ' + roleName(member.roleId, roles) + '), who gets its access';
    return passes + ': ' + user.name + '\'s role ' + roleName(user.roleId, roles) + ' is above ' + memberText;
  }

  private Set<Id> rolesBelow(Id roleId, Map<Id, RecordAccessFactTypes.RoleFact> roles) {
    if (!rolesBelowCache.containsKey(roleId)) {
      Set<Id> below = new Set<Id>();
      for (Id candidate : roles.keySet()) {
        if (isAbove(roleId, candidate, roles)) {
          below.add(candidate);
        }
      }
      rolesBelowCache.put(roleId, below);
    }
    return rolesBelowCache.get(roleId);
  }

  /** Manager groups: a user's managers, or a user and their internal subordinates. */
  private String managerGroupReach(RecordAccessFactTypes.UserFact user, RecordAccessFactTypes.PrincipalFact grantee) {
    if (grantee.relatedUserId == null) {
      return null;
    }
    if (grantee.groupType == 'Manager' && facts.getManagerChain(grantee.relatedUserId).contains(user.id)) {
      return 'manager:' + user.name + ' is one of them';
    }
    if (
      grantee.groupType == 'ManagerAndSubordinatesInternal' &&
      user.userType == 'Standard' &&
      (grantee.relatedUserId == user.id || facts.getManagerChain(user.id).contains(grantee.relatedUserId))
    ) {
      return 'manager:' + user.name + ' is in it';
    }
    return null;
  }

  // ---------------------------------------------------------------------------------------------
  // Levels: object permission AND sharing, or an override permission.

  private RecordAccessExplanation.LevelVerdict levelVerdict(
    String name,
    RecordAccessFactTypes.PermissionFact permissions,
    List<RecordAccessReason> grants,
    Integer sharingLevel,
    Integer neededLevel,
    Boolean salesforceSays,
    RecordAccessFactTypes.RecordFact record
  ) {
    RecordAccessExplanation.LevelVerdict level = new RecordAccessExplanation.LevelVerdict(name);
    String objectLabel = record.objectLabel;
    addOverride(
      level,
      permissions.modifyAllData,
      RecordAccessReason.MODIFY_ALL_DATA,
      'Modify All Data',
      permissions.sourcesOf('ModifyAllData'),
      'every record in the org'
    );
    if (name == READ) {
      addOverride(
        level,
        permissions.viewAllData,
        RecordAccessReason.VIEW_ALL_DATA,
        'View All Data',
        permissions.sourcesOf('ViewAllData'),
        'every record in the org'
      );
    }
    addOverride(
      level,
      permissions.modifyAll,
      RecordAccessReason.MODIFY_ALL,
      'Modify All on ' + objectLabel,
      permissions.sourcesOf('ModifyAll'),
      'every ' + objectLabel
    );
    if (name == READ) {
      addOverride(
        level,
        permissions.viewAll,
        RecordAccessReason.VIEW_ALL,
        'View All on ' + objectLabel,
        permissions.sourcesOf('ViewAll'),
        'every ' + objectLabel
      );
    }
    Boolean hasObjectPermission = name == READ
      ? permissions.canRead
      : (name == EDIT ? permissions.canEdit : permissions.canDelete);
    addSharedAccess(level, hasObjectPermission, permissions, name, grants, sharingLevel, neededLevel, record);
    return finish(level, salesforceSays);
  }

  private static void addOverride(
    RecordAccessExplanation.LevelVerdict level,
    Boolean has,
    String kind,
    String permissionName,
    List<String> sources,
    String scope
  ) {
    if (has) {
      level.reasons.add(
        new RecordAccessReason(
          kind,
          null,
          permissionName + ' (from ' + joinSources(sources) + ') opens ' + scope + ', whatever the sharing.'
        )
      );
    }
  }

  private static void addSharedAccess(
    RecordAccessExplanation.LevelVerdict level,
    Boolean hasObjectPermission,
    RecordAccessFactTypes.PermissionFact permissions,
    String permissionName,
    List<RecordAccessReason> grants,
    Integer sharingLevel,
    Integer neededLevel,
    RecordAccessFactTypes.RecordFact record
  ) {
    String objectLabel = record.objectLabel;
    Boolean sharingIsEnough = sharingLevel >= neededLevel;
    Boolean overridden = !level.reasons.isEmpty();
    if (hasObjectPermission && sharingIsEnough) {
      level.reasons.add(
        new RecordAccessReason(
          RecordAccessReason.OBJECT_PERMISSION,
          null,
          permissionName +
            ' permission on ' +
            objectLabel +
            ' comes from ' +
            joinSources(permissions.sourcesOf(permissionName)) +
            '.'
        )
      );
      for (RecordAccessReason grant : grants) {
        if (grant.level >= neededLevel) {
          level.reasons.add(grant);
        }
      }
    }
    if (overridden) {
      return;
    }
    if (!hasObjectPermission) {
      level.blockers.add(
        new RecordAccessReason(
          RecordAccessReason.MISSING_OBJECT_PERMISSION,
          null,
          'No ' +
            permissionName +
            ' permission on ' +
            objectLabel +
            ': none of ' +
            joinSources(permissions.assigned) +
            ' grants it.'
        )
      );
    }
    if (!sharingIsEnough) {
      level.blockers.add(
        new RecordAccessReason(
          RecordAccessReason.INSUFFICIENT_SHARING,
          sharingLevel,
          sharingBlocker(permissionName, neededLevel, sharingLevel, record)
        )
      );
    }
  }

  private static String sharingBlocker(
    String action,
    Integer neededLevel,
    Integer sharingLevel,
    RecordAccessFactTypes.RecordFact record
  ) {
    String nothing = record.isActivity()
      ? 'No access reaches the user: they don\'t own it, their role isn\'t above the owner\'s, and its related records don\'t open it.'
      : 'No sharing reaches the user: they don\'t own it, the org-wide default doesn\'t open it, and no role, share or group gives access.';
    String has = sharingLevel <= RecordAccessLevels.NONE
      ? nothing
      : 'Sharing gives only ' + RecordAccessLevels.accessPhrase(sharingLevel) + '.';
    if (record.isDetail() && action != READ) {
      return action +
        ' on ' +
        withArticle(record.objectLabel) +
        ' needs ' +
        (neededLevel == RecordAccessLevels.READ ? 'Read' : 'Edit') +
        ' access to its master record. ' +
        has;
    }
    if (record.isActivity() && action != READ) {
      return (action == EDIT ? 'Editing ' : 'Deleting ') +
        withArticle(record.objectLabel) +
        ' someone else owns needs a role above its owner. ' +
        has;
    }
    if (action == DELETE_LEVEL) {
      return 'Deleting ' +
        withArticle(record.objectLabel) +
        ' needs full access: ownership, a role above the owner, membership of the owning queue, ' +
        (TRANSFER_OBJECTS.contains(record.objectApiName) ? 'a Public Read/Write/Transfer default, ' : '') +
        'or Modify All. ' +
        has;
    }
    return action + ' needs ' + RecordAccessLevels.label(neededLevel) + ' sharing access. ' + has;
  }

  private static RecordAccessExplanation.LevelVerdict finish(
    RecordAccessExplanation.LevelVerdict level,
    Boolean salesforceSays
  ) {
    level.hasAccess = salesforceSays == true;
    level.engineHasAccess = !level.reasons.isEmpty();
    setStatus(level);
    return level;
  }

  private static void setStatus(RecordAccessExplanation.LevelVerdict level) {
    if (level.hasAccess == level.engineHasAccess) {
      level.status = RecordAccessExplanation.EXPLAINED;
    } else if (level.hasAccess) {
      level.status = RecordAccessExplanation.UNEXPLAINED_GRANT;
    } else {
      level.status = RecordAccessExplanation.UNEXPLAINED_DENIAL;
    }
  }

  /**
   * A converted Lead can be read and edited only with the View and Edit Converted Leads permission,
   * even with Modify All Data; deleting it follows the usual rules (ADR 016).
   */
  private static void blockConvertedLead(
    RecordAccessExplanation explanation,
    RecordAccessFactTypes.PermissionFact permissions
  ) {
    for (RecordAccessExplanation.LevelVerdict level : explanation.levels) {
      if (level.name == DELETE_LEVEL) {
        continue;
      }
      level.reasons.clear();
      level.blockers.clear();
      level.blockers.add(
        new RecordAccessReason(
          RecordAccessReason.CONVERTED_LEAD,
          null,
          'This Lead has been converted. ' +
            (level.name == READ ? 'Reading' : 'Editing') +
            ' a converted Lead needs the View and Edit Converted Leads permission, even with Modify All Data, and ' +
            (permissions.assigned.isEmpty()
              ? 'the user has no profile or permission set that grants it.'
              : 'none of ' + joinSources(permissions.assigned) + ' grants it.')
        )
      );
      level.engineHasAccess = false;
      setStatus(level);
    }
  }

  /**
   * Only Marketing Users (a checkbox on the user record) may change Campaigns, whatever their
   * permissions. This names that cause where Salesforce denies; it doesn't predict a denial (ADR 016).
   */
  private static void blockNonMarketingUser(RecordAccessExplanation explanation) {
    for (RecordAccessExplanation.LevelVerdict level : explanation.levels) {
      if (level.name == READ || level.hasAccess || !level.engineHasAccess) {
        continue;
      }
      level.reasons.clear();
      level.blockers.clear();
      level.blockers.add(
        new RecordAccessReason(
          RecordAccessReason.MARKETING_USER,
          null,
          explanation.userName +
            ' isn\'t a Marketing User (a checkbox on the user record), and this org lets only Marketing Users ' +
            (level.name == EDIT ? 'edit' : 'delete') +
            ' Campaigns, even with Modify All Data.'
        )
      );
      level.engineHasAccess = false;
      setStatus(level);
    }
  }

  /** For an activity whose related records don't open it, says which one the user can't read. */
  private static void explainUnreadableRelated(RecordAccessExplanation explanation, String blocker) {
    for (RecordAccessExplanation.LevelVerdict level : explanation.levels) {
      if (level.name != READ) {
        continue;
      }
      for (RecordAccessReason reason : level.blockers) {
        if (reason.kind == RecordAccessReason.INSUFFICIENT_SHARING) {
          reason.summary = blocker;
        }
      }
    }
  }

  /**
   * Salesforce gives its Automated Process users (the user type that runs platform automation, such
   * as Automated Process and Data.com Clean) full access to every record, with no profile permission
   * or sharing behind it. Observed in UserRecordAccess for private and public objects alike.
   */
  private static void grantAutomatedProcess(
    RecordAccessExplanation explanation,
    RecordAccessFactTypes.RecordFact record
  ) {
    for (RecordAccessExplanation.LevelVerdict level : explanation.levels) {
      level.reasons.clear();
      level.blockers.clear();
      level.reasons.add(
        new RecordAccessReason(
          RecordAccessReason.SYSTEM_USER,
          null,
          explanation.userName +
            ' has the Automated Process user type, which Salesforce gives full access to every ' +
            record.objectLabel +
            ', with no sharing or object permission behind it.'
        )
      );
      level.engineHasAccess = true;
      setStatus(level);
    }
  }

  /**
   * Restriction rules hide records from the users they apply to, but UserRecordAccess doesn't apply
   * them, so its verdict is overridden here. Measured in a scratch org: a rule hides the records that
   * don't match its filter; with two rules on one object, the user sees none; View All on the object
   * and Modify All Data exempt the user (ADR 018).
   */
  private void applyRestrictionRules(
    RecordAccessExplanation explanation,
    RecordAccessFactTypes.UserFact user,
    RecordAccessFactTypes.RecordFact record,
    RecordAccessFactTypes.PermissionFact permissions
  ) {
    if (permissions.viewAll || permissions.modifyAll || permissions.viewAllData || permissions.modifyAllData) {
      explanation.restrictionRulesChecked = true;
      return; // Restriction rules don't apply to users who can see every record of the object.
    }
    List<RecordAccessFactTypes.RestrictionRuleFact> rules = facts.getRestrictionRules(user, record);
    if (rules == null) {
      return;
    }
    explanation.restrictionRulesChecked = true;
    if (rules.isEmpty()) {
      return;
    }
    String hiddenBy;
    if (rules.size() > 1) {
      List<String> labels = new List<String>();
      for (RecordAccessFactTypes.RestrictionRuleFact rule : rules) {
        labels.add('"' + rule.label + '"');
      }
      hiddenBy =
        rules.size() +
        ' restriction rules apply to ' +
        user.name +
        ' on ' +
        record.objectLabel +
        ' (' +
        String.join(labels, ', ') +
        '), and when more than one applies, Salesforce hides every ' +
        record.objectLabel +
        ' from them.';
    } else {
      RecordAccessFactTypes.RestrictionRuleFact rule = rules[0];
      if (rule.recordMatches == null) {
        explanation.notes.add(
          'Restriction rule "' +
            rule.label +
            '" applies to ' +
            user.name +
            ', but Access Explainer couldn\'t check this record against its filter (' +
            rule.recordFilter +
            '): ' +
            rule.problem +
            ' If the record doesn\'t match, ' +
            user.name +
            ' can\'t see it, whatever the verdicts say.'
        );
        return;
      }
      if (rule.recordMatches) {
        explanation.notes.add(
          'Restriction rule "' +
            rule.label +
            '" applies to ' +
            user.name +
            ', and this record matches its filter (' +
            rule.recordFilter +
            '), so it stays visible.'
        );
        return;
      }
      hiddenBy =
        'Restriction rule "' +
        rule.label +
        '" lets ' +
        user.name +
        ' see only the ' +
        record.objectLabel +
        ' records that match ' +
        rule.recordFilter +
        ', and this one doesn\'t.';
    }
    Boolean hidSomething = false;
    for (RecordAccessExplanation.LevelVerdict level : explanation.levels) {
      if (!level.hasAccess) {
        continue;
      }
      level.reasons.clear();
      level.blockers.clear();
      level.blockers.add(new RecordAccessReason(RecordAccessReason.RESTRICTION_RULE, null, hiddenBy));
      level.hasAccess = false;
      level.engineHasAccess = false;
      level.hiddenByRestrictionRule = true;
      setStatus(level);
      hidSomething = true;
    }
    if (hidSomething) {
      explanation.notes.add(
        'Salesforce\'s own access check (UserRecordAccess) says ' +
          user.name +
          ' has access, but it ignores restriction rules, so the verdicts here apply the rule.'
      );
    }
  }

  /** Salesforce gives inactive users no access, whatever their sharing and permissions. */
  private static void blockInactiveUser(RecordAccessExplanation explanation) {
    for (RecordAccessExplanation.LevelVerdict level : explanation.levels) {
      level.reasons.clear();
      level.blockers.clear();
      level.blockers.add(
        new RecordAccessReason(
          RecordAccessReason.INACTIVE_USER,
          null,
          explanation.userName + ' is an inactive user, and inactive users can\'t access any record.'
        )
      );
      level.engineHasAccess = false;
      setStatus(level);
    }
  }

  /**
   * Keeps the blockers truthful where the engine and Salesforce disagree: it never says "no sharing
   * reaches the user" when Salesforce shows that something does, and it names the likely cause of a
   * role-hierarchy reason Salesforce doesn't honour.
   */
  private void reconcileWithSalesforce(
    RecordAccessExplanation explanation,
    RecordAccessFactTypes.UserFact user,
    RecordAccessFactTypes.RecordFact record
  ) {
    Boolean missingGrant = false;
    String sharingSetHint;
    for (RecordAccessExplanation.LevelVerdict level : explanation.levels) {
      if (level.status == RecordAccessExplanation.UNEXPLAINED_GRANT) {
        missingGrant = true;
        level.blockers.clear();
        if (sharingSetHint == null) {
          sharingSetHint = likelySharingSet(user, record);
        }
        if (sharingSetHint != '') {
          level.blockers.add(new RecordAccessReason(RecordAccessReason.SHARING_SET_LIKELY, null, sharingSetHint));
          continue;
        }
        level.blockers.add(
          new RecordAccessReason(
            RecordAccessReason.NOT_FOUND,
            null,
            'Salesforce allows this, but Access Explainer couldn\'t find what gives the access. It may come from something it doesn\'t read, such as an Experience Cloud share group.'
          )
        );
      }
      if (
        level.status == RecordAccessExplanation.UNEXPLAINED_DENIAL &&
        onlyHierarchyGrants(level) &&
        record.objectApiName.endsWith('__c')
      ) {
        level.blockers.add(
          new RecordAccessReason(
            RecordAccessReason.HIERARCHY_OFF,
            null,
            'Salesforce doesn\'t honour the role-hierarchy reason above. "Grant Access Using Hierarchies" is probably turned off for ' +
              record.objectLabel +
              ' (Setup, Sharing Settings).'
          )
        );
      }
    }
    if (!missingGrant) {
      return;
    }
    for (RecordAccessExplanation.LevelVerdict level : explanation.levels) {
      if (level.status != RecordAccessExplanation.EXPLAINED) {
        continue;
      }
      for (RecordAccessReason blocker : level.blockers) {
        if (blocker.kind == RecordAccessReason.INSUFFICIENT_SHARING) {
          blocker.summary =
            level.name +
            ' is denied by Salesforce. Some of this user\'s sharing comes from something Access Explainer doesn\'t read yet, so it can\'t say exactly which ' +
            level.name.toLowerCase() +
            ' access is missing.';
        }
      }
    }
  }

  /**
   * Sharing sets give partner and customer users access to records that point at their own Account
   * or Contact. Salesforce doesn't expose sharing sets to Apex (not even through the Tooling API), so
   * the engine can only name the likely cause, never confirm it (ADR 019). Returns '' when there's
   * no such pointer.
   */
  private String likelySharingSet(RecordAccessFactTypes.UserFact user, RecordAccessFactTypes.RecordFact record) {
    if (!usesExternalDefault(user) || (user.accountId == null && user.contactId == null)) {
      return '';
    }
    Set<Id> own = new Set<Id>();
    if (user.accountId != null) {
      own.add(user.accountId);
    }
    if (user.contactId != null) {
      own.add(user.contactId);
    }
    List<String> fields = facts.getLookupsTo(record.id, own);
    if (fields.isEmpty()) {
      return '';
    }
    return 'Salesforce allows this, most likely through a sharing set: ' +
      user.name +
      ' is a partner or customer user, and this ' +
      record.objectLabel +
      '\'s ' +
      String.join(fields, ' and ') +
      ' ' +
      (fields.size() == 1 ? 'points' : 'point') +
      ' to their own Account or Contact. Salesforce doesn\'t let Apex read sharing sets, so Access Explainer can\'t confirm it or name the set (Setup, Digital Experiences, Settings, Sharing Sets).';
  }

  private static Boolean onlyHierarchyGrants(RecordAccessExplanation.LevelVerdict level) {
    Boolean sawHierarchy = false;
    for (RecordAccessReason reason : level.reasons) {
      if (reason.level == null) {
        continue; // object permissions and overrides
      }
      if (reason.kind != RecordAccessReason.ROLE_HIERARCHY) {
        return false;
      }
      sawHierarchy = true;
    }
    return sawHierarchy;
  }

  // ---------------------------------------------------------------------------------------------
  // Field-level security, which applies only once the object itself is readable or editable.

  private RecordAccessExplanation.FieldVerdict fieldVerdict(
    RecordAccessFactTypes.UserFact user,
    RecordAccessFactTypes.RecordFact record,
    RecordAccessFactTypes.PermissionFact objectPermissions,
    String fieldApiName
  ) {
    RecordAccessFactTypes.FieldPermissionFact permissions = facts.getFieldPermissions(
      user.id,
      record.objectApiName,
      fieldApiName
    );
    RecordAccessExplanation.FieldVerdict field = new RecordAccessExplanation.FieldVerdict();
    field.apiName = permissions.fieldApiName;
    field.label = permissions.fieldLabel;
    field.isPermissionable = permissions.isPermissionable;
    RecordAccessFactTypes.SalesforceFieldVerdict verdict = facts.getSalesforceFieldVerdict(
      user.id,
      record.objectApiName,
      permissions.fieldApiName
    );
    field.canRead = verdict.canRead;
    field.canEdit = verdict.canEdit;
    field.readSources = permissions.readSources;
    field.editSources = permissions.editSources;

    // Salesforce's Automated Process users read and edit every field, like every record.
    Boolean systemUser = user.userType == AUTOMATED_PROCESS && user.isActive != false;
    if (systemUser) {
      field.readSources = new List<String>{ 'the Automated Process user type' };
      field.editSources = field.readSources;
    }
    Boolean objectRead =
      systemUser ||
      objectPermissions.canRead ||
      objectPermissions.viewAll ||
      objectPermissions.modifyAll ||
      objectPermissions.viewAllData ||
      objectPermissions.modifyAllData;
    Boolean objectEdit =
      systemUser ||
      objectPermissions.canEdit ||
      objectPermissions.modifyAll ||
      objectPermissions.modifyAllData;
    if (!objectRead) {
      field.blocker =
        'No Read permission on ' +
        record.objectLabel +
        ', so none of its fields can be seen, whatever their field-level security.';
    } else if (!objectEdit && permissions.canEdit) {
      field.blocker =
        'No Edit permission on ' +
        record.objectLabel +
        ', so its fields can\'t be edited, whatever their field-level security.';
    }
    // Fields outside field-level security (Name, required fields) are always readable where the
    // object is; whether they're editable depends on the field type, so only permissionable fields
    // are checked for edit.
    Boolean engineRead = objectRead && (systemUser || !permissions.isPermissionable || permissions.canRead);
    Boolean engineEdit = objectEdit && (systemUser || permissions.canEdit);
    Boolean agrees = engineRead == field.canRead && (!permissions.isPermissionable || engineEdit == field.canEdit);
    if (agrees) {
      field.status = RecordAccessExplanation.EXPLAINED;
    } else if (field.canRead && !engineRead || field.canEdit && !engineEdit) {
      field.status = RecordAccessExplanation.UNEXPLAINED_GRANT;
    } else {
      field.status = RecordAccessExplanation.UNEXPLAINED_DENIAL;
    }
    return field;
  }

  // ---------------------------------------------------------------------------------------------
  // Helpers.

  /** True if roleId sits strictly above otherRoleId in the role hierarchy. */
  @TestVisible
  private static Boolean isAbove(Id roleId, Id otherRoleId, Map<Id, RecordAccessFactTypes.RoleFact> roles) {
    if (roleId == null || otherRoleId == null || roleId == otherRoleId) {
      return false;
    }
    Id current = roles.containsKey(otherRoleId) ? roles.get(otherRoleId).parentRoleId : null;
    Integer guard = 0;
    while (current != null && guard < 1000) {
      if (current == roleId) {
        return true;
      }
      current = roles.containsKey(current) ? roles.get(current).parentRoleId : null;
      guard++;
    }
    return false;
  }

  private static String roleName(Id roleId, Map<Id, RecordAccessFactTypes.RoleFact> roles) {
    return roleId != null && roles.containsKey(roleId) ? roles.get(roleId).name : 'none';
  }

  @TestVisible
  private static String rowCauseLabel(String rowCause) {
    if (ROW_CAUSE_LABELS.containsKey(rowCause)) {
      return ROW_CAUSE_LABELS.get(rowCause);
    }
    return 'a share with reason ' + rowCause; // Apex sharing reasons and other custom causes.
  }

  /** "a Task", "an Account": the label with its indefinite article. */
  @TestVisible
  private static String withArticle(String label) {
    if (String.isBlank(label)) {
      return label;
    }
    return ('AEIO'.contains(label.left(1).toUpperCase()) ? 'an ' : 'a ') + label;
  }

  private static String sentence(String text) {
    return String.isBlank(text) ? text : text.left(1).toUpperCase() + text.substring(1);
  }

  private static Integer highestLevel(List<RecordAccessReason> grants) {
    Integer highest = RecordAccessLevels.NONE;
    for (RecordAccessReason grant : grants) {
      if (grant.level != null && grant.level > highest) {
        highest = grant.level;
      }
    }
    return highest;
  }

  private static String joinSources(List<String> sources) {
    if (sources == null || sources.isEmpty()) {
      return 'nothing assigned';
    }
    return String.join(sources, ', ');
  }

  private class StrongestFirst implements Comparator<RecordAccessReason> {
    public Integer compare(RecordAccessReason a, RecordAccessReason b) {
      Integer left = a.level == null ? 0 : a.level;
      Integer right = b.level == null ? 0 : b.level;
      return right - left;
    }
  }
}
