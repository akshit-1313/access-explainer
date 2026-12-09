// Demo setup, step 1 of 2 (setup objects): demo users, their roles, group and queue membership,
// and permission sets. Safe to run more than once. Needs 1 free Salesforce licence and 3 free
// Salesforce Platform licences, which a new Developer Edition scratch org has.
String suffix = '@' + UserInfo.getOrganizationId().toLowerCase() + '.access-explainer.demo';
Map<String, Id> roles = new Map<String, Id>();
for (UserRole r : [SELECT Id, DeveloperName FROM UserRole WHERE DeveloperName LIKE 'Demo_%']) {
  roles.put(r.DeveloperName, r.Id);
}
Map<String, Id> profiles = new Map<String, Id>();
for (Profile p : [SELECT Id, Name FROM Profile WHERE Name IN ('Standard User', 'Standard Platform User')]) {
  profiles.put(p.Name, p.Id);
}
// First name, role, profile.
List<List<String>> specs = new List<List<String>>{
  new List<String>{ 'Maya', 'Demo_CEO', 'Standard User' },
  new List<String>{ 'Arjun', 'Demo_Manager', 'Standard Platform User' },
  new List<String>{ 'Priya', 'Demo_Rep', 'Standard Platform User' },
  new List<String>{ 'Rahul', 'Demo_Rep', 'Standard Platform User' }
};
Map<String, User> users = new Map<String, User>();
for (User u : [SELECT Id, FirstName, Username FROM User WHERE Username LIKE :('%' + suffix)]) {
  users.put(u.FirstName, u);
}
List<User> toInsert = new List<User>();
for (List<String> spec : specs) {
  if (users.containsKey(spec[0])) {
    continue;
  }
  String username = spec[0].toLowerCase() + suffix;
  User u = new User(
    FirstName = spec[0],
    LastName = 'Demo',
    Alias = spec[0].toLowerCase().left(5) + 'd',
    Email = spec[0].toLowerCase() + '@example.com',
    Username = username,
    UserRoleId = roles.get(spec[1]),
    ProfileId = profiles.get(spec[2]),
    TimeZoneSidKey = 'Asia/Kolkata',
    LocaleSidKey = 'en_IN',
    EmailEncodingKey = 'UTF-8',
    LanguageLocaleKey = 'en_US',
    // Developer Edition orgs have only a few Salesforce CRM Content feature licences, and new users
    // get one by default; the demo users don't need it.
    UserPermissionsSFContentUser = false
  );
  toInsert.add(u);
  users.put(spec[0], u);
}
insert toInsert;

Group team = [SELECT Id FROM Group WHERE DeveloperName = 'Demo_Support_Team' LIMIT 1];
Group queue = [SELECT Id FROM Group WHERE DeveloperName = 'Demo_Review_Queue' AND Type = 'Queue' LIMIT 1];
List<GroupMember> members = new List<GroupMember>();
for (Group g : new List<Group>{ team, queue }) {
  if ([SELECT COUNT() FROM GroupMember WHERE GroupId = :g.Id AND UserOrGroupId = :users.get('Priya').Id] == 0) {
    members.add(new GroupMember(GroupId = g.Id, UserOrGroupId = users.get('Priya').Id));
  }
}
insert members;

Map<String, Id> permissionSets = new Map<String, Id>();
for (PermissionSet ps : [
  SELECT Id, Name
  FROM PermissionSet
  WHERE Name IN ('Demo_Project_Access', 'Demo_Project_Budget_Editor', 'Demo_Project_Auditor', 'Access_Explainer_User')
]) {
  permissionSets.put(ps.Name, ps.Id);
}
Map<Id, Set<Id>> assigned = new Map<Id, Set<Id>>();
for (PermissionSetAssignment a : [
  SELECT AssigneeId, PermissionSetId
  FROM PermissionSetAssignment
  WHERE PermissionSetId IN :permissionSets.values()
]) {
  if (!assigned.containsKey(a.AssigneeId)) {
    assigned.put(a.AssigneeId, new Set<Id>());
  }
  assigned.get(a.AssigneeId).add(a.PermissionSetId);
}
// User (or ADMIN for the person running this script), permission set.
List<List<String>> grants = new List<List<String>>{
  new List<String>{ 'Maya', 'Demo_Project_Access' },
  new List<String>{ 'Arjun', 'Demo_Project_Access' },
  new List<String>{ 'Arjun', 'Demo_Project_Auditor' },
  new List<String>{ 'Priya', 'Demo_Project_Access' },
  new List<String>{ 'Rahul', 'Demo_Project_Access' },
  new List<String>{ 'Rahul', 'Demo_Project_Budget_Editor' },
  new List<String>{ 'ADMIN', 'Access_Explainer_User' },
  new List<String>{ 'ADMIN', 'Demo_Project_Access' },
  new List<String>{ 'ADMIN', 'Demo_Project_Budget_Editor' }
};
List<PermissionSetAssignment> assignments = new List<PermissionSetAssignment>();
for (List<String> grant : grants) {
  Id userId = grant[0] == 'ADMIN' ? UserInfo.getUserId() : users.get(grant[0]).Id;
  Id psId = permissionSets.get(grant[1]);
  if (assigned.containsKey(userId) && assigned.get(userId).contains(psId)) {
    continue;
  }
  assignments.add(new PermissionSetAssignment(AssigneeId = userId, PermissionSetId = psId));
}
insert assignments;
System.debug('DEMO users ready: ' + users.keySet());
