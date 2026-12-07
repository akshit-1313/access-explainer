// Demo setup, step 2 of 2 (records): five Demo Projects, each showing a different way access
// is granted or refused. Re-running replaces them.
String suffix = '@' + UserInfo.getOrganizationId().toLowerCase() + '.access-explainer.demo';
Map<String, Id> users = new Map<String, Id>();
for (User u : [SELECT Id, FirstName FROM User WHERE Username LIKE :('%' + suffix)]) {
  users.put(u.FirstName, u.Id);
}
Group queue = [SELECT Id FROM Group WHERE DeveloperName = 'Demo_Review_Queue' AND Type = 'Queue' LIMIT 1];
delete [SELECT Id FROM Demo_Project__c];

List<Demo_Project__c> projects = new List<Demo_Project__c>{
  // Private, owned by a rep: the owner-based rule shares it Read with the Support Team (Priya).
  new Demo_Project__c(Name = 'Rahul - private roadmap', OwnerId = users.get('Rahul'), Status__c = 'Open', Budget__c = 50000),
  // Public: the criteria-based rule shares it Edit with the Support Team.
  new Demo_Project__c(Name = 'Rahul - public launch', OwnerId = users.get('Rahul'), Status__c = 'Public', Budget__c = 120000),
  // Owned by a queue: its members (Priya) get full access.
  new Demo_Project__c(Name = 'Review backlog', OwnerId = queue.Id, Status__c = 'Open', Budget__c = 8000),
  // Owned by the manager, manually shared Read with Rahul.
  new Demo_Project__c(Name = 'Arjun - shared plan', OwnerId = users.get('Arjun'), Status__c = 'Open', Budget__c = 30000),
  // Owned by the CEO: nobody below sees it, except through View All (Arjun's Auditor permission set).
  new Demo_Project__c(Name = 'Maya - strategy', OwnerId = users.get('Maya'), Status__c = 'Open', Budget__c = 900000)
};
insert projects;
insert new Demo_Project__Share(
  ParentId = projects[3].Id,
  UserOrGroupId = users.get('Rahul'),
  AccessLevel = 'Read',
  RowCause = Schema.Demo_Project__Share.RowCause.Manual
);
System.debug('DEMO projects ready: ' + projects.size());
