# AutomationLens

> Applies to **AutomationLens v1.0.0.3 (beta)**. Report problems on [GitHub Issues](https://github.com/cloudsmithy26/AutomationLens/issues).

See what runs when a Salesforce record is saved, in what order, and which fields each step writes,
natively in your org.

Logic for one object is spread across record-triggered flows, Apex triggers, validation rules,
workflow rules, Process Builder and managed packages. Tracing why a field changed means opening many
Setup screens. AutomationLens scans one object and puts it all on one page.

![AutomationLens demo](https://github.com/cloudsmithy26/AutomationLens/raw/main/docs/media/automationlens-demo.gif)

## Get started

1. **[Installation](Installation)**: install the package and assign access (5 min)
2. **[Configuration](Configuration)**: one-time credential setup per org (5 min)
3. **[User Guide](User-Guide)**: scans, timeline, field write map, findings and the dossier

## Reference

- **[Troubleshooting](Troubleshooting)**: known errors, their causes and fixes
- **[Architecture](Architecture)**: how a scan works, the data model and the finding rules
- **[FAQ](FAQ)**: common questions
- **[Release Notes](https://github.com/cloudsmithy26/AutomationLens/releases)**: versions and changes

## What you get

| Feature         | What it shows                                                                                                                                                  |
| --------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Timeline        | Every automation for one event (Insert, Update, Delete, Undelete), grouped by order-of-execution phase                                                         |
| Field write map | For one field, every automation that reads or writes it, in the order they run                                                                                 |
| Findings        | Overwrites, validation rules checking values changed later, recursion loops, mixed Apex and Flow entry points, flows without entry criteria, legacy automation |
| Dossier         | One-click Markdown or PDF export to hand to your team                                                                                                          |

AutomationLens is read-only: it never changes the automation it scans.

## At a glance

|              |                                                                                           |
| ------------ | ----------------------------------------------------------------------------------------- |
| Package type | Unlocked (Salesforce 2GP), no namespace                                                   |
| API version  | 64.0                                                                                      |
| UI           | Lightning Web Components                                                                  |
| Auth         | Named Credential, OAuth Client Credentials Flow; no session Ids                           |
| Part of      | The "Lens" suite, after [DeploymentLens](https://github.com/cloudsmithy26/DeploymentLens) |
