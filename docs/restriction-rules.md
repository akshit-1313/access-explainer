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

Tested end to end on 2026-12-14 in a scratch org with territories, Experience Cloud and restriction
rules: with the steps below, the engine read the rules through the Named Credential and its Read
verdict matched what each demo user could actually query for 44 of 44 user and record pairs.

The engine calls `callout:Access_Explainer_Tooling/services/data/v67.0/tooling/query`. Any Named
Credential with that name that reaches your org's API as a user who can view setup works. This is the
way that was tested, with OAuth. Pick the Auth. Provider's URL suffix first, because the External
Client App needs the callback URL it makes; these steps use `Access_Explainer_Tooling_Auth`.

1. **External Client App.** In **Setup → External Client App Manager → New External Client App**:
   any name, your contact email, _Distribution State_ Local. Under _API (Enable OAuth Settings)_, tick
   _Enable OAuth_, set the callback URL to
   `https://<your My Domain>.my.salesforce.com/services/authcallback/Access_Explainer_Tooling_Auth`,
   and add the scopes _Manage user data via APIs (api)_ and _Perform requests at any time
   (refresh_token, offline_access)_. Leave the security settings at their defaults. Then, under
   _Settings → OAuth Settings → Consumer Key and Secret_ (Salesforce emails you a code), copy the key
   and secret.
2. **Auth. Provider.** In **Setup → Auth. Providers → New**, choose type _Salesforce_, name it
   `Access Explainer Tooling Auth` with the URL suffix `Access_Explainer_Tooling_Auth`, paste the
   consumer key and secret, and set the default scopes to `api refresh_token`.
3. **External Credential.** In **Setup → Named Credentials → External Credentials → New**: label
   `Access Explainer Tooling`, protocol _OAuth 2.0_, flow _Browser Flow_, identity provider the Auth.
   Provider above. Add a principal of type _Named Principal_ (for example `Admin`).
4. **Named Credential.** In **Setup → Named Credentials → New**: name `Access_Explainer_Tooling`, URL
   `https://<your My Domain>.my.salesforce.com`, the External Credential above, _Generate
   Authorization Header_ ticked, callouts enabled.
5. **Access.** In a permission set given to everyone who runs Access Explainer (and to the agent's
   user, if you use the Agentforce action), add the principal under _External Credential Principal
   Access_ (`Access_Explainer_Tooling - Admin`), and assign it.
6. **Authenticate.** On the External Credential, open the principal's menu, choose _Authenticate_, log
   in as an administrator (the Tooling API query needs _View Setup and Configuration_) and click
   _Allow_. Every callout then runs as that administrator. In a scratch org, which starts without a
   password, set one first with `sf org generate password`.

To check it: explain a user who has a restriction rule. The note _"Restriction rules weren't
checked"_ should be gone, and a record the rule hides shows as "can't".

Two things that didn't work while testing, so you don't repeat them:

- An External Client App deployed as metadata gets a consumer key but rejects every secret at the
  token step (`invalid_client`), even its own; one created on the setup screen works. New orgs can't
  create classic Connected Apps at all.
- An Auth. Provider's consumer secret can't be changed by deploying its metadata again ("Consumer
  Secret update is not allowed"); edit it on the setup screen instead.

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
