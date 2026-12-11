// Demo setup, optional step 3: standard-object records (Account, Contact, Opportunity, Case, Lead,
// Tasks and an Event) owned by the demo users, for scripts/demo/check-standard.sh. Every record is
// named "AE Test - ..." (or "AE Test ..." for people) and is deleted and recreated on each run. Run
// after seed-users.apex. The org-wide defaults stay as the org has them.
String suffix = '@' + UserInfo.getOrganizationId().toLowerCase() + '.access-explainer.demo';
Map<String, Id> u = new Map<String, Id>();
for (User x : [SELECT Id, FirstName FROM User WHERE Username LIKE :('%' + suffix)]) {
  u.put(x.FirstName, x.Id);
}
delete [SELECT Id FROM Task WHERE Subject LIKE 'AE Test - %'];
delete [SELECT Id FROM Event WHERE Subject LIKE 'AE Test - %'];
delete [SELECT Id FROM Case WHERE Subject LIKE 'AE Test - %'];
delete [SELECT Id FROM Opportunity WHERE Name LIKE 'AE Test - %'];
delete [SELECT Id FROM Lead WHERE Company LIKE 'AE Test - %'];
delete [SELECT Id FROM Contact WHERE LastName LIKE 'AE Test%'];
delete [SELECT Id FROM Account WHERE Name LIKE 'AE Test - %'];

// Rahul and Priya are Standard Platform users: they can use Accounts and Contacts, but have no
// permission on Opportunities, Cases or Leads, so Maya (Standard User) owns those.
Account rahulAccount = new Account(Name = 'AE Test - Rahul account', OwnerId = u.get('Rahul'), Phone = '000');
Account mayaAccount = new Account(Name = 'AE Test - Maya account', OwnerId = u.get('Maya'));
insert new List<Account>{ rahulAccount, mayaAccount };
Contact contact = new Contact(LastName = 'AE Test Contact', AccountId = rahulAccount.Id, OwnerId = u.get('Rahul'));
// A private contact: no account, so only its owner, those above her and admins can read it.
Contact privateContact = new Contact(LastName = 'AE Test Private', OwnerId = u.get('Maya'));
insert new List<Contact>{ contact, privateContact };
Opportunity deal = new Opportunity(
  Name = 'AE Test - Maya deal',
  AccountId = rahulAccount.Id,
  OwnerId = u.get('Maya'),
  StageName = 'Prospecting',
  CloseDate = Date.today().addDays(30),
  Amount = 1000
);
insert deal;
insert new Case(Subject = 'AE Test - Maya case', AccountId = rahulAccount.Id, OwnerId = u.get('Maya'));
insert new Lead(LastName = 'AE Test Lead', Company = 'AE Test - Lead co', OwnerId = u.get('Maya'));

insert new List<Task>{
  new Task(Subject = 'AE Test - Maya task on Rahul account', WhatId = rahulAccount.Id, OwnerId = u.get('Maya')),
  new Task(Subject = 'AE Test - Rahul task on contact', WhoId = contact.Id, WhatId = rahulAccount.Id, OwnerId = u.get('Rahul')),
  new Task(Subject = 'AE Test - Rahul task on Maya deal', WhatId = deal.Id, OwnerId = u.get('Rahul')),
  new Task(Subject = 'AE Test - Arjun task on Maya account', WhatId = mayaAccount.Id, OwnerId = u.get('Arjun')),
  // Salesforce opens these two through their related records only when every one of them is
  // readable (ADR 013): the first has a deal the reps have no permission on, the second a private contact.
  new Task(Subject = 'AE Test - Maya task on contact and deal', WhoId = contact.Id, WhatId = deal.Id, OwnerId = u.get('Maya')),
  new Task(Subject = 'AE Test - Maya task on private contact', WhoId = privateContact.Id, WhatId = rahulAccount.Id, OwnerId = u.get('Maya'))
};
insert new Event(
  Subject = 'AE Test - Priya event with contact',
  WhoId = contact.Id,
  OwnerId = u.get('Priya'),
  StartDateTime = System.now().addDays(1),
  EndDateTime = System.now().addDays(1).addHours(1)
);

// A converted Lead: reading and editing it need View and Edit Converted Leads (ADR 016).
Lead converted = new Lead(LastName = 'AE Test Converted', Company = 'AE Test - Converted co', OwnerId = u.get('Maya'));
insert converted;
Database.LeadConvert conversion = new Database.LeadConvert();
conversion.setLeadId(converted.Id);
conversion.setConvertedStatus([SELECT ApiName FROM LeadStatus WHERE IsConverted = TRUE LIMIT 1].ApiName);
conversion.setDoNotCreateOpportunity(true);
Database.convertLead(conversion);

// A Campaign owned by Rahul, when the person running this may create one: many orgs let only
// Marketing Users (a checkbox on the user record) do that (ADR 016).
try {
  delete Database.query('SELECT Id FROM Campaign WHERE Name LIKE \'AE Test - %\'');
  SObject campaign = Schema.getGlobalDescribe().get('Campaign').newSObject();
  campaign.put('Name', 'AE Test - campaign');
  campaign.put('IsActive', true);
  campaign.put('OwnerId', u.get('Rahul'));
  Database.insert(campaign);
} catch (Exception e) {
  System.debug('No Campaign seeded: ' + e.getMessage());
}
