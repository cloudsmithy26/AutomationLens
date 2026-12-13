/**
 * Record-triggered flows and Process Builder processes.
 * collect() reads FlowDefinitionView with SOQL (no callout); parse() reads Flow.Metadata through the Tooling API.
 */
public with sharing class AL_FlowCollector implements AL_Collector {
    public static final String TYPE_FLOW = 'Flow';
    public static final String TYPE_PB = 'Process Builder';

    public List<AL_SourceItem> collect(String objectApiName) {
        List<AL_SourceItem> items = new List<AL_SourceItem>();
        for (FlowDefinitionView f : [
            SELECT
                ApiName,
                Label,
                DurableId,
                ProcessType,
                TriggerType,
                RecordTriggerType,
                TriggerOrder,
                ActiveVersionId,
                NamespacePrefix,
                ManageableState,
                LastModifiedDate,
                LastModifiedBy
            FROM FlowDefinitionView
            WHERE
                IsActive = TRUE
                AND TriggerType IN ('RecordBeforeSave', 'RecordAfterSave', 'RecordBeforeDelete')
                AND TriggerObjectOrEvent.QualifiedApiName = :objectApiName
        ]) {
            items.add(toItem(f, TYPE_FLOW));
        }
        // Process Builder does not expose its object on FlowDefinitionView: each process is checked in parse().
        for (FlowDefinitionView f : [
            SELECT
                ApiName,
                Label,
                DurableId,
                ProcessType,
                TriggerType,
                RecordTriggerType,
                TriggerOrder,
                ActiveVersionId,
                NamespacePrefix,
                ManageableState,
                LastModifiedDate,
                LastModifiedBy
            FROM FlowDefinitionView
            WHERE IsActive = TRUE AND ProcessType = 'Workflow'
        ]) {
            items.add(toItem(f, TYPE_PB));
        }
        return items;
    }

    private AL_SourceItem toItem(FlowDefinitionView f, String type) {
        AL_SourceItem item = new AL_SourceItem(type, f.DurableId, f.ApiName, f.Label);
        item.namespace = f.NamespacePrefix;
        item.isManaged = String.isNotBlank(f.NamespacePrefix) && f.ManageableState != 'unmanaged';
        item.lastModified = f.LastModifiedDate;
        item.lastModifiedBy = f.LastModifiedBy;
        item.put('versionId', f.ActiveVersionId)
            .put('triggerType', f.TriggerType)
            .put('recordTriggerType', f.RecordTriggerType)
            .put('triggerOrder', f.TriggerOrder)
            .put('processType', f.ProcessType);
        return item;
    }

    public AL_ParseResult parse(AL_SourceItem item) {
        AL_ParseResult result = new AL_ParseResult();
        if (item.automationType == TYPE_PB) {
            if (!item.isManaged) {
                Map<String, Object> md = fetch(item);
                new AL_FlowParser(item, md).parseProcess(result);
            }
            return result;
        }
        if (item.isManaged) {
            AL_ParseResult.Entry e = result.add(baseFlowRow(item));
            e.automation.Parse_Confidence__c = 'Not parsed';
            e.note('Managed package (' + item.namespace + '): contents are hidden.');
            return result;
        }
        Map<String, Object> md = fetch(item);
        new AL_FlowParser(item, md).parseRecordTriggered(result);
        return result;
    }

    private Map<String, Object> fetch(AL_SourceItem item) {
        AL_ToolingClient client = new AL_ToolingClient();
        String versionId = item.attr('versionId');
        Map<String, Object> rec;
        if (versionId != null && versionId.startsWith('301')) {
            rec = client.queryOne('SELECT Id, Metadata FROM Flow WHERE Id = ' + AL_Util.quote(versionId));
        } else {
            rec = client.queryOne(
                'SELECT Id, Metadata FROM Flow WHERE DefinitionId = ' + AL_Util.quote(item.sourceId) + ' AND Status = \'Active\''
            );
        }
        if (rec == null) {
            throw new AL_ToolingClient.ToolingException('Active flow version not found for ' + item.developerName);
        }
        item.put('versionId', (String) rec.get('Id'));
        return (Map<String, Object>) rec.get('Metadata');
    }

    /** Automation row with events, phase and order taken from FlowDefinitionView. */
    public static AL_Automation__c baseFlowRow(AL_SourceItem item) {
        AL_Automation__c a = item.newAutomation();
        a.Events__c = eventsFor(item.attr('recordTriggerType'));
        String triggerType = item.attr('triggerType');
        AL_Phases.apply(
            a,
            triggerType == 'RecordBeforeSave'
                ? AL_Phases.BEFORE_SAVE_FLOW
                : triggerType == 'RecordBeforeDelete' ? AL_Phases.BEFORE_DELETE_FLOW : AL_Phases.AFTER_SAVE_FLOW
        );
        String order = item.attr('triggerOrder');
        a.Order_In_Phase__c = String.isBlank(order) ? null : Decimal.valueOf(order);
        String versionId = item.attr('versionId');
        if (versionId != null && versionId.startsWith('301')) {
            a.Metadata_Id__c = versionId;
            a.Setup_URL__c = AL_Util.baseUrl() + '/builder_platform_interaction/flowBuilder.app?flowId=' + versionId;
        } else {
            a.Setup_URL__c = AL_Util.baseUrl() + '/lightning/setup/Flows/home';
        }
        return a;
    }

    public static String eventsFor(String recordTriggerType) {
        switch on recordTriggerType {
            when 'Create' {
                return 'Insert';
            }
            when 'Update' {
                return 'Update';
            }
            when 'CreateAndUpdate' {
                return 'Insert;Update';
            }
            when 'Delete' {
                return 'Delete';
            }
            when else {
                return null;
            }
        }
    }
}
