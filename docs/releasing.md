# Releasing

How a version of Access Explainer becomes an installable unlocked package. Every command here is
run by the maintainer, against the maintainer's Dev Hub. The package has no namespace (see
[ADR 006](adr/006-unlocked-package-without-namespace.md)).

## Before the first release (once)

The Dev Hub already has **Unlocked Packages and Second-Generation Managed Packages** turned on
(apex-resilience uses it). Create the package; this adds a `packageAliases` entry to
`sfdx-project.json`, which is committed.

```sh
sf package create --name access-explainer --package-type Unlocked \
  --path force-app --no-namespace --target-dev-hub devhub
```

Only `force-app` is packaged. `demo/` is a second package directory without a `package` key, so it
is never part of a version.

## Each release

1. **Check `main` is green**, and that `sfdx-project.json` has the version you want
   (`versionNumber` such as `0.1.0.NEXT`, `versionName` such as `v0.1`).

2. **Create a beta version.** `--code-coverage` runs the Apex tests in a build org and records
   coverage, which promotion requires (at least 75%; the project gates at 90%).

   ```sh
   sf package version create --package access-explainer --installation-key-bypass \
     --code-coverage --wait 30 --target-dev-hub devhub
   ```

3. **Install it in a fresh scratch org and try it.**

   ```sh
   sf org create scratch --definition-file config/project-scratch-def.json --alias pkg-check \
     --duration-days 1 --target-dev-hub devhub
   sf package install --package access-explainer@0.1.0-1 --target-org pkg-check \
     --security-type AdminsOnly --wait 15
   sf org assign permset --name Access_Explainer_User --target-org pkg-check
   ```

   Open the **Access Explainer** tab and explain the admin's access to any record.

4. **Promote.** This can't be undone: a promoted version can be installed in production, and its
   version number can't be reused.

   ```sh
   sf package version promote --package access-explainer@0.1.0-1 --target-dev-hub devhub
   ```

5. **Record it:** move the `Unreleased` entries in `CHANGELOG.md` under a version heading, add the
   install link to the README, commit the `sfdx-project.json` aliases, and create a GitHub release
   tagged `v0.1.0` with the changelog section and the install URL:
   `https://login.salesforce.com/packaging/installPackage.apexp?p0=04t...`

6. **Bump the version** in `sfdx-project.json` for the next release.
