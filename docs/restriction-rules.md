# Restriction rules

Salesforce's own access check, `UserRecordAccess`, ignores restriction rules: it reports that a user
can read a record a restriction rule hides from them (measured, [ADR 018](adr/018-restriction-rules-override-userrecordaccess.md)).
Access Explainer can apply the rules itself, but Salesforce exposes them only through the Tooling
API, so it needs a Named Credential that lets Apex call the org's own API.

Without it, nothing breaks: explanations carry a note that restriction rules weren't checked.

## What it does with them

For the user and record being explained, it reads every active restriction rule on the record's
object (`EnforcementType` Restrict; scoping rules don't change access), and keeps the ones whose user
criteria match the user. Then:

- **No rule applies:** nothing changes.
- **One rule applies and the record matches its filter:** nothing changes, and a note says the rule
  applies.
- **One rule applies and the record doesn't match:** every level Salesforce allowed becomes "can't",
  with the rule and its filter as the reason, and a note that `UserRecordAccess` reported access.
- **Two or more rules apply:** the same, because Salesforce then hides every record of the object
  from the user.
- **The user has View All on the object, Modify All on it, View All Data or Modify All Data:** the
  rules don't apply to them.

User criteria and record filters run as SOQL in your org, with `$User` fields filled in from the
user. A rule whose filter can't be run is reported in a note and doesn't change the verdict.

## Setting up the Named Credential

> [!NOTE]
> The engine's handling of restriction rules is tested against real rules in a scratch org, and the
> Tooling API call is tested with a mock. The Named Credential setup below hasn't yet been run end to
> end in an org.

The engine calls `callout:Access_Explainer_Tooling/services/data/v67.0/tooling/query`. Any Named
Credential with that name that reaches your org's API as a user who can view setup works. One way,
with OAuth:

1. **External Client App.** In Setup, create an External Client App with OAuth turned on, the
   callback URL `https://<your My Domain>.my.salesforce.com/services/authcallback/Access_Explainer_Tooling`,
   and the scopes _Manage user data via APIs (api)_ and _Perform requests at any time
   (refresh_token, offline_access)_. Note its consumer key and secret.
2. **Auth. Provider.** Create one of type _Salesforce_, named `Access_Explainer_Tooling`, with that
   consumer key and secret.
3. **External Credential.** Create one with the _OAuth 2.0_ protocol, _Browser Flow_, and the Auth.
   Provider above. Add a _Named Principal_ and authenticate it as an administrator (the Tooling API
   query needs _View Setup and Configuration_).
4. **Named Credential.** Create one named `Access_Explainer_Tooling`, with your My Domain URL
   (`https://<your My Domain>.my.salesforce.com`), the External Credential above, and _Generate
   Authorization Header_ checked.
5. **Access.** In a permission set given to everyone who runs Access Explainer (and to the agent's
   user, if you use the Agentforce action), add the External Credential principal under _External
   Credential Principal Access_.

To check it: explain a user who has a restriction rule. The note _"Restriction rules weren't
checked"_ should be gone.

## Without a Named Credential

Scripts can read the rules another way and hand them in:

```apex
RecordAccessRestrictionRules.Definition rule = new RecordAccessRestrictionRules.Definition();
rule.label = 'Own projects only';
rule.targetEntity = 'Demo_Project__c';
rule.userCriteria = '$User.Id = \'005...\'';
rule.recordFilter = 'OwnerId = $User.Id';
RecordAccessRestrictionRules.definitionsOverride = new List<RecordAccessRestrictionRules.Definition>{ rule };
```

The rules themselves come from `sf data query --use-tooling-api --query "SELECT MasterLabel,
TargetEntity, UserCriteria, RecordFilter, IsActive, EnforcementType FROM RestrictionRule"`.
