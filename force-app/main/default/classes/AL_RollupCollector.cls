/**
 * Roll-up summary fields on parent objects that summarize the scanned object.
 * Candidates come from FieldDefinition (SOQL); the summary definition is confirmed with CustomField.Metadata (Tooling).
 */
public with sharing class AL_RollupCollector implements AL_Collector {
    public static final String TYPE_ROLLUP = 'Roll-up Summary';

    /** Standard parents that support roll-ups without a master-detail field on the child. */
    private static final Map<String, List<String>> STANDARD_PARENTS = new Map<String, List<String>>{
        'opportunity' => new List<String>{ 'Account' },
        'opportunitylineitem' => new List<String>{ 'Opportunity' },
        'quotelineitem' => new List<String>{ 'Quote' },
        'campaignmember' => new List<String>{ 'Campaign' },
        'orderitem' => new List<String>{ 'Order' },
        'contract' => new List<String>{ 'Account' }
    };

    public List<AL_SourceItem> collect(String objectApiName) {
        Set<String> parents = AL_Schema.masterDetailParents(objectApiName);
        if (STANDARD_PARENTS.containsKey(objectApiName.toLowerCase())) {
            parents.addAll(STANDARD_PARENTS.get(objectApiName.toLowerCase()));
        }
        List<AL_SourceItem> items = new List<AL_SourceItem>();
        if (parents.isEmpty()) {
            return items;
        }
        List<FieldDefinition> candidates = new List<FieldDefinition>();
        for (String p : parents) {
            candidates.addAll(
                [
                    SELECT QualifiedApiName, Label, DataType, DurableId, EntityDefinition.QualifiedApiName
                    FROM FieldDefinition
                    WHERE EntityDefinition.QualifiedApiName = :p
                ]
            );
        }
        for (FieldDefinition fd : candidates) {
            if (fd.DataType == null || !fd.DataType.startsWith('Roll-Up Summary') || !fd.QualifiedApiName.endsWith('__c')) {
                continue;
            }
            String durable = fd.DurableId == null ? '' : fd.DurableId;
            String fieldId = durable.contains('.') ? durable.substringAfterLast('.') : null;
            String parent = fd.EntityDefinition.QualifiedApiName;
            AL_SourceItem item = new AL_SourceItem(TYPE_ROLLUP, fieldId, parent + '.' + fd.QualifiedApiName, parent + '.' + fd.Label);
            item.put('parent', parent).put('field', fd.QualifiedApiName).put('dataType', fd.DataType);
            items.add(item);
        }
        return items;
    }

    public AL_ParseResult parse(AL_SourceItem item) {
        AL_ParseResult result = new AL_ParseResult();
        String obj = item.objectApiName;
        String parent = item.attr('parent');
        if (item.sourceId == null || !item.sourceId.startsWith('00N')) {
            return result;
        }
        Map<String, Object> md = new AL_ToolingClient().metadata('CustomField', item.sourceId);
        String foreignKey = AL_Json.str(md, 'summaryForeignKey');
        if (foreignKey == null || !foreignKey.toLowerCase().startsWith(obj.toLowerCase() + '.')) {
            return result; // summarizes another child object
        }
        AL_Automation__c a = item.newAutomation();
        a.Events__c = 'Insert;Update;Delete;Undelete';
        AL_Phases.apply(a, AL_Phases.ROLLUP_SUMMARY);
        a.Setup_URL__c = AL_Util.baseUrl() + '/lightning/setup/ObjectManager/' + parent + '/FieldsAndRelationships/' + item.sourceId + '/view';
        String op = AL_Json.str(md, 'summaryOperation');
        String summarized = AL_Json.str(md, 'summarizedField');
        List<String> filters = new List<String>();
        AL_ParseResult.Entry e = result.add(a);
        for (Map<String, Object> f : AL_Json.maps(md, 'summaryFilterItems')) {
            String field = stripObject((String) f.get('field'), obj);
            filters.add(field + ' ' + f.get('operation') + ' \'' + f.get('value') + '\'');
            e.touchPath(obj, field, 'Read', 'Certain', 'Roll-up filter', null);
        }
        a.Entry_Condition__c =
            (op == null ? '' : op.toUpperCase()) +
            (summarized == null ? ' of records' : ' of ' + stripObject(summarized, obj)) +
            ' into ' +
            item.developerName +
            (filters.isEmpty() ? '' : ' where ' + String.join(filters, ' AND '));
        if (summarized != null) {
            e.touchPath(obj, stripObject(summarized, obj), 'Read', 'Certain', 'Summarized field', null);
        }
        e.touch(parent, item.attr('field'), 'Write', 'Certain', item.developerName, op, false);
        e.action(parent, 'Update', 'Certain', item.developerName);
        return result;
    }

    private static String stripObject(String field, String obj) {
        if (field != null && field.toLowerCase().startsWith(obj.toLowerCase() + '.')) {
            return field.substring(obj.length() + 1);
        }
        return field;
    }
}
