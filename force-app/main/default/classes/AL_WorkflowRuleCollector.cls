/**
 * @description Workflow rules: criteria fields are reads, field updates are writes (with the value or formula),
 * outbound messages and tasks are object actions.
 */
public with sharing class AL_WorkflowRuleCollector implements AL_Collector {
    public static final String TYPE_WF = 'Workflow Rule';

    /**
     * @description Lists the object's workflow rules, with the Ids of all its field updates.
     * @param objectApiName API name of the scanned object
     * @return one source item per rule
     */
    public List<AL_SourceItem> collect(String objectApiName) {
        String tableIdList = AL_Util.inList(AL_Schema.tableEnumOrIds(objectApiName));
        AL_ToolingClient toolingClient = new AL_ToolingClient();
        List<Map<String, Object>> listRules = toolingClient.query(
            'SELECT Id, Name, TableEnumOrId, NamespacePrefix, ManageableState, LastModifiedDate, LastModifiedBy.Name ' +
                'FROM WorkflowRule WHERE TableEnumOrId IN ' +
                tableIdList
        );
        List<AL_SourceItem> listItems = new List<AL_SourceItem>();
        if (listRules.isEmpty()) {
            return listItems;
        }
        Map<String, String> mapFieldUpdateIdsByName = new Map<String, String>();
        for (Map<String, Object> mapFieldUpdateByField : toolingClient.query(
            'SELECT Id, Name FROM WorkflowFieldUpdate WHERE SourceTableEnumOrId IN ' + tableIdList
        )) {
            mapFieldUpdateIdsByName.put(((String) mapFieldUpdateByField.get('Name')).toLowerCase(), (String) mapFieldUpdateByField.get('Id'));
        }
        String fieldUpdateJson = JSON.serialize(mapFieldUpdateIdsByName);
        for (Map<String, Object> mapRuleByField : listRules) {
            String ruleName = (String) mapRuleByField.get('Name');
            AL_SourceItem sourceItem = new AL_SourceItem(TYPE_WF, (String) mapRuleByField.get('Id'), ruleName, ruleName);
            sourceItem.namespace = (String) mapRuleByField.get('NamespacePrefix');
            sourceItem.isManaged = String.isNotBlank(sourceItem.namespace) && mapRuleByField.get('ManageableState') != 'unmanaged';
            sourceItem.lastModified = AL_CollectorSupport.toDatetime(mapRuleByField.get('LastModifiedDate'));
            sourceItem.lastModifiedBy = AL_Json.str(mapRuleByField, 'LastModifiedBy.Name');
            sourceItem.put('fieldUpdates', fieldUpdateJson);
            listItems.add(sourceItem);
        }
        return listItems;
    }

    /**
     * @description Reads the rule's criteria and actions.
     * @param sourceItem the rule found by collect()
     * @return the automation with its reads, writes and actions
     */
    public AL_ParseResult parse(AL_SourceItem sourceItem) {
        AL_ParseResult result = new AL_ParseResult();
        AL_Automation__c automation = sourceItem.newAutomation();
        AL_Phases.apply(automation, AL_Phases.WORKFLOW_RULES);
        automation.Setup_URL__c = AL_Util.baseUrl() + '/lightning/setup/WorkflowRules/page?address=%2F' + sourceItem.sourceId;
        automation.Events__c = 'Insert;Update';
        AL_ParseResult.Entry entry = result.add(automation);
        if (sourceItem.isManaged) {
            automation.Parse_Confidence__c = 'Not parsed';
            entry.note('Managed package (' + sourceItem.namespace + '): contents are hidden.');
            return result;
        }
        String objectName = sourceItem.objectApiName;
        AL_ToolingClient toolingClient = new AL_ToolingClient();
        Map<String, Object> mapMetadataByKey = toolingClient.metadata('WorkflowRule', sourceItem.sourceId);
        automation.Is_Active__c = AL_Json.bool(mapMetadataByKey, 'active');
        automation.Events__c = 'onCreateOnly'.equals(AL_Json.str(mapMetadataByKey, 'triggerType')) ? 'Insert' : 'Insert;Update';

        // Criteria
        List<String> listConditions = new List<String>();
        for (Map<String, Object> mapCriteriaByKey : AL_Json.maps(mapMetadataByKey, 'criteriaItems')) {
            String field = stripObject((String) mapCriteriaByKey.get('field'), objectName);
            listConditions.add(
                field +
                    ' ' +
                    mapCriteriaByKey.get('operation') +
                    ' ' +
                    (mapCriteriaByKey.get('value') == null ? '' : '\'' + mapCriteriaByKey.get('value') + '\'')
            );
            entry.touchPath(objectName, field, 'Read', 'Certain', 'Rule criteria', null);
        }
        String formula = AL_Json.str(mapMetadataByKey, 'formula');
        if (String.isNotBlank(formula)) {
            automation.Entry_Condition__c = formula;
            AL_FormulaParser.addReads(entry, objectName, formula, 'Rule criteria');
        } else if (!listConditions.isEmpty()) {
            String booleanFilter = AL_Json.str(mapMetadataByKey, 'booleanFilter');
            automation.Entry_Condition__c = booleanFilter == null
                ? String.join(listConditions, ' AND ')
                : 'Custom logic ' + booleanFilter + ': ' + String.join(listConditions, '; ');
        }
        if (AL_Json.str(mapMetadataByKey, 'triggerType') == 'onCreateOrTriggeringUpdate') {
            automation.Entry_Condition__c = AL_Util.appendLine(
                automation.Entry_Condition__c,
                '(created, and every time edited to subsequently meet criteria)',
                32000
            );
        }

        // Actions, immediate and time-dependent
        Map<String, String> mapFieldUpdateIdsByName = sourceItem.attr('fieldUpdates') == null
            ? new Map<String, String>()
            : (Map<String, String>) JSON.deserialize(sourceItem.attr('fieldUpdates'), Map<String, String>.class);
        List<Map<String, Object>> listActions = AL_Json.maps(mapMetadataByKey, 'actions');
        for (Map<String, Object> mapTimeTriggerByKey : AL_Json.maps(mapMetadataByKey, 'workflowTimeTriggers')) {
            for (Map<String, Object> mapActionByKey : AL_Json.maps(mapTimeTriggerByKey, 'actions')) {
                mapActionByKey.put(
                    'timeTrigger',
                    mapTimeTriggerByKey.get('timeLength') +
                        ' ' +
                        mapTimeTriggerByKey.get('workflowTimeTriggerUnit') +
                        ' from ' +
                        mapTimeTriggerByKey.get('offsetFromField')
                );
                listActions.add(mapActionByKey);
            }
        }
        for (Map<String, Object> mapActionByKey : listActions) {
            String actionName = (String) mapActionByKey.get('name');
            String actionType = (String) mapActionByKey.get('type');
            String source = actionName + (mapActionByKey.get('timeTrigger') == null ? '' : ' (time trigger: ' + mapActionByKey.get('timeTrigger') + ')');
            if (actionType == 'FieldUpdate') {
                handleFieldUpdate(entry, toolingClient, objectName, actionName, source, mapFieldUpdateIdsByName);
            } else if (actionType == 'OutboundMessage') {
                entry.action('External system', 'Outbound Message', 'Certain', source);
            } else if (actionType == 'Task') {
                entry.action('Task', 'Create', 'Certain', source);
            } else if (actionType == 'Alert') {
                entry.note('Sends email alert ' + actionName + '.');
            }
        }
        return result;
    }

    /**
     * Reads one field update. Tooling queries that return Metadata accept one record per query,
     * so each field update is its own callout; a rule has only a few.
     */
    private void handleFieldUpdate(
        AL_ParseResult.Entry entry,
        AL_ToolingClient toolingClient,
        String objectName,
        String actionName,
        String source,
        Map<String, String> mapFieldUpdateIdsByName
    ) {
        String fieldUpdateId = mapFieldUpdateIdsByName.get(actionName == null ? '' : actionName.toLowerCase());
        if (fieldUpdateId == null && actionName != null) {
            fieldUpdateId = mapFieldUpdateIdsByName.get(actionName.replace('_', ' ').toLowerCase());
        }
        if (fieldUpdateId == null) {
            entry.note('Field update ' + actionName + ' not found.');
            return;
        }
        Map<String, Object> mapFieldUpdateByKey = toolingClient.metadata('WorkflowFieldUpdate', fieldUpdateId);
        String field = AL_Json.str(mapFieldUpdateByKey, 'field');
        String targetObject = AL_Json.str(mapFieldUpdateByKey, 'targetObject');
        if (String.isNotBlank(targetObject) && !targetObject.equalsIgnoreCase(objectName)) {
            AL_Schema.Resolved parentField = AL_Schema.resolvePath(objectName, targetObject + '.Id');
            entry.action(parentField == null || parentField.unknown ? targetObject : parentField.objectName, 'Update', 'Certain', source);
            return;
        }
        entry.touchPath(objectName, field, 'Write', 'Certain', source, fieldUpdateValue(mapFieldUpdateByKey));
    }

    private static String fieldUpdateValue(Map<String, Object> mapFieldUpdateByKey) {
        String operation = AL_Json.str(mapFieldUpdateByKey, 'operation');
        switch on operation {
            when 'Literal' {
                return AL_Json.str(mapFieldUpdateByKey, 'literalValue');
            }
            when 'Formula' {
                return AL_Json.str(mapFieldUpdateByKey, 'formula');
            }
            when 'Null' {
                return 'null';
            }
            when 'LookupValue' {
                return AL_Json.str(mapFieldUpdateByKey, 'lookupValue');
            }
            when 'NextValue' {
                return 'Next picklist value';
            }
            when 'PreviousValue' {
                return 'Previous picklist value';
            }
            when else {
                return operation;
            }
        }
    }

    private static String stripObject(String field, String objectName) {
        if (field != null && field.toLowerCase().startsWith(objectName.toLowerCase() + '.')) {
            return field.substring(objectName.length() + 1);
        }
        return field;
    }
}
