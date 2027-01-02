# Troubleshooting

> Applies to **AutomationLens v1.0.0.3 (beta)**. Report problems on [GitHub Issues](https://github.com/cloudsmithy26/AutomationLens/issues).

The **AutomationLens Setup** tab diagnoses most connection problems and shows a fix with each
failure. Full reference:

## Setup and connection errors

| Symptom                                               | Cause                                                                                     | Fix                                                                                           |
| ----------------------------------------------------- | ----------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------- |
| `invalid_client_id`                                   | The new External Client App is still activating                                           | Wait 2 to 10 minutes, then click **Test connection**                                          |
| `no client credentials user enabled`                  | The app has no Run As user                                                                | App > **Policies** > Edit > OAuth Policies: enable Client Credentials Flow **and** set Run As |
| HTTP 302 / redirect                                   | The Named Credential points at the wrong host                                             | Click **Connect** on the Setup tab again; it sets the `.my.salesforce.com` URL                |
| HTTP 401                                              | Wrong key or secret, or Client Credentials Flow not enabled on both Settings and Policies | Check both checkboxes, then paste the key and secret and **Connect** again                    |
| HTTP 403                                              | The Run As user lacks permissions                                                         | Give the Run As user **API Enabled** and **View Setup and Configuration**, or use an admin    |
| "We couldn't access the credential(s)"                | The user has no AutomationLens permission set, or the principal has no saved key          | Assign a permission set; paste the key and secret and **Connect** again                       |
| Insufficient privileges when clicking Connect         | Only admins can change credentials                                                        | Run setup as a System Administrator                                                           |
| Everything worked, then broke after a sandbox refresh | The org URL changed                                                                       | Click **Connect** again on the Setup tab                                                      |

## App errors

| Symptom                                    | Cause                                                  | Fix                                                              |
| ------------------------------------------ | ------------------------------------------------------ | ---------------------------------------------------------------- |
| "No such column" or "insufficient access"  | No AutomationLens permission set (admins need one too) | Assign **AutomationLens_Admin** or **AutomationLens_User**       |
| Setup banner on the workbench              | The Tooling API connection isn't working               | Click **Open setup**; see [Configuration](Configuration)         |
| Scan status **Failed**                     | An error during the scan; the message is on the scan   | Fix the cause shown and click **Rescan**                         |
| Scan failed with **Regex too complicated** | A large Apex handler class on v1.0.0.1                 | Install v1.0.0.2 or later, which scans large classes in segments |
| **Collector warnings** on a scan           | One automation type could not be read                  | Usually the connection; the rest of the scan is still valid      |
| Can't delete scans                         | Deleting needs the Admin permission set                | Assign **AutomationLens_Admin**                                  |

## Result questions

| Symptom                                                     | Explanation                                                                                                                                                                                                                          |
| ----------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| An automation shows **Not parsed**                          | Its contents couldn't be read: managed package, Apex too large, or a pattern the scanner doesn't know. Check the notes on the automation.                                                                                            |
| Apex writes marked **Likely**                               | Apex is scanned with patterns, not compiled. `put()` calls are resolved when the field name is a literal, a String constant or a field token; names computed at run time and some trigger frameworks are noted rather than resolved. |
| Note: **Dynamic field write (put)**                         | The field name is computed at run time (a loop variable, a method call, a map lookup), so the field can't be known without running the code. The note lists each line and the expression used.                                       |
| A trigger's writes are on the before row, not the after row | Handler classes are placed by name: `...BeforeHandler` on the before row, `...AfterHandler` on the after row. Classes without Before or After in the name are treated as shared, and their writes are shown on the before row.       |
| Note: **DML on generic SObject variables**                  | A shared DML helper takes `List<SObject>`. The object it updates depends on the caller, so it is noted once per class.                                                                                                               |
| A field shows as unknown                                    | The automation references a field that doesn't exist on the object, often dead code or a deleted field. Worth checking.                                                                                                              |
| CASCADE_LOOP doesn't fire                                   | It needs a completed scan of the other object too. Scan both objects.                                                                                                                                                                |
| A finding is a false positive                               | Click **Ignore**. It stays ignored on later scans.                                                                                                                                                                                   |
| An old scan disappeared                                     | Only the latest `Scans_Kept_Per_Object` scans (default 10) are kept per object.                                                                                                                                                      |

## Still stuck?

[Open an issue](https://github.com/cloudsmithy26/AutomationLens/issues) with the exact error text,
your org type (production, sandbox or scratch) and which step of [Configuration](Configuration) you
completed.
