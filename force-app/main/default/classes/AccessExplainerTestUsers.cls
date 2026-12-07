/**
 * Test users for the service, controller and action tests.
 */
@IsTest
public class AccessExplainerTestUsers {
  /** A Standard User, with the Access Explainer User permission set if asked. */
  public static User create(String alias, Boolean withPermission) {
    return create(alias, withPermission, 'Standard User');
  }

  public static User create(String alias, Boolean withPermission, String profileName) {
    String username = alias + String.valueOf(Crypto.getRandomInteger()).replace('-', 'n') + '@access-explainer.test';
    Profile profile = [SELECT Id FROM Profile WHERE Name = :profileName LIMIT 1];
    User u = new User(
      Alias = alias.left(8),
      Email = username,
      Username = username,
      FirstName = 'Test',
      LastName = alias,
      ProfileId = profile.Id,
      TimeZoneSidKey = 'GMT',
      LocaleSidKey = 'en_US',
      EmailEncodingKey = 'UTF-8',
      LanguageLocaleKey = 'en_US'
    );
    System.runAs(new User(Id = UserInfo.getUserId())) {
      insert u;
      if (withPermission) {
        PermissionSet permissionSet = [SELECT Id FROM PermissionSet WHERE Name = 'Access_Explainer_User' LIMIT 1];
        insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = permissionSet.Id);
      }
    }
    return u;
  }

  /** An Account owned by the running admin, inserted without sharing concerns. */
  public static Account account(String name) {
    Account a = new Account(Name = name);
    System.runAs(new User(Id = UserInfo.getUserId())) {
      insert a;
    }
    return a;
  }
}
