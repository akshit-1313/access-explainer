/**
 * Everything the explainer needs to know about an org, behind one interface. RecordAccessSoqlFacts
 * reads it from the org; tests use an in-memory implementation, because Apex tests can't create
 * the sharing-rule and territory shares the logic must handle (see ADR 002).
 */
public interface RecordAccessFacts {
  RecordAccessFactTypes.UserFact getUser(Id userId);

  RecordAccessFactTypes.RecordFact getRecord(Id recordId);

  /**
   * The object's internal org-wide default, normalised to Private, Read, ReadWrite,
   * ReadWriteTransfer, FullAccess or ControlledByParent.
   */
  String getInternalSharingModel(String objectApiName);

  /** The object's external org-wide default, for partner and customer users, normalised the same way. */
  String getExternalSharingModel(String objectApiName);

  /** The user's managers, nearest first (User.ManagerId, then that user's manager, and so on). */
  List<Id> getManagerChain(Id userId);

  /** Every role in the org by Id. */
  Map<Id, RecordAccessFactTypes.RoleFact> getRoles();

  /** Groups the user belongs to, directly, through their role or through nested groups. */
  Map<Id, RecordAccessFactTypes.GroupFact> getGroupsContainingUser(RecordAccessFactTypes.UserFact user);

  /** The record's share rows, from its share object (AccountShare, Project__Share and so on). */
  List<RecordAccessFactTypes.ShareFact> getShares(String objectApiName, Id recordId);

  /** Account share rows, read at the level they grant on the account's child object. */
  List<RecordAccessFactTypes.ShareFact> getAccountChildShares(Id accountId, String childObjectApiName);

  /** Users and groups named in share rows, by Id. */
  Map<Id, RecordAccessFactTypes.PrincipalFact> describePrincipals(Set<Id> userOrGroupIds);

  /**
   * A member of the group (a user, or a role group) whose role is one of roleIds, or null. Nested
   * groups count; for a territory group, so do users assigned to the territories it covers.
   */
  RecordAccessFactTypes.PrincipalFact findMemberInRoles(Id groupId, Set<Id> roleIds);

  /** Labels of the record's lookup fields whose value is one of targetIds. */
  List<String> getLookupsTo(Id recordId, Set<Id> targetIds);

  /**
   * Active restriction rules that apply to the user on the record's object, each checked against
   * the record; null when the org's restriction rules can't be read (ADR 018).
   */
  List<RecordAccessFactTypes.RestrictionRuleFact> getRestrictionRules(
    RecordAccessFactTypes.UserFact user,
    RecordAccessFactTypes.RecordFact record
  );

  RecordAccessFactTypes.PermissionFact getPermissions(Id userId, String objectApiName);

  RecordAccessFactTypes.FieldPermissionFact getFieldPermissions(Id userId, String objectApiName, String fieldApiName);

  /** Salesforce's own answer, from UserRecordAccess. */
  RecordAccessFactTypes.SalesforceVerdict getSalesforceVerdict(Id userId, Id recordId);

  /** Salesforce's own field-level answer, from UserFieldAccess. */
  RecordAccessFactTypes.SalesforceFieldVerdict getSalesforceFieldVerdict(
    Id userId,
    String objectApiName,
    String fieldApiName
  );
}
