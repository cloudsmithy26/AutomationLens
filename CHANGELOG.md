# Changelog

Package versions of AutomationLens (unlocked package). Beta versions install only in sandboxes and
scratch orgs.

## v1.0.0.3 beta (2027-01-02)

Package version `04tbm000001BDNxAAO`.

### Added

- **Referenced classes on trigger rows.** Classes that the handler classes use (called classes and
  `extends` base classes) are listed with the classes that use them, for example
  `NT_ParticipantTriggerHelper (used by WCF_ParticipantAfterHandler)`. New field
  `AL_Automation__c.Referenced_Classes__c`, in both permission sets.
- **`put()` field writes are resolved** when the field name is a string literal, a `String` constant or
  a field token (`Opportunity.Amount`). `map.get(key).put(...)` is judged by the map's value type.
  Literal `put()` writes were not recorded at all before. New patterns: `String_Constant` (type
  `STRING_CONST`) and `Handler_Extends`.

### Changed

- The "Dynamic field write (put)" note now lists every unresolved line with its expression.
- The Timeline opens on **Insert** instead of Update.
- Findings: automation names are in quotes in the message and bold in the details, and the fix is
  shown in its own **Fix** box. Every rule puts its fix on a `Fix:` line; the dossier shows it too.
- Timeline: section headings and class and trigger names are bold.

### Fixed

- **Links from the field write map and findings sometimes didn't open the automation** on the
  Timeline: only later events were tried, a second click on the same link did nothing, and the Type
  filter could hide it.
- Missing space in "last modified by _name_ on _date_".
- Spacing after the `>` in the scan breadcrumb.
- `Var_Map` no longer merges two `Map<...>` parameters into one declaration.

### Upgrading from v1.0.0.2

Uninstall v1.0.0.2 first (this deletes its scans), then install v1.0.0.3, and rescan to fill in
referenced classes and resolved writes. If you deploy from source, include the new field, the
permission sets and the changed custom metadata (`AL_Apex_Pattern.Dynamic_Put`, `AL_Apex_Pattern.Var_Map`,
the new `AL_Apex_Pattern.String_Constant` and `AL_Apex_Pattern.Handler_Extends`).

## v1.0.0.2 beta (2026-12-19)

Package version `04tbm0000017oU9AAI`.

### Fixed

- **Scan failed with "Regex too complicated"** on orgs with large Apex handler classes. Apex patterns
  now run on segments of about 8,000 characters, each with a new Matcher, so one large class no longer
  fails the whole scan.
- **False "Dynamic field write (put)" notes.** `put()` on a Map variable, or on a record of another
  object, is no longer reported. The `Dynamic_Put` pattern now captures the receiver, and a new
  `Var_Map` pattern (type `MAP_VAR`) finds Map variables.
- **One note per DML line in shared DML helpers.** DML on generic `SObject` variables, and DML on
  variables of unknown type, now give one note per class with the line numbers.
- **Before and after trigger rows showed the same handlers and notes, and all writes were on the before
  row.** Handler classes now get a before or after context from their name (`...BeforeHandler`,
  `...AfterHandler`) or from the class that calls them. Handlers, field writes, DML and notes appear on
  the matching row. Classes shared by both contexts behave as before.

### Upgrading from v1.0.0.1

Salesforce doesn't upgrade one beta package version to another. Uninstall v1.0.0.1 first (this deletes
its scans), then install v1.0.0.2. If you deploy from source instead, include the changed custom
metadata (`AL_Apex_Pattern.Dynamic_Put`, `AL_Apex_Pattern.Var_Declaration`, the new
`AL_Apex_Pattern.Var_Map`) along with the classes.

## v1.0.0.1 beta (2026-12-14)

Package version `04tbm0000016klxAAA`. First beta.
