/**
 * The result of explaining one user's access to one record (and optionally one field).
 * Salesforce's own verdict is always the answer; the engine's reasons explain it, and any
 * disagreement between the two is reported instead of hidden (see ADR 001).
 */
public inherited sharing class RecordAccessExplanation {
  /** The engine's reasons agree with Salesforce's verdict. */
  public static final String EXPLAINED = 'EXPLAINED';
  /** Salesforce grants this access, but the engine found no reason for it. */
  public static final String UNEXPLAINED_GRANT = 'UNEXPLAINED_GRANT';
  /** Salesforce denies this access, although the engine found reasons that should grant it. */
  public static final String UNEXPLAINED_DENIAL = 'UNEXPLAINED_DENIAL';

  @AuraEnabled
  public Id userId;
  @AuraEnabled
  public String userName;
  @AuraEnabled
  public Boolean userIsActive;
  @AuraEnabled
  public Id recordId;
  @AuraEnabled
  public String objectApiName;
  @AuraEnabled
  public String objectLabel;
  /** Set by RecordAccessExplainerService only if the viewer can read the record. */
  @AuraEnabled
  public String recordLabel;
  @AuraEnabled
  public String ownerName;
  @AuraEnabled
  public String orgWideDefault;
  /** Salesforce's maximum access (UserRecordAccess.MaxAccessLevel): None, Read, Edit, Delete, Transfer or All. */
  @AuraEnabled
  public String salesforceMaxAccess;
  /** Sharing grants found, strongest first. Access also needs the matching object permission. */
  @AuraEnabled
  public List<RecordAccessReason> sharingGrants = new List<RecordAccessReason>();
  @AuraEnabled
  public List<LevelVerdict> levels = new List<LevelVerdict>();
  @AuraEnabled
  public FieldVerdict field;
  /** True when every level's reasons agree with Salesforce. */
  @AuraEnabled
  public Boolean fullyExplained;
  /**
   * False when the org's restriction rules couldn't be read. Salesforce's verdict ignores them, so
   * a user it allows may still be unable to see the record (ADR 018).
   */
  @AuraEnabled
  public Boolean restrictionRulesChecked = false;
  /** Short notes for the reader, such as a restriction rule that applies but leaves the record visible. */
  @AuraEnabled
  public List<String> notes = new List<String>();

  public LevelVerdict level(String name) {
    for (LevelVerdict verdict : levels) {
      if (verdict.name == name) {
        return verdict;
      }
    }
    return null;
  }

  /** One access level (Read, Edit or Delete): Salesforce's answer and the reasons behind it. */
  public class LevelVerdict {
    @AuraEnabled
    public String name;
    /**
     * Salesforce's verdict from UserRecordAccess. This is the answer shown to people, except where a
     * restriction rule hides the record, which UserRecordAccess doesn't apply (ADR 018).
     */
    @AuraEnabled
    public Boolean hasAccess;
    /** UserRecordAccess allowed this, but a restriction rule hides the record from the user. */
    @AuraEnabled
    public Boolean hiddenByRestrictionRule = false;
    /** What the engine's reasons add up to; differs from hasAccess only when status isn't EXPLAINED. */
    @AuraEnabled
    public Boolean engineHasAccess;
    @AuraEnabled
    public String status;
    /** Why the user has this access (when they do). */
    @AuraEnabled
    public List<RecordAccessReason> reasons = new List<RecordAccessReason>();
    /** What stops the user (when they don't). */
    @AuraEnabled
    public List<RecordAccessReason> blockers = new List<RecordAccessReason>();

    public LevelVerdict(String name) {
      this.name = name;
    }
  }

  /** Field-level security for one field. */
  public class FieldVerdict {
    @AuraEnabled
    public String apiName;
    @AuraEnabled
    public String label;
    /** False for fields Salesforce always shows, such as required fields and the Name field. */
    @AuraEnabled
    public Boolean isPermissionable;
    @AuraEnabled
    public Boolean canRead;
    @AuraEnabled
    public Boolean canEdit;
    @AuraEnabled
    public List<String> readSources = new List<String>();
    @AuraEnabled
    public List<String> editSources = new List<String>();
    @AuraEnabled
    public String status;
    /** Why the field is hidden or read-only when field-level security isn't the reason. */
    @AuraEnabled
    public String blocker;
  }
}
