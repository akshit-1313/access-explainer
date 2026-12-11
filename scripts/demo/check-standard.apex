// Compares Access Explainer with Salesforce for one user and one group of the standard-object
// records from seed-standard-records.apex, with one field per object. check-standard.sh runs it for
// every active user in the org, Salesforce's own system users included.
Id userId = '{{USER}}';
String grp = '{{GROUP}}';
Boolean verbose = {{VERBOSE}};
Map<Id, String> recs = new Map<Id, String>();
Map<String, String> fieldFor = new Map<String, String>{ 'Account' => 'Phone', 'Contact' => 'Email', 'Opportunity' => 'Amount', 'Case' => 'Description', 'Lead' => 'Email' };
if (grp == 'Core') {
  for (Account a : [SELECT Id, Name FROM Account WHERE Name LIKE 'AE Test - %' ORDER BY Name]) recs.put(a.Id, a.Name.removeStart('AE Test - '));
  for (Contact a : [SELECT Id FROM Contact WHERE LastName = 'AE Test Contact']) recs.put(a.Id, 'Contact on Rahul account');
  for (Opportunity a : [SELECT Id FROM Opportunity WHERE Name LIKE 'AE Test - %']) recs.put(a.Id, 'Opp: Maya deal');
}
if (grp == 'Core2') {
  for (Case a : [SELECT Id FROM Case WHERE Subject LIKE 'AE Test - %']) recs.put(a.Id, 'Case: Maya case');
  for (Lead a : [SELECT Id, IsConverted FROM Lead WHERE Company LIKE 'AE Test - %']) recs.put(a.Id, a.IsConverted ? 'Lead: converted' : 'Lead: Maya lead');
  for (SObject c : Database.query('SELECT Id FROM Campaign WHERE Name LIKE \'AE Test - %\'')) recs.put(c.Id, 'Campaign: Rahul campaign');
}
if (grp == 'Activity') {
  for (Task t : [SELECT Id, Subject FROM Task WHERE Subject LIKE 'AE Test - %' ORDER BY Subject]) recs.put(t.Id, 'Task: ' + t.Subject.removeStart('AE Test - '));
  for (Event t : [SELECT Id, Subject FROM Event WHERE Subject LIKE 'AE Test - %']) recs.put(t.Id, 'Event: ' + t.Subject.removeStart('AE Test - '));
}
RecordAccessFacts facts = RecordAccessExplainerService.facts();
Integer checked = 0, agreed = 0;
for (Id rid : recs.keySet()) {
  String obj = rid.getSObjectType().getDescribe().getName();
  RecordAccessExplanation e;
  try {
    e = RecordAccessExplainerService.explain(userId, rid, fieldFor.get(obj), facts);
  } catch (Exception ex) {
    System.debug('ROW~' + userId + '~' + recs.get(rid) + '~ERROR~~' + ex.getTypeName() + ': ' + ex.getMessage());
    continue;
  }
  String access = '';
  List<String> gaps = new List<String>();
  for (RecordAccessExplanation.LevelVerdict l : e.levels) {
    access += l.hasAccess ? l.name.left(1) : '-';
    checked++;
    if (l.status == RecordAccessExplanation.EXPLAINED) agreed++; else gaps.add(l.name + ' ' + l.status);
    if (verbose) {
      for (RecordAccessReason r : l.reasons) System.debug('WHY~' + l.name + ' YES ' + r.kind + ': ' + r.summary);
      for (RecordAccessReason r : l.blockers) System.debug('WHY~' + l.name + ' NO ' + r.kind + ': ' + r.summary);
    }
  }
  String fld = '';
  if (e.field != null) {
    fld = e.field.canRead ? (e.field.canEdit ? 'edit' : 'read') : 'hidden';
    checked++;
    if (e.field.status == RecordAccessExplanation.EXPLAINED) agreed++; else gaps.add('field ' + e.field.status);
    if (verbose && e.field.blocker != null) System.debug('WHY~field: ' + e.field.blocker);
  }
  System.debug('ROW~' + e.userName + '~' + recs.get(rid) + '~' + access + '~' + fld + '~' + (gaps.isEmpty() ? 'agrees' : String.join(gaps, ', ')) + '~' + e.salesforceMaxAccess);
}
System.debug('SUM~' + agreed + '~' + checked + '~' + Limits.getQueries());
