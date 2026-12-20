# Changelog

Package versions of AutomationLens (unlocked package). Beta versions install only in sandboxes and
scratch orgs.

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
