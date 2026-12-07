/**
 * Record access levels as ordered integers, so "at least Edit" is a comparison.
 * Salesforce reports sharing levels as None, Read, Edit and All, and org-wide defaults with their
 * own vocabulary (Private, ReadWrite, ReadEditTransfer, FullAccess and so on); both map here.
 */
public inherited sharing class RecordAccessLevels {
  public static final Integer NONE = 0;
  public static final Integer READ = 1;
  public static final Integer EDIT = 2;
  public static final Integer ALL = 3;

  /** Org-wide default whose records take their access from a parent record. */
  public static final String CONTROLLED_BY_PARENT = 'ControlledByParent';

  /** Maps a share row's access level (None, Read, Edit, All) to an ordered level. */
  public static Integer fromShareLevel(String apiValue) {
    switch on apiValue {
      when 'Read' {
        return READ;
      }
      when 'Edit' {
        return EDIT;
      }
      when 'All' {
        return ALL;
      }
      when else {
        return NONE;
      }
    }
  }

  /**
   * Maps a normalised org-wide default (see RecordAccessSoqlFacts.normaliseSharingModel) to the
   * level every internal user gets. ControlledByParent has no level of its own and returns null.
   */
  public static Integer fromSharingModel(String sharingModel) {
    switch on sharingModel {
      when 'Read' {
        return READ;
      }
      when 'ReadWrite', 'ReadWriteTransfer' {
        return EDIT;
      }
      when 'FullAccess' {
        return ALL;
      }
      when 'ControlledByParent' {
        return null;
      }
      when else {
        return NONE;
      }
    }
  }

  /** Human-readable name of an org-wide default, as Setup shows it. */
  public static String sharingModelLabel(String sharingModel) {
    switch on sharingModel {
      when 'Private' {
        return 'Private';
      }
      when 'Read' {
        return 'Public Read Only';
      }
      when 'ReadWrite' {
        return 'Public Read/Write';
      }
      when 'ReadWriteTransfer' {
        return 'Public Read/Write/Transfer';
      }
      when 'FullAccess' {
        return 'Public Full Access';
      }
      when 'ControlledByParent' {
        return 'Controlled by Parent';
      }
      when else {
        return sharingModel;
      }
    }
  }

  public static String label(Integer level) {
    if (level == null || level <= NONE) {
      return 'None';
    }
    if (level == READ) {
      return 'Read';
    }
    if (level == EDIT) {
      return 'Edit';
    }
    return 'Full access';
  }
}
