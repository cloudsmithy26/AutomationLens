/**
 * @description Collectors and parsers against recorded Tooling API JSON.
 */
@isTest
private class AL_ParserTest {
  private static Map<String, AL_Field_Touch__c> touchesByField(
    AL_ParseResult.Entry parsedEntry,
    String access
  ) {
    Map<String, AL_Field_Touch__c> mapTouchesByField = new Map<String, AL_Field_Touch__c>();
    for (AL_Field_Touch__c fieldTouch : parsedEntry.listTouches) {
      if (fieldTouch.Access__c == access) {
        mapTouchesByField.put(
          fieldTouch.Object_API_Name__c + '.' + fieldTouch.Field_API_Name__c,
          fieldTouch
        );
      }
    }
    return mapTouchesByField;
  }

  private static Set<String> actionKeys(AL_ParseResult.Entry parsedEntry) {
    Set<String> setActionKeys = new Set<String>();
    for (AL_Object_Action__c objectAction : parsedEntry.listActions) {
      setActionKeys.add(
        objectAction.Action__c + ' ' + objectAction.Target_Object__c
      );
    }
    return setActionKeys;
  }

  @isTest
  static void recordTriggeredFlow() {
    Test.setMock(HttpCalloutMock.class, AL_TestSupport.fullMock());
    Test.startTest();
    AL_ParseResult parseResult = new AL_FlowCollector()
      .parse(AL_TestSupport.flowItem());
    Test.stopTest();

    Assert.areEqual(
      3,
      parseResult.listEntries.size(),
      'Immediate path plus two async paths'
    );
    AL_ParseResult.Entry mainEntry = parseResult.listEntries[0];
    Assert.areEqual(AL_Phases.BEFORE_SAVE_FLOW, mainEntry.automation.Phase__c);
    Assert.areEqual('Insert;Update', mainEntry.automation.Events__c);
    Assert.areEqual(10, mainEntry.automation.Order_In_Phase__c);
    Assert.isTrue(
      mainEntry.automation.Entry_Condition__c.contains(
        'StageName = \'Closed Won\''
      ),
      mainEntry.automation.Entry_Condition__c
    );
    Assert.isTrue(
      mainEntry.automation.Entry_Condition__c.contains('only when'),
      'Record-changed flag shown'
    );

    Map<String, AL_Field_Touch__c> mapWritesByField = touchesByField(
      mainEntry,
      'Write'
    );
    Assert.isTrue(
      mapWritesByField.containsKey('Opportunity.Probability'),
      'Assignment to $Record is a write'
    );
    Assert.areEqual(
      '100',
      mapWritesByField.get('Opportunity.Probability').Value_Expression__c
    );
    Assert.isTrue(mapWritesByField.containsKey('Opportunity.Description'));
    Assert.isTrue(
      mapWritesByField.containsKey('Opportunity.NextStep'),
      'Update of the triggering record is a write'
    );

    Map<String, AL_Field_Touch__c> mapReadsByField = touchesByField(
      mainEntry,
      'Read'
    );
    Assert.isTrue(
      mapReadsByField.containsKey('Opportunity.StageName'),
      'Entry filter is a read'
    );
    Assert.isTrue(
      mapReadsByField.containsKey('Opportunity.Amount'),
      'Decision and formula are reads'
    );
    Assert.isTrue(
      mapReadsByField.containsKey('Account.Name'),
      'Parent field resolved through the relationship'
    );

    Set<String> setMainActions = actionKeys(mainEntry);
    Assert.isTrue(
      setMainActions.contains('Update Account'),
      String.valueOf(setMainActions)
    );
    Assert.isTrue(
      mainEntry.automation.Parse_Notes__c.contains('Helper_Flow'),
      'Subflow noted'
    );
    Assert.isTrue(
      mainEntry.automation.Parse_Notes__c.contains('MyInvocable'),
      'Apex action noted'
    );

    AL_ParseResult.Entry scheduledEntry = parseResult.listEntries[1];
    Assert.areEqual(AL_Phases.ASYNC_PATHS, scheduledEntry.automation.Phase__c);
    Assert.isTrue(
      scheduledEntry.automation.Entry_Condition__c.contains('CloseDate'),
      scheduledEntry.automation.Entry_Condition__c
    );
    Set<String> setPathActions = actionKeys(scheduledEntry);
    Assert.isTrue(
      setPathActions.contains('Create Task'),
      String.valueOf(setPathActions)
    );
    Assert.isTrue(
      setPathActions.contains('Publish Event Order_Event__e'),
      String.valueOf(setPathActions)
    );
    Assert.isTrue(
      parseResult.listEntries[2]
        .automation.Entry_Condition__c.contains('asynchronously')
    );
  }

  @isTest
  static void managedFlowIsNotParsed() {
    AL_SourceItem sourceItem = AL_TestSupport.flowItem();
    sourceItem.isManaged = true;
    sourceItem.namespace = 'pkg';
    AL_ParseResult parseResult = new AL_FlowCollector().parse(sourceItem);
    Assert.areEqual(1, parseResult.listEntries.size());
    Assert.areEqual(
      'Not parsed',
      parseResult.listEntries[0].automation.Parse_Confidence__c
    );
    Assert.isTrue(parseResult.listEntries[0].listTouches.isEmpty());
  }

  @isTest
  static void processBuilder() {
    Test.setMock(HttpCalloutMock.class, AL_TestSupport.fullMock());
    Test.startTest();
    AL_ParseResult parseResult = new AL_FlowCollector()
      .parse(AL_TestSupport.pbItem());
    Test.stopTest();

    Assert.areEqual(1, parseResult.listEntries.size());
    AL_ParseResult.Entry processEntry = parseResult.listEntries[0];
    Assert.areEqual('Process Builder', processEntry.automation.Type__c);
    Assert.areEqual(
      AL_Phases.PROCESS_BUILDER,
      processEntry.automation.Phase__c
    );
    Assert.areEqual('Insert;Update', processEntry.automation.Events__c);
    Assert.isTrue(
      processEntry.automation.Entry_Condition__c.contains(
        'Is Won: StageName = \'Closed Won\''
      ),
      processEntry.automation.Entry_Condition__c
    );
    Assert.isTrue(
      processEntry.automation.Entry_Condition__c.contains('Formula:'),
      processEntry.automation.Entry_Condition__c
    );
    Assert.isTrue(
      touchesByField(processEntry, 'Write').containsKey('Opportunity.NextStep')
    );
    Assert.isTrue(
      touchesByField(processEntry, 'Read').containsKey('Opportunity.StageName')
    );
    Assert.isTrue(
      touchesByField(processEntry, 'Read').containsKey('Opportunity.Amount')
    );
    Assert.isTrue(actionKeys(processEntry).contains('Update Account'));
    Assert.isTrue(actionKeys(processEntry).contains('Create Task'));
  }

  @isTest
  static void processBuilderOnOtherObjectIsSkipped() {
    Test.setMock(HttpCalloutMock.class, AL_TestSupport.fullMock());
    AL_SourceItem sourceItem = AL_TestSupport.pbItem();
    sourceItem.objectApiName = 'Case';
    Test.startTest();
    AL_ParseResult parseResult = new AL_FlowCollector().parse(sourceItem);
    Test.stopTest();
    Assert.areEqual(0, parseResult.listEntries.size());
  }

  @isTest
  static void flowCollectQueriesRunAndEventsMap() {
    List<AL_SourceItem> listSourceItems = new AL_FlowCollector()
      .collect('Opportunity');
    Assert.isNotNull(listSourceItems);
    Assert.areEqual('Insert', AL_FlowCollector.eventsFor('Create'));
    Assert.areEqual('Update', AL_FlowCollector.eventsFor('Update'));
    Assert.areEqual('Delete', AL_FlowCollector.eventsFor('Delete'));
    Assert.isNull(AL_FlowCollector.eventsFor(null));
    AL_SourceItem beforeDeleteItem = AL_TestSupport.flowItem();
    beforeDeleteItem.put('triggerType', 'RecordBeforeDelete')
      .put('versionId', null);
    Assert.areEqual(
      AL_Phases.BEFORE_DELETE_FLOW,
      AL_FlowCollector.baseFlowRow(beforeDeleteItem).Phase__c
    );
  }

  @isTest
  static void validationRule() {
    Test.setMock(HttpCalloutMock.class, AL_TestSupport.fullMock());
    AL_ValidationRuleCollector validationCollector = new AL_ValidationRuleCollector();
    Test.startTest();
    List<AL_SourceItem> listSourceItems = validationCollector.collect(
      'Opportunity'
    );
    listSourceItems[0].objectApiName = 'Opportunity';
    AL_ParseResult parseResult = validationCollector.parse(listSourceItems[0]);
    Test.stopTest();

    Assert.areEqual(1, listSourceItems.size());
    Assert.areEqual('Admin User', listSourceItems[0].lastModifiedBy);
    Assert.isNotNull(listSourceItems[0].lastModified, 'Tooling date parsed');
    AL_ParseResult.Entry ruleEntry = parseResult.listEntries[0];
    Assert.areEqual(AL_Phases.VALIDATION_RULES, ruleEntry.automation.Phase__c);
    Map<String, AL_Field_Touch__c> mapReadsByField = touchesByField(
      ruleEntry,
      'Read'
    );
    Assert.isTrue(
      mapReadsByField.containsKey('Opportunity.StageName'),
      String.valueOf(mapReadsByField.keySet())
    );
    Assert.isTrue(mapReadsByField.containsKey('Opportunity.Description'));
    Assert.isTrue(mapReadsByField.containsKey('Account.Name'));
    Assert.isTrue(
      mapReadsByField.get('Opportunity.Bogus__c').Is_Unknown_Field__c,
      'Unknown fields are kept and flagged'
    );
    Assert.isTrue(
      touchesByField(ruleEntry, 'Write').isEmpty(),
      'Validation rules only read'
    );
  }

  @isTest
  static void managedValidationRule() {
    AL_SourceItem sourceItem = new AL_SourceItem(
      'Validation Rule',
      AL_TestSupport.VR_ID,
      'X',
      'X'
    );
    sourceItem.objectApiName = 'Opportunity';
    sourceItem.isManaged = true;
    sourceItem.namespace = 'pkg';
    AL_ParseResult parseResult = new AL_ValidationRuleCollector()
      .parse(sourceItem);
    Assert.areEqual(
      'Not parsed',
      parseResult.listEntries[0].automation.Parse_Confidence__c
    );
  }

  @isTest
  static void workflowRule() {
    Test.setMock(HttpCalloutMock.class, AL_TestSupport.fullMock());
    AL_WorkflowRuleCollector workflowCollector = new AL_WorkflowRuleCollector();
    Test.startTest();
    List<AL_SourceItem> listSourceItems = workflowCollector.collect(
      'Opportunity'
    );
    listSourceItems[0].objectApiName = 'Opportunity';
    AL_ParseResult parseResult = workflowCollector.parse(listSourceItems[0]);
    Test.stopTest();

    AL_ParseResult.Entry ruleEntry = parseResult.listEntries[0];
    Assert.areEqual(AL_Phases.WORKFLOW_RULES, ruleEntry.automation.Phase__c);
    Assert.isTrue(ruleEntry.automation.Is_Active__c);
    AL_Field_Touch__c stageWrite = touchesByField(ruleEntry, 'Write')
      .get('Opportunity.StageName');
    Assert.isNotNull(stageWrite, 'Field update is a write');
    Assert.areEqual('Negotiation/Review', stageWrite.Value_Expression__c);
    Assert.isTrue(
      touchesByField(ruleEntry, 'Read').containsKey('Opportunity.Amount'),
      'Criteria field is a read'
    );
    Set<String> setRuleActions = actionKeys(ruleEntry);
    Assert.isTrue(
      setRuleActions.contains('Outbound Message External system'),
      String.valueOf(setRuleActions)
    );
    Assert.isTrue(setRuleActions.contains('Create Task'));
    Assert.isTrue(
      ruleEntry.automation.Parse_Notes__c.contains('Missing'),
      'Unknown field update noted'
    );
    Assert.isTrue(
      ruleEntry.automation.Entry_Condition__c.contains('Amount greaterThan'),
      ruleEntry.automation.Entry_Condition__c
    );
  }

  @isTest
  static void workflowCollectorWithNoRules() {
    Test.setMock(
      HttpCalloutMock.class,
      new AL_TestSupport.ToolingMock()
        .route('FROM WorkflowRule', AL_TestSupport.records('[]'))
    );
    Test.startTest();
    List<AL_SourceItem> listSourceItems = new AL_WorkflowRuleCollector()
      .collect('Opportunity');
    Test.stopTest();
    Assert.areEqual(0, listSourceItems.size());
  }

  @isTest
  static void rollupSummary() {
    Test.setMock(HttpCalloutMock.class, AL_TestSupport.fullMock());
    AL_SourceItem sourceItem = new AL_SourceItem(
      'Roll-up Summary',
      AL_TestSupport.ROLLUP_ID,
      'Account.Total_Won__c',
      'Account.Total Won'
    );
    sourceItem.objectApiName = 'Opportunity';
    sourceItem.put('parent', 'Account').put('field', 'Total_Won__c');
    Test.startTest();
    AL_ParseResult parseResult = new AL_RollupCollector().parse(sourceItem);
    List<AL_SourceItem> listFoundItems = new AL_RollupCollector()
      .collect('Opportunity');
    Test.stopTest();

    Assert.isNotNull(listFoundItems);
    AL_ParseResult.Entry rollupEntry = parseResult.listEntries[0];
    Assert.areEqual(AL_Phases.ROLLUP_SUMMARY, rollupEntry.automation.Phase__c);
    Assert.isTrue(
      touchesByField(rollupEntry, 'Write').containsKey('Account.Total_Won__c')
    );
    Assert.isTrue(
      touchesByField(rollupEntry, 'Read').containsKey('Opportunity.Amount')
    );
    Assert.isTrue(actionKeys(rollupEntry).contains('Update Account'));
    Assert.isTrue(
      rollupEntry.automation.Entry_Condition__c.startsWith('SUM of Amount'),
      rollupEntry.automation.Entry_Condition__c
    );
  }

  @isTest
  static void rollupOnOtherChildIsSkipped() {
    Test.setMock(HttpCalloutMock.class, AL_TestSupport.fullMock());
    AL_SourceItem sourceItem = new AL_SourceItem(
      'Roll-up Summary',
      AL_TestSupport.ROLLUP_ID,
      'Account.X__c',
      'Account.X'
    );
    sourceItem.objectApiName = 'Contract';
    sourceItem.put('parent', 'Account').put('field', 'X__c');
    Test.startTest();
    AL_ParseResult parseResult = new AL_RollupCollector().parse(sourceItem);
    Test.stopTest();
    Assert.areEqual(0, parseResult.listEntries.size());
  }

  @isTest
  static void duplicateAndAssignmentRules() {
    List<AL_SourceItem> listDuplicateRules = new AL_DuplicateRuleCollector()
      .collect('Lead');
    AL_SourceItem duplicateItem = new AL_SourceItem(
      'Duplicate Rule',
      '0Bm000000000001AAA',
      'Dup',
      'Dup'
    );
    duplicateItem.objectApiName = 'Lead';
    AL_ParseResult duplicateResult = new AL_DuplicateRuleCollector()
      .parse(duplicateItem);
    Assert.areEqual(
      AL_Phases.DUPLICATE_RULES,
      duplicateResult.listEntries[0].automation.Phase__c
    );
    Assert.isNotNull(listDuplicateRules);

    Assert.areEqual(
      0,
      new AL_AssignmentRuleCollector().collect('Opportunity').size(),
      'Only Lead and Case'
    );
    Assert.isNotNull(new AL_AssignmentRuleCollector().collect('Lead'));
    AL_SourceItem assignmentItem = new AL_SourceItem(
      'Assignment Rule',
      '01Q000000000009AAA',
      'Std',
      'Std'
    );
    assignmentItem.objectApiName = 'Case';
    AL_ParseResult assignmentResult = new AL_AssignmentRuleCollector()
      .parse(assignmentItem);
    Assert.isTrue(
      touchesByField(assignmentResult.listEntries[0], 'Write')
        .containsKey('Case.OwnerId')
    );
  }

  @isTest
  static void apexTriggerWithoutBody() {
    List<AL_SourceItem> listFoundItems = new AL_ApexTriggerCollector()
      .collect('Opportunity');
    Assert.isNotNull(listFoundItems);
    AL_SourceItem sourceItem = new AL_SourceItem(
      'Apex Trigger',
      '01q000000000001AAA',
      'OppTrigger',
      'OppTrigger'
    );
    sourceItem.objectApiName = 'Opportunity';
    sourceItem.put('beforeEvents', 'Insert;Update')
      .put('afterEvents', 'Update');
    AL_ParseResult parseResult = new AL_ApexTriggerCollector()
      .parse(sourceItem);
    Assert.areEqual(
      2,
      parseResult.listEntries.size(),
      'One row for before, one for after'
    );
    Assert.areEqual(
      AL_Phases.BEFORE_TRIGGER,
      parseResult.listEntries[0].automation.Phase__c
    );
    Assert.areEqual(
      AL_Phases.AFTER_TRIGGER,
      parseResult.listEntries[1].automation.Phase__c
    );
    Assert.areEqual(
      'Not parsed',
      parseResult.listEntries[0].automation.Parse_Confidence__c,
      'No body to scan'
    );

    sourceItem.namespace = 'pkg';
    AL_ParseResult managedResult = new AL_ApexTriggerCollector()
      .parse(sourceItem);
    Assert.isTrue(managedResult.listEntries[0].automation.Is_Managed__c);
  }

  @isTest
  static void apexTriggerHandlersGoToTheirRow() {
    Id triggerId = '01q000000000002AAA';
    AL_ApexTriggerCollector.mapBodiesByTriggerId = new Map<Id, String>{
      triggerId => AL_TestSupport.HANDLER_TRIGGER_BODY
    };
    AL_TestSupport.addHandlerBodies();
    AL_SourceItem sourceItem = new AL_SourceItem(
      'Apex Trigger',
      triggerId,
      'OppTrigger',
      'OppTrigger'
    );
    sourceItem.objectApiName = 'Opportunity';
    sourceItem.put('beforeEvents', 'Insert').put('afterEvents', 'Update');

    AL_ParseResult parseResult = new AL_ApexTriggerCollector()
      .parse(sourceItem);

    AL_ParseResult.Entry beforeEntry = parseResult.listEntries[0];
    AL_ParseResult.Entry afterEntry = parseResult.listEntries[1];
    Assert.areEqual(
      'ALTestOppBeforeHandler',
      beforeEntry.automation.Handler_Class__c
    );
    Assert.areEqual(
      'ALTestOppAfterHandler',
      afterEntry.automation.Handler_Class__c
    );
    Assert.areEqual(
      'ALTestDmlHelper (used by ALTestOppAfterHandler)',
      afterEntry.automation.Referenced_Classes__c,
      'Class called by the after handler is listed on the after row'
    );
    Assert.isTrue(
      String.isBlank(beforeEntry.automation.Referenced_Classes__c),
      'The before handler uses no other class'
    );
    Assert.isTrue(
      touchesByField(beforeEntry, 'Write')
        .containsKey('Opportunity.Description'),
      'Before handler write on before row'
    );
    Assert.isTrue(
      touchesByField(afterEntry, 'Write').isEmpty(),
      'No writes on after row'
    );
    Assert.isTrue(
      actionKeys(afterEntry).contains('Update Account'),
      String.valueOf(actionKeys(afterEntry))
    );
    Assert.isTrue(
      actionKeys(beforeEntry).isEmpty(),
      'After handler DML not on before row'
    );
    Assert.isTrue(
      afterEntry.automation.Parse_Notes__c.contains('ALTestDmlHelper'),
      'Helper note on after row'
    );
    Assert.isNull(
      beforeEntry.automation.Parse_Notes__c,
      'No after-only notes on before row'
    );
  }

  @isTest
  static void notParsedEntryAndDates() {
    AL_SourceItem sourceItem = AL_TestSupport.flowItem();
    AL_ParseResult.Entry notParsedEntry = AL_CollectorSupport.notParsed(
      sourceItem,
      'boom'
    );
    Assert.areEqual(
      'Not parsed',
      notParsedEntry.automation.Parse_Confidence__c
    );
    Assert.isTrue(notParsedEntry.automation.Parse_Notes__c.contains('boom'));
    List<String> listAutomationTypes = new List<String>{
      'Apex Trigger',
      'Validation Rule',
      'Workflow Rule',
      'Process Builder',
      'Duplicate Rule',
      'Assignment Rule',
      'Roll-up Summary',
      'Other'
    };
    for (String automationType : listAutomationTypes) {
      sourceItem.automationType = automationType;
      Assert.isNotNull(AL_CollectorSupport.notParsed(sourceItem, 'reason'));
    }
    Assert.isNull(AL_CollectorSupport.toDatetime(null));
    Assert.isNull(AL_CollectorSupport.toDatetime('not a date'));
    Datetime currentTime = System.now();
    Assert.areEqual(currentTime, AL_CollectorSupport.toDatetime(currentTime));
  }

  @isTest
  static void toolingErrors() {
    Test.setMock(
      HttpCalloutMock.class,
      new AL_TestSupport.ToolingMock()
        .route('tooling', '[{"message":"bad"}]', 400)
    );
    Test.startTest();
    try {
      new AL_ToolingClient().query('SELECT Id FROM ApexClass');
      Assert.fail('Expected an exception');
    } catch (AL_ToolingClient.ToolingException toolingException) {
      Assert.isTrue(toolingException.getMessage().contains('400'));
    }
    Test.stopTest();
  }

  @isTest
  static void toolingPaging() {
    AL_TestSupport.ToolingMock toolingMock = new AL_TestSupport.ToolingMock()
      .route('/query/01gNEXT', '{"done":true,"records":[{"Id":"2"}]}')
      .route(
        '/query/?q=',
        '{"done":false,"nextRecordsUrl":"/services/data/v64.0/tooling/query/01gNEXT","records":[{"Id":"1"}]}'
      );
    Test.setMock(HttpCalloutMock.class, toolingMock);
    Test.startTest();
    List<Map<String, Object>> listRows = new AL_ToolingClient()
      .query('SELECT Id FROM ApexClass');
    Test.stopTest();
    Assert.areEqual(2, listRows.size());
    Assert.areEqual(
      2,
      toolingMock.listRequestedEndpoints.size(),
      'Second page fetched from nextRecordsUrl'
    );
  }
}
