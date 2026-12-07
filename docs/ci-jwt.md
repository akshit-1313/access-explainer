# CI authentication with JWT and an External Client App

The `scratch-org-tests` job logs in to the Dev Hub with the JWT bearer flow: CI proves its
identity with a private key and gets a short-lived session, so no refresh token is stored in
GitHub. Until the three secrets below exist, the job is skipped (the `static-analysis` job reports
why) instead of failing.

This repository uses the same Dev Hub as
[apex-resilience](https://github.com/akshit-1313/apex-resilience), so its External Client App and
key pair can be reused. For a new Dev Hub, follow apex-resilience's
[docs/ci-jwt.md](https://github.com/akshit-1313/apex-resilience/blob/main/docs/ci-jwt.md) to create
the key, the certificate and the app.

## Add the GitHub secrets

In **Settings > Secrets and variables > Actions**, or with the GitHub CLI from the folder that holds
the key (the value is read from the file, so it never appears on screen):

| Secret               | Value                                          |
| -------------------- | ---------------------------------------------- |
| `SF_JWT_KEY`         | The full contents of `server.key`              |
| `SF_CLIENT_ID`       | The External Client App's Consumer Key         |
| `SF_DEVHUB_USERNAME` | The username of the Dev Hub user CI logs in as |

```sh
gh secret set SF_JWT_KEY --repo akshit-1313/access-explainer < server.key
gh secret set SF_CLIENT_ID --repo akshit-1313/access-explainer        # paste the Consumer Key
gh secret set SF_DEVHUB_USERNAME --repo akshit-1313/access-explainer  # paste the username
```

Then run the workflow once from the **Actions** tab (**CI > Run workflow**) and check that
`scratch-org-tests` logs in and passes.

## Scratch-org signup with an External Client App

Scratch-org signup copies the Dev Hub session's app into the new org and can't copy an External
Client App (error C-1016, [forcedotcom/cli#3515](https://github.com/forcedotcom/cli/issues/3515)).
The workflow sets `SF_SCRATCH_SIGNUP_CONNECTED_APP=PlatformCLI` so signup uses Salesforce's built-in
CLI app instead.

## Scratch-org allowance

A free Dev Hub allows 5 active scratch orgs and 10 new ones per rolling 24 hours, shared between
CI, apex-resilience and local work. Each CI run creates one org for a day and deletes it at the end.
