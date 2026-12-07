/**
 * Apex for the accessExplainer and accessExplainerApp Lightning web components.
 */
public with sharing class RecordAccessExplainerController {
  @AuraEnabled
  public static RecordAccessExplanation explain(Id userId, Id recordId, String fieldApiName) {
    try {
      return RecordAccessExplainerService.explain(userId, recordId, fieldApiName);
    } catch (RecordAccessExplainerService.AccessExplainerException e) {
      throw auraError(e.getMessage());
    }
  }

  /** Fields of the record's object, for the field picker, sorted by label. */
  @AuraEnabled(cacheable=true)
  public static List<FieldOption> listFields(Id recordId) {
    List<FieldOption> options = new List<FieldOption>();
    if (recordId == null) {
      return options;
    }
    for (Schema.SObjectField field : recordId.getSObjectType().getDescribe().fields.getMap().values()) {
      Schema.DescribeFieldResult describe = field.getDescribe();
      options.add(new FieldOption(describe.getLabel() + ' (' + describe.getName() + ')', describe.getName()));
    }
    options.sort();
    return options;
  }

  private static AuraHandledException auraError(String message) {
    AuraHandledException error = new AuraHandledException(message);
    error.setMessage(message); // So tests and logs see the message, not "Script-thrown exception".
    return error;
  }

  public class FieldOption implements Comparable {
    @AuraEnabled
    public String label;
    @AuraEnabled
    public String value;

    public FieldOption(String label, String value) {
      this.label = label;
      this.value = value;
    }

    public Integer compareTo(Object other) {
      return label.toLowerCase().compareTo(((FieldOption) other).label.toLowerCase());
    }
  }
}
