/**
 * Plain data read by RecordAccessFacts. Apex interfaces can't hold inner classes, so they live here.
 */
public inherited sharing class RecordAccessFactTypes {
  public class UserFact {
    public Id id;
    public String name;
    public Id roleId;
    public Boolean isActive = true;
    /** Standard for internal users; Experience Cloud and guest users have other types. */
    public String userType = 'Standard';
    /** The Marketing User checkbox on the user record, which many orgs require for changing Campaigns. */
    public Boolean isMarketingUser = false;
    /** For partner and customer users: their own Account and Contact. */
    public Id accountId;
    public Id contactId;
  }

  public class RecordFact {
    public Id id;
    public String objectApiName;
    public String objectLabel;
    public Id ownerId;
    public String ownerName;
    public Id ownerRoleId;
    /** The parent Account of a Case, Contact or Opportunity. */
    public Id accountId;
    /** The master record of a master-detail child, which has no owner of its own. */
    public Id masterId;
    /** The master-detail field's "Read access on the master is enough to create, edit and delete". */
    public Boolean writeRequiresMasterRead = false;
    /** For Task and Event: the related record (WhatId) and person (WhoId) that control access. */
    public Id whatId;
    public Id whoId;
    /** A Lead that has been converted: reading and editing it need View and Edit Converted Leads. */
    public Boolean isConvertedLead = false;

    /** A master-detail child: no owner, sharing comes entirely from the master. */
    public Boolean isDetail() {
      return ownerId == null && masterId != null;
    }

    public Boolean isActivity() {
      return objectApiName == 'Task' || objectApiName == 'Event';
    }

    public Boolean isOwnedByGroup() {
      return ownerId != null && ownerId.getSObjectType() == Schema.Group.SObjectType;
    }
  }

  public class RoleFact {
    public Id id;
    public String name;
    public Id parentRoleId;

    public RoleFact(Id id, String name, Id parentRoleId) {
      this.id = id;
      this.name = name;
      this.parentRoleId = parentRoleId;
    }
  }

  public class GroupFact {
    public Id id;
    /** Readable name, such as "public group Support Team" or "role Sales Manager and subordinates". */
    public String label;
    /** How the user is in the group, such as "your role Sales Rep". */
    public String via;

    public GroupFact(Id id, String label, String via) {
      this.id = id;
      this.label = label;
      this.via = via;
    }
  }

  public class ShareFact {
    public Id userOrGroupId;
    /** Owner, Manual, Rule, Team, ImplicitChild, Territory, or an Apex sharing reason. */
    public String rowCause;
    public Integer level;

    public ShareFact(Id userOrGroupId, String rowCause, Integer level) {
      this.userOrGroupId = userOrGroupId;
      this.rowCause = rowCause;
      this.level = level;
    }
  }

  /** A user or group named in a share row. */
  public class PrincipalFact {
    public Id id;
    public String label;
    public Boolean isGroup;
    /** The user's role, or the role a Role or RoleAndSubordinates group is for. */
    public Id roleId;
    /** Group type: Regular, Queue, Role, RoleAndSubordinates, RoleAndSubordinatesInternal, Organization, Manager... */
    public String groupType;
    /** For Manager and ManagerAndSubordinatesInternal groups: the user the group is built around. */
    public Id relatedUserId;
    /**
     * Users above the group's members in the role hierarchy get its access: public groups and queues
     * with "Grant Access Using Hierarchies", and territory groups always (ADR 017).
     */
    public Boolean includesBosses = false;
  }

  /** A restriction rule that applies to a user on one object, checked against one record (ADR 018). */
  public class RestrictionRuleFact {
    public String label;
    /** The rule's record filter as written, such as "OwnerId = $User.Id". */
    public String recordFilter;
    /** Whether the record matches the filter; null when the filter couldn't be checked. */
    public Boolean recordMatches;
    /** Why the rule couldn't be checked, when recordMatches is null. */
    public String problem;
  }

  /** Object permissions plus the two system permissions that override sharing. */
  public class PermissionFact {
    public Boolean canRead = false;
    public Boolean canEdit = false;
    public Boolean canDelete = false;
    public Boolean viewAll = false;
    public Boolean modifyAll = false;
    public Boolean viewAllData = false;
    public Boolean modifyAllData = false;
    public Boolean viewEditConvertedLeads = false;
    /** Permission name (Read, Edit, Delete, ViewAll, ModifyAll, ViewAllData, ModifyAllData) to sources. */
    public Map<String, List<String>> sources = new Map<String, List<String>>();
    /** Every profile, permission set and permission set group assigned, for blocker messages. */
    public List<String> assigned = new List<String>();

    public void grant(String permission, String source) {
      if (!sources.containsKey(permission)) {
        sources.put(permission, new List<String>());
      }
      sources.get(permission).add(source);
    }

    public List<String> sourcesOf(String permission) {
      return sources.containsKey(permission) ? sources.get(permission) : new List<String>();
    }
  }

  public class FieldPermissionFact {
    public String fieldApiName;
    public String fieldLabel;
    public Boolean isPermissionable = true;
    public Boolean canRead = false;
    public Boolean canEdit = false;
    public List<String> readSources = new List<String>();
    public List<String> editSources = new List<String>();
  }

  public class SalesforceVerdict {
    public Boolean canRead = false;
    public Boolean canEdit = false;
    public Boolean canDelete = false;
    public String maxAccessLevel = 'None';
  }

  public class SalesforceFieldVerdict {
    public Boolean canRead = false;
    public Boolean canEdit = false;
  }
}
