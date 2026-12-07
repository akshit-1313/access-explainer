/**
 * Explains why a user can or can't read, edit or delete a record, and see or edit a field.
 *
 * Record access in Salesforce is two layers that must both allow an action:
 * - object permissions (profile, permission sets): may the user read, edit or delete records of
 *   this object at all? View All, Modify All and the View All Data / Modify All Data system
 *   permissions skip the second layer.
 * - record sharing: does this record reach the user, through ownership, the org-wide default,
 *   the role hierarchy, a share row (manual, sharing rule, team, territory), an Account share, or
 *   a parent record?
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
    'Team' => 'team membership',
    'ImplicitChild' => 'implicit sharing from the parent account',
    'ImplicitParent' => 'implicit sharing from a child record',
    'Territory' => 'a territory assignment',
    'TerritoryRule' => 'a territory assignment rule',
    'TerritoryManual' => 'a manual territory assignment',
    'Owner' => 'ownership'
  };

  private final RecordAccessFacts facts;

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
    String sharingModel = facts.getInternalSharingModel(record.objectApiName);
    explanation.orgWideDefault = RecordAccessLevels.sharingModelLabel(sharingModel);

    RecordAccessFactTypes.PermissionFact permissions = facts.getPermissions(user.id, record.objectApiName);
    RecordAccessFactTypes.SalesforceVerdict verdict = facts.getSalesforceVerdict(user.id, record.id);
    explanation.salesforceMaxAccess = verdict.maxAccessLevel;

    List<RecordAccessReason> grants = sharingGrants(user, record, 0);
    grants.sort(new StrongestFirst());
    explanation.sharingGrants = grants;
    Integer sharingLevel = highestLevel(grants);

    explanation.levels.add(readVerdict(permissions, grants, sharingLevel, verdict.canRead, record.objectLabel));
    explanation.levels.add(editVerdict(permissions, grants, sharingLevel, verdict.canEdit, record.objectLabel));
    explanation.levels.add(deleteVerdict(permissions, grants, sharingLevel, verdict.canDelete, record.objectLabel));

    if (String.isNotBlank(fieldApiName)) {
      explanation.field = fieldVerdict(user.id, record.objectApiName, fieldApiName);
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
  // Sharing: every way the record reaches the user, with the level each one grants.

  private List<RecordAccessReason> sharingGrants(
    RecordAccessFactTypes.UserFact user,
    RecordAccessFactTypes.RecordFact record,
    Integer depth
  ) {
    List<RecordAccessReason> grants = new List<RecordAccessReason>();
    String sharingModel = facts.getInternalSharingModel(record.objectApiName);

    if (sharingModel == RecordAccessLevels.CONTROLLED_BY_PARENT) {
      Id parentId = record.objectApiName == 'Contact' ? record.accountId : record.masterId;
      if (parentId != null && depth < MAX_PARENT_DEPTH) {
        RecordAccessFactTypes.RecordFact parent = facts.getRecord(parentId);
        if (parent != null) {
          for (RecordAccessReason parentGrant : sharingGrants(user, parent, depth + 1)) {
            grants.add(
              new RecordAccessReason(
                RecordAccessReason.PARENT_RECORD,
                parentGrant.level,
                record.objectLabel +
                  ' sharing is controlled by its parent ' +
                  parent.objectLabel +
                  ', and on the parent: ' +
                  parentGrant.summary
              )
            );
          }
        }
      }
      // Master-detail children have no owner; a Contact still does, so keep going for Contacts.
      if (record.ownerId == null) {
        return grants;
      }
    } else {
      Integer defaultLevel = RecordAccessLevels.fromSharingModel(sharingModel);
      if (defaultLevel > RecordAccessLevels.NONE && user.userType == 'Standard') {
        grants.add(
          new RecordAccessReason(
            RecordAccessReason.ORG_WIDE_DEFAULT,
            defaultLevel,
            'The org-wide default for ' +
              record.objectLabel +
              ' is ' +
              RecordAccessLevels.sharingModelLabel(sharingModel) +
              ', so every internal user gets ' +
              RecordAccessLevels.label(defaultLevel) +
              ' access.'
          )
        );
      }
    }

    Map<Id, RecordAccessFactTypes.GroupFact> groups = facts.getGroupsContainingUser(user);
    Map<Id, RecordAccessFactTypes.RoleFact> roles = facts.getRoles();
    addOwnershipGrants(grants, user, record, groups, roles);

    List<RecordAccessFactTypes.ShareFact> shares = facts.getShares(record.objectApiName, record.id);
    addShareGrants(grants, user, record, shares, groups, roles, RecordAccessReason.SHARE, null);

    if (record.accountId != null && sharingModel != RecordAccessLevels.CONTROLLED_BY_PARENT) {
      List<RecordAccessFactTypes.ShareFact> accountShares = facts.getAccountChildShares(
        record.accountId,
        record.objectApiName
      );
      addShareGrants(
        grants,
        user,
        record,
        accountShares,
        groups,
        roles,
        RecordAccessReason.ACCOUNT_SHARE,
        'On the parent Account, '
      );
    }
    return grants;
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
    if (!record.isOwnedByGroup() && isAbove(user.roleId, record.ownerRoleId, roles)) {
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
    RecordAccessFactTypes.RecordFact record,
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
              lead + cause + ' gives ' + user.name + ' ' + RecordAccessLevels.label(share.level) + ' access directly.'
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
                RecordAccessLevels.label(share.level) +
                ' access, and ' +
                user.name +
                ' is in it (' +
                grantee.via +
                ').'
            )
          )
        );
      } else if (user.roleId != null) {
        otherPrincipals.add(share.userOrGroupId);
        forOthers.add(share);
      }
    }

    if (forOthers.isEmpty()) {
      return;
    }
    // Access shared with someone below the user in the role hierarchy reaches the user too.
    Map<Id, RecordAccessFactTypes.PrincipalFact> principals = facts.describePrincipals(otherPrincipals);
    for (RecordAccessFactTypes.ShareFact share : forOthers) {
      RecordAccessFactTypes.PrincipalFact grantee = principals.get(share.userOrGroupId);
      if (grantee == null || grantee.roleId == null) {
        continue;
      }
      Boolean inherits = grantee.isGroup
        ? isAtOrAbove(user.roleId, grantee.roleId, roles)
        : isAbove(user.roleId, grantee.roleId, roles);
      if (grantee.isGroup && grantee.roleId == user.roleId) {
        inherits = false; // Already covered by group membership if it applied.
      }
      if (inherits) {
        grants.add(
          new RecordAccessReason(
            RecordAccessReason.ROLE_HIERARCHY,
            share.level,
            sentence(
              lead +
                rowCauseLabel(share.rowCause) +
                ' gives ' +
                (grantee.isGroup ? 'the ' : '') +
                grantee.label +
                ' ' +
                RecordAccessLevels.label(share.level) +
                ' access, and ' +
                user.name +
                '\'s role ' +
                roleName(user.roleId, roles) +
                ' is above ' +
                (grantee.isGroup ? 'that role' : grantee.label) +
                ' in the role hierarchy.'
            )
          )
        );
      }
    }
  }

  // ---------------------------------------------------------------------------------------------
  // Levels: object permission AND sharing, or an override permission.

  private RecordAccessExplanation.LevelVerdict readVerdict(
    RecordAccessFactTypes.PermissionFact permissions,
    List<RecordAccessReason> grants,
    Integer sharingLevel,
    Boolean salesforceSays,
    String objectLabel
  ) {
    RecordAccessExplanation.LevelVerdict level = new RecordAccessExplanation.LevelVerdict(READ);
    addOverride(
      level,
      permissions.modifyAllData,
      RecordAccessReason.MODIFY_ALL_DATA,
      'Modify All Data',
      permissions.sourcesOf('ModifyAllData'),
      'every record in the org'
    );
    addOverride(
      level,
      permissions.viewAllData,
      RecordAccessReason.VIEW_ALL_DATA,
      'View All Data',
      permissions.sourcesOf('ViewAllData'),
      'every record in the org'
    );
    addOverride(
      level,
      permissions.modifyAll,
      RecordAccessReason.MODIFY_ALL,
      'Modify All on ' + objectLabel,
      permissions.sourcesOf('ModifyAll'),
      'every ' + objectLabel
    );
    addOverride(
      level,
      permissions.viewAll,
      RecordAccessReason.VIEW_ALL,
      'View All on ' + objectLabel,
      permissions.sourcesOf('ViewAll'),
      'every ' + objectLabel
    );
    addSharedAccess(
      level,
      permissions.canRead,
      permissions,
      'Read',
      grants,
      sharingLevel,
      RecordAccessLevels.READ,
      objectLabel
    );
    return finish(level, salesforceSays);
  }

  private RecordAccessExplanation.LevelVerdict editVerdict(
    RecordAccessFactTypes.PermissionFact permissions,
    List<RecordAccessReason> grants,
    Integer sharingLevel,
    Boolean salesforceSays,
    String objectLabel
  ) {
    RecordAccessExplanation.LevelVerdict level = new RecordAccessExplanation.LevelVerdict(EDIT);
    addOverride(
      level,
      permissions.modifyAllData,
      RecordAccessReason.MODIFY_ALL_DATA,
      'Modify All Data',
      permissions.sourcesOf('ModifyAllData'),
      'every record in the org'
    );
    addOverride(
      level,
      permissions.modifyAll,
      RecordAccessReason.MODIFY_ALL,
      'Modify All on ' + objectLabel,
      permissions.sourcesOf('ModifyAll'),
      'every ' + objectLabel
    );
    addSharedAccess(
      level,
      permissions.canEdit,
      permissions,
      'Edit',
      grants,
      sharingLevel,
      RecordAccessLevels.EDIT,
      objectLabel
    );
    return finish(level, salesforceSays);
  }

  private RecordAccessExplanation.LevelVerdict deleteVerdict(
    RecordAccessFactTypes.PermissionFact permissions,
    List<RecordAccessReason> grants,
    Integer sharingLevel,
    Boolean salesforceSays,
    String objectLabel
  ) {
    RecordAccessExplanation.LevelVerdict level = new RecordAccessExplanation.LevelVerdict(DELETE_LEVEL);
    addOverride(
      level,
      permissions.modifyAllData,
      RecordAccessReason.MODIFY_ALL_DATA,
      'Modify All Data',
      permissions.sourcesOf('ModifyAllData'),
      'every record in the org'
    );
    addOverride(
      level,
      permissions.modifyAll,
      RecordAccessReason.MODIFY_ALL,
      'Modify All on ' + objectLabel,
      permissions.sourcesOf('ModifyAll'),
      'every ' + objectLabel
    );
    // Deleting needs full access to the record: ownership, a role above the owner, or a queue the user is in.
    addSharedAccess(
      level,
      permissions.canDelete,
      permissions,
      'Delete',
      grants,
      sharingLevel,
      RecordAccessLevels.ALL,
      objectLabel
    );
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
    String objectLabel
  ) {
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
          sharingBlocker(neededLevel, sharingLevel, objectLabel)
        )
      );
    }
  }

  private static String sharingBlocker(Integer neededLevel, Integer sharingLevel, String objectLabel) {
    String has = sharingLevel <= RecordAccessLevels.NONE
      ? 'No sharing reaches the user: they don\'t own it, the org-wide default doesn\'t open it, and no role, share or group gives access.'
      : 'Sharing gives only ' + RecordAccessLevels.label(sharingLevel) + ' access.';
    if (neededLevel == RecordAccessLevels.ALL) {
      return 'Deleting a ' +
        objectLabel +
        ' needs full access: ownership, a role above the owner, membership of the owning queue, or Modify All. ' +
        has;
    }
    return RecordAccessLevels.label(neededLevel) +
      ' needs ' +
      RecordAccessLevels.label(neededLevel) +
      ' sharing access. ' +
      has;
  }

  private static RecordAccessExplanation.LevelVerdict finish(
    RecordAccessExplanation.LevelVerdict level,
    Boolean salesforceSays
  ) {
    level.hasAccess = salesforceSays == true;
    level.engineHasAccess = !level.reasons.isEmpty();
    if (level.hasAccess == level.engineHasAccess) {
      level.status = RecordAccessExplanation.EXPLAINED;
    } else if (level.hasAccess) {
      level.status = RecordAccessExplanation.UNEXPLAINED_GRANT;
    } else {
      level.status = RecordAccessExplanation.UNEXPLAINED_DENIAL;
    }
    return level;
  }

  // ---------------------------------------------------------------------------------------------
  // Field-level security.

  private RecordAccessExplanation.FieldVerdict fieldVerdict(Id userId, String objectApiName, String fieldApiName) {
    RecordAccessFactTypes.FieldPermissionFact permissions = facts.getFieldPermissions(
      userId,
      objectApiName,
      fieldApiName
    );
    RecordAccessExplanation.FieldVerdict field = new RecordAccessExplanation.FieldVerdict();
    field.apiName = permissions.fieldApiName;
    field.label = permissions.fieldLabel;
    field.isPermissionable = permissions.isPermissionable;
    RecordAccessFactTypes.SalesforceFieldVerdict verdict = facts.getSalesforceFieldVerdict(
      userId,
      objectApiName,
      permissions.fieldApiName
    );
    field.canRead = verdict.canRead;
    field.canEdit = verdict.canEdit;
    field.readSources = permissions.readSources;
    field.editSources = permissions.editSources;
    // Fields outside field-level security (Name, required fields) are always readable; whether
    // they're editable depends on the field type, so only permissionable fields are checked for edit.
    Boolean engineRead = !permissions.isPermissionable || permissions.canRead;
    Boolean agrees =
      engineRead == field.canRead && (!permissions.isPermissionable || permissions.canEdit == field.canEdit);
    if (agrees) {
      field.status = RecordAccessExplanation.EXPLAINED;
    } else if (field.canRead && !engineRead || field.canEdit && !permissions.canEdit) {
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

  private static Boolean isAtOrAbove(Id roleId, Id otherRoleId, Map<Id, RecordAccessFactTypes.RoleFact> roles) {
    return roleId != null && (roleId == otherRoleId || isAbove(roleId, otherRoleId, roles));
  }

  private static String roleName(Id roleId, Map<Id, RecordAccessFactTypes.RoleFact> roles) {
    return roleId != null && roles.containsKey(roleId) ? roles.get(roleId).name : 'none';
  }

  private static String rowCauseLabel(String rowCause) {
    if (ROW_CAUSE_LABELS.containsKey(rowCause)) {
      return ROW_CAUSE_LABELS.get(rowCause);
    }
    return 'a share with reason ' + rowCause; // Apex sharing reasons and other custom causes.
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
