/** Assignment rules (Lead and Case only). They write OwnerId. */
public with sharing class AL_AssignmentRuleCollector implements AL_Collector {
    public static final String TYPE_ASSIGN = 'Assignment Rule';

    public List<AL_SourceItem> collect(String objectApiName) {
        List<AL_SourceItem> items = new List<AL_SourceItem>();
        if (objectApiName != 'Lead' && objectApiName != 'Case') {
            return items;
        }
        for (AssignmentRule r : [
            SELECT Id, Name, Active, LastModifiedDate, LastModifiedBy.Name
            FROM AssignmentRule
            WHERE SobjectType = :objectApiName
            ORDER BY Name
        ]) {
            AL_SourceItem item = new AL_SourceItem(TYPE_ASSIGN, r.Id, r.Name, r.Name);
            item.isActive = r.Active;
            item.lastModified = r.LastModifiedDate;
            item.lastModifiedBy = r.LastModifiedBy?.Name;
            items.add(item);
        }
        return items;
    }

    public AL_ParseResult parse(AL_SourceItem item) {
        AL_ParseResult result = new AL_ParseResult();
        AL_Automation__c a = item.newAutomation();
        a.Events__c = 'Insert;Update';
        AL_Phases.apply(a, AL_Phases.ASSIGNMENT_RULES);
        a.Setup_URL__c = AL_Util.baseUrl() + '/lightning/setup/' + (item.objectApiName == 'Lead' ? 'LeadRules' : 'CaseRules') + '/home';
        a.Entry_Condition__c = 'Runs when the save requests assignment rules (for example the "Assign using active assignment rule" checkbox or DMLOptions).';
        result.add(a).write(item.objectApiName, 'OwnerId', 'Certain', 'Rule entries', 'Owner from matching rule entry');
        return result;
    }
}
