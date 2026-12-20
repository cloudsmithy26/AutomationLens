# AutomationLens

**See what runs when a Salesforce record is saved, in what order, and which fields each step writes.**

Logic for one object is spread across flows, Apex triggers, validation rules, workflow rules and
Process Builder. AutomationLens scans one object and shows it all on one page, natively in your org.

- **Timeline**: every automation per event (Insert, Update, Delete, Undelete), in order-of-execution phases.
- **Field write map**: for each field, every automation that writes it, in the order they run.
- **Findings**: overwrites, validation rules checking fields changed later, recursion loops, mixed
  Apex and Flow entry points, flows without entry criteria, and legacy automation to migrate.
- **Dossier**: one-click Markdown or PDF export to hand to your team.

Read-only: AutomationLens never changes your automation.

## See it in action

![AutomationLens demo: scan, timeline, field write map, findings and dossier download](docs/media/automationlens-demo.gif)

Shown at 2x speed. [Watch the full video](docs/media/automationlens-demo.mp4) (1:22).

| Timeline                             | Field write map                                    | Findings                             |
| ------------------------------------ | -------------------------------------------------- | ------------------------------------ |
| ![Timeline](docs/media/timeline.png) | ![Field write map](docs/media/field-write-map.png) | ![Findings](docs/media/findings.png) |

Sample dossier: [Markdown](docs/samples/AutomationLens_Opportunity_dossier.md) ·
[PDF](docs/samples/AutomationLens_Opportunity_dossier.pdf)

## Install

**v1.0.0.2 beta** (package version `04tbm0000017oU9AAI`): sandboxes and scratch orgs only.
Salesforce does not allow beta versions in production; a production link follows with the released version.
What changed: [CHANGELOG.md](CHANGELOG.md). Coming from v1.0.0.1? Uninstall it first: beta versions can't be upgraded.

- Sandbox: [install AutomationLens v1.0.0.2 beta](https://test.salesforce.com/packaging/installPackage.apexp?p0=04tbm0000017oU9AAI)
  (choose **Install for Admins Only**)
- CLI: `sf package install --package 04tbm0000017oU9AAI --target-org <your-sandbox> --wait 30`

Then assign a permission set:

```bash
sf org assign permset --name AutomationLens_Admin --target-org <your-org>
```

To deploy from source instead: `sf project deploy start --source-dir force-app --target-org <your-org> --test-level RunLocalTests`.

Then follow **[docs/SETUP.md](docs/SETUP.md)** (about 5 minutes). The Named Credential and External
Credential come with the package. You create one External Client App, paste its key and secret
on the **AutomationLens Setup** tab, and click **Connect**.

| Permission set       | For                                                          |
| -------------------- | ------------------------------------------------------------ |
| AutomationLens_Admin | Admins: everything, plus deleting scans and the Setup tab    |
| AutomationLens_User  | Everyone else: run scans, view results, acknowledge findings |

## Try it with sample automations

The `seed` folder has a trigger, three flows, two validation rules and a workflow rule on
Opportunity that clash on purpose:

```bash
sf project deploy start --source-dir seed --target-org <your-org> --test-level RunSpecifiedTests --tests OppTriggerHandlerTest
```

Open **AutomationLens**, click **New scan**, pick Opportunity.

## More

- [docs/SETUP.md](docs/SETUP.md): setup and troubleshooting
- [docs/DESIGN.md](docs/DESIGN.md): scope, data model, finding rules and architecture

## Support the project

AutomationLens is free and open source. If it saves you time, you can
[buy me a coffee](https://buymeacoffee.com/cloudsmith).

[![Buy me a coffee](https://img.shields.io/badge/Buy%20me%20a%20coffee-cloudsmith-FFDD00?logo=buymeacoffee&logoColor=black)](https://buymeacoffee.com/cloudsmith)
