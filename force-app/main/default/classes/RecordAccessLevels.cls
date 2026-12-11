/**
 * Record access levels as ordered integers, so "at least Edit" is a comparison.
 * Salesforce reports sharing levels as None, Read, Edit and All, and org-wide defaults with their
 * own vocabulary (Private, ReadWrite, ReadEditTransfer, FullAccess and so on); both map here.
 * TRANSFER sits between Edit and full access: a Public Read/Write/Transfer default lets every
 * internal user edit, delete and transfer a record (UserRecordAccess reports it as Transfer).
 */
public inherited sharing class RecordAccessLevels {
  public static final Integer NONE = 0;
  public static final Integer READ = 1;
  public static final Integer EDIT = 2;
  public static final Integer TRANSFER = 3;
  public static final Integer ALL = 4;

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
      when 'ReadWrite' {
        return EDIT;
      }
      when 'ReadWriteTransfer' {
        return TRANSFER;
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

  /** "Read access", "Edit access", "full access": the level as a noun phrase, for sentences. */
  public static String accessPhrase(Integer level) {
    return level != null && level >= ALL ? 'full access' : label(level) + ' access';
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
    if (level == TRANSFER) {
      return 'Read/Write/Transfer';
    }
    return 'Full access';
  }

  /** Readable form of UserRecordAccess.MaxAccessLevel (None, Read, Edit, Delete, Transfer, All). */
  public static String maxAccessLabel(String maxAccessLevel) {
    switch on maxAccessLevel {
      when 'All' {
        return 'Full access';
      }
      when 'Transfer' {
        return 'Read, edit, delete and transfer';
      }
      when 'Delete' {
        return 'Read, edit and delete';
      }
      when 'Edit' {
        return 'Read and edit';
      }
      when 'Read' {
        return 'Read only';
      }
      when else {
        return 'No access';
      }
    }
  }
}
