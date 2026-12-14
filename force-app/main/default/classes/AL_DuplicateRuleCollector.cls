/**
 * @description Duplicate rules for the object: name and active state. No field touches.
 */
public with sharing class AL_DuplicateRuleCollector implements AL_Collector {
    public static final String TYPE_DUP = 'Duplicate Rule';

    /**
     * @description Lists the object's duplicate rules.
     * @param objectApiName API name of the scanned object
     * @return one source item per duplicate rule
     */
    public List<AL_SourceItem> collect(String objectApiName) {
        List<AL_SourceItem> listItems = new List<AL_SourceItem>();
        // Setup metadata is read in system mode: scanning is gated by the AutomationLens permission sets,
        // and scan users do not need View Setup.
        for (DuplicateRule duplicateRule : [
            SELECT Id, DeveloperName, MasterLabel, IsActive, NamespacePrefix, LastModifiedDate, LastModifiedBy.Name
            FROM DuplicateRule
            WHERE SobjectType = :objectApiName
            ORDER BY MasterLabel
        ]) {
            AL_SourceItem sourceItem = new AL_SourceItem(
                TYPE_DUP,
                duplicateRule.Id,
                duplicateRule.DeveloperName,
                duplicateRule.MasterLabel
            );
            sourceItem.isActive = duplicateRule.IsActive;
            sourceItem.namespace = duplicateRule.NamespacePrefix;
            sourceItem.lastModified = duplicateRule.LastModifiedDate;
            sourceItem.lastModifiedBy = duplicateRule.LastModifiedBy?.Name;
            listItems.add(sourceItem);
        }
        return listItems;
    }

    /**
     * @description Builds the automation row for one duplicate rule.
     * @param sourceItem the rule found by collect()
     * @return the parsed automation
     */
    public AL_ParseResult parse(AL_SourceItem sourceItem) {
        AL_ParseResult result = new AL_ParseResult();
        AL_Automation__c automation = sourceItem.newAutomation();
        automation.Events__c = 'Insert;Update';
        AL_Phases.apply(automation, AL_Phases.DUPLICATE_RULES);
        automation.Setup_URL__c = AL_Util.baseUrl() + '/lightning/setup/DuplicateRules/home';
        automation.Entry_Condition__c = 'Runs on create and edit; can block the save or alert.';
        result.add(automation);
        return result;
    }
}
