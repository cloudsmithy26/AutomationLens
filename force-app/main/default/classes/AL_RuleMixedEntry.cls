/** MIXED_ENTRY: the object has both an Apex trigger and record-triggered flows on the same event. */
public with sharing class AL_RuleMixedEntry implements AL_FindingRule {
    private static final Set<String> FLOW_PHASES = new Set<String>{
        AL_Phases.BEFORE_SAVE_FLOW,
        AL_Phases.AFTER_SAVE_FLOW,
        AL_Phases.BEFORE_DELETE_FLOW
    };

    public List<AL_Finding__c> evaluate(AL_AnalysisContext ctx) {
        List<AL_Finding__c> findings = new List<AL_Finding__c>();
        for (String event : AL_Util.ALL_EVENTS) {
            if (!ctx.events.contains(event)) {
                continue;
            }
            List<String> triggers = new List<String>();
            List<String> flows = new List<String>();
            AL_Automation__c firstTrigger;
            AL_Automation__c firstFlow;
            for (AL_Automation__c a : ctx.automationsFor(event, true)) {
                if (a.Type__c == 'Apex Trigger') {
                    if (!triggers.contains(a.Developer_Name__c)) {
                        triggers.add(a.Developer_Name__c);
                    }
                    firstTrigger = firstTrigger == null ? a : firstTrigger;
                } else if (a.Type__c == 'Flow' && FLOW_PHASES.contains(a.Phase__c)) {
                    flows.add(a.Label__c);
                    firstFlow = firstFlow == null ? a : firstFlow;
                }
            }
            if (firstTrigger == null || firstFlow == null) {
                continue;
            }
            String message = ctx.objectApiName + ' ' + event + ' uses both Apex and Flow as entry points';
            String detail =
                'Apex triggers: ' +
                String.join(triggers, ', ') +
                '\nRecord-triggered flows: ' +
                String.join(flows, ', ') +
                '\nThe order between flows and triggers follows the order of execution, which makes the combined behaviour hard to follow. ' +
                'Consider one entry point per object and event, or document which tool owns which fields.';
            findings.add(ctx.newFinding(firstTrigger, firstFlow, null, event, message, detail, false));
        }
        return findings;
    }
}
