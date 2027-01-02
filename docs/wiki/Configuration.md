# Configuration

> Applies to **AutomationLens v1.0.0.3 (beta)**. Report problems on [GitHub Issues](https://github.com/cloudsmithy26/AutomationLens/issues).

One-time setup per org, about 5 minutes, done as a System Administrator.

AutomationLens reads flows, validation rules, workflow rules and roll-up summaries through the org's
own Tooling API. The package ships the Named Credential and External Credential. Salesforce never
lets a package include OAuth secrets, so you create one External Client App and the **AutomationLens
Setup** tab does the rest.

| Comes with the package                                              | You create              |
| ------------------------------------------------------------------- | ----------------------- |
| Named Credential `AL_Self`                                          | One External Client App |
| External Credential `AL_Self_EC` (OAuth 2.0, Client Credentials)    |                         |
| Principal access in both permission sets                            |                         |
| **AutomationLens Setup** tab that fills in the URLs, key and secret |                         |

**Open App Launcher > AutomationLens Setup first.** It shows your org's callback URL with a copy
button, and checks each step.

## Step 1: Create an External Client App

Setup > **External Client App Manager** > **New External Client App**:

1. Name: **AutomationLens**. Contact email: yours. Distribution State: **Local**.
2. Expand **API (Enable OAuth Settings)** and check **Enable OAuth**.
3. **Callback URL**: paste the value from the Setup tab. It is required but unused by this flow.
4. **OAuth Scopes**: add **Manage user data via APIs (api)**.
5. **Flow Enablement**: check **Enable Client Credentials Flow**. Click **Create**.

Then the policies, a separate tab and the most-missed step:

6. Open the app > **Policies** tab > **Edit**.
7. Under **OAuth Policies**, check **Enable Client Credentials Flow** and set **Run As** to an admin
   user. Save.
8. **Settings** tab > OAuth Settings > **Consumer Key and Secret**: copy both values.

> New External Client Apps take 2 to 10 minutes to become active. Testing sooner returns
> `invalid_client_id` even when everything is correct.

## Step 2: Connect

On the **AutomationLens Setup** tab, paste the Consumer Key and Consumer Secret and click **Connect**.
The page then:

1. Points `AL_Self` at this org's My Domain URL.
2. Sets the `AL_Self_EC` token endpoint to `https://<my-domain>/services/oauth2/token`.
3. Saves the key and secret on the `Admin` principal. Salesforce stores the secret encrypted.
4. Runs a test Tooling API query.

Each step shows its own result. A green **Connection** result means you are done: open the
**AutomationLens** tab and start a scan. On failure, the result includes a fix; see
**[Troubleshooting](Troubleshooting)**.

> The org URL must be the API host, which always ends in `.my.salesforce.com`. The Setup tab works it
> out for you. Never copy the `.lightning.force.com` address from the browser.

| Org type          | URL pattern                                   |
| ----------------- | --------------------------------------------- |
| Production        | `acme.my.salesforce.com`                      |
| Developer Edition | `acme-dev-ed.develop.my.salesforce.com`       |
| Sandbox           | `acme--uat.sandbox.my.salesforce.com`         |
| Scratch org       | `random-words-1234.scratch.my.salesforce.com` |

## Without the connection

Apex triggers, duplicate rules and assignment rules are read with SOQL and scan without this setup.
The workbench shows a banner with **Open setup** and **Check again** until the connection works.

## After a sandbox refresh

The org URL changes, so open the Setup tab and click **Connect** again. If the test then fails with a
key error, create or reuse the sandbox's own External Client App and paste its key and secret.

## Settings

Behaviour is set in custom metadata (Setup > Custom Metadata Types > **Manage Records**), not code.
Editing it needs the Customize Application permission.

| `AL_Setting__mdt` record | Default          | What it does                                                             |
| ------------------------ | ---------------- | ------------------------------------------------------------------------ |
| Named_Credential         | `AL_Self`        | Named Credential used for Tooling API callouts                           |
| Tooling_Api_Version      | `64.0`           | Tooling API version                                                      |
| Collectors               | All 7 collectors | Which automation types are scanned, as a comma-separated list of classes |
| Apex_Follow_Depth        | `2`              | How many levels of handler classes are followed from a trigger           |
| Batch_Size               | `50`             | Items parsed per Queueable job (keeps callouts under the limit)          |
| Scans_Kept_Per_Object    | `10`             | Older scans of the same object are deleted after a new scan completes    |
| Max_Apex_Body_Chars      | `1000000`        | Larger Apex bodies are skipped and marked Not parsed                     |

Other custom metadata:

| Type                   | Use it to                                                                        |
| ---------------------- | -------------------------------------------------------------------------------- |
| `AL_Finding_Rule__mdt` | Switch a finding rule off (Active) or change its default severity                |
| `AL_Phase__mdt`        | Adjust the order-of-execution phases after a Salesforce release                  |
| `AL_Apex_Pattern__mdt` | Add regexes for your trigger framework's handler calls (see pattern types below) |

`AL_Apex_Pattern__mdt` pattern types, by `Pattern_Type__c`:

| Type           | Capture groups                                                                                       | Shipped records                              |
| -------------- | ---------------------------------------------------------------------------------------------------- | -------------------------------------------- |
| `HANDLER_CALL` | 1 = class name                                                                                       | Handler_New, Handler_Static, Handler_Extends |
| `VAR_TYPE`     | 1 = type, 2 = variable                                                                               | Var_Declaration, Var_Collection, Var_Array   |
| `MAP_VAR`      | 1 = Map variable                                                                                     | Var_Map                                      |
| `FIELD_ASSIGN` | 1 = variable, 2 = field                                                                              | Field_Assign                                 |
| `DML_VAR`      | 1 = operation, 2 = variable                                                                          | Dml_Statement, Dml_Database, Dml_Publish     |
| `DML_NEW`      | 1 = operation, 2 = SObject type                                                                      | Dml_New                                      |
| `DYNAMIC`      | optional 1 = receiver of `put()`, optional 2 = accessor (`.get(...)` or `[...]`), 3 = field argument | Dynamic_Put                                  |
| `STRING_CONST` | 1 = variable; the match must end at the opening quote of the literal                                 | String_Constant                              |

Patterns run on segments of about 8,000 characters, so a pattern can't match across a segment boundary.
Keep each regex to a single statement.
