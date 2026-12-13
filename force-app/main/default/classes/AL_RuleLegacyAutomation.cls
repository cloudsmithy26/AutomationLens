/**
 * @description LEGACY_AUTOMATION: active Process Builder processes or workflow rules exist. One summary finding per scan.
 */
public with sharing class AL_RuleLegacyAutomation implements AL_FindingRule {
    /**
     * @description Raises one finding listing every active Process Builder process and workflow rule.
     * @param analysisContext the scan being analysed
     * @return one finding, or none when there is no legacy automation
     */
    public List<AL_Finding__c> evaluate(AL_AnalysisContext analysisContext) {
        List<AL_Finding__c> listFindings = new List<AL_Finding__c>();
        List<AL_Automation__c> listProcesses = new List<AL_Automation__c>();
        List<AL_Automation__c> listWorkflows = new List<AL_Automation__c>();
        for (AL_Automation__c automation : analysisContext.listAutomations) {
            if (!automation.Is_Active__c || automation.Is_Managed__c) {
                continue;
            }
            if (automation.Type__c == 'Process Builder') {
                listProcesses.add(automation);
            } else if (automation.Type__c == 'Workflow Rule') {
                listWorkflows.add(automation);
            }
        }
        if (listProcesses.isEmpty() && listWorkflows.isEmpty()) {
            return listFindings;
        }
        List<String> listMessageParts = new List<String>();
        if (!listProcesses.isEmpty()) {
            listMessageParts.add(
                listProcesses.size() + (listProcesses.size() == 1 ? ' Process Builder' : ' Process Builder processes')
            );
        }
        if (!listWorkflows.isEmpty()) {
            listMessageParts.add(listWorkflows.size() + (listWorkflows.size() == 1 ? ' workflow rule' : ' workflow rules'));
        }
        String message = String.join(listMessageParts, ' and ') + ' to migrate to Flow';
        List<String> listNames = new List<String>();
        for (AL_Automation__c process : listProcesses) {
            listNames.add('- Process Builder: ' + process.Label__c);
        }
        for (AL_Automation__c workflow : listWorkflows) {
            listNames.add('- Workflow rule: ' + workflow.Label__c);
        }
        String detail =
            'Salesforce has retired Process Builder and workflow rules in favour of Flow.\n' +
            String.join(listNames, '\n') +
            '\nUse the Migrate to Flow tool in Setup, then check the field write map for fields these also write.';
        List<AL_Automation__c> listLegacy = new List<AL_Automation__c>(listProcesses);
        listLegacy.addAll(listWorkflows);
        listFindings.add(
            analysisContext.newFinding(listLegacy[0], listLegacy.size() > 1 ? listLegacy[1] : null, null, null, message, detail, false)
        );
        return listFindings;
    }
}
