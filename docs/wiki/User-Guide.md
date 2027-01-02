# User guide

> Applies to **AutomationLens v1.0.0.3 (beta)**. Report problems on [GitHub Issues](https://github.com/cloudsmithy26/AutomationLens/issues).

Open App Launcher > **AutomationLens**. Everything happens on the one workbench tab: a list of scans,
and for each scan the **Timeline**, **Field write map** and **Findings** tabs.

## Run a scan

1. Click **New scan**.
2. **Object**: type to find it (Opportunity, Case, Invoice__c…).
3. **Events**: choose Insert, Update, Delete and/or Undelete.
4. Click **Start scan**.

The scan runs in the background in stages: collecting, parsing, analyzing. The workbench shows the
stage and the item count as it goes. A typical object finishes in under 2 minutes. You can leave the
page; the scan keeps running.

The **Scans** list shows each object's scans with status, automation count and open findings.
**Latest scan per object only** hides older ones; **Delete selected** removes scans (Admins only).
Open a scan to see its results. **Rescan** runs the same object and events again.

Collector warnings (for example, a type that could not be read without the
[Configuration](Configuration) connection) appear under **Collector warnings** on the scan.

## Timeline

![Timeline](https://github.com/cloudsmithy26/AutomationLens/raw/main/docs/media/timeline.png)

Everything that runs for one **Event**, grouped by order-of-execution phase: before-save flows, before
triggers, validation rules, duplicate rules, after triggers, assignment rules, workflow rules, Process
Builder, after-save flows, roll-up summaries and async paths. The Timeline opens on **Insert**.

- Filter by **Type**. Turn on **Show empty phases** to see the full order of execution, including
  phases with nothing in them.
- Expand an automation to see its **Entry condition**, the fields it **Reads** and **Writes** (with the
  value and where in the automation), **Records on other objects** it creates or updates, handler
  classes, **Referenced classes** (the classes those handlers use, with who uses them) and notes.
  Class and trigger names are shown in bold.
- **Open in Setup** goes to Flow Builder, the rule or the Apex class.
- Badges mark confidence: **Likely** for Apex (pattern-based), **Not parsed** where contents can't be
  read, and managed-package items.
- When the object was scanned before, automations are marked Added or Changed, and a **Removed since
  the previous scan** list shows what is gone.

## Field write map

![Field write map](https://github.com/cloudsmithy26/AutomationLens/raw/main/docs/media/field-write-map.png)

Type a **Field** (StageName, Probability, Amount…) to see every automation that reads or writes it,
in execution order, with phase, events, access, value, where and confidence. Turn on **Writes only**
to hide reads. Click an automation to jump to it on the Timeline, which switches to an event the
automation runs on.

This answers "why did this field change?" without opening Setup.

## Findings

![Findings](https://github.com/cloudsmithy26/AutomationLens/raw/main/docs/media/findings.png)

Findings are sorted most severe first. Each has a message, **Details and fix**, and links to the one or
two automations involved. Automation names are in quotes in the message and bold in the details, and
the suggested fix is shown in its own green **Fix** box.

| Code              | Severity | Fires when                                                                                                  |
| ----------------- | -------- | ----------------------------------------------------------------------------------------------------------- |
| FIELD_OVERWRITE   | Critical | Two automations write the same field on the same event, and their entry conditions don't exclude each other |
| VR_AFTER_WRITE    | Warning  | A validation rule reads a field that a later phase changes, so it checks a value the record won't end with  |
| CASCADE_LOOP      | Warning  | This object updates another object whose automation updates this object back (recursion risk)               |
| MIXED_ENTRY       | Warning  | Apex triggers and record-triggered flows both run on the same event                                         |
| NO_ENTRY_CRITERIA | Info     | An update flow has no entry condition, so it runs on every edit                                             |
| LEGACY_AUTOMATION | Info     | Active Process Builder or workflow rules that should move to Flow                                           |

Review them with **Acknowledge**, **Ignore** or **Reopen**, and filter with **Show** (Open,
Acknowledged, Ignored, All). Your decisions carry over to the next scan of the same object, so a
rescan doesn't bring back findings you already reviewed. **Re-run analysis** applies rule changes
without scanning again.

CASCADE_LOOP needs a scan of the other object too. For example, scan Account as well as Opportunity.

## Dossier

On a scan, click **Dossier (Markdown)** or **Dossier (PDF)** to download a handover document with the
findings, the execution order for each event and the field write map.
See a [sample Markdown dossier](https://github.com/cloudsmithy26/AutomationLens/blob/main/docs/samples/AutomationLens_Opportunity_dossier.md).

## Good to know

- Results are a snapshot from the time of the scan. Rescan after changing automation.
- Apex field writes come from pattern matching, so they are marked **Likely**. `record.put('Field', value)`
  and `put()` with a String constant or field token are resolved; field names computed at run time and
  complex trigger frameworks are noted, never silently dropped.
- A trigger shows as a before row and an after row. Handler classes named `...Before...` or
  `...After...` (and the classes they call) appear only on that row; shared classes appear on both,
  with their field writes on the before row.
- Managed-package triggers and flows are listed by name and namespace. Their contents are hidden by
  Salesforce, so they show no fields.
- AutomationLens stores field names, element names and line numbers, never Apex source code.
