// Compares Access Explainer with Salesforce (UserRecordAccess, UserFieldAccess) for one demo
// user and every Demo Project. scripts/demo/check-agreement.sh runs it for each demo user.
String firstName = '{{FIRST_NAME}}';
String suffix = '@' + UserInfo.getOrganizationId().toLowerCase() + '.access-explainer.demo';
Id userId = firstName == 'ADMIN'
  ? UserInfo.getUserId()
  : [SELECT Id FROM User WHERE FirstName = :firstName AND Username LIKE :('%' + suffix) LIMIT 1].Id;
RecordAccessExplainer explainer = new RecordAccessExplainer(new RecordAccessSoqlFacts());
Integer checked = 0;
Integer agreed = 0;
for (Demo_Project__c p : [SELECT Id, Name FROM Demo_Project__c ORDER BY Name]) {
  RecordAccessExplanation e = explainer.explain(userId, p.Id, 'Budget__c');
  String access = '';
  List<String> gaps = new List<String>();
  for (RecordAccessExplanation.LevelVerdict level : e.levels) {
    access += level.hasAccess ? level.name.left(1) : '-';
    checked++;
    if (level.status == RecordAccessExplanation.EXPLAINED) {
      agreed++;
    } else {
      gaps.add(level.name + ' ' + level.status);
    }
  }
  String budget = e.field.canRead ? (e.field.canEdit ? 'edit' : 'read') : 'hidden';
  checked++;
  if (e.field.status == RecordAccessExplanation.EXPLAINED) {
    agreed++;
  } else {
    gaps.add('Budget ' + e.field.status);
  }
  System.debug('ROW~' + e.userName + '~' + p.Name + '~' + access + '~' + budget + '~' + (gaps.isEmpty() ? 'agrees' : String.join(gaps, ', ')));
}
System.debug('SUM~' + firstName + '~' + agreed + '~' + checked);
