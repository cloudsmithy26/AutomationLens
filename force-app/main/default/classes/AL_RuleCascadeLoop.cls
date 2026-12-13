/**
 * CASCADE_LOOP: an automation on A updates object B, and an automation on B (from the latest completed scan of B)
 * updates A. One hop only.
 */
public with sharing class AL_RuleCascadeLoop implements AL_FindingRule {
    public List<AL_Finding__c> evaluate(AL_AnalysisContext ctx) {
        List<AL_Finding__c> findings = new List<AL_Finding__c>();
        Map<String, List<AL_Automation__c>> sourcesByTarget = new Map<String, List<AL_Automation__c>>();
        for (AL_Automation__c a : ctx.automations) {
            if (!a.Is_Active__c) {
                continue;
            }
            for (AL_Object_Action__c act : ctx.actions(a)) {
                String target = act.Target_Object__c;
                if (target == null || target.equalsIgnoreCase(ctx.objectApiName) || (act.Action__c != 'Update' && act.Action__c != 'Create')) {
                    continue;
                }
                String key = target.toLowerCase();
                if (!sourcesByTarget.containsKey(key)) {
                    sourcesByTarget.put(key, new List<AL_Automation__c>());
                }
                sourcesByTarget.get(key).add(a);
            }
        }
        if (sourcesByTarget.isEmpty()) {
            return findings;
        }

        // Latest completed scan of each target object.
        Map<String, Id> latestScan = new Map<String, Id>();
        for (AL_Scan__c s : [
            SELECT Id, Object_API_Name__c
            FROM AL_Scan__c
            WHERE Object_API_Name__c IN :sourcesByTarget.keySet() AND Status__c = 'Complete' AND Id != :ctx.scan.Id
            WITH USER_MODE
            ORDER BY CreatedDate DESC
        ]) {
            String key = s.Object_API_Name__c.toLowerCase();
            if (!latestScan.containsKey(key)) {
                latestScan.put(key, s.Id);
            }
        }
        if (latestScan.isEmpty()) {
            return findings;
        }
        List<AL_Automation__c> remote = [
            SELECT
                Id,
                Label__c,
                Type__c,
                Developer_Name__c,
                Phase__c,
                Scan__r.Object_API_Name__c,
                (SELECT Target_Object__c, Action__c, Confidence__c, Source_Element__c FROM Object_Actions__r)
            FROM AL_Automation__c
            WHERE Scan__c IN :latestScan.values() AND Is_Active__c = TRUE
            WITH USER_MODE
        ];
        Set<String> seen = new Set<String>();
        for (AL_Automation__c b : remote) {
            for (AL_Object_Action__c back : b.Object_Actions__r) {
                if (back.Target_Object__c == null || !back.Target_Object__c.equalsIgnoreCase(ctx.objectApiName)) {
                    continue;
                }
                if (back.Action__c != 'Update' && back.Action__c != 'Create') {
                    continue;
                }
                String other = b.Scan__r.Object_API_Name__c;
                for (AL_Automation__c a : sourcesByTarget.get(other.toLowerCase())) {
                    String key = a.Id + '|' + b.Id;
                    if (!seen.add(key)) {
                        continue;
                    }
                    Boolean likely = back.Confidence__c == 'Likely' || hasLikelyAction(ctx, a, other);
                    String message =
                        ctx.objectApiName +
                        ' → ' +
                        other +
                        ' → ' +
                        ctx.objectApiName +
                        ': recursion risk (' +
                        a.Label__c +
                        ', then ' +
                        b.Label__c +
                        ')';
                    String detail =
                        a.Label__c +
                        ' changes ' +
                        other +
                        ' records, and ' +
                        b.Label__c +
                        ' (scanned on ' +
                        other +
                        ') changes ' +
                        ctx.objectApiName +
                        ' records in ' +
                        back.Source_Element__c +
                        '.\nEach save can start the other again. Add entry criteria that stop the second pass, or a recursion guard in Apex.';
                    findings.add(ctx.newFinding(a, b, null, null, message, detail, likely));
                }
            }
        }
        return findings;
    }

    private static Boolean hasLikelyAction(AL_AnalysisContext ctx, AL_Automation__c a, String target) {
        for (AL_Object_Action__c act : ctx.actions(a)) {
            if (act.Target_Object__c != null && act.Target_Object__c.equalsIgnoreCase(target) && act.Confidence__c == 'Likely') {
                return true;
            }
        }
        return false;
    }
}
