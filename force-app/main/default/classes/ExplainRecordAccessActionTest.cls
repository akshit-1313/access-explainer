@IsTest
private class ExplainRecordAccessActionTest {
  private static List<ExplainRecordAccessAction.Result> run(String userText, String recordId, String field) {
    ExplainRecordAccessAction.Request request = new ExplainRecordAccessAction.Request();
    request.user = userText;
    request.recordId = recordId;
    request.fieldApiName = field;
    return ExplainRecordAccessAction.explain(new List<ExplainRecordAccessAction.Request>{ request });
  }

  @IsTest
  static void explainsByUserIdUsernameAndName() {
    User agent = AccessExplainerTestUsers.create('aeagent', true);
    Account a = AccessExplainerTestUsers.account('AE Action Account');
    User target = [SELECT Id, Username, Name FROM User WHERE Id = :agent.Id];
    System.runAs(agent) {
      Test.startTest();
      ExplainRecordAccessAction.Result byId = run(target.Id, a.Id, null)[0];
      ExplainRecordAccessAction.Result byUsername = run(target.Username, a.Id, 'Industry')[0];
      ExplainRecordAccessAction.Result byName = run(target.Name, String.valueOf(a.Id).left(15), null)[0];
      Test.stopTest();

      Assert.isTrue(byId.explanation.startsWith(target.Name), 'Plain-English answer: ' + byId.explanation);
      Assert.isNotNull(byId.canRead, 'Read verdict returned');
      Assert.isNotNull(byId.canEdit, 'Edit verdict returned');
      Assert.isNotNull(byId.canDelete, 'Delete verdict returned');
      Assert.isTrue(byUsername.explanation.contains('Industry field'), 'Field is explained: ' + byUsername.explanation);
      Assert.areEqual(byId.canRead, byName.canRead, 'A 15-character Id and a full name work too');
    }
  }

  @IsTest
  static void explainsWhatWentWrong() {
    User agent = AccessExplainerTestUsers.create('aeagent2', true);
    Account a = AccessExplainerTestUsers.account('AE Action Account 2');
    System.runAs(agent) {
      Assert.isTrue(
        run('Nobody Called This', a.Id, null)[0].explanation.startsWith('No user is called'),
        'Unknown user'
      );
      Assert.isTrue(
        run(agent.Id, 'not-an-id', null)[0].explanation.contains('isn\'t a valid record Id'),
        'Bad record Id'
      );
      Assert.isTrue(
        run(String.valueOf(a.Id), a.Id, null)[0].explanation.startsWith('No user is called'),
        'An Account Id is not a user'
      );
    }
    User noPermission = AccessExplainerTestUsers.create('aenoagent', false);
    System.runAs(noPermission) {
      Assert.isTrue(
        run(noPermission.Id, a.Id, null)[0].explanation.contains('Access Explainer User permission set'),
        'Permission is checked for the agent user too'
      );
    }
  }

  @IsTest
  static void asksForBothAUserAndARecord() {
    Assert.isTrue(run('', '001000000000001', null)[0].explanation.startsWith('Give both a user'), 'No user');
    Assert.isTrue(run('Someone', ' ', null)[0].explanation.startsWith('Give both a user'), 'No record');
    List<ExplainRecordAccessAction.Result> results = ExplainRecordAccessAction.explain(
      new List<ExplainRecordAccessAction.Request>{ null }
    );
    Assert.isTrue(results[0].explanation.startsWith('Give both a user'), 'No request at all');
  }

  @IsTest
  static void oneFailingRequestDoesNotFailTheOthers() {
    User agent = AccessExplainerTestUsers.create('aefail', true);
    Account a = AccessExplainerTestUsers.account('AE Failing Account');
    // Facts that fail the way an unexpected org setup could: Salesforce's verdict comes back empty.
    RecordAccessFakeFacts failing = new RecordAccessFakeFacts();
    RecordAccessFactTypes.UserFact user = new RecordAccessFactTypes.UserFact();
    user.id = agent.Id;
    user.name = 'Test aefail';
    failing.users.put(agent.Id, user);
    RecordAccessFactTypes.RecordFact record = new RecordAccessFactTypes.RecordFact();
    record.id = a.Id;
    record.objectApiName = 'Account';
    record.objectLabel = 'Account';
    failing.records.put(a.Id, record);
    failing.verdicts.put(agent.Id + ':' + a.Id, null);
    RecordAccessExplainerService.factsOverride = failing;

    ExplainRecordAccessAction.Request bad = new ExplainRecordAccessAction.Request();
    bad.user = agent.Id;
    bad.recordId = a.Id;
    ExplainRecordAccessAction.Request blank = new ExplainRecordAccessAction.Request();
    List<ExplainRecordAccessAction.Result> results;
    System.runAs(agent) {
      results = ExplainRecordAccessAction.explain(new List<ExplainRecordAccessAction.Request>{ bad, blank });
    }
    Assert.areEqual(2, results.size(), 'Every request gets an answer');
    Assert.isTrue(
      results[0].explanation.startsWith('Access Explainer couldn\'t explain this request'),
      'The failure is reported, not thrown: ' + results[0].explanation
    );
    Assert.isTrue(results[1].explanation.startsWith('Give both a user'), 'The next request is still answered');
  }

  @IsTest
  static void refusesAmbiguousNames() {
    User first = AccessExplainerTestUsers.create('aetwin1', true);
    User second = AccessExplainerTestUsers.create('aetwin2', false);
    System.runAs(new User(Id = UserInfo.getUserId())) {
      second.LastName = first.LastName;
      update second;
    }
    Account a = AccessExplainerTestUsers.account('AE Twin Account');
    System.runAs(first) {
      String text = run('Test ' + first.LastName, a.Id, null)[0].explanation;
      Assert.isTrue(text.startsWith('More than one user matches'), 'Asks which one: ' + text);
    }
  }

  // Found in a client sandbox: asked about an inactive user by name, v0.2.1 explained a different,
  // active user with the same name, because the lookup searched active users only.
  @IsTest
  static void neverSwapsAnInactiveUserForAnActiveNamesake() {
    User asker = AccessExplainerTestUsers.create('aeasker', true);
    User active = AccessExplainerTestUsers.create('aeactive', false);
    User inactive = AccessExplainerTestUsers.create('aegone', false);
    System.runAs(new User(Id = UserInfo.getUserId())) {
      inactive.LastName = active.LastName;
      inactive.IsActive = false;
      update inactive;
    }
    Account a = AccessExplainerTestUsers.account('AE Namesake Account');
    System.runAs(asker) {
      String text = run('Test ' + active.LastName, a.Id, null)[0].explanation;
      Assert.isTrue(text.startsWith('More than one user matches'), 'Asks which one: ' + text);
      Assert.isTrue(text.contains('(inactive)'), 'Says which one is inactive: ' + text);
    }
  }

  @IsTest
  static void findsAnInactiveUserByName() {
    User asker = AccessExplainerTestUsers.create('aeasker2', true);
    User inactive = AccessExplainerTestUsers.create('aegone2', false);
    System.runAs(new User(Id = UserInfo.getUserId())) {
      inactive.IsActive = false;
      update inactive;
    }
    Account a = AccessExplainerTestUsers.account('AE Inactive Account');
    System.runAs(asker) {
      String text = run('Test ' + inactive.LastName, a.Id, null)[0].explanation;
      Assert.isTrue(text.contains('is an inactive user'), 'Explains the inactive user: ' + text);
    }
  }
}
