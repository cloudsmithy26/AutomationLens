# Installation

> Applies to **AutomationLens v1.0.0.3 (beta)**. Report problems on [GitHub Issues](https://github.com/cloudsmithy26/AutomationLens/issues).

## Requirements

- Salesforce org on API 64.0 or later, Lightning Experience
- System Administrator access for the install and the one-time [Configuration](Configuration)

## Install the package

Log in to the target org, then open the install URL:

| Org type                       | Install URL                                                                      |
| ------------------------------ | -------------------------------------------------------------------------------- |
| Sandbox                        | https://test.salesforce.com/packaging/installPackage.apexp?p0=04tbm000001BDNxAAO |
| Production / Developer Edition | Available with the released (non-beta) version                                   |

> **v1.0 is a beta.** Salesforce allows beta package versions only in sandboxes and scratch orgs.
> A production install link will be added here when the version is released. Get the current
> `04t…` version Id from the [Releases page](https://github.com/cloudsmithy26/AutomationLens/releases).

> **Upgrading from an earlier beta?** Beta versions can't be upgraded. Uninstall the old version first
> (this deletes its scans), then install v1.0.0.3. See the [Changelog](https://github.com/cloudsmithy26/AutomationLens/blob/main/CHANGELOG.md).

Choose **Install for Admins Only** (recommended). Users get access through a permission set.

CLI alternative:

```bash
sf package install --package 04tbm000001BDNxAAO --target-org <your-org> --wait 30
```

### Deploy from source instead

```bash
git clone https://github.com/cloudsmithy26/AutomationLens.git
cd AutomationLens
sf project deploy start --source-dir force-app --target-org <your-org> --test-level RunLocalTests
```

## Assign access

Assign a permission set to every user who should use the app, **admins included**. AutomationLens
queries its objects in user mode, and an install does not grant field access to profiles.
Without a permission set the app fails with "No such column".

| Permission set           | For                                                                    |
| ------------------------ | ---------------------------------------------------------------------- |
| **AutomationLens_Admin** | Admins: everything, plus deleting scans and running setup              |
| **AutomationLens_User**  | Everyone else: run scans, view results, acknowledge or ignore findings |

Setup > Permission Sets > choose one > **Manage Assignments**, or:

```bash
sf org assign permset --name AutomationLens_Admin --target-org <your-org>
```

Each permission set includes Apex class access, tab visibility, object and field access and External
Credential principal access, so one assignment covers everything.

## Optional: sample automations

To try AutomationLens on an org with no automation yet, deploy the sample Opportunity automations.
They are a trigger, flows, validation rules and a workflow rule that clash on purpose:

```bash
sf project deploy start --source-dir seed --target-org <your-org> --test-level RunSpecifiedTests --tests OppTriggerHandlerTest
```

Use a sandbox or scratch org for this, never production.

## Next step

Flows, validation rules, workflow rules and roll-ups are read through the Tooling API, which needs a
one-time connection. Continue to **[Configuration](Configuration)**.
