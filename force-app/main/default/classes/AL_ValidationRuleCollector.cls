/** Validation rules: active state and fields referenced in the error condition formula (reads only). */
public with sharing class AL_ValidationRuleCollector implements AL_Collector {
    public static final String TYPE_VR = 'Validation Rule';

    public List<AL_SourceItem> collect(String objectApiName) {
        List<AL_SourceItem> items = new List<AL_SourceItem>();
        List<Map<String, Object>> rows = new AL_ToolingClient()
            .query(
                'SELECT Id, ValidationName, Active, NamespacePrefix, ManageableState, LastModifiedDate, LastModifiedBy.Name ' +
                    'FROM ValidationRule WHERE EntityDefinition.QualifiedApiName = ' +
                    AL_Util.quote(objectApiName)
            );
        for (Map<String, Object> r : rows) {
            AL_SourceItem item = new AL_SourceItem(TYPE_VR, (String) r.get('Id'), (String) r.get('ValidationName'), (String) r.get('ValidationName'));
            item.isActive = r.get('Active') == true;
            item.namespace = (String) r.get('NamespacePrefix');
            item.isManaged = String.isNotBlank(item.namespace) && r.get('ManageableState') != 'unmanaged';
            item.lastModified = AL_CollectorSupport.toDatetime(r.get('LastModifiedDate'));
            item.lastModifiedBy = AL_Json.str(r, 'LastModifiedBy.Name');
            items.add(item);
        }
        return items;
    }

    public AL_ParseResult parse(AL_SourceItem item) {
        AL_ParseResult result = new AL_ParseResult();
        AL_Automation__c a = item.newAutomation();
        a.Events__c = 'Insert;Update';
        AL_Phases.apply(a, AL_Phases.VALIDATION_RULES);
        a.Setup_URL__c = AL_Util.baseUrl() + '/lightning/setup/ObjectManager/' + item.objectApiName + '/ValidationRules/' + item.sourceId + '/view';
        AL_ParseResult.Entry e = result.add(a);
        if (item.isManaged) {
            a.Parse_Confidence__c = 'Not parsed';
            e.note('Managed package (' + item.namespace + '): formula not read.');
            return result;
        }
        Map<String, Object> md = new AL_ToolingClient().metadata('ValidationRule', item.sourceId);
        String formula = AL_Json.str(md, 'errorConditionFormula');
        a.Entry_Condition__c = formula;
        AL_FormulaParser.addReads(e, item.objectApiName, formula, 'Error condition formula');
        String message = AL_Json.str(md, 'errorMessage');
        if (message != null) {
            e.note('Error message: ' + message);
        }
        return result;
    }
}
