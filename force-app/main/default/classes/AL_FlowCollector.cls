/**
 * @description Record-triggered flows and Process Builder processes.
 * collect() reads FlowDefinitionView with SOQL (no callout); parse() reads Flow.Metadata through the Tooling API.
 */
public with sharing class AL_FlowCollector implements AL_Collector {
    public static final String TYPE_FLOW = 'Flow';
    public static final String TYPE_PB = 'Process Builder';

    /**
     * @description Lists the object's active record-triggered flows and every active Process Builder process.
     * @param objectApiName API name of the scanned object
     * @return one source item per flow or process
     */
    public List<AL_SourceItem> collect(String objectApiName) {
        List<AL_SourceItem> listItems = new List<AL_SourceItem>();
        // Setup metadata is read in system mode: scanning is gated by the AutomationLens permission sets.
        for (FlowDefinitionView flowDefinition : [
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
            listItems.add(toItem(flowDefinition, TYPE_FLOW));
        }
        // Process Builder does not expose its object on FlowDefinitionView: each process is checked in parse().
        for (FlowDefinitionView flowDefinition : [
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
            listItems.add(toItem(flowDefinition, TYPE_PB));
        }
        return listItems;
    }

    private AL_SourceItem toItem(FlowDefinitionView flowDefinition, String automationType) {
        AL_SourceItem sourceItem = new AL_SourceItem(automationType, flowDefinition.DurableId, flowDefinition.ApiName, flowDefinition.Label);
        sourceItem.namespace = flowDefinition.NamespacePrefix;
        sourceItem.isManaged = String.isNotBlank(flowDefinition.NamespacePrefix) && flowDefinition.ManageableState != 'unmanaged';
        sourceItem.lastModified = flowDefinition.LastModifiedDate;
        sourceItem.lastModifiedBy = flowDefinition.LastModifiedBy;
        sourceItem.put('versionId', flowDefinition.ActiveVersionId)
            .put('triggerType', flowDefinition.TriggerType)
            .put('recordTriggerType', flowDefinition.RecordTriggerType)
            .put('triggerOrder', flowDefinition.TriggerOrder)
            .put('processType', flowDefinition.ProcessType);
        return sourceItem;
    }

    /**
     * @description Reads the flow's active version and parses it.
     * @param sourceItem the flow or process found by collect()
     * @return the automation rows; empty for a process on another object
     */
    public AL_ParseResult parse(AL_SourceItem sourceItem) {
        AL_ParseResult result = new AL_ParseResult();
        if (sourceItem.automationType == TYPE_PB) {
            if (!sourceItem.isManaged) {
                new AL_FlowParser(sourceItem, fetch(sourceItem)).parseProcess(result);
            }
            return result;
        }
        if (sourceItem.isManaged) {
            AL_ParseResult.Entry entry = result.add(baseFlowRow(sourceItem));
            entry.automation.Parse_Confidence__c = 'Not parsed';
            entry.note('Managed package (' + sourceItem.namespace + '): contents are hidden.');
            return result;
        }
        new AL_FlowParser(sourceItem, fetch(sourceItem)).parseRecordTriggered(result);
        return result;
    }

    private Map<String, Object> fetch(AL_SourceItem sourceItem) {
        AL_ToolingClient toolingClient = new AL_ToolingClient();
        String versionId = sourceItem.attr('versionId');
        Map<String, Object> mapFlowByField;
        if (versionId != null && versionId.startsWith('301')) {
            mapFlowByField = toolingClient.queryOne('SELECT Id, Metadata FROM Flow WHERE Id = ' + AL_Util.quote(versionId));
        } else {
            mapFlowByField = toolingClient.queryOne(
                'SELECT Id, Metadata FROM Flow WHERE DefinitionId = ' + AL_Util.quote(sourceItem.sourceId) + ' AND Status = \'Active\''
            );
        }
        if (mapFlowByField == null) {
            throw new AL_ToolingClient.ToolingException('Active flow version not found for ' + sourceItem.developerName);
        }
        sourceItem.put('versionId', (String) mapFlowByField.get('Id'));
        return (Map<String, Object>) mapFlowByField.get('Metadata');
    }

    /**
     * @description Automation row with events, phase and order taken from FlowDefinitionView.
     * @param sourceItem the flow
     * @return the unsaved automation
     */
    public static AL_Automation__c baseFlowRow(AL_SourceItem sourceItem) {
        AL_Automation__c automation = sourceItem.newAutomation();
        automation.Events__c = eventsFor(sourceItem.attr('recordTriggerType'));
        String triggerType = sourceItem.attr('triggerType');
        AL_Phases.apply(
            automation,
            triggerType == 'RecordBeforeSave'
                ? AL_Phases.BEFORE_SAVE_FLOW
                : triggerType == 'RecordBeforeDelete' ? AL_Phases.BEFORE_DELETE_FLOW : AL_Phases.AFTER_SAVE_FLOW
        );
        String triggerOrder = sourceItem.attr('triggerOrder');
        automation.Order_In_Phase__c = String.isBlank(triggerOrder) ? null : Decimal.valueOf(triggerOrder);
        String versionId = sourceItem.attr('versionId');
        if (versionId != null && versionId.startsWith('301')) {
            automation.Metadata_Id__c = versionId;
            automation.Setup_URL__c = AL_Util.baseUrl() + '/builder_platform_interaction/flowBuilder.app?flowId=' + versionId;
        } else {
            automation.Setup_URL__c = AL_Util.baseUrl() + '/lightning/setup/Flows/home';
        }
        return automation;
    }

    /**
     * @description Maps a flow's record trigger type to events.
     * @param recordTriggerType Create, Update, CreateAndUpdate or Delete
     * @return a multi-select value such as Insert;Update, or null
     */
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
