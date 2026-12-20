# AutomationLens setup

AutomationLens reads flows, validation rules, workflow rules and roll-ups through the Tooling API,
using the packaged **AL_Self** Named Credential. You do this once per org, as a System Administrator.

| Comes with the package                                              | You create              |
| ------------------------------------------------------------------- | ----------------------- |
| Named Credential `AL_Self`                                          | One External Client App |
| External Credential `AL_Self_EC` (OAuth, Client Credentials)        |                         |
| Principal access for both permission sets                           |                         |
| **AutomationLens Setup** tab that fills in the URLs, key and secret |                         |

## 1. Install and assign the permission set

Install the package (v1.0.0.2 beta, sandboxes and scratch orgs only):
[sandbox install link](https://test.salesforce.com/packaging/installPackage.apexp?p0=04tbm0000017oU9AAI), or

```bash
sf package install --package 04tbm0000017oU9AAI --target-org <your-org> --wait 30
sf org assign permset --name AutomationLens_Admin --target-org <your-org>
```

Or deploy from source: `sf project deploy start --source-dir force-app --target-org <your-org> --test-level RunLocalTests`.

Assign a permission set to every user, admins included. Without one, the app fails with
"No such column" and cannot use the Named Credential.

## 2. Create the External Client App

Open App Launcher > **AutomationLens Setup**. The page shows the callback URL with a copy button.

Setup > **External Client App Manager** > **New External Client App**:

1. Name **AutomationLens**, your contact email, Distribution State **Local**.
2. **API (Enable OAuth Settings)**: check **Enable OAuth**, paste the callback URL from the Setup tab.
3. OAuth Scopes: add **Manage user data via APIs (api)**.
4. Flow Enablement: check **Enable Client Credentials Flow**. Click **Create**.
5. **Policies** tab > **Edit** > OAuth Policies: check **Enable Client Credentials Flow** and set
   **Run As** to an admin user. Save.
6. **Settings** tab > OAuth Settings > **Consumer Key and Secret**: copy both values.

## 3. Connect

On the **AutomationLens Setup** tab, paste the Consumer Key and Consumer Secret and click **Connect**.
The page then:

1. Points `AL_Self` at this org's My Domain URL.
2. Sets the `AL_Self_EC` token endpoint to `https://<my-domain>/services/oauth2/token`.
3. Saves the key and secret on the `Admin` principal (the secret is stored encrypted by Salesforce).
4. Tests a Tooling API query.

A green **Connection** result means you are done. Open the **AutomationLens** tab and start a scan.

New External Client Apps can take 2-10 minutes to become active. If the test reports
`invalid_client_id`, wait and click **Test connection** again.

## Troubleshooting

The Setup tab shows a fix with every failure. The common ones:

| Message                                | Fix                                                                                                                 |
| -------------------------------------- | ------------------------------------------------------------------------------------------------------------------- |
| `invalid_client_id`                    | The app is still activating. Wait a few minutes, then click **Test connection**.                                    |
| `no client credentials user enabled`   | Set **Run As** on the app's Policies tab (step 2.5).                                                                |
| HTTP 401                               | Wrong key or secret, or Client Credentials Flow not enabled on both Settings and Policies. Paste and connect again. |
| HTTP 403                               | The Run As user needs **API Enabled** and **View Setup and Configuration**.                                         |
| "We couldn't access the credential(s)" | The user has no AutomationLens permission set.                                                                      |
| Insufficient privileges on Connect     | Run setup as a System Administrator.                                                                                |

## Notes

- After a sandbox refresh, open the Setup tab and click **Connect** again, since the org URL changes.
  If the test then fails with a key error, paste the key and secret from the sandbox's app.
- To use another Named Credential name or API version, edit the `Named_Credential` and
  `Tooling_Api_Version` records of `AL_Setting__mdt`.
- Without the connection, Apex triggers, duplicate rules and assignment rules still scan, and the
  workbench shows a banner with an **Open setup** button.
