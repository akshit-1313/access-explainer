/**
 * Restriction rules: reading them through the Tooling API (mocked), and checking their user criteria
 * and record filters with real SOQL against real records.
 */
@IsTest
private class RecordAccessRestrictionRulesTest {
  private static RecordAccessRestrictionRules.Definition rule(String target, String criteria, String filter) {
    RecordAccessRestrictionRules.Definition definition = new RecordAccessRestrictionRules.Definition();
    definition.label = 'Rule on ' + target;
    definition.targetEntity = target;
    definition.userCriteria = criteria;
    definition.recordFilter = filter;
    return definition;
  }

  private static String me() {
    return '$User.Id = \'' + UserInfo.getUserId() + '\'';
  }

  @IsTest
  static void userCriteriaAreCheckedAgainstTheUser() {
    Id userId = UserInfo.getUserId();
    Assert.isTrue(RecordAccessRestrictionRules.userMatches(me(), userId), 'Matches by Id');
    Assert.isTrue(RecordAccessRestrictionRules.userMatches('$User.IsActive = true', userId), 'Boolean field');
    Assert.isTrue(RecordAccessRestrictionRules.userMatches(null, userId), 'No criteria means everyone');
    Assert.isFalse(
      RecordAccessRestrictionRules.userMatches('$User.Id = \'005000000000000AAA\'', userId),
      'Someone else'
    );
    Boolean hasPermission = FeatureManagement.checkPermission('Access_Explainer_User');
    Assert.areEqual(
      !hasPermission,
      RecordAccessRestrictionRules.userMatches('$Permission.Access_Explainer_User = false', userId),
      'Custom permission test'
    );
  }

  @IsTest
  static void recordFiltersAreCheckedAgainstTheRecord() {
    Account mine = new Account(Name = 'Mine');
    insert mine;
    Id userId = UserInfo.getUserId();

    Assert.isTrue(
      RecordAccessRestrictionRules.recordMatches('OwnerId = $User.Id', 'Account', mine.Id, userId),
      '$User fields are filled in'
    );
    Assert.isFalse(
      RecordAccessRestrictionRules.recordMatches('Name = \'Theirs\'', 'Account', mine.Id, userId),
      'Doesn\'t match'
    );
    Assert.isTrue(RecordAccessRestrictionRules.recordMatches('', 'Account', mine.Id, userId), 'No filter');
    try {
      RecordAccessRestrictionRules.recordMatches('Name = 1', 'No_Such_Object__c', mine.Id, userId);
      Assert.fail('An unknown object is reported');
    } catch (IllegalArgumentException e) {
      Assert.isTrue(e.getMessage().contains('unknown object'), e.getMessage());
    }
  }

  @IsTest
  static void literalsAreValidSoql() {
    Assert.areEqual('null', RecordAccessRestrictionRules.literal(null), 'null');
    Assert.areEqual('true', RecordAccessRestrictionRules.literal(true), 'Boolean');
    Assert.areEqual('5', RecordAccessRestrictionRules.literal(5), 'Number');
    Assert.areEqual('2026-12-13', RecordAccessRestrictionRules.literal(Date.newInstance(2026, 12, 13)), 'Date');
    Assert.areEqual(
      '2026-12-13T10:00:00Z',
      RecordAccessRestrictionRules.literal(Datetime.newInstanceGmt(2026, 12, 13, 10, 0, 0)),
      'Datetime'
    );
    Assert.areEqual('\'O\\\'Brien\'', RecordAccessRestrictionRules.literal('O\'Brien'), 'Quotes are escaped');
  }

  @IsTest
  static void onlyActiveRestrictionRulesForTheUserAndObjectApply() {
    Account mine = new Account(Name = 'Mine');
    insert mine;
    RecordAccessRestrictionRules.Definition applies = rule('Account', me(), 'OwnerId = $User.Id');
    RecordAccessRestrictionRules.Definition scoping = rule('Account', me(), 'OwnerId = $User.Id');
    scoping.enforcementType = 'Scoping';
    RecordAccessRestrictionRules.Definition inactive = rule('Account', me(), 'OwnerId = $User.Id');
    inactive.isActive = false;
    RecordAccessRestrictionRules.Definition otherObject = rule('Contact', me(), 'OwnerId = $User.Id');
    RecordAccessRestrictionRules.Definition otherUser = rule('Account', '$User.Id = \'005000000000000AAA\'', null);
    RecordAccessRestrictionRules.Definition badCriteria = rule('Account', '$User.No_Such_Field__c = 1', null);
    RecordAccessRestrictionRules.Definition badFilter = rule('Account', me(), 'No_Such_Field__c = 1');
    RecordAccessRestrictionRules.definitionsOverride = new List<RecordAccessRestrictionRules.Definition>{
      applies,
      scoping,
      inactive,
      otherObject,
      otherUser,
      badCriteria,
      badFilter
    };

    List<RecordAccessFactTypes.RestrictionRuleFact> facts = new RecordAccessRestrictionRules()
      .rulesFor(UserInfo.getUserId(), 'Account', mine.Id);

    Assert.areEqual(3, facts.size(), 'The applying rule and the two that can\'t be checked');
    Assert.isTrue(facts[0].recordMatches, 'The user owns the record');
    Assert.isNull(facts[1].recordMatches, 'Criteria that can\'t be checked');
    Assert.isTrue(facts[1].problem.contains('user criteria'), facts[1].problem);
    Assert.isNull(facts[2].recordMatches, 'A filter that can\'t be checked');
    Assert.isNotNull(facts[2].problem, 'Says why');
  }

  private class ToolingMock implements HttpCalloutMock {
    private Integer status;
    ToolingMock(Integer status) {
      this.status = status;
    }
    public HttpResponse respond(HttpRequest request) {
      Assert.isTrue(request.getEndpoint().startsWith('callout:Access_Explainer_Tooling/'), request.getEndpoint());
      HttpResponse response = new HttpResponse();
      response.setStatusCode(status);
      response.setBody(
        '{"done":true,"records":[{"attributes":{"type":"RestrictionRule"},"MasterLabel":"Own only",' +
          '"TargetEntity":"Account","UserCriteria":"$User.IsActive = true","RecordFilter":"Name = \'Theirs\'",' +
          '"IsActive":true,"EnforcementType":"Restrict"}]}'
      );
      return response;
    }
  }

  @IsTest
  static void rulesAreReadThroughTheToolingApi() {
    Account mine = new Account(Name = 'Mine');
    insert mine;
    RecordAccessRestrictionRules.namedCredentialExists = true;
    Test.setMock(HttpCalloutMock.class, new ToolingMock(200));

    Test.startTest();
    List<RecordAccessFactTypes.RestrictionRuleFact> facts = new RecordAccessRestrictionRules()
      .rulesFor(UserInfo.getUserId(), 'Account', mine.Id);
    Test.stopTest();

    Assert.areEqual(1, facts.size(), 'One rule');
    Assert.areEqual('Own only', facts[0].label, 'Label');
    Assert.isFalse(facts[0].recordMatches, 'The record doesn\'t match');
  }

  @IsTest
  static void rulesAreUnknownWhenTheToolingApiFails() {
    RecordAccessRestrictionRules.namedCredentialExists = true;
    Test.setMock(HttpCalloutMock.class, new ToolingMock(401));

    Test.startTest();
    List<RecordAccessFactTypes.RestrictionRuleFact> facts = new RecordAccessRestrictionRules()
      .rulesFor(UserInfo.getUserId(), 'Account', null);
    Test.stopTest();

    Assert.isNull(facts, 'Unknown, not "none"');
  }

  @IsTest
  static void rulesAreUnknownWithoutTheNamedCredential() {
    RecordAccessRestrictionRules.namedCredentialExists = false;

    Assert.isNull(new RecordAccessRestrictionRules().rulesFor(UserInfo.getUserId(), 'Account', null), 'Unknown');
  }
}
