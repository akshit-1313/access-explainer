// Compares Access Explainer with Salesforce (UserRecordAccess, UserFieldAccess) for one demo
// user and every demo record. scripts/demo/check-agreement.sh runs it for each demo user.
String firstName = '{{FIRST_NAME}}';
// One kind of record per run (Project, Milestone, Expense or Task), a page of records at a time,
// keeps each run under the SOQL limit in orgs with more than the demo's records.
String kind = '{{KIND}}';
Integer page = {{PAGE}};
Integer pageSize = 5;
String suffix = '@' + UserInfo.getOrganizationId().toLowerCase() + '.access-explainer.demo';
Id userId = firstName == 'ADMIN'
  ? UserInfo.getUserId()
  : [SELECT Id FROM User WHERE FirstName = :firstName AND Username LIKE :('%' + suffix) LIMIT 1].Id;
RecordAccessExplainer explainer = new RecordAccessExplainer(new RecordAccessSoqlFacts());
Integer checked = 0;
Integer agreed = 0;
// Every demo record: projects (with the Budget field), their master-detail children, and Tasks.
Map<Id, String> records = new Map<Id, String>();
if (kind == 'Project') {
  for (Demo_Project__c p : [SELECT Id, Name FROM Demo_Project__c ORDER BY Name]) {
    records.put(p.Id, p.Name);
  }
}
if (kind == 'Milestone') {
  for (Demo_Milestone__c m : [SELECT Id, Project__r.Name FROM Demo_Milestone__c ORDER BY Project__r.Name]) {
    records.put(m.Id, 'Milestone: ' + m.Project__r.Name);
  }
}
if (kind == 'Expense') {
  for (Demo_Expense__c x : [SELECT Id, Project__r.Name FROM Demo_Expense__c ORDER BY Project__r.Name]) {
    records.put(x.Id, 'Expense: ' + x.Project__r.Name);
  }
}
if (kind == 'Task') {
  for (Task t : [SELECT Id, Subject FROM Task WHERE Subject LIKE 'Demo - %' ORDER BY Subject]) {
    records.put(t.Id, 'Task: ' + t.Subject.removeStart('Demo - '));
  }
}
List<Id> ordered = new List<Id>(records.keySet());
Integer first = page * pageSize;
Integer last = Math.min(first + pageSize, ordered.size());
for (Integer i = first; i < last; i++) {
  Id recordId = ordered[i];
  Boolean isProject = recordId.getSObjectType() == Schema.Demo_Project__c.SObjectType;
  RecordAccessExplanation e = explainer.explain(userId, recordId, isProject ? 'Budget__c' : null);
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
  String budget = '';
  if (isProject) {
    budget = e.field.canRead ? (e.field.canEdit ? 'edit' : 'read') : 'hidden';
    checked++;
    if (e.field.status == RecordAccessExplanation.EXPLAINED) {
      agreed++;
    } else {
      gaps.add('Budget ' + e.field.status);
    }
  }
  System.debug('ROW~' + e.userName + '~' + records.get(recordId) + '~' + access + '~' + budget + '~' + (gaps.isEmpty() ? 'agrees' : String.join(gaps, ', ')));
}
System.debug('SUM~' + firstName + '~' + agreed + '~' + checked + '~' + (last < ordered.size()));
