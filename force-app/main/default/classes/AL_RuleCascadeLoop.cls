/**
 * @description CASCADE_LOOP: an automation on A updates object B, and an automation on B (from the latest
 * completed scan of B) updates A. One hop only.
 */
public with sharing class AL_RuleCascadeLoop implements AL_FindingRule {
    /**
     * @description Finds A → B → A update loops using the latest completed scan of each target object.
     * @param analysisContext the scan being analysed
     * @return one finding per pair of automations that can trigger each other
     */
    public List<AL_Finding__c> evaluate(AL_AnalysisContext analysisContext) {
        List<AL_Finding__c> listFindings = new List<AL_Finding__c>();
        Map<String, List<AL_Automation__c>> mapSourcesByTarget = new Map<String, List<AL_Automation__c>>();
        for (AL_Automation__c automation : analysisContext.listAutomations) {
            if (!automation.Is_Active__c) {
                continue;
            }
            for (AL_Object_Action__c objectAction : analysisContext.actions(automation)) {
                String target = objectAction.Target_Object__c;
                if (
                    target == null ||
                    target.equalsIgnoreCase(analysisContext.objectApiName) ||
                    (objectAction.Action__c != 'Update' && objectAction.Action__c != 'Create')
                ) {
                    continue;
                }
                String targetKey = target.toLowerCase();
                if (!mapSourcesByTarget.containsKey(targetKey)) {
                    mapSourcesByTarget.put(targetKey, new List<AL_Automation__c>());
                }
                mapSourcesByTarget.get(targetKey).add(automation);
            }
        }
        if (mapSourcesByTarget.isEmpty()) {
            return listFindings;
        }

        // Latest completed scan of each target object.
        Map<String, Id> mapLatestScanIdsByObject = new Map<String, Id>();
        for (AL_Scan__c targetScan : [
            SELECT Id, Object_API_Name__c
            FROM AL_Scan__c
            WHERE Object_API_Name__c IN :mapSourcesByTarget.keySet() AND Status__c = 'Complete' AND Id != :analysisContext.scan.Id
            WITH USER_MODE
            ORDER BY CreatedDate DESC
        ]) {
            String objectKey = targetScan.Object_API_Name__c.toLowerCase();
            if (!mapLatestScanIdsByObject.containsKey(objectKey)) {
                mapLatestScanIdsByObject.put(objectKey, targetScan.Id);
            }
        }
        if (mapLatestScanIdsByObject.isEmpty()) {
            return listFindings;
        }
        List<AL_Automation__c> listRemoteAutomations = [
            SELECT
                Id,
                Label__c,
                Type__c,
                Developer_Name__c,
                Phase__c,
                Scan__r.Object_API_Name__c,
                (SELECT Target_Object__c, Action__c, Confidence__c, Source_Element__c FROM Object_Actions__r)
            FROM AL_Automation__c
            WHERE Scan__c IN :mapLatestScanIdsByObject.values() AND Is_Active__c = TRUE
            WITH USER_MODE
        ];
        Set<String> setSeenPairs = new Set<String>();
        for (AL_Automation__c remoteAutomation : listRemoteAutomations) {
            for (AL_Object_Action__c backAction : remoteAutomation.Object_Actions__r) {
                if (backAction.Target_Object__c == null || !backAction.Target_Object__c.equalsIgnoreCase(analysisContext.objectApiName)) {
                    continue;
                }
                if (backAction.Action__c != 'Update' && backAction.Action__c != 'Create') {
                    continue;
                }
                String otherObject = remoteAutomation.Scan__r.Object_API_Name__c;
                for (AL_Automation__c sourceAutomation : mapSourcesByTarget.get(otherObject.toLowerCase())) {
                    if (!setSeenPairs.add(sourceAutomation.Id + '|' + remoteAutomation.Id)) {
                        continue;
                    }
                    Boolean isLikely =
                        backAction.Confidence__c == 'Likely' || hasLikelyAction(analysisContext, sourceAutomation, otherObject);
                    String message =
                        analysisContext.objectApiName +
                        ' → ' +
                        otherObject +
                        ' → ' +
                        analysisContext.objectApiName +
                        ': recursion risk (' +
                        sourceAutomation.Label__c +
                        ', then ' +
                        remoteAutomation.Label__c +
                        ')';
                    String detail =
                        sourceAutomation.Label__c +
                        ' changes ' +
                        otherObject +
                        ' records, and ' +
                        remoteAutomation.Label__c +
                        ' (scanned on ' +
                        otherObject +
                        ') changes ' +
                        analysisContext.objectApiName +
                        ' records in ' +
                        backAction.Source_Element__c +
                        '.\nEach save can start the other again. Add entry criteria that stop the second pass, or a recursion guard in Apex.';
                    listFindings.add(analysisContext.newFinding(sourceAutomation, remoteAutomation, null, null, message, detail, isLikely));
                }
            }
        }
        return listFindings;
    }

    private static Boolean hasLikelyAction(AL_AnalysisContext analysisContext, AL_Automation__c automation, String target) {
        for (AL_Object_Action__c objectAction : analysisContext.actions(automation)) {
            if (
                objectAction.Target_Object__c != null &&
                objectAction.Target_Object__c.equalsIgnoreCase(target) &&
                objectAction.Confidence__c == 'Likely'
            ) {
                return true;
            }
        }
        return false;
    }
}
