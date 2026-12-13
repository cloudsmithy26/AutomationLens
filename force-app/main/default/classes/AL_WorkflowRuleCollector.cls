/**
 * Workflow rules: criteria fields are reads, field updates are writes (with the value or formula),
 * outbound messages and tasks are object actions.
 */
public with sharing class AL_WorkflowRuleCollector implements AL_Collector {
    public static final String TYPE_WF = 'Workflow Rule';

    public List<AL_SourceItem> collect(String objectApiName) {
        String tableIds = AL_Util.inList(AL_Schema.tableEnumOrIds(objectApiName));
        AL_ToolingClient client = new AL_ToolingClient();
        List<Map<String, Object>> rules = client.query(
            'SELECT Id, Name, TableEnumOrId, NamespacePrefix, ManageableState, LastModifiedDate, LastModifiedBy.Name ' +
                'FROM WorkflowRule WHERE TableEnumOrId IN ' +
                tableIds
        );
        List<AL_SourceItem> items = new List<AL_SourceItem>();
        if (rules.isEmpty()) {
            return items;
        }
        Map<String, String> fieldUpdates = new Map<String, String>();
        for (Map<String, Object> fu : client.query('SELECT Id, Name FROM WorkflowFieldUpdate WHERE SourceTableEnumOrId IN ' + tableIds)) {
            fieldUpdates.put(((String) fu.get('Name')).toLowerCase(), (String) fu.get('Id'));
        }
        String fieldUpdateJson = JSON.serialize(fieldUpdates);
        for (Map<String, Object> r : rules) {
            AL_SourceItem item = new AL_SourceItem(TYPE_WF, (String) r.get('Id'), (String) r.get('Name'), (String) r.get('Name'));
            item.namespace = (String) r.get('NamespacePrefix');
            item.isManaged = String.isNotBlank(item.namespace) && r.get('ManageableState') != 'unmanaged';
            item.lastModified = AL_CollectorSupport.toDatetime(r.get('LastModifiedDate'));
            item.lastModifiedBy = AL_Json.str(r, 'LastModifiedBy.Name');
            item.put('fieldUpdates', fieldUpdateJson);
            items.add(item);
        }
        return items;
    }

    public AL_ParseResult parse(AL_SourceItem item) {
        AL_ParseResult result = new AL_ParseResult();
        AL_Automation__c a = item.newAutomation();
        AL_Phases.apply(a, AL_Phases.WORKFLOW_RULES);
        a.Setup_URL__c = AL_Util.baseUrl() + '/lightning/setup/WorkflowRules/page?address=%2F' + item.sourceId;
        a.Events__c = 'Insert;Update';
        AL_ParseResult.Entry e = result.add(a);
        if (item.isManaged) {
            a.Parse_Confidence__c = 'Not parsed';
            e.note('Managed package (' + item.namespace + '): contents are hidden.');
            return result;
        }
        String obj = item.objectApiName;
        AL_ToolingClient client = new AL_ToolingClient();
        Map<String, Object> md = client.metadata('WorkflowRule', item.sourceId);
        a.Is_Active__c = AL_Json.bool(md, 'active');
        a.Events__c = 'onCreateOnly'.equals(AL_Json.str(md, 'triggerType')) ? 'Insert' : 'Insert;Update';

        // Criteria
        List<String> conds = new List<String>();
        for (Map<String, Object> ci : AL_Json.maps(md, 'criteriaItems')) {
            String field = stripObject((String) ci.get('field'), obj);
            conds.add(field + ' ' + ci.get('operation') + ' ' + (ci.get('value') == null ? '' : '\'' + ci.get('value') + '\''));
            e.touchPath(obj, field, 'Read', 'Certain', 'Rule criteria', null);
        }
        String formula = AL_Json.str(md, 'formula');
        if (String.isNotBlank(formula)) {
            a.Entry_Condition__c = formula;
            AL_FormulaParser.addReads(e, obj, formula, 'Rule criteria');
        } else if (!conds.isEmpty()) {
            String logic = AL_Json.str(md, 'booleanFilter');
            a.Entry_Condition__c = logic == null ? String.join(conds, ' AND ') : 'Custom logic ' + logic + ': ' + String.join(conds, '; ');
        }
        String triggerType = AL_Json.str(md, 'triggerType');
        if (triggerType == 'onCreateOrTriggeringUpdate') {
            a.Entry_Condition__c = AL_Util.appendLine(a.Entry_Condition__c, '(created, and every time edited to subsequently meet criteria)', 32000);
        }

        // Actions, immediate and time-dependent
        Map<String, String> fieldUpdates = item.attr('fieldUpdates') == null
            ? new Map<String, String>()
            : (Map<String, String>) JSON.deserialize(item.attr('fieldUpdates'), Map<String, String>.class);
        List<Map<String, Object>> actions = AL_Json.maps(md, 'actions');
        for (Map<String, Object> tt : AL_Json.maps(md, 'workflowTimeTriggers')) {
            for (Map<String, Object> act : AL_Json.maps(tt, 'actions')) {
                act.put('timeTrigger', tt.get('timeLength') + ' ' + tt.get('workflowTimeTriggerUnit') + ' from ' + tt.get('offsetFromField'));
                actions.add(act);
            }
        }
        for (Map<String, Object> act : actions) {
            String name = (String) act.get('name');
            String type = (String) act.get('type');
            String source = name + (act.get('timeTrigger') == null ? '' : ' (time trigger: ' + act.get('timeTrigger') + ')');
            if (type == 'FieldUpdate') {
                handleFieldUpdate(e, client, obj, name, source, fieldUpdates);
            } else if (type == 'OutboundMessage') {
                e.action('External system', 'Outbound Message', 'Certain', source);
            } else if (type == 'Task') {
                e.action('Task', 'Create', 'Certain', source);
            } else if (type == 'Alert') {
                e.note('Sends email alert ' + name + '.');
            }
        }
        return result;
    }

    private void handleFieldUpdate(
        AL_ParseResult.Entry e,
        AL_ToolingClient client,
        String obj,
        String name,
        String source,
        Map<String, String> fieldUpdates
    ) {
        String fuId = fieldUpdates.get(name == null ? '' : name.toLowerCase());
        if (fuId == null && name != null) {
            fuId = fieldUpdates.get(name.replace('_', ' ').toLowerCase());
        }
        if (fuId == null) {
            e.note('Field update ' + name + ' not found.');
            return;
        }
        Map<String, Object> fu = client.metadata('WorkflowFieldUpdate', fuId);
        String field = AL_Json.str(fu, 'field');
        String targetObject = AL_Json.str(fu, 'targetObject');
        if (String.isNotBlank(targetObject) && !targetObject.equalsIgnoreCase(obj)) {
            AL_Schema.Resolved parent = AL_Schema.resolvePath(obj, targetObject + '.Id');
            e.action(parent == null || parent.unknown ? targetObject : parent.objectName, 'Update', 'Certain', source);
            return;
        }
        e.touchPath(obj, field, 'Write', 'Certain', source, fieldUpdateValue(fu));
    }

    private static String fieldUpdateValue(Map<String, Object> fu) {
        String op = AL_Json.str(fu, 'operation');
        switch on op {
            when 'Literal' {
                return AL_Json.str(fu, 'literalValue');
            }
            when 'Formula' {
                return AL_Json.str(fu, 'formula');
            }
            when 'Null' {
                return 'null';
            }
            when 'LookupValue' {
                return AL_Json.str(fu, 'lookupValue');
            }
            when 'NextValue' {
                return 'Next picklist value';
            }
            when 'PreviousValue' {
                return 'Previous picklist value';
            }
            when else {
                return op;
            }
        }
    }

    private static String stripObject(String field, String obj) {
        if (field != null && field.toLowerCase().startsWith(obj.toLowerCase() + '.')) {
            return field.substring(obj.length() + 1);
        }
        return field;
    }
}
