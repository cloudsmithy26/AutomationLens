# AutomationLens design

AutomationLens answers one question per object and save event: **what runs, in what order, and which
fields each step reads and writes.** It is a Salesforce-native app (Apex + LWC) that scans the org it is
installed in. It is read-only: it never changes the automation it scans.

Setup steps are in [SETUP.md](SETUP.md).

## Why

Logic for one object is spread across flows, triggers, validation rules, workflow rules, Process
Builder and managed packages. Existing tools list or order automations. AutomationLens adds:

- **Field write map**: for any field, every automation that reads or writes it, in execution order.
- **Findings**: overwrites, validation rules that check values changed later, loops, mixed entry points
  and legacy automation.
- **Dossier**: a Markdown or PDF export per object for handovers.

## Scope

| Covered                          | Details                                                                                               |
| -------------------------------- | ----------------------------------------------------------------------------------------------------- |
| Events                           | Insert, Update, Delete, Undelete                                                                      |
| Record-triggered flows           | Before save, after save, before delete, async and scheduled paths; entry criteria; trigger order      |
| Apex triggers                    | Events, handler and referenced classes (followed 2 levels), likely field writes, DML on other objects |
| Validation rules                 | Fields in the formula                                                                                 |
| Workflow rules / Process Builder | Criteria, field updates, actions; flagged for migration                                               |
| Other                            | Duplicate rules, assignment rules (Lead, Case), roll-up summaries on parents                          |
| Managed packages                 | Listed by name and namespace; contents hidden                                                         |

Not in v1: scanning another org, full Apex parsing, debug-log replay, approval processes and
escalation rules, platform-event flows, and any change to automation.

## How a scan works

```
AL_ScanService.startScan
  └─ AL_ScanJob (Queueable chain, AL_ScanFinalizer on every job)
       START → COLLECT_ITEMS → PARSE_ITEMS (batches of Batch_Size) → ANALYZE_SCAN
```

1. **Collect**: each collector lists the automations for the object (light queries).
2. **Parse**: each item becomes AL_Automation__c rows, plus their field touches and object actions.
   Tooling callouts happen only here.
3. **Analyze**: the finding rules run on the saved records only, so they can be re-run without rescanning.

Progress is published on `AL_Scan_Progress__e`, and the UI also polls every 5 s. Older scans are pruned
to `Scans_Kept_Per_Object`.

## Components

| Part                        | Classes                                                                                                                                                                                                |
| --------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Collectors (`AL_Collector`) | AL_FlowCollector (flows and Process Builder), AL_ApexTriggerCollector, AL_ValidationRuleCollector, AL_WorkflowRuleCollector, AL_DuplicateRuleCollector, AL_AssignmentRuleCollector, AL_RollupCollector |
| Parsing helpers             | AL_FlowParser, AL_ApexScanner, AL_FormulaParser, AL_Schema, AL_ToolingClient                                                                                                                           |
| Rules (`AL_FindingRule`)    | AL_RuleFieldOverwrite, AL_RuleVrAfterWrite, AL_RuleCascadeLoop, AL_RuleMixedEntry, AL_RuleNoEntryCriteria, AL_RuleLegacyAutomation                                                                     |
| Pipeline                    | AL_ScanService, AL_ScanJob, AL_ScanFinalizer, AL_AnalysisService, AL_AnalysisContext                                                                                                                   |
| Data access and views       | AL_ScanSelector (shared SOQL), AL_WorkbenchService (timelines, field map, findings)                                                                                                                    |
| Controllers                 | AL_WorkbenchController, AL_DossierController, AL_DossierPdfController, AL_SetupController                                                                                                              |
| UI (LWC)                    | alWorkbench hosting alScanList, alTimeline, alFieldMap, alFindings, alSetupCheck; alSetup on the Setup tab                                                                                             |

Adding an automation type is one `AL_Collector` class plus an entry in the `Collectors` setting.
Adding a rule is one `AL_FindingRule` class plus an `AL_Finding_Rule__mdt` record.

## Data model

A scan owns everything below it, so deleting a scan deletes its results.

```
AL_Scan__c ─┬─< AL_Automation__c ─┬─< AL_Field_Touch__c
            │                     └─< AL_Object_Action__c
            └─< AL_Finding__c (looks up 1 or 2 automations)
```

| Object              | One record is               | Key fields                                                                                                                                                                                                                         |
| ------------------- | --------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| AL_Scan__c          | One scan of one object      | Object_API_Name__c, Events__c, Status__c (Queued → Collecting → Parsing → Analyzing → Complete / Failed), Items_Total__c, Items_Processed__c, Warnings__c, Error_Message__c, Previous_Scan__c                                      |
| AL_Automation__c    | One automation in one phase | Type__c, Developer_Name__c, Phase__c, Phase_Sequence__c, Order_In_Phase__c, Events__c, Entry_Condition__c, Parse_Confidence__c (Certain, Likely, Not parsed), Is_Managed__c, Setup_URL__c, Handler_Class__c, Referenced_Classes__c |
| AL_Field_Touch__c   | One field read or written   | Object_API_Name__c, Field_API_Name__c, Access__c (Read, Write), Confidence__c, Value_Expression__c, Source_Element__c, Is_Unknown_Field__c                                                                                         |
| AL_Object_Action__c | DML on another object       | Target_Object__c, Action__c (Create, Update, Delete, Publish Event, Outbound Message)                                                                                                                                              |
| AL_Finding__c       | One issue                   | Rule_Code__c, Severity__c, Event__c, Field_API_Name__c, Message__c, Detail__c, Status__c (New, Acknowledged, Ignored), Fingerprint__c                                                                                              |

Configuration lives in custom metadata, so behaviour changes without code:

| Type                 | Holds                                                                                                                                                                   |
| -------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| AL_Phase__mdt        | The order of execution: code, label, sequence, events                                                                                                                   |
| AL_Finding_Rule__mdt | Rule class, active flag, default severity                                                                                                                               |
| AL_Apex_Pattern__mdt | Regexes for Apex scanning (handlers, field assignments, DML, variable types)                                                                                            |
| AL_Setting__mdt      | Collectors, Named_Credential (AL_Self), Tooling_Api_Version (64.0), Apex_Follow_Depth (2), Batch_Size (50), Scans_Kept_Per_Object (10), Max_Apex_Body_Chars (1,000,000) |

## Finding rules

| Code              | Severity | Fires when                                                                                                  |
| ----------------- | -------- | ----------------------------------------------------------------------------------------------------------- |
| FIELD_OVERWRITE   | Critical | Two automations write the same field on the same event, and their entry conditions don't exclude each other |
| VR_AFTER_WRITE    | Warning  | A validation rule reads a field that a later phase changes                                                  |
| CASCADE_LOOP      | Warning  | Object A updates B and an automation on B updates A (uses B's latest scan)                                  |
| MIXED_ENTRY       | Warning  | Apex triggers and record-triggered flows on the same event                                                  |
| NO_ENTRY_CRITERIA | Info     | An update flow with no entry condition                                                                      |
| LEGACY_AUTOMATION | Info     | Active Process Builder or workflow rules (one summary finding)                                              |

To keep noise down:

- Writers whose conditions test the same picklist or checkbox for different values are skipped.
- Findings that rely on a Likely (Apex) write are capped at Warning.
- Acknowledged and Ignored statuses carry over to the next scan through `Fingerprint__c`.
- Messages put automation names in double quotes. Details mark them `**bold**` and put the fix on
  its own `Fix:` line; the findings tab and the dossier show both set apart.

## Parsing notes

- **Apex**: comments and string literals are stripped, then the `AL_Apex_Pattern__mdt` regexes run.
  Variable types come from declarations in the source, so no callout per class is needed. Both
  `update listRecords;` and `update as user listRecords;` are recognised. Results are Likely, and
  anything the patterns can't resolve is noted, never dropped. `put()` writes are resolved when the
  field name is a string literal (`opp.put('Amount', x)`), a `String` variable or constant set to one
  literal, or a field token (`Opportunity.Amount`). `put()` on a Map, on `map.get(key)` of a Map whose
  values aren't records of the object, or on a record of another object is not a field write. Only
  names computed at run time are noted, with the line and the expression. DML on generic `SObject`
  variables (shared DML helpers) and DML on variables of unknown type give one note per class.
- **Triggers** become two rows (before and after phase). Each handler class gets a context: a class
  whose name contains `Before` or `After` (not both) gets that context; any other class takes the context
  of the class that calls it. Writes, DML, notes and handler names go on the matching row. Classes below
  the handlers (called classes and `extends` base classes) are listed in `Referenced_Classes__c` with the
  classes that use them. Code shared by
  both contexts puts its writes on the before row and its DML on the after row. Each async or scheduled flow path is its own row.
- **Fields** are checked against the describe; unknown names are kept and flagged.
- **Managed** flows and triggers get a row with no touches, so the order stays complete.
- Apex source is never stored, only field names, element names and line numbers.

## Platform limits

- Tooling `Metadata` returns one record per query, so collectors make one callout per item. Parsing runs
  in batches of `Batch_Size` per Queueable to stay under the callout limit.
- Apex bodies over `Max_Apex_Body_Chars` are skipped and marked Not parsed (heap limit).
- Apex stops a regex Matcher that reads its input more than about a million times ("Regex too
  complicated", which can't be caught). The scanner runs each pattern on segments of about 8,000
  characters, cut after a `;`, `{` or `}`, with a new Matcher per segment.
- `FieldDefinition` allows only `=` on EntityDefinition, so roll-ups need one query per parent object.
- Setup objects (ApexTrigger, FlowDefinitionView, DuplicateRule, AssignmentRule) are read with SOQL
  instead of Tooling. This saves callouts, and they are queried in system mode so scan users don't need
  View Setup.

## Security

- Tooling calls go through the packaged `AL_Self` Named Credential and the `AL_Self_EC` External
  Credential (OAuth client credentials), never the session Id. `AL_SetupController` points them at the
  org; the only manual step is the External Client App ([SETUP.md](SETUP.md)).
- Permission sets: **AutomationLens_User** runs scans and reviews findings; **AutomationLens_Admin** also
  deletes scans.
- Apex is `with sharing`. AL objects are queried `WITH USER_MODE`. DML only touches AL objects.

## Testing

- Every Tooling response is mocked with recorded JSON (`AL_TestSupport.ToolingMock`).
- `AL_TestSupport.seedConflictScan()` builds a scan where all 6 rules fire.
- `seed/` holds real sample Opportunity automations for demos: a trigger, flows, a validation rule, a
  workflow rule and a Process Builder.
- Coverage target is 85% or more.

## Open questions

- Unlocked package with a namespace (easier AppExchange listing) or source only? There is no namespace yet.
- Scan a remote org through a second Named Credential, shared with DeploymentLens?
- Which trigger frameworks (fflib, TriggerHandler, custom) should get patterns first?
