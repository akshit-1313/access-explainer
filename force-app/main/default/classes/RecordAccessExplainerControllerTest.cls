@IsTest
private class RecordAccessExplainerControllerTest {
  @IsTest
  static void explainsForTheComponent() {
    User viewer = AccessExplainerTestUsers.create('aectrl', true);
    Account a = AccessExplainerTestUsers.account('AE Controller Account');
    System.runAs(viewer) {
      RecordAccessExplanation explanation = RecordAccessExplainerController.explain(viewer.Id, a.Id, null);
      Assert.areEqual(3, explanation.levels.size(), 'Read, Edit and Delete');
    }
  }

  @IsTest
  static void turnsRefusalsIntoAuraErrors() {
    User viewer = AccessExplainerTestUsers.create('aectrl2', false);
    Account a = AccessExplainerTestUsers.account('AE Controller Account 2');
    System.runAs(viewer) {
      try {
        RecordAccessExplainerController.explain(viewer.Id, a.Id, null);
        Assert.fail('Expected an AuraHandledException');
      } catch (AuraHandledException e) {
        Assert.isTrue(
          e.getMessage().contains('Access Explainer User'),
          'The real message reaches the component: ' + e.getMessage()
        );
      }
    }
  }

  @IsTest
  static void listsFieldsSortedByLabel() {
    Account a = AccessExplainerTestUsers.account('AE Fields Account');
    List<RecordAccessExplainerController.FieldOption> options = RecordAccessExplainerController.listFields(a.Id);
    Assert.isFalse(options.isEmpty(), 'Account has fields');
    for (Integer i = 1; i < options.size(); i++) {
      Assert.isTrue(
        options[i - 1].label.toLowerCase().compareTo(options[i].label.toLowerCase()) <= 0,
        'Sorted by label, ignoring case'
      );
    }
    Assert.isTrue(RecordAccessExplainerController.listFields(null).isEmpty(), 'No record, no fields');
  }
}
