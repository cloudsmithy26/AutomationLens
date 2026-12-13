/**
 * @description Validation rules: active state and fields referenced in the error condition formula (reads only).
 */
public with sharing class AL_ValidationRuleCollector implements AL_Collector {
    public static final String TYPE_VR = 'Validation Rule';

    /**
     * @description Lists the object's validation rules through the Tooling API.
     * @param objectApiName API name of the scanned object
     * @return one source item per rule
     */
    public List<AL_SourceItem> collect(String objectApiName) {
        List<AL_SourceItem> listItems = new List<AL_SourceItem>();
        List<Map<String, Object>> listRows = new AL_ToolingClient()
            .query(
                'SELECT Id, ValidationName, Active, NamespacePrefix, ManageableState, LastModifiedDate, LastModifiedBy.Name ' +
                    'FROM ValidationRule WHERE EntityDefinition.QualifiedApiName = ' +
                    AL_Util.quote(objectApiName)
            );
        for (Map<String, Object> mapRowValuesByField : listRows) {
            String ruleName = (String) mapRowValuesByField.get('ValidationName');
            AL_SourceItem sourceItem = new AL_SourceItem(TYPE_VR, (String) mapRowValuesByField.get('Id'), ruleName, ruleName);
            sourceItem.isActive = mapRowValuesByField.get('Active') == true;
            sourceItem.namespace = (String) mapRowValuesByField.get('NamespacePrefix');
            sourceItem.isManaged =
                String.isNotBlank(sourceItem.namespace) && mapRowValuesByField.get('ManageableState') != 'unmanaged';
            sourceItem.lastModified = AL_CollectorSupport.toDatetime(mapRowValuesByField.get('LastModifiedDate'));
            sourceItem.lastModifiedBy = AL_Json.str(mapRowValuesByField, 'LastModifiedBy.Name');
            listItems.add(sourceItem);
        }
        return listItems;
    }

    /**
     * @description Reads the rule's formula and records the fields it checks.
     * @param sourceItem the rule found by collect()
     * @return the automation and its read touches
     */
    public AL_ParseResult parse(AL_SourceItem sourceItem) {
        AL_ParseResult result = new AL_ParseResult();
        AL_Automation__c automation = sourceItem.newAutomation();
        automation.Events__c = 'Insert;Update';
        AL_Phases.apply(automation, AL_Phases.VALIDATION_RULES);
        automation.Setup_URL__c =
            AL_Util.baseUrl() + '/lightning/setup/ObjectManager/' + sourceItem.objectApiName + '/ValidationRules/' + sourceItem.sourceId + '/view';
        AL_ParseResult.Entry entry = result.add(automation);
        if (sourceItem.isManaged) {
            automation.Parse_Confidence__c = 'Not parsed';
            entry.note('Managed package (' + sourceItem.namespace + '): formula not read.');
            return result;
        }
        Map<String, Object> mapMetadataByKey = new AL_ToolingClient().metadata('ValidationRule', sourceItem.sourceId);
        String formula = AL_Json.str(mapMetadataByKey, 'errorConditionFormula');
        automation.Entry_Condition__c = formula;
        AL_FormulaParser.addReads(entry, sourceItem.objectApiName, formula, 'Error condition formula');
        String errorMessage = AL_Json.str(mapMetadataByKey, 'errorMessage');
        if (errorMessage != null) {
            entry.note('Error message: ' + errorMessage);
        }
        return result;
    }
}
