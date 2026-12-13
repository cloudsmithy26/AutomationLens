AutomationLens: v1 scope and data model
Dec 12, 2026 · @Ven
Overview
AutomationLens v1 is a Salesforce-native app (LWC + Apex) that answers one question per object and DML event: what runs on save, in what order, and which fields each step reads and writes. It ships as an open-source unlocked package, the second tool in the "Lens" suite after DeploymentLens.
Problem. Logic for one object is spread across record-triggered flows, Apex triggers and handler classes, validation rules, workflow rules, Process Builder and managed packages. Tracing why a field changed means opening many Setup screens and reading code by hand.
Users. Salesforce architects and consultants doing discovery or handover, developers debugging unexpected field values, and admins planning a Process Builder or workflow migration.
Why build it when tools exist. Flow Trigger Explorer covers only record-triggered flows. eXec-Ray, Automation Hunter and Klarv inventory automations and order them. None gives a field-level write map with conflict findings, which is the core of v1:
• Field write map: for any field, every automation that writes it, in execution order.
• Findings: same-field overwrites, validation rules checking fields changed later, competing entry points, legacy automation still active.
• Automation dossier: a per-object export for client handovers.
v1 scope
v1 scans the org it is installed in, one object at a time, and stores the results so they can be browsed, compared across scans and exported.
In scope
Area
v1 coverage
Events
Insert, Update, Delete, Undelete
Record-triggered flows
Before save, after save, async and scheduled paths; entry criteria; trigger order; fields read and written on $Record; records created or updated on other objects
Apex triggers
Events, handler class detection, best-effort field writes on Trigger.new, DML on other objects (handler followed 2 levels deep)
Validation rules
Active state, fields referenced in the formula
Workflow rules
Criteria, field updates, outbound messages
Process Builder
Active processes, criteria nodes, field updates (flagged for migration)
Other
Duplicate rules, assignment rules (Lead and Case), roll-up summary fields on the parent
Managed packages
Triggers and flows listed by name and namespace; contents marked as hidden
Analysis
Execution timeline, field write map, 6 finding rules (see Analysis rules)
Output
LWC app, Markdown and PDF automation dossier per object
Out of scope for v1
• Scanning a different org (v2: Named Credential to a remote org, plus drift between orgs with DeploymentLens)
• Full Apex parsing (call graphs, dynamic SOQL, framework-specific trigger dispatchers beyond simple patterns)
• Debug log replay to show what actually ran in one transaction
• Approval processes, entitlement and escalation rules, Platform Event-triggered flows, CDC subscribers
• Fixing anything: v1 is read-only, it never changes automation
Success criteria
1.  A full scan of an object with 20 automations finishes in under 2 minutes without hitting governor limits.
2.  On a test org seeded with known conflicts, all 6 finding rules fire with no false negatives.
3.  Field writes for flows, validation rules, workflow and Process Builder are 100% accurate; Apex writes are labelled "likely" and reach 80% recall on the test org.
4.  A consultant can produce a dossier for a client object in under 5 minutes.
Architecture
AutomationLens is a single unlocked package that runs entirely inside the org it scans. A scan is a chain of Queueable jobs that read metadata through the Tooling API once and save the results; the UI and the finding rules then work only on those saved records.
Only the collectors make callouts. Because parsing and analysis read saved records, finding rules can be re-run or changed without scanning the org again.
Data model
Five custom objects hold scan results; four custom metadata types hold configuration that ships with the package. A Scan is the parent of everything: Automation, Field Touch, Object Action and Finding records are master-detail children, so deleting an old scan cleans up after itself. API names below omit the package namespace.
Relationships: Scan 1→many Automation; Automation 1→many Field Touch and 1→many Object Action; Scan 1→many Finding; each Finding looks up to 1 or 2 Automations.
AL_Scan__c — one scan of one object
Field
Type
Notes
Name
Auto number
SCAN-{00000}
Object_API_Name__c
Text(255)
Scanned object, such as Opportunity
Events__c
Multi-select picklist
Insert; Update; Delete; Undelete
Status__c
Picklist
Queued, Collecting, Parsing, Analyzing, Complete, Failed
Started_At__c / Completed_At__c
Date/Time
Duration shown on the scan list
Automation_Count__c
Roll-up (COUNT)
From AL_Automation__c
Open_Finding_Count__c
Roll-up (COUNT, Status = New)
From AL_Finding__c
API_Version__c
Text(10)
Tooling API version used
Error_Message__c
Long text(32k)
Set when Status = Failed
Previous_Scan__c
Lookup(AL_Scan__c)
Same object, for scan-to-scan comparison
AL_Automation__c — one automation that runs for the object
Field
Type
Notes
Scan__c
Master-detail(AL_Scan__c)

Type__c
Picklist
Flow, Apex Trigger, Validation Rule, Workflow Rule, Process Builder, Duplicate Rule, Assignment Rule, Roll-up Summary
Label__c / Developer_Name__c
Text(255)

Metadata_Id__c
Text(18)
Tooling API Id; builds the Setup link
Namespace__c
Text(15)
Blank for org-owned
Is_Managed__c
Checkbox
True when contents can't be read
Is_Active__c
Checkbox

Events__c
Multi-select picklist
Events it fires on
Phase__c
Picklist
Order-of-execution phase, values from AL_Phase__mdt
Phase_Sequence__c
Number(3,0)
Copied from AL_Phase__mdt for sorting
Order_In_Phase__c
Number(5,0)
Flow TriggerOrder; blank where Salesforce gives no order
Entry_Condition__c
Long text(32k)
Flow entry criteria, rule formula or trigger context
Handler_Class__c
Text(255)
Apex only: detected handler
Parse_Confidence__c
Picklist
Certain, Likely, Not parsed
Last_Modified__c / Last_Modified_By__c
Date/Time / Text
From the metadata record
Setup_URL__c
URL
Deep link to Flow Builder, Setup or the class
AL_Field_Touch__c — one field read or written by one automation
Field
Type
Notes
Automation__c
Master-detail(AL_Automation__c)

Scan__c
Lookup(AL_Scan__c)
Denormalized so the field write map is one query
Object_API_Name__c
Text(255)
Usually the scanned object; can be a parent via $Record.Account
Field_API_Name__c
Text(255)
Indexed: the field search queries it
Access__c
Picklist
Read, Write
Confidence__c
Picklist
Certain, Likely
Source_Element__c
Text(255)
Flow element name, formula, or class and line number
Value_Expression__c
Text(255)
What it sets, when known, such as 10 or {!$Record.Amount}
AL_Object_Action__c — DML on another object (cascade source)
Field
Type
Notes
Automation__c
Master-detail(AL_Automation__c)

Target_Object__c
Text(255)
Such as Account
Action__c
Picklist
Create, Update, Delete, Publish Event
Confidence__c
Picklist
Certain, Likely
Source_Element__c
Text(255)
Where it was found
AL_Finding__c — one issue the analysis raised
Field
Type
Notes
Scan__c
Master-detail(AL_Scan__c)

Rule_Code__c
Text(40)
Matches AL_Finding_Rule__mdt
Severity__c
Picklist
Critical, Warning, Info
Field_API_Name__c
Text(255)
When the finding is about one field
Primary_Automation__c / Secondary_Automation__c
Lookup(AL_Automation__c)
The one or two automations involved
Message__c
Text(255)
Plain sentence shown in the UI
Detail__c
Long text(32k)
Explanation and suggested fix
Status__c
Picklist
New, Acknowledged, Ignored
Fingerprint__c
Text(80), unique per scan
Hash of rule + automations + field; carries Status forward to the next scan
Custom metadata
Type
Holds
Key fields
AL_Phase__mdt
The order of execution as data
Phase code, label, sequence, applicable events, notes. Updated per Salesforce release without code changes
AL_Finding_Rule__mdt
Rule switches
Rule code, active, default severity, description
AL_Apex_Pattern__mdt
Regexes for Apex scanning
Pattern type (handler call, field assign, DML), regex, enabled
AL_Setting__mdt
Tunables
Apex follow depth (default 2), scans kept per object (default 10), batch size
Collectors and parsers
Each automation type has one collector (finds the records) and one parser (turns metadata into AL_Automation__c, AL_Field_Touch__c and AL_Object_Action__c rows). All of them implement the same Apex interface, so adding a type in v2 is one new class plus a custom metadata row.
public interface AL_Collector {
    List<AL_SourceItem> collect(String objectApiName);   // light list query
    AL_ParseResult parse(AL_SourceItem item);             // one item, may call out
}
Type
Where the data comes from
What the parser extracts
Write confidence
Record-triggered flow
Tooling FlowDefinitionView (active version, trigger type, object), then Flow.Metadata for each active version
Start element: trigger type, record trigger type, entry criteria, trigger order. recordUpdates and assignments on $Record = writes; filters, decisions and formulas = reads; recordCreates/recordUpdates on other objects = object actions
Certain
Process Builder
Same as flows, ProcessType = 'Workflow'
Criteria nodes, field updates, records updated on related objects
Certain
Apex trigger
Tooling ApexTrigger (Body, TableEnumOrId, Usage* event flags, Status)
Events, before/after, handler class name via AL_Apex_Pattern__mdt
Certain for events
Apex handler classes
Tooling ApexClass Body and SymbolTable, followed up to 2 levels from the trigger
Assignments to fields on variables typed as the scanned SObject or iterating Trigger.new; DML statements on typed lists = object actions
Likely
Validation rule
Tooling ValidationRule (EntityDefinition = object), then Metadata per rule
Fields referenced in errorConditionFormula (merge-field tokenizer)
Certain (reads only)
Workflow rule
Tooling WorkflowRule, plus WorkflowFieldUpdate and outbound messages
Criteria fields = reads; field updates = writes, with the value or formula
Certain
Duplicate rule
SOQL DuplicateRule where SobjectType = object
Name, active, action on insert and edit
n/a
Assignment rule
SOQL AssignmentRule (Lead and Case only)
Name, active; writes OwnerId
Certain
Roll-up summary
Tooling CustomField on parent objects whose summary points at the object
Parent field written; counts as an object action on the parent
Certain
Apex scanning approach. Strip comments and string literals, then apply the regexes in AL_Apex_Pattern__mdt. Use SymbolTable variable types to confirm that opp.StageName = ... really targets an Opportunity. Anything the patterns can't resolve (dynamic put(), generic SObject handling, framework dispatchers) is saved as an automation with Parse_Confidence__c = Not parsed and shown in the UI, never silently dropped.
Managed packages. Triggers and flows in a namespace with hidden bodies get an AL_Automation__c row with Is_Managed__c = true and no field touches. The timeline shows them so the order is still complete.
Field-name resolution. Every extracted field is checked against Schema.describeSObjects for the scanned object and its parents. Unknown names (typos in dead code, deleted fields) are kept with a warning, which is useful in itself.
Analysis rules
v1 ships 6 rules. Each is one Apex class implementing AL_FindingRule, switched on or off in AL_Finding_Rule__mdt. Rules run on the saved scan data only, with no callouts, so they can be re-run instantly after a rule change.
Code
Severity
Fires when
Example message
FIELD_OVERWRITE
Critical
2 or more automations write the same field for the same event and their entry conditions don't obviously exclude each other
Probability is set by Opp_SetDefaults (before-save flow), then overwritten by OppHandler (before trigger)
VR_AFTER_WRITE
Warning
A validation rule reads a field that an automation writes in a later phase, so the rule checks a value the record won't end with
Require_Close_Reason checks StageName, which PB_Opportunity_Legacy changes after validation
CASCADE_LOOP
Warning
Object A updates object B, and a scanned automation on B updates A (one hop, using the previous scan of B if one exists)
Opportunity → Account → Opportunity: recursion risk
MIXED_ENTRY
Warning
The object has both an Apex trigger and record-triggered flows on the same event
Opportunity Update uses both Apex and Flow as entry points
NO_ENTRY_CRITERIA
Info
A record-triggered flow on Update has no entry condition, so it runs on every edit
Opp_Sync runs on every update; add entry criteria
LEGACY_AUTOMATION
Info
An active Process Builder or workflow rule exists
1 Process Builder and 2 workflow rules to migrate to Flow
Keeping noise down
• FIELD_OVERWRITE compares entry conditions with a simple check: if both conditions test the same picklist or checkbox for different values, the pair is skipped. Anything more complex is reported and the user can mark it Ignored.
• Findings with Likely confidence on either side are capped at Warning.
• Ignored and Acknowledged statuses carry forward to the next scan through Fingerprint__c, so a re-scan doesn't bring back findings the team already reviewed.
UI screens
One Lightning app, AutomationLens, with a single tab that hosts a parent LWC alWorkbench. Four views sit inside it; all read saved scan data through cacheable Apex methods.
View
LWC
What it shows
Key actions
Scan list
alScanList
Objects scanned, last scan date, status, automation and open-finding counts
New scan (object picker + events), rescan, delete old scans
Timeline
alTimeline
Automations for one object and event, grouped by phase in execution order; managed and Not-parsed items badged
Switch event, filter by type, open in Setup, expand to see fields read and written
Field write map
alFieldMap
Search box for a field; every automation that reads or writes it, in order, with value expression and confidence
Jump to the automation in the timeline
Findings
alFindings
Findings grouped by severity with message and detail
Acknowledge, ignore, open both automations
Scan progress. While a scan runs, the workbench subscribes to a AL_Scan_Progress__e platform event through lightning/empApi and shows the current stage and item count.
Dossier export. A button on the Timeline view calls AL_DossierController, which builds Markdown from the scan and offers it as a download. PDF uses a Visualforce page rendered renderAs="pdf" from the same Markdown-to-HTML output.
Comparison (stretch for v1). When Previous_Scan__c is set, the Timeline marks automations added, removed or changed since the last scan.
Limits, security and testing
Governor limits. Tooling queries that return Metadata (Flow, ValidationRule, WorkflowRule) allow only one record per query, so a big object can need dozens of callouts. Each Queueable job processes up to 50 items (100 callouts per transaction, leaving headroom), then chains the next job. Apex bodies over 1 MB are skipped with a Not parsed marker to stay under the 6 MB heap limit for async jobs.
Callout setup. Calling the org's own Tooling API from Apex uses a Named Credential (AL_Self) with an External Credential on an OAuth connected app. The setup is documented in the README and checked by a setup screen on first launch. The session-ID shortcut is not used, because Salesforce blocks it in async contexts and it fails security review.
Security.
• Permission set AutomationLens_User: read on all AL objects, runs scans. AutomationLens_Admin: also deletes scans and edits custom metadata.
• The app is read-only towards org automation: no Metadata API deploys and no DML outside AL objects.
• Apex is with sharing, uses WITH USER_MODE for SOQL on AL objects, and is checked with Salesforce Code Analyzer (PMD) in CI.
• Apex source bodies are not stored; only extracted field names, element names and line numbers are saved.
Testing.
• Unit tests mock every Tooling API response with HttpCalloutMock and recorded JSON fixtures; target 85% coverage.
• A seed scratch-org definition (config/conflict-org.json plus a data and metadata pack) deploys an Opportunity with known automations: an overwrite, a validation rule after a write, an Opportunity-Account loop, mixed entry points, a flow with no entry criteria and an active Process Builder. CI scans it and asserts all 6 rules fire.
• Run on 2 or 3 real client sandboxes before release to measure Apex recall and false positives.
Milestones and open questions
v1 is about 6 weeks of part-time work, in five steps that each end with something usable. Week counts assume roughly 10 hours a week.
1.  Weekend proof of concept (week 0). Flows and validation rules for one object, field write map only, run on a messy client sandbox. Go or no-go: continue only if it finds at least one conflict nobody knew about.
2.  Data model and pipeline (weeks 1–2). AL objects, custom metadata, Named Credential setup, Queueable chain, flow, Process Builder, validation rule and workflow collectors.
3.  Apex and the rest (weeks 3–4). Trigger and handler scanning, duplicate and assignment rules, roll-ups, managed-package rows.
4.  Analysis and UI (week 5). The 6 finding rules, Timeline, Field write map and Findings views, scan progress.
5.  Release (week 6). Dossier export, conflict seed org in CI, README with setup steps, unlocked package version 1.0 on GitHub.
Open questions
[ ] Unlocked package with a namespace, or source-only repo? A namespace makes a later AppExchange listing easier.
[ ] Should v1 already scan a remote org through a second Named Credential, so it shares plumbing with DeploymentLens?
[ ] Which Apex trigger frameworks do your client orgs use most (fflib, Kevin O'Hara's TriggerHandler, custom)? Those patterns go into AL_Apex_Pattern__mdt first.
[ ] Is the PDF dossier needed in v1, or is Markdown enough for handovers?
[ ] Should the timeline show the full order-of-execution phases even when a phase has no automations, as a teaching aid?

Getting started (v1 build)
==========================

Deploy
------
    sf project deploy start --source-dir force-app --target-org AutomationLens --test-level RunLocalTests
    sf org assign permset --name AutomationLens_Admin --target-org AutomationLens

Assign the permission set even to System Administrators. Every query on AL objects runs WITH USER_MODE, and a deploy does not grant field access to profiles, so without it the app fails with "No such column".

- AutomationLens_User: read everything, run scans, acknowledge or ignore findings.
- AutomationLens_Admin: also deletes scans. Editing the custom metadata (phases, rules, Apex patterns, settings) needs Customize Application.

Open the AutomationLens app from the App Launcher.

Named Credential AL_Self (Tooling API callouts)
-----------------------------------------------
Flows, Process Builder, validation rules, workflow rules and roll-up summaries are read through the Tooling API. Apex triggers, duplicate rules and assignment rules use SOQL and scan without this setup. The workbench shows a setup banner until the callout works.

1. Setup > External Client App Manager (or App Manager for a connected app): create an app with OAuth enabled, scopes "Manage user data via APIs (api)" and "Perform requests at any time (refresh_token, offline_access)". Use a temporary callback URL for now.
2. Setup > Auth. Providers > New, type Salesforce. Enter the app's consumer key and secret, set Default Scopes to "api refresh_token". Save, then copy the Callback URL into the app's callback URL.
3. Setup > Named Credentials > External Credentials > New: label AL Self, authentication protocol OAuth 2.0, flow type Browser Flow, scope "api refresh_token", identity provider = the Auth Provider. Add a principal: Named Principal, for example AL_Self_Principal.
4. Setup > Named Credentials > New: name AL_Self, URL = the org's My Domain URL (https://<domain>.my.salesforce.com), External Credential = AL Self. Keep "Generate Authorization Header" checked.
5. Edit AutomationLens_User and AutomationLens_Admin: External Credential Principal Access > add AL_Self_Principal.
6. Back on the External Credential, use Actions > Authenticate on the principal and log in.
7. In the workbench, choose "Check again" on the setup banner.

To use a different Named Credential name or Tooling API version, change AL_Setting__mdt records Named_Credential and Tooling_Api_Version.

How the build maps to this spec
-------------------------------
- Collectors (AL_Collector): AL_FlowCollector (flows and Process Builder), AL_ApexTriggerCollector, AL_ValidationRuleCollector, AL_WorkflowRuleCollector, AL_DuplicateRuleCollector, AL_AssignmentRuleCollector, AL_RollupCollector. They are registered in AL_Setting__mdt.Collectors, so a new type is one class plus one edit to that setting.
- Pipeline: AL_ScanService starts a chain of AL_ScanJob Queueables (start, collect, parse in batches of Batch_Size, analyze). AL_ScanFinalizer marks a scan Failed when a job hits an uncatchable limit. Progress goes out on AL_Scan_Progress__e, and the workbench also polls as a fallback.
- Rules: AL_RuleFieldOverwrite, AL_RuleVrAfterWrite, AL_RuleCascadeLoop, AL_RuleMixedEntry, AL_RuleNoEntryCriteria, AL_RuleLegacyAutomation. Each is switched in AL_Finding_Rule__mdt.Apex_Class__c and Active__c.
- UI: alWorkbench (tab) hosting alScanList, alTimeline, alFieldMap, alFindings and alSetupCheck. The dossier is AL_DossierController (Markdown) and the AL_DossierPdf page (PDF).

Decisions taken where the spec was open or the platform differed:
- No namespace yet (sfdx-project.json namespace is blank).
- FlowDefinitionView, ApexTrigger, ApexClass, DuplicateRule, AssignmentRule and FieldDefinition are read with SOQL instead of Tooling, which saves callouts.
- Apex variable types come from declarations in the source (AL_Apex_Pattern__mdt VAR_TYPE patterns), not from SymbolTable, so no callout is needed per class.
- A trigger with before and after events becomes two automation rows, one per phase. Field writes go on the before row and DML on the after row.
- Each async or scheduled path of a flow is its own row, in phase ASYNC_PATHS.
- Extra fields beyond the spec: AL_Scan__c.Items_Total__c, Items_Processed__c and Warnings__c; AL_Automation__c.Parse_Notes__c; AL_Field_Touch__c.Is_Unknown_Field__c; AL_Finding__c.Event__c; the Outbound Message value on AL_Object_Action__c.Action__c.
- LEGACY_AUTOMATION raises one summary finding per scan. FIELD_OVERWRITE raises one finding per consecutive pair of writers and field.
- The timeline has a "Show empty phases" toggle, off by default.

Not built yet: the seed conflict org (config/conflict-org.json plus a metadata pack) and the CI pipeline with Code Analyzer.
