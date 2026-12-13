/**
 * @description Assignment rules (Lead and Case only). They write OwnerId.
 */
public with sharing class AL_AssignmentRuleCollector implements AL_Collector {
    public static final String TYPE_ASSIGN = 'Assignment Rule';

    /**
     * @description Lists the assignment rules for Lead or Case.
     * @param objectApiName API name of the scanned object
     * @return one source item per rule; empty for other objects
     */
    public List<AL_SourceItem> collect(String objectApiName) {
        List<AL_SourceItem> listItems = new List<AL_SourceItem>();
        if (objectApiName != 'Lead' && objectApiName != 'Case') {
            return listItems;
        }
        // Setup metadata is read in system mode: scanning is gated by the AutomationLens permission sets,
        // and scan users do not need View Setup.
        for (AssignmentRule assignmentRule : [
            SELECT Id, Name, Active, LastModifiedDate, LastModifiedBy.Name
            FROM AssignmentRule
            WHERE SobjectType = :objectApiName
            ORDER BY Name
        ]) {
            AL_SourceItem sourceItem = new AL_SourceItem(TYPE_ASSIGN, assignmentRule.Id, assignmentRule.Name, assignmentRule.Name);
            sourceItem.isActive = assignmentRule.Active;
            sourceItem.lastModified = assignmentRule.LastModifiedDate;
            sourceItem.lastModifiedBy = assignmentRule.LastModifiedBy?.Name;
            listItems.add(sourceItem);
        }
        return listItems;
    }

    /**
     * @description Builds the automation row for one assignment rule, which writes OwnerId.
     * @param sourceItem the rule found by collect()
     * @return the parsed automation and its OwnerId write
     */
    public AL_ParseResult parse(AL_SourceItem sourceItem) {
        AL_ParseResult result = new AL_ParseResult();
        AL_Automation__c automation = sourceItem.newAutomation();
        automation.Events__c = 'Insert;Update';
        AL_Phases.apply(automation, AL_Phases.ASSIGNMENT_RULES);
        automation.Setup_URL__c =
            AL_Util.baseUrl() + '/lightning/setup/' + (sourceItem.objectApiName == 'Lead' ? 'LeadRules' : 'CaseRules') + '/home';
        automation.Entry_Condition__c = 'Runs when the save requests assignment rules (for example the "Assign using active assignment rule" checkbox or DMLOptions).';
        result.add(automation).write(sourceItem.objectApiName, 'OwnerId', 'Certain', 'Rule entries', 'Owner from matching rule entry');
        return result;
    }
}
