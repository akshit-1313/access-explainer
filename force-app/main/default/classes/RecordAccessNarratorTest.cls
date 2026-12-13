@IsTest
private class RecordAccessNarratorTest {
  private static RecordAccessFakeFacts org;
  private static Id owner;
  private static Id viewer;
  private static Id account;

  private static void setup() {
    org = new RecordAccessFakeFacts();
    Id role = org.addRole('Rep', null);
    owner = org.addUser('Olivia Owner', role);
    viewer = org.addUser('Priya Viewer', role);
    org.grantObject(viewer, 'Account', 'profile Standard User', new List<String>{ 'Read', 'Edit', 'Delete' });
    account = org.addRecord(Schema.Account.SObjectType, owner);
  }

  @IsTest
  static void narratesGrantsAndBlockers() {
    setup();
    org.share(account, viewer, 'Manual', RecordAccessLevels.READ);
    org.salesforceSays(viewer, account, true, false, false);
    RecordAccessExplanation explanation = new RecordAccessExplainer(org).explain(viewer, account, null);
    explanation.recordLabel = 'Acme';

    String text = RecordAccessNarrator.narrate(explanation);

    Assert.isTrue(text.startsWith('Priya Viewer can read Account "Acme", can\'t edit it, and can\'t delete it.'), text);
    Assert.isTrue(text.contains('Can read because:'), 'Reasons are given: ' + text);
    Assert.isTrue(text.contains('A manual share gives Priya Viewer Read access directly.'), text);
    Assert.isTrue(text.contains('Can\'t edit:'), 'Blockers are given: ' + text);
  }

  @IsTest
  static void usesTheIdWhenTheViewerCantSeeTheName() {
    setup();
    org.salesforceSays(viewer, account, false, false, false);
    String text = RecordAccessNarrator.narrate(new RecordAccessExplainer(org).explain(viewer, account, null));

    Assert.isTrue(text.contains('this Account (' + account + ')'), 'Falls back to the Id: ' + text);
  }

  @IsTest
  static void flagsInactiveUsersAndUnexplainedAccess() {
    setup();
    org.users.get(viewer).isActive = false;
    org.salesforceSays(viewer, account, true, false, false); // a grant the engine can't explain
    String text = RecordAccessNarrator.narrate(new RecordAccessExplainer(org).explain(viewer, account, null));

    Assert.isTrue(text.contains('is an inactive user'), text);
    Assert.isTrue(text.contains('Salesforce allows it, but no reason was found.'), text);
    Assert.isTrue(text.contains('can\'t read is involved'), 'The gap is admitted: ' + text);
  }

  @IsTest
  static void narratesContradictionsAndFields() {
    setup();
    org.sharingModels.put('Account', 'ReadWrite');
    org.salesforceSays(viewer, account, false, false, false); // a denial the engine can't explain
    RecordAccessFactTypes.FieldPermissionFact rating = new RecordAccessFactTypes.FieldPermissionFact();
    rating.fieldApiName = 'Rating';
    rating.fieldLabel = 'Rating';
    rating.canRead = true;
    rating.canEdit = true;
    rating.readSources.add('permission set Sales');
    rating.editSources.add('permission set Sales');
    org.fieldPermissions.put(viewer + ':Account.Rating', rating);

    String text = RecordAccessNarrator.narrate(new RecordAccessExplainer(org).explain(viewer, account, 'Rating'));

    Assert.isTrue(text.contains('Salesforce denies it, although these reasons found should allow it:'), text);
    Assert.isTrue(text.contains('org-wide default for Account is Public Read/Write'), 'The reasons are shown: ' + text);
    Assert.isTrue(text.contains('Read access comes from permission set Sales.'), text);
    Assert.isTrue(text.contains('Edit access comes from permission set Sales.'), text);
  }

  @IsTest
  static void narratesFieldsOutsideFieldLevelSecurityAndHiddenFields() {
    setup();
    RecordAccessFactTypes.FieldPermissionFact name = new RecordAccessFactTypes.FieldPermissionFact();
    name.fieldApiName = 'Name';
    name.fieldLabel = 'Account Name';
    name.isPermissionable = false;
    org.fieldPermissions.put(viewer + ':Account.Name', name);

    String always = RecordAccessNarrator.narrate(new RecordAccessExplainer(org).explain(viewer, account, 'Name'));
    String hidden = RecordAccessNarrator.narrate(new RecordAccessExplainer(org).explain(viewer, account, 'Rating'));

    Assert.isTrue(always.contains('can always see the Account Name field'), always);
    Assert.isTrue(hidden.contains('No profile or permission set assigned to them grants it.'), hidden);
  }
}
