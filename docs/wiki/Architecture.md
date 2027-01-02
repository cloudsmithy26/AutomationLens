# Architecture

> Applies to **AutomationLens v1.0.0.3 (beta)**. Report problems on [GitHub Issues](https://github.com/cloudsmithy26/AutomationLens/issues).

## The problem it solves

Salesforce has no single place that shows everything that runs when a record is saved. Flow, Apex,
validation rule and workflow metadata live in different APIs. AutomationLens reads them all, stores
what it finds, and analyses the stored results. It runs entirely inside the org it scans, and it is
read-only towards that org's automation.

## How a scan works

```
LWC alWorkbench
   └─ AL_WorkbenchController.startScan
        └─ AL_ScanService ──> AL_ScanJob (Queueable chain, AL_ScanFinalizer on every job)
              START ─> COLLECT_ITEMS ─> PARSE_ITEMS (batches of Batch_Size) ─> ANALYZE_SCAN
                          │                  │                                    │
                     collectors list    parsers read metadata               finding rules run
                     automations        via callout:AL_Self                 on saved records only
                                          └─ External Credential AL_Self_EC
                                               (OAuth 2.0 Client Credentials)
```

1. **Collect**: each collector lists the object's automations with light queries.
2. **Parse**: each item becomes `AL_Automation__c` rows plus the fields it touches and the records it
   changes on other objects. Tooling API callouts happen only here.
3. **Analyze**: the finding rules read the saved records. No callouts, so rules can be re-run instantly.

Progress is published on the `AL_Scan_Progress__e` platform event; the UI also polls every 5 seconds.

## Components

| Component                        | Role                                                                                                                                                                                                                 |
| -------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Collectors (`AL_Collector`)      | `AL_FlowCollector` (flows and Process Builder), `AL_ApexTriggerCollector`, `AL_ValidationRuleCollector`, `AL_WorkflowRuleCollector`, `AL_DuplicateRuleCollector`, `AL_AssignmentRuleCollector`, `AL_RollupCollector` |
| Parsing helpers                  | `AL_FlowParser`, `AL_ApexScanner`, `AL_FormulaParser`, `AL_Schema` (describe checks), `AL_ToolingClient`                                                                                                             |
| Finding rules (`AL_FindingRule`) | `AL_RuleFieldOverwrite`, `AL_RuleVrAfterWrite`, `AL_RuleCascadeLoop`, `AL_RuleMixedEntry`, `AL_RuleNoEntryCriteria`, `AL_RuleLegacyAutomation`                                                                       |
| Pipeline                         | `AL_ScanService`, `AL_ScanJob`, `AL_ScanFinalizer`, `AL_AnalysisService`                                                                                                                                             |
| Data and views                   | `AL_ScanSelector` (shared SOQL), `AL_WorkbenchService` (timelines, field map, findings)                                                                                                                              |
| Controllers                      | `AL_WorkbenchController`, `AL_DossierController` (Markdown), `AL_DossierPdfController` (PDF page), `AL_SetupController`                                                                                              |
| LWC                              | `alWorkbench` hosting `alScanList`, `alTimeline`, `alFieldMap`, `alFindings`, `alSetupCheck`; `alSetup` on the Setup tab                                                                                             |

Extending it: a new automation type is one `AL_Collector` class plus an entry in the `Collectors`
setting. A new finding rule is one `AL_FindingRule` class plus an `AL_Finding_Rule__mdt` record.

## Where the data comes from

| Type                                    | Source                                                                                                           | Confidence |
| --------------------------------------- | ---------------------------------------------------------------------------------------------------------------- | ---------- |
| Record-triggered flows, Process Builder | `FlowDefinitionView` (SOQL), then Tooling `Flow.Metadata`                                                        | Certain    |
| Apex triggers and handlers              | `ApexTrigger` / `ApexClass` body (SOQL), scanned with `AL_Apex_Pattern__mdt` regexes, handlers followed 2 levels | Likely     |
| Validation rules                        | Tooling `ValidationRule` metadata (formula fields are reads)                                                     | Certain    |
| Workflow rules                          | Tooling `WorkflowRule` and `WorkflowFieldUpdate`                                                                 | Certain    |
| Duplicate and assignment rules          | `DuplicateRule`, `AssignmentRule` (SOQL; assignment rules write OwnerId)                                         | Certain    |
| Roll-up summaries                       | `FieldDefinition` (SOQL), then Tooling `CustomField` metadata                                                    | Certain    |

Anything that can't be resolved is saved as **Not parsed** with a note, never silently dropped.
Every field name is checked against the describe; unknown names are kept and flagged.

## Data model

A scan owns all its results, so deleting a scan cleans up everything under it.

```
AL_Scan__c ─┬─< AL_Automation__c ─┬─< AL_Field_Touch__c   (one field read or written)
            │                     └─< AL_Object_Action__c (DML on another object)
            └─< AL_Finding__c (looks up 1 or 2 automations)
```

| Object                | One record is                                                                                              |
| --------------------- | ---------------------------------------------------------------------------------------------------------- |
| `AL_Scan__c`          | One scan of one object: events, status, progress, warnings, link to the previous scan                      |
| `AL_Automation__c`    | One automation in one phase: type, phase and order, events, entry condition, confidence                    |
| `AL_Field_Touch__c`   | One field read or written: access, value, where, confidence                                                |
| `AL_Object_Action__c` | A create, update, delete, event or outbound message on another object                                      |
| `AL_Finding__c`       | One issue: rule, severity, message, fix, status and a fingerprint that carries the status to the next scan |

Configuration is custom metadata: `AL_Phase__mdt` (order of execution), `AL_Finding_Rule__mdt`,
`AL_Apex_Pattern__mdt` and `AL_Setting__mdt`. See [Configuration](Configuration#settings).

## Platform limits

- Tooling `Metadata` returns one record per query, so parsing makes one callout per item. Parsing runs
  in batches of `Batch_Size` per Queueable job to stay under the callout limit.
- Apex bodies over `Max_Apex_Body_Chars` are skipped to stay under the async heap limit.
- Apex patterns run on segments of about 8,000 characters, each with a new Matcher, to stay under the
  regex limit ("Regex too complicated") on large classes.
- Setup objects are read with SOQL where possible, which saves callouts.

## Security posture

- **No session Ids**: Tooling calls use the `AL_Self` Named Credential with OAuth Client Credentials.
- **Read-only**: no Metadata API deploys and no DML outside AutomationLens objects.
- **`with sharing`** on all classes. AutomationLens objects are queried `WITH USER_MODE` and written
  `as user`. Setup objects are queried in system mode so scan users don't need View Setup; access is
  gated by the permission sets.
- **No source stored**: only field names, element names and line numbers are saved.
- Secrets live only in the org's External Credential principal, never in code or the package.
