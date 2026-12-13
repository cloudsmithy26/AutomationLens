/** NO_ENTRY_CRITERIA: a record-triggered flow on Update has no entry condition, so it runs on every edit. */
public with sharing class AL_RuleNoEntryCriteria implements AL_FindingRule {
    public List<AL_Finding__c> evaluate(AL_AnalysisContext ctx) {
        List<AL_Finding__c> findings = new List<AL_Finding__c>();
        if (!ctx.events.contains('Update')) {
            return findings;
        }
        for (AL_Automation__c a : ctx.automationsFor('Update', false)) {
            Boolean savePhase = a.Phase__c == AL_Phases.BEFORE_SAVE_FLOW || a.Phase__c == AL_Phases.AFTER_SAVE_FLOW;
            if (a.Type__c != 'Flow' || !savePhase || String.isNotBlank(a.Entry_Condition__c)) {
                continue;
            }
            String message = a.Label__c + ' runs on every update; add entry criteria';
            String detail =
                a.Label__c +
                ' (' +
                ctx.phaseLabel(a) +
                ') has no entry condition, so it runs on every edit of every ' +
                ctx.objectApiName +
                ' record, including updates made by other automations.\n' +
                'Add entry conditions, ideally with "Only when a record is updated to meet the condition requirements".';
            findings.add(ctx.newFinding(a, null, null, 'Update', message, detail, false));
        }
        return findings;
    }
}
