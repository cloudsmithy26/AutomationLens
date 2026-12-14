# AutomationLens

Salesforce-native app (Apex + LWC) that scans one object's automations and shows execution order,
field writes and findings. Read-only: it never changes the automation it scans.

- Spec and data model: docs/DESIGN.md. Setup: docs/SETUP.md.
- `force-app/`: the package. `seed/`: sample Opportunity automations for demos (not part of the package).
- API version 64.0 everywhere (sfdx-project.json, every `-meta.xml`).
- Default scratch org alias: `AutomationLens`.

## Commands

Run `sf` from PowerShell. In Git Bash it fails with `'C:\Program' is not recognized`.

```powershell
# Compile check, no tests, no org changes
sf project deploy start --source-dir force-app --target-org AutomationLens --dry-run --test-level NoTestRun
# Full validation with all local tests (do this before saying a change is done)
sf project deploy validate --source-dir force-app --target-org AutomationLens --test-level RunLocalTests --wait 30
# Seed automations
sf project deploy start --source-dir seed --target-org AutomationLens --test-level RunSpecifiedTests --tests OppTriggerHandlerTest
# Anonymous Apex (save the file as UTF-8 without BOM, or compilation fails on line 1)
sf apex run --target-org AutomationLens --file script.apex
npm run lint        # ESLint for LWC
npm run prettier    # Prettier for Apex, LWC, XML
```

The user deploys to their org themselves. Validate (dry-run/validate) freely, but don't run a real
deploy or change org config unless asked. If you test something in the org, clean it up.

## Apex coding guidelines

### Naming
- No one- or two-letter names anywhere: not for variables, loop counters, parameters or caught
  exceptions. Write `index`, `accountRecord`, `caughtException`, never `i`, `a`, `e`, `ex`, `nc`.
- Every name says what it holds: `openFindingCount`, not `count` or `tmp`.
- Collections carry their type as a prefix:
  - `List`: `listAccounts`, `listFindings`
  - `Set`: `setAccountIds`, `setFieldNames`
  - `Map`: `mapAccountsById`, `mapTouchesByField` (name it `map<Values>By<Key>`)
- Every component starts with `AL_`: classes, objects, CMDT, events, permission sets.
- Classes and interfaces `PascalCase` (`AL_ScanService`); methods and variables
  `camelCase`; constants `UPPER_SNAKE_CASE` and `static final` (`MAX_RETRY_COUNT`).
- Tests are named `<ClassName>Test`. LWC bundles start with `al` (`alTimeline`).
- Exception: `@AuraEnabled` DTO properties (`id`, `ok`, `writes`, ...) keep their names; the LWC reads them as JSON.
- Reserved words that broke compiles here: `from`, `any`, `inner`, `hint`, and `COLLECT` as an enum
  value. Apex is case-insensitive, so an enum `Stage` clashes with a field `stage`.

### Class design
- Small, single-purpose classes:
  - Controllers (`*Controller`) stay thin: validate input, call a service, return.
  - Services (`*Service`) hold the logic and orchestrate DML and callouts.
  - Reusable SOQL goes in one place (a `*Selector` class) instead of being repeated.
  - Triggers: one trigger per object, no logic in the `.trigger` file. Delegate to
    `<Object>TriggerHandler` (see `seed/`).
- In this app: `AL_ScanSelector` holds the shared scan/automation/finding queries; `AL_WorkbenchService`
  builds the workbench views (timelines, field map, findings) used by `AL_WorkbenchController` and
  `AL_DossierController`.
- Extension points in this app:
  - New automation type: one class implementing `AL_Collector`, plus an entry in the `Collectors` setting.
  - New finding rule: one class implementing `AL_FindingRule`, plus an `AL_Finding_Rule__mdt` record.
- Settings come from `AL_Setting__mdt` through `AL_Settings`. Behaviour is switched in CMDT
  (`AL_Finding_Rule__mdt`, `AL_Apex_Pattern__mdt`, `AL_Phase__mdt`), not hard-coded.

### Bulkification and governor limits
- No SOQL, SOSL, DML, callouts or `System.enqueueJob` inside loops.
- Collect Ids or keys into a `Set` first, query once, then match results in memory with a `Map`.
- Methods take collections (`List<SObject>`, `Set<Id>`), not single records.
- Return early on empty input: `if (listRecords.isEmpty()) { return; }`.
- Recursion guards are a static `Set<Id>`, not a Boolean (a Boolean breaks on chunks over 200).
- Platform limits that force a query or callout per item (each has a code comment; keep them that way):
  `FieldDefinition` accepts only `=` on its EntityDefinition (one query per parent object), and Tooling
  `Metadata` can only be read one record per query (one callout per workflow field update).
- `EntityDefinition` does not support queryMore: page with `QualifiedApiName > :lastName ORDER BY QualifiedApiName LIMIT 200`.

### Security and sharing
- `with sharing` on every class. Use `without sharing` only when required, with the reason in the
  class ApexDoc.
- SOQL uses `WITH USER_MODE`; DML uses `insert as user` / `AccessLevel.USER_MODE`. SYSTEM_MODE only
  for housekeeping such as pruning old scans, with a comment saying why.
- Exception: setup objects (`ApexTrigger`, `DuplicateRule`, `AssignmentRule`, `FlowDefinitionView`) are
  queried in system mode, with a comment, so scan users don't need View Setup. Access is gated by the permission sets.
- DML written `update as user listRecords;` is recognised by the scanner (`AL_Apex_Pattern__mdt` Dml_* and Var_Declaration).
- Run `Security.stripInaccessible()` on records that come from LWC or external payloads.
- Dynamic SOQL: bind variables (`:value`) only. Validate object and field names against the describe
  (`AL_Schema`) or escape them with `String.escapeSingleQuotes()`.
- No hard-coded Ids, URLs, keys or secrets. Use CMDT, Named Credentials or describe calls.
- Tooling API calls go through `AL_ToolingClient` and the `AL_Self` Named Credential. Never use the session Id.

### Errors and async
- Never leave a `catch` block empty. Record the error (a scan's `Error_Message__c` / `Warnings__c`)
  or rethrow. To LWC, throw `AuraHandledException` with `setMessage`.
- For bulk DML where one bad record must not roll back the rest, use `Database.insert(listRecords, false)`
  and check the `Database.SaveResult` list.
- Prefer Queueable over `@future`; chain jobs and add a `System.Finalizer` (see `AL_ScanJob`, `AL_ScanFinalizer`).

### Documentation and clean code
- ApexDoc on every public or global class and method: `@description`, `@param`, `@return`.
- No commented-out code, unused variables or leftover `System.debug` before committing.

## Named Credential / ConnectApi

- `AL_Self` (Named Credential) and `AL_Self_EC` (External Credential, OAuth Client Credentials)
  ship with the package pointing at login.salesforce.com. `AL_SetupController` repoints them with
  `ConnectApi.NamedCredentials`.
- ConnectApi allows one credential write per transaction, and no callout can follow a write in the
  same transaction. Keep each write its own `@AuraEnabled` call; the LWC chains them.
- ConnectApi is wrapped in `AL_SetupController.Gateway` so tests can replace it with a fake.

## Tests

- Never use `SeeAllData=true`. Build data in `@TestSetup` or `AL_TestSupport`.
- Cover the positive path, the error path and permissions (`System.runAs`).
- Bulk-test triggers and anything that takes records with 200 or more records.
- Use the `Assert` class (`Assert.areEqual`, `Assert.isTrue`, `Assert.fail`), not `System.assert*`.
- Assert behaviour, not just lines. Keep coverage at 85% or more (currently about 90%).
- Tests that hit AL objects run as `System.runAs(AL_TestSupport.user())`: a Standard User with
  AutomationLens_Admin. USER_MODE needs field permissions, which deploys do not grant to profiles.
- Mock callouts with `AL_TestSupport.ToolingMock` (`fullMock()` covers a whole scan).
- Queueable chains: `AL_ScanJob.captureInTests` collects enqueued jobs so tests can step through stages.

## LWC

- Use `lwc:if`, not `if:true`. Shared helpers live in `c/alUtils` (`reduceErrors`, `downloadText`).
- Scan progress arrives on `/event/AL_Scan_Progress__e` via empApi, with a 5 s polling fallback.
- New Apex methods used by LWC need class access in both permission sets where relevant.

## Metadata gotchas

- Any new field, class, tab or page must be added to `AutomationLens_User` and/or
  `AutomationLens_Admin`; users see "No such column" otherwise.
- CustomApplication: don't add `isNav*` elements (invalid on this API version).
- Permission set XML elements stay in alphabetical order.
