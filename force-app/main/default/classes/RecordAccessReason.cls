/**
 * One reason a user has (or lacks) access: a sharing grant, a permission, or a missing prerequisite.
 * The text never contains record names, only user, group, role and permission names, so an
 * explanation can be shown to someone who can't see the records involved (see ADR 003).
 */
public inherited sharing class RecordAccessReason {
  /** Kinds of reason. Strings rather than an enum so they serialise readably to LWC and JSON. */
  public static final String OWNER = 'OWNER';
  public static final String QUEUE_OWNER = 'QUEUE_OWNER';
  public static final String ORG_WIDE_DEFAULT = 'ORG_WIDE_DEFAULT';
  public static final String ROLE_HIERARCHY = 'ROLE_HIERARCHY';
  public static final String SHARE = 'SHARE';
  public static final String ACCOUNT_SHARE = 'ACCOUNT_SHARE';
  public static final String PARENT_RECORD = 'PARENT_RECORD';
  public static final String OBJECT_PERMISSION = 'OBJECT_PERMISSION';
  public static final String VIEW_ALL = 'VIEW_ALL';
  public static final String MODIFY_ALL = 'MODIFY_ALL';
  public static final String VIEW_ALL_DATA = 'VIEW_ALL_DATA';
  public static final String MODIFY_ALL_DATA = 'MODIFY_ALL_DATA';
  public static final String MISSING_OBJECT_PERMISSION = 'MISSING_OBJECT_PERMISSION';
  public static final String INSUFFICIENT_SHARING = 'INSUFFICIENT_SHARING';
  public static final String FIELD_PERMISSION = 'FIELD_PERMISSION';
  public static final String INACTIVE_USER = 'INACTIVE_USER';
  public static final String NOT_FOUND = 'NOT_FOUND';
  public static final String HIERARCHY_OFF = 'HIERARCHY_OFF';
  public static final String SYSTEM_USER = 'SYSTEM_USER';
  public static final String CONVERTED_LEAD = 'CONVERTED_LEAD';
  public static final String MARKETING_USER = 'MARKETING_USER';
  public static final String OWN_ACCOUNT = 'OWN_ACCOUNT';
  public static final String RESTRICTION_RULE = 'RESTRICTION_RULE';
  public static final String SHARING_SET_LIKELY = 'SHARING_SET_LIKELY';

  @AuraEnabled
  public String kind;
  /** Sharing level this reason grants (RecordAccessLevels); null for permission reasons. */
  @AuraEnabled
  public Integer level;
  @AuraEnabled
  public String summary;

  public RecordAccessReason(String kind, Integer level, String summary) {
    this.kind = kind;
    this.level = level;
    this.summary = summary;
  }
}
