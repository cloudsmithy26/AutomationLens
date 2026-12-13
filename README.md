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

[Watch the demo video](docs/media/automationlens-demo.webm) (1:22): scan, timeline, field write map,
findings and dossier download.

| Timeline | Field write map | Findings |
|---|---|---|
| ![Timeline](docs/media/timeline.png) | ![Field write map](docs/media/field-write-map.png) | ![Findings](docs/media/findings.png) |

Sample dossier: [Markdown](docs/samples/AutomationLens_Opportunity_dossier.md) ·
[PDF](docs/samples/AutomationLens_Opportunity_dossier.pdf)

## Install

```bash
sf project deploy start --source-dir force-app --target-org <your-org> --test-level RunLocalTests
sf org assign permset --name AutomationLens_Admin --target-org <your-org>
```

Then follow **[docs/SETUP.md](docs/SETUP.md)** (about 5 minutes). The Named Credential and External
Credential come with the package. You create one External Client App, paste its key and secret
on the **AutomationLens Setup** tab, and click **Connect**.

| Permission set | For |
|---|---|
| AutomationLens_Admin | Admins: everything, plus deleting scans and the Setup tab |
| AutomationLens_User | Everyone else: run scans, view results, acknowledge findings |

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
