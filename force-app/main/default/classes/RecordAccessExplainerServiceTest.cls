@IsTest
private class RecordAccessExplainerServiceTest {
  @IsTest
  static void refusesCallersWithoutTheCustomPermission() {
    User viewer = AccessExplainerTestUsers.create('aenoperm', false);
    Account a = AccessExplainerTestUsers.account('AE Service Account');
    System.runAs(viewer) {
      try {
        RecordAccessExplainerService.explain(viewer.Id, a.Id, null);
        Assert.fail('Callers without Access_Explainer_User must be refused');
      } catch (RecordAccessExplainerService.AccessExplainerException e) {
        Assert.isTrue(
          e.getMessage().contains('Access Explainer User permission set'),
          'The message says what is missing'
        );
      }
    }
  }

  @IsTest
  static void explainsAndShowsTheRecordNameToAViewerWhoCanReadIt() {
    User viewer = AccessExplainerTestUsers.create('aeview', true);
    Account a = AccessExplainerTestUsers.account('AE Visible Account');
    RecordAccessExplanation explanation;
    System.runAs(viewer) {
      Test.startTest();
      explanation = RecordAccessExplainerService.explain(viewer.Id, a.Id, 'Industry');
      Test.stopTest();
    }
    Boolean canRead = explanation.level(RecordAccessExplainer.READ).hasAccess;
    if (canRead) {
      Assert.areEqual('AE Visible Account', explanation.recordLabel, 'A viewer who can read the record sees its name');
    } else {
      Assert.isNull(explanation.recordLabel, 'A viewer who can\'t read the record never sees its name');
    }
    Assert.areEqual('Industry', explanation.field.apiName, 'The field is explained too');
  }

  @IsTest
  static void hidesTheRecordNameFromAViewerWhoCantReadIt() {
    List<Profile> minimum = [SELECT Id FROM Profile WHERE Name = 'Minimum Access - Salesforce' LIMIT 1];
    if (minimum.isEmpty()) {
      Assert.isTrue(true, 'Skipped: this org has no Minimum Access profile');
      return;
    }
    User viewer = AccessExplainerTestUsers.create('aemin', true, 'Minimum Access - Salesforce');
    Account a = AccessExplainerTestUsers.account('AE Secret Account');
    RecordAccessExplanation explanation;
    System.runAs(viewer) {
      explanation = RecordAccessExplainerService.explain(viewer.Id, a.Id, null);
    }
    Assert.isNull(explanation.recordLabel, 'No Account access for the viewer, so no name');
    Assert.areEqual(a.Id, explanation.recordId, 'The Id is still shown');
  }

  @IsTest
  static void rejectsBadInput() {
    User viewer = AccessExplainerTestUsers.create('aebad', true);
    Account a = AccessExplainerTestUsers.account('AE Input Account');
    System.runAs(viewer) {
      assertRejected(a.Id, a.Id, null, 'Choose a user');
      assertRejected(viewer.Id, null, null, 'Choose a record');
      assertRejected(viewer.Id, a.Id, 'No_Such_Field__c', 'has no field named No_Such_Field__c');
    }
  }

  @IsTest
  static void turnsEngineErrorsIntoReadableMessages() {
    User viewer = AccessExplainerTestUsers.create('aemiss', true);
    RecordAccessFakeFacts fake = new RecordAccessFakeFacts();
    fake.users.put(viewer.Id, new RecordAccessFactTypes.UserFact());
    fake.users.get(viewer.Id).id = viewer.Id;
    RecordAccessExplainerService.factsOverride = fake;
    Id missingAccount = RecordAccessFakeFacts.fakeId(Schema.Account.SObjectType);
    System.runAs(viewer) {
      assertRejected(viewer.Id, missingAccount, null, 'No record found');
    }
  }

  @IsTest
  static void viewerSafeLabelIsNullForObjectsWithoutANameField() {
    Assert.isNull(
      RecordAccessExplainerService.viewerSafeLabel(RecordAccessFakeFacts.fakeId(Schema.AccountShare.SObjectType)),
      'Share rows have no name field'
    );
  }

  @IsTest
  static void refusesSetupObjects() {
    User viewer = AccessExplainerTestUsers.create('aesetup', true);
    Profile standard = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
    System.runAs(viewer) {
      assertRejected(viewer.Id, standard.Id, null, 'is a setup object without record sharing');
      assertRejected(viewer.Id, viewer.Id, null, 'is a setup object without record sharing');
    }
  }

  @IsTest
  static void knowsWhichObjectsHaveRecordSharing() {
    Assert.isTrue(RecordAccessExplainerService.isExplainable(Schema.Account.SObjectType), 'Owned records');
    Assert.isTrue(RecordAccessExplainerService.isExplainable(Schema.Task.SObjectType), 'Activities');
    Assert.isFalse(RecordAccessExplainerService.isExplainable(Schema.User.SObjectType), 'Users');
    Assert.isFalse(RecordAccessExplainerService.isExplainable(Schema.PermissionSet.SObjectType), 'Setup');
    Assert.isFalse(RecordAccessExplainerService.isExplainable(Schema.AccountShare.SObjectType), 'No owner, no master');
    Assert.isTrue(RecordAccessExplainerService.SETUP_OBJECTS.contains('UserRole'), 'Roles are setup');
  }

  // Found in a client sandbox: Reports and Dashboards got a made-up org-wide default and object
  // permission, marked as explained; Campaign Members were refused as "setup objects".
  @IsTest
  static void refusesWhatItDoesntExplainHonestly() {
    String report = RecordAccessExplainerService.refusalFor(Schema.Report.SObjectType);
    Assert.isTrue(report.contains('doesn\'t explain Report records yet'), report);
    Assert.isTrue(report.contains('folder'), report);
    String member = RecordAccessExplainerService.refusalFor(Schema.CampaignMember.SObjectType);
    Assert.isTrue(member.contains('its Campaign'), member);
    Assert.isFalse(member.contains('setup object'), 'A Campaign Member isn\'t a setup object: ' + member);
    String file = RecordAccessExplainerService.refusalFor(Schema.ContentDocument.SObjectType);
    Assert.isTrue(file.contains('library membership and file sharing'), file);
    String share = RecordAccessExplainerService.refusalFor(Schema.AccountShare.SObjectType);
    Assert.isTrue(share.contains('no owner or master-detail parent'), share);
    Assert.isTrue(
      RecordAccessExplainerService.refusalFor(Schema.User.SObjectType).contains('is a setup object'),
      'Users are setup objects'
    );
    Assert.isNull(RecordAccessExplainerService.refusalFor(Schema.Account.SObjectType), 'Accounts are explained');
  }

  private static void assertRejected(Id userId, Id recordId, String field, String expected) {
    try {
      RecordAccessExplainerService.explain(userId, recordId, field);
      Assert.fail('Expected a rejection containing: ' + expected);
    } catch (RecordAccessExplainerService.AccessExplainerException e) {
      Assert.isTrue(e.getMessage().contains(expected), 'Got: ' + e.getMessage());
    }
  }
}
