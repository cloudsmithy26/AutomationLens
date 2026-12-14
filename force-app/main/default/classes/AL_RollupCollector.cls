/**
 * @description Roll-up summary fields on parent objects that summarize the scanned object.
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

    /**
     * @description Lists roll-up summary fields on the object's parents.
     * @param objectApiName API name of the scanned (child) object
     * @return one source item per candidate roll-up field
     */
    public List<AL_SourceItem> collect(String objectApiName) {
        Set<String> setParents = AL_Schema.masterDetailParents(objectApiName);
        if (STANDARD_PARENTS.containsKey(objectApiName.toLowerCase())) {
            setParents.addAll(STANDARD_PARENTS.get(objectApiName.toLowerCase()));
        }
        List<AL_SourceItem> listItems = new List<AL_SourceItem>();
        if (setParents.isEmpty()) {
            return listItems;
        }
        List<FieldDefinition> listCandidates = new List<FieldDefinition>();
        // FieldDefinition only accepts "=" on EntityDefinition, so this is one query per parent.
        // A child has few parents (master-detail fields plus the standard ones above).
        for (String parentObject : setParents) {
            listCandidates.addAll(
                [
                    SELECT QualifiedApiName, Label, DataType, DurableId, EntityDefinition.QualifiedApiName
                    FROM FieldDefinition
                    WHERE EntityDefinition.QualifiedApiName = :parentObject
                ]
            );
        }
        for (FieldDefinition fieldDefinition : listCandidates) {
            if (
                fieldDefinition.DataType == null ||
                !fieldDefinition.DataType.startsWith('Roll-Up Summary') ||
                !fieldDefinition.QualifiedApiName.endsWith('__c')
            ) {
                continue;
            }
            String durableId = fieldDefinition.DurableId == null ? '' : fieldDefinition.DurableId;
            String fieldId = durableId.contains('.') ? durableId.substringAfterLast('.') : null;
            String parentObject = fieldDefinition.EntityDefinition.QualifiedApiName;
            AL_SourceItem sourceItem = new AL_SourceItem(
                TYPE_ROLLUP,
                fieldId,
                parentObject + '.' + fieldDefinition.QualifiedApiName,
                parentObject + '.' + fieldDefinition.Label
            );
            sourceItem.put('parent', parentObject).put('field', fieldDefinition.QualifiedApiName).put('dataType', fieldDefinition.DataType);
            listItems.add(sourceItem);
        }
        return listItems;
    }

    /**
     * @description Confirms the roll-up summarizes the scanned object and records what it reads and writes.
     * @param sourceItem the roll-up field found by collect()
     * @return the automation, or an empty result when the roll-up summarizes another child
     */
    public AL_ParseResult parse(AL_SourceItem sourceItem) {
        AL_ParseResult result = new AL_ParseResult();
        String childObject = sourceItem.objectApiName;
        String parentObject = sourceItem.attr('parent');
        if (sourceItem.sourceId == null || !sourceItem.sourceId.startsWith('00N')) {
            return result;
        }
        Map<String, Object> mapMetadataByKey = new AL_ToolingClient().metadata('CustomField', sourceItem.sourceId);
        String foreignKey = AL_Json.str(mapMetadataByKey, 'summaryForeignKey');
        if (foreignKey == null || !foreignKey.toLowerCase().startsWith(childObject.toLowerCase() + '.')) {
            return result; // summarizes another child object
        }
        AL_Automation__c automation = sourceItem.newAutomation();
        automation.Events__c = 'Insert;Update;Delete;Undelete';
        AL_Phases.apply(automation, AL_Phases.ROLLUP_SUMMARY);
        automation.Setup_URL__c =
            AL_Util.baseUrl() + '/lightning/setup/ObjectManager/' + parentObject + '/FieldsAndRelationships/' + sourceItem.sourceId + '/view';
        String summaryOperation = AL_Json.str(mapMetadataByKey, 'summaryOperation');
        String summarizedField = AL_Json.str(mapMetadataByKey, 'summarizedField');
        List<String> listFilters = new List<String>();
        AL_ParseResult.Entry entry = result.add(automation);
        for (Map<String, Object> mapFilterValuesByKey : AL_Json.maps(mapMetadataByKey, 'summaryFilterItems')) {
            String field = stripObject((String) mapFilterValuesByKey.get('field'), childObject);
            listFilters.add(field + ' ' + mapFilterValuesByKey.get('operation') + ' \'' + mapFilterValuesByKey.get('value') + '\'');
            entry.touchPath(childObject, field, 'Read', 'Certain', 'Roll-up filter', null);
        }
        automation.Entry_Condition__c =
            (summaryOperation == null ? '' : summaryOperation.toUpperCase()) +
            (summarizedField == null ? ' of records' : ' of ' + stripObject(summarizedField, childObject)) +
            ' into ' +
            sourceItem.developerName +
            (listFilters.isEmpty() ? '' : ' where ' + String.join(listFilters, ' AND '));
        if (summarizedField != null) {
            entry.touchPath(childObject, stripObject(summarizedField, childObject), 'Read', 'Certain', 'Summarized field', null);
        }
        entry.touch(parentObject, sourceItem.attr('field'), 'Write', 'Certain', sourceItem.developerName, summaryOperation, false);
        entry.action(parentObject, 'Update', 'Certain', sourceItem.developerName);
        return result;
    }

    private static String stripObject(String field, String objectName) {
        if (field != null && field.toLowerCase().startsWith(objectName.toLowerCase() + '.')) {
            return field.substring(objectName.length() + 1);
        }
        return field;
    }
}
