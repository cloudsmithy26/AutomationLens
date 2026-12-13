/** Collectors and parsers against recorded Tooling API JSON. */
@isTest
private class AL_ParserTest {
    private static Map<String, AL_Field_Touch__c> touchesByField(AL_ParseResult.Entry e, String access) {
        Map<String, AL_Field_Touch__c> result = new Map<String, AL_Field_Touch__c>();
        for (AL_Field_Touch__c t : e.touches) {
            if (t.Access__c == access) {
                result.put(t.Object_API_Name__c + '.' + t.Field_API_Name__c, t);
            }
        }
        return result;
    }

    private static Set<String> actionKeys(AL_ParseResult.Entry e) {
        Set<String> result = new Set<String>();
        for (AL_Object_Action__c a : e.actions) {
            result.add(a.Action__c + ' ' + a.Target_Object__c);
        }
        return result;
    }

    @isTest
    static void recordTriggeredFlow() {
        Test.setMock(HttpCalloutMock.class, AL_TestSupport.fullMock());
        Test.startTest();
        AL_ParseResult r = new AL_FlowCollector().parse(AL_TestSupport.flowItem());
        Test.stopTest();

        Assert.areEqual(3, r.entries.size(), 'Immediate path plus two async paths');
        AL_ParseResult.Entry main = r.entries[0];
        Assert.areEqual(AL_Phases.BEFORE_SAVE_FLOW, main.automation.Phase__c);
        Assert.areEqual('Insert;Update', main.automation.Events__c);
        Assert.areEqual(10, main.automation.Order_In_Phase__c);
        Assert.isTrue(main.automation.Entry_Condition__c.contains('StageName = \'Closed Won\''), main.automation.Entry_Condition__c);
        Assert.isTrue(main.automation.Entry_Condition__c.contains('only when'), 'Record-changed flag shown');

        Map<String, AL_Field_Touch__c> writes = touchesByField(main, 'Write');
        Assert.isTrue(writes.containsKey('Opportunity.Probability'), 'Assignment to $Record is a write');
        Assert.areEqual('100', writes.get('Opportunity.Probability').Value_Expression__c);
        Assert.isTrue(writes.containsKey('Opportunity.Description'));
        Assert.isTrue(writes.containsKey('Opportunity.NextStep'), 'Update of the triggering record is a write');

        Map<String, AL_Field_Touch__c> reads = touchesByField(main, 'Read');
        Assert.isTrue(reads.containsKey('Opportunity.StageName'), 'Entry filter is a read');
        Assert.isTrue(reads.containsKey('Opportunity.Amount'), 'Decision and formula are reads');
        Assert.isTrue(reads.containsKey('Account.Name'), 'Parent field resolved through the relationship');

        Set<String> actions = actionKeys(main);
        Assert.isTrue(actions.contains('Update Account'), String.valueOf(actions));
        Assert.isTrue(main.automation.Parse_Notes__c.contains('Helper_Flow'), 'Subflow noted');
        Assert.isTrue(main.automation.Parse_Notes__c.contains('MyInvocable'), 'Apex action noted');

        AL_ParseResult.Entry scheduled = r.entries[1];
        Assert.areEqual(AL_Phases.ASYNC_PATHS, scheduled.automation.Phase__c);
        Assert.isTrue(scheduled.automation.Entry_Condition__c.contains('CloseDate'), scheduled.automation.Entry_Condition__c);
        Set<String> pathActions = actionKeys(scheduled);
        Assert.isTrue(pathActions.contains('Create Task'), String.valueOf(pathActions));
        Assert.isTrue(pathActions.contains('Publish Event Order_Event__e'), String.valueOf(pathActions));
        Assert.isTrue(r.entries[2].automation.Entry_Condition__c.contains('asynchronously'));
    }

    @isTest
    static void managedFlowIsNotParsed() {
        AL_SourceItem item = AL_TestSupport.flowItem();
        item.isManaged = true;
        item.namespace = 'pkg';
        AL_ParseResult r = new AL_FlowCollector().parse(item);
        Assert.areEqual(1, r.entries.size());
        Assert.areEqual('Not parsed', r.entries[0].automation.Parse_Confidence__c);
        Assert.isTrue(r.entries[0].touches.isEmpty());
    }

    @isTest
    static void processBuilder() {
        Test.setMock(HttpCalloutMock.class, AL_TestSupport.fullMock());
        Test.startTest();
        AL_ParseResult r = new AL_FlowCollector().parse(AL_TestSupport.pbItem());
        Test.stopTest();

        Assert.areEqual(1, r.entries.size());
        AL_ParseResult.Entry e = r.entries[0];
        Assert.areEqual('Process Builder', e.automation.Type__c);
        Assert.areEqual(AL_Phases.PROCESS_BUILDER, e.automation.Phase__c);
        Assert.areEqual('Insert;Update', e.automation.Events__c);
        Assert.isTrue(e.automation.Entry_Condition__c.contains('Is Won: StageName = \'Closed Won\''), e.automation.Entry_Condition__c);
        Assert.isTrue(e.automation.Entry_Condition__c.contains('Formula:'), e.automation.Entry_Condition__c);
        Assert.isTrue(touchesByField(e, 'Write').containsKey('Opportunity.NextStep'));
        Assert.isTrue(touchesByField(e, 'Read').containsKey('Opportunity.StageName'));
        Assert.isTrue(touchesByField(e, 'Read').containsKey('Opportunity.Amount'));
        Assert.isTrue(actionKeys(e).contains('Update Account'));
        Assert.isTrue(actionKeys(e).contains('Create Task'));
    }

    @isTest
    static void processBuilderOnOtherObjectIsSkipped() {
        Test.setMock(HttpCalloutMock.class, AL_TestSupport.fullMock());
        AL_SourceItem item = AL_TestSupport.pbItem();
        item.objectApiName = 'Case';
        Test.startTest();
        AL_ParseResult r = new AL_FlowCollector().parse(item);
        Test.stopTest();
        Assert.areEqual(0, r.entries.size());
    }

    @isTest
    static void flowCollectQueriesRunAndEventsMap() {
        List<AL_SourceItem> items = new AL_FlowCollector().collect('Opportunity');
        Assert.isNotNull(items);
        Assert.areEqual('Insert', AL_FlowCollector.eventsFor('Create'));
        Assert.areEqual('Update', AL_FlowCollector.eventsFor('Update'));
        Assert.areEqual('Delete', AL_FlowCollector.eventsFor('Delete'));
        Assert.isNull(AL_FlowCollector.eventsFor(null));
        AL_SourceItem del = AL_TestSupport.flowItem();
        del.put('triggerType', 'RecordBeforeDelete').put('versionId', null);
        Assert.areEqual(AL_Phases.BEFORE_DELETE_FLOW, AL_FlowCollector.baseFlowRow(del).Phase__c);
    }

    @isTest
    static void validationRule() {
        Test.setMock(HttpCalloutMock.class, AL_TestSupport.fullMock());
        AL_ValidationRuleCollector c = new AL_ValidationRuleCollector();
        Test.startTest();
        List<AL_SourceItem> items = c.collect('Opportunity');
        items[0].objectApiName = 'Opportunity';
        AL_ParseResult r = c.parse(items[0]);
        Test.stopTest();

        Assert.areEqual(1, items.size());
        Assert.areEqual('Admin User', items[0].lastModifiedBy);
        Assert.isNotNull(items[0].lastModified, 'Tooling date parsed');
        AL_ParseResult.Entry e = r.entries[0];
        Assert.areEqual(AL_Phases.VALIDATION_RULES, e.automation.Phase__c);
        Map<String, AL_Field_Touch__c> reads = touchesByField(e, 'Read');
        Assert.isTrue(reads.containsKey('Opportunity.StageName'), String.valueOf(reads.keySet()));
        Assert.isTrue(reads.containsKey('Opportunity.Description'));
        Assert.isTrue(reads.containsKey('Account.Name'));
        Assert.isTrue(reads.get('Opportunity.Bogus__c').Is_Unknown_Field__c, 'Unknown fields are kept and flagged');
        Assert.isTrue(touchesByField(e, 'Write').isEmpty(), 'Validation rules only read');
    }

    @isTest
    static void managedValidationRule() {
        AL_SourceItem item = new AL_SourceItem('Validation Rule', AL_TestSupport.VR_ID, 'X', 'X');
        item.objectApiName = 'Opportunity';
        item.isManaged = true;
        item.namespace = 'pkg';
        AL_ParseResult r = new AL_ValidationRuleCollector().parse(item);
        Assert.areEqual('Not parsed', r.entries[0].automation.Parse_Confidence__c);
    }

    @isTest
    static void workflowRule() {
        Test.setMock(HttpCalloutMock.class, AL_TestSupport.fullMock());
        AL_WorkflowRuleCollector c = new AL_WorkflowRuleCollector();
        Test.startTest();
        List<AL_SourceItem> items = c.collect('Opportunity');
        items[0].objectApiName = 'Opportunity';
        AL_ParseResult r = c.parse(items[0]);
        Test.stopTest();

        AL_ParseResult.Entry e = r.entries[0];
        Assert.areEqual(AL_Phases.WORKFLOW_RULES, e.automation.Phase__c);
        Assert.isTrue(e.automation.Is_Active__c);
        AL_Field_Touch__c w = touchesByField(e, 'Write').get('Opportunity.StageName');
        Assert.isNotNull(w, 'Field update is a write');
        Assert.areEqual('Negotiation/Review', w.Value_Expression__c);
        Assert.isTrue(touchesByField(e, 'Read').containsKey('Opportunity.Amount'), 'Criteria field is a read');
        Set<String> actions = actionKeys(e);
        Assert.isTrue(actions.contains('Outbound Message External system'), String.valueOf(actions));
        Assert.isTrue(actions.contains('Create Task'));
        Assert.isTrue(e.automation.Parse_Notes__c.contains('Missing'), 'Unknown field update noted');
        Assert.isTrue(e.automation.Entry_Condition__c.contains('Amount greaterThan'), e.automation.Entry_Condition__c);
    }

    @isTest
    static void workflowCollectorWithNoRules() {
        Test.setMock(HttpCalloutMock.class, new AL_TestSupport.ToolingMock().route('FROM WorkflowRule', AL_TestSupport.records('[]')));
        Test.startTest();
        List<AL_SourceItem> items = new AL_WorkflowRuleCollector().collect('Opportunity');
        Test.stopTest();
        Assert.areEqual(0, items.size());
    }

    @isTest
    static void rollupSummary() {
        Test.setMock(HttpCalloutMock.class, AL_TestSupport.fullMock());
        AL_SourceItem item = new AL_SourceItem('Roll-up Summary', AL_TestSupport.ROLLUP_ID, 'Account.Total_Won__c', 'Account.Total Won');
        item.objectApiName = 'Opportunity';
        item.put('parent', 'Account').put('field', 'Total_Won__c');
        Test.startTest();
        AL_ParseResult r = new AL_RollupCollector().parse(item);
        List<AL_SourceItem> found = new AL_RollupCollector().collect('Opportunity');
        Test.stopTest();

        Assert.isNotNull(found);
        AL_ParseResult.Entry e = r.entries[0];
        Assert.areEqual(AL_Phases.ROLLUP_SUMMARY, e.automation.Phase__c);
        Assert.isTrue(touchesByField(e, 'Write').containsKey('Account.Total_Won__c'));
        Assert.isTrue(touchesByField(e, 'Read').containsKey('Opportunity.Amount'));
        Assert.isTrue(actionKeys(e).contains('Update Account'));
        Assert.isTrue(e.automation.Entry_Condition__c.startsWith('SUM of Amount'), e.automation.Entry_Condition__c);
    }

    @isTest
    static void rollupOnOtherChildIsSkipped() {
        Test.setMock(HttpCalloutMock.class, AL_TestSupport.fullMock());
        AL_SourceItem item = new AL_SourceItem('Roll-up Summary', AL_TestSupport.ROLLUP_ID, 'Account.X__c', 'Account.X');
        item.objectApiName = 'Contract';
        item.put('parent', 'Account').put('field', 'X__c');
        Test.startTest();
        AL_ParseResult r = new AL_RollupCollector().parse(item);
        Test.stopTest();
        Assert.areEqual(0, r.entries.size());
    }

    @isTest
    static void duplicateAndAssignmentRules() {
        List<AL_SourceItem> dups = new AL_DuplicateRuleCollector().collect('Lead');
        AL_SourceItem dup = new AL_SourceItem('Duplicate Rule', '0Bm000000000001AAA', 'Dup', 'Dup');
        dup.objectApiName = 'Lead';
        AL_ParseResult dr = new AL_DuplicateRuleCollector().parse(dup);
        Assert.areEqual(AL_Phases.DUPLICATE_RULES, dr.entries[0].automation.Phase__c);
        Assert.isNotNull(dups);

        Assert.areEqual(0, new AL_AssignmentRuleCollector().collect('Opportunity').size(), 'Only Lead and Case');
        Assert.isNotNull(new AL_AssignmentRuleCollector().collect('Lead'));
        AL_SourceItem ar = new AL_SourceItem('Assignment Rule', '01Q000000000009AAA', 'Std', 'Std');
        ar.objectApiName = 'Case';
        AL_ParseResult r = new AL_AssignmentRuleCollector().parse(ar);
        Assert.isTrue(touchesByField(r.entries[0], 'Write').containsKey('Case.OwnerId'));
    }

    @isTest
    static void apexTriggerWithoutBody() {
        List<AL_SourceItem> found = new AL_ApexTriggerCollector().collect('Opportunity');
        Assert.isNotNull(found);
        AL_SourceItem item = new AL_SourceItem('Apex Trigger', '01q000000000001AAA', 'OppTrigger', 'OppTrigger');
        item.objectApiName = 'Opportunity';
        item.put('beforeEvents', 'Insert;Update').put('afterEvents', 'Update');
        AL_ParseResult r = new AL_ApexTriggerCollector().parse(item);
        Assert.areEqual(2, r.entries.size(), 'One row for before, one for after');
        Assert.areEqual(AL_Phases.BEFORE_TRIGGER, r.entries[0].automation.Phase__c);
        Assert.areEqual(AL_Phases.AFTER_TRIGGER, r.entries[1].automation.Phase__c);
        Assert.areEqual('Not parsed', r.entries[0].automation.Parse_Confidence__c, 'No body to scan');

        item.namespace = 'pkg';
        AL_ParseResult managed = new AL_ApexTriggerCollector().parse(item);
        Assert.isTrue(managed.entries[0].automation.Is_Managed__c);
    }

    @isTest
    static void notParsedEntryAndDates() {
        AL_SourceItem item = AL_TestSupport.flowItem();
        AL_ParseResult.Entry e = AL_CollectorSupport.notParsed(item, 'boom');
        Assert.areEqual('Not parsed', e.automation.Parse_Confidence__c);
        Assert.isTrue(e.automation.Parse_Notes__c.contains('boom'));
        for (String t : new List<String>{ 'Apex Trigger', 'Validation Rule', 'Workflow Rule', 'Process Builder', 'Duplicate Rule', 'Assignment Rule', 'Roll-up Summary', 'Other' }) {
            item.automationType = t;
            Assert.isNotNull(AL_CollectorSupport.notParsed(item, 'x'));
        }
        Assert.isNull(AL_CollectorSupport.toDatetime(null));
        Assert.isNull(AL_CollectorSupport.toDatetime('not a date'));
        Datetime now = System.now();
        Assert.areEqual(now, AL_CollectorSupport.toDatetime(now));
    }

    @isTest
    static void toolingErrors() {
        Test.setMock(HttpCalloutMock.class, new AL_TestSupport.ToolingMock().route('tooling', '[{"message":"bad"}]', 400));
        Test.startTest();
        try {
            new AL_ToolingClient().query('SELECT Id FROM ApexClass');
            Assert.fail('Expected an exception');
        } catch (AL_ToolingClient.ToolingException e) {
            Assert.isTrue(e.getMessage().contains('400'));
        }
        Test.stopTest();
    }

    @isTest
    static void toolingPaging() {
        AL_TestSupport.ToolingMock mock = new AL_TestSupport.ToolingMock()
            .route('/query/01gNEXT', '{"done":true,"records":[{"Id":"2"}]}')
            .route('/query/?q=', '{"done":false,"nextRecordsUrl":"/services/data/v64.0/tooling/query/01gNEXT","records":[{"Id":"1"}]}');
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        List<Map<String, Object>> rows = new AL_ToolingClient().query('SELECT Id FROM ApexClass');
        Test.stopTest();
        Assert.areEqual(2, rows.size());
    }
}
