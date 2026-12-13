/** Duplicate rules for the object: name and active state. No field touches. */
public with sharing class AL_DuplicateRuleCollector implements AL_Collector {
    public static final String TYPE_DUP = 'Duplicate Rule';

    public List<AL_SourceItem> collect(String objectApiName) {
        List<AL_SourceItem> items = new List<AL_SourceItem>();
        for (DuplicateRule d : [
            SELECT Id, DeveloperName, MasterLabel, IsActive, NamespacePrefix, LastModifiedDate, LastModifiedBy.Name
            FROM DuplicateRule
            WHERE SobjectType = :objectApiName
            ORDER BY MasterLabel
        ]) {
            AL_SourceItem item = new AL_SourceItem(TYPE_DUP, d.Id, d.DeveloperName, d.MasterLabel);
            item.isActive = d.IsActive;
            item.namespace = d.NamespacePrefix;
            item.lastModified = d.LastModifiedDate;
            item.lastModifiedBy = d.LastModifiedBy?.Name;
            items.add(item);
        }
        return items;
    }

    public AL_ParseResult parse(AL_SourceItem item) {
        AL_ParseResult result = new AL_ParseResult();
        AL_Automation__c a = item.newAutomation();
        a.Events__c = 'Insert;Update';
        AL_Phases.apply(a, AL_Phases.DUPLICATE_RULES);
        a.Setup_URL__c = AL_Util.baseUrl() + '/lightning/setup/DuplicateRules/home';
        a.Entry_Condition__c = 'Runs on create and edit; can block the save or alert.';
        result.add(a);
        return result;
    }
}
