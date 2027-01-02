# FAQ

> Applies to **AutomationLens v1.0.0.3 (beta)**. Report problems on [GitHub Issues](https://github.com/cloudsmithy26/AutomationLens/issues).

**Does AutomationLens change my automation?**
No. It is read-only. It never deploys metadata and only writes to its own objects.

**Why do I have to create the External Client App myself?**
Salesforce does not allow packages to ship OAuth consumer secrets, so every org owns its credentials.
AutomationLens packages everything else (Named Credential, External Credential, principal access),
and the Setup tab fills in the URLs and saves the key for you.

**Can I use it without the connection?**
Partly. Apex triggers, duplicate rules and assignment rules scan without it. Flows, Process Builder,
validation rules, workflow rules and roll-ups need the Tooling API connection.

**Can I install it in production?**
Not yet. v1.0 is a beta, and Salesforce allows beta packages only in sandboxes and scratch orgs. A
production version will follow the beta. Scanning a full-copy sandbox shows production's automation anyway.

**Does it work in sandboxes and scratch orgs?**
Yes, with the same setup. After a sandbox refresh, click **Connect** on the Setup tab again.

**Which automation types are covered?**
Record-triggered flows (before save, after save, before delete, async and scheduled paths), Apex
triggers and their handler classes, validation rules, workflow rules, Process Builder, duplicate
rules, assignment rules (Lead and Case) and roll-up summaries. Managed-package items are listed by name.

**What isn't covered?**
Approval processes, escalation and entitlement rules, platform-event-triggered flows, CDC
subscribers, and scanning a different org. It also doesn't replay a real transaction; it shows what
_can_ run, based on metadata.

**How accurate are the Apex results?**
Flow, validation rule, workflow and Process Builder results come straight from metadata and are
exact. Apex is scanned with patterns, so its field writes are marked **Likely**. Patterns for your
trigger framework can be added in `AL_Apex_Pattern__mdt`.

**Does it store my Apex code?**
No. Only field names, element names and line numbers are saved.

**How many API calls does a scan use?**
Roughly one Tooling callout per flow, validation rule, workflow rule and roll-up being parsed. Triggers,
duplicate rules and assignment rules use SOQL, not callouts. Viewing results uses no callouts.

**Who should get which permission set?**
**AutomationLens_Admin** for admins (deletes scans, runs setup). **AutomationLens_User** for
architects, developers and consultants who run scans and review findings. Results reveal org
internals, so treat it as a tool for technical users.

**Can I share the results with someone outside Salesforce?**
Yes. Download the **Dossier** as Markdown or PDF from any scan.

**How do I add a finding rule or automation type?**
A rule is one Apex class implementing `AL_FindingRule` plus an `AL_Finding_Rule__mdt` record. An
automation type is one class implementing `AL_Collector` plus an entry in the `Collectors` setting.
See [Architecture](Architecture).
