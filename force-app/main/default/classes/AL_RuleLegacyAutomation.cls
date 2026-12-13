/** LEGACY_AUTOMATION: active Process Builder processes or workflow rules exist. One summary finding per scan. */
public with sharing class AL_RuleLegacyAutomation implements AL_FindingRule {
    public List<AL_Finding__c> evaluate(AL_AnalysisContext ctx) {
        List<AL_Finding__c> findings = new List<AL_Finding__c>();
        List<AL_Automation__c> processes = new List<AL_Automation__c>();
        List<AL_Automation__c> workflows = new List<AL_Automation__c>();
        for (AL_Automation__c a : ctx.automations) {
            if (!a.Is_Active__c || a.Is_Managed__c) {
                continue;
            }
            if (a.Type__c == 'Process Builder') {
                processes.add(a);
            } else if (a.Type__c == 'Workflow Rule') {
                workflows.add(a);
            }
        }
        if (processes.isEmpty() && workflows.isEmpty()) {
            return findings;
        }
        List<String> parts = new List<String>();
        if (!processes.isEmpty()) {
            parts.add(processes.size() + (processes.size() == 1 ? ' Process Builder' : ' Process Builder processes'));
        }
        if (!workflows.isEmpty()) {
            parts.add(workflows.size() + (workflows.size() == 1 ? ' workflow rule' : ' workflow rules'));
        }
        String message = String.join(parts, ' and ') + ' to migrate to Flow';
        List<String> names = new List<String>();
        for (AL_Automation__c a : processes) {
            names.add('- Process Builder: ' + a.Label__c);
        }
        for (AL_Automation__c a : workflows) {
            names.add('- Workflow rule: ' + a.Label__c);
        }
        String detail =
            'Salesforce has retired Process Builder and workflow rules in favour of Flow.\n' +
            String.join(names, '\n') +
            '\nUse the Migrate to Flow tool in Setup, then check the field write map for fields these also write.';
        List<AL_Automation__c> all = new List<AL_Automation__c>(processes);
        all.addAll(workflows);
        findings.add(ctx.newFinding(all[0], all.size() > 1 ? all[1] : null, null, null, message, detail, false));
        return findings;
    }
}
