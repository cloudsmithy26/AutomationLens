/**
 * @description Shared fixtures for AutomationLens tests: a routing Tooling API mock, recorded JSON
 * and a seeded conflict scenario.
 */
@isTest
public class AL_TestSupport {
  public static final String FLOW_VERSION_ID = '301000000000001AAA';
  public static final String PB_VERSION_ID = '301000000000002AAA';
  public static final String VR_ID = '03d000000000001AAA';
  public static final String WF_ID = '01Q000000000001AAA';
  public static final String FU_ID = '04Y000000000001AAA';
  public static final String ROLLUP_ID = '00N000000000001AAA';
  private static final Integer HTTP_OK = 200;
  private static final Integer HTTP_NOT_FOUND = 404;

  private static User cachedUser;

  /**
   * @description Answers Tooling queries by the first route whose key appears in the decoded endpoint.
   */
  public class ToolingMock implements HttpCalloutMock {
    public List<String> listRouteKeys = new List<String>();
    public Map<String, String> mapBodiesByRouteKey = new Map<String, String>();
    public Map<String, Integer> mapStatusesByRouteKey = new Map<String, Integer>();
    public List<String> listRequestedEndpoints = new List<String>();

    /**
     * @description Adds a route that answers with HTTP 200.
     * @param routeKey Text the decoded endpoint must contain
     * @param responseBody JSON to return
     * @return This mock, for chaining
     */
    public ToolingMock route(String routeKey, String responseBody) {
      return route(routeKey, responseBody, HTTP_OK);
    }

    /**
     * @description Adds a route with an explicit status code.
     * @param routeKey Text the decoded endpoint must contain
     * @param responseBody JSON to return
     * @param statusCode HTTP status to return
     * @return This mock, for chaining
     */
    public ToolingMock route(
      String routeKey,
      String responseBody,
      Integer statusCode
    ) {
      listRouteKeys.add(routeKey);
      mapBodiesByRouteKey.put(routeKey, responseBody);
      mapStatusesByRouteKey.put(routeKey, statusCode);
      return this;
    }

    /**
     * @description Returns the first matching route, or a 404 when none matches.
     * @param request The outgoing request
     * @return The recorded response
     */
    public HttpResponse respond(HttpRequest request) {
      String endpoint = EncodingUtil.urlDecode(request.getEndpoint(), 'UTF-8');
      listRequestedEndpoints.add(endpoint);
      HttpResponse response = new HttpResponse();
      response.setHeader('Content-Type', 'application/json');
      for (String routeKey : listRouteKeys) {
        if (endpoint.contains(routeKey)) {
          response.setStatusCode(mapStatusesByRouteKey.get(routeKey));
          response.setBody(mapBodiesByRouteKey.get(routeKey));
          return response;
        }
      }
      response.setStatusCode(HTTP_NOT_FOUND);
      response.setBody('[{"message":"no route","errorCode":"NOT_FOUND"}]');
      return response;
    }
  }

  /**
   * @description A Standard User with the AutomationLens_Admin permission set. The app queries its objects
   * WITH USER_MODE, so tests must run as someone with field-level access, exactly like real users.
   * @return The test user (created once per transaction)
   */
  public static User user() {
    if (cachedUser != null) {
      return cachedUser;
    }
    Profile standardProfile = [
      SELECT Id
      FROM Profile
      WHERE Name = 'Standard User'
      LIMIT 1
    ];
    PermissionSet adminPermissionSet = [
      SELECT Id
      FROM PermissionSet
      WHERE Name = 'AutomationLens_Admin'
      LIMIT 1
    ];
    String uniqueSuffix =
      String.valueOf(Crypto.getRandomInteger()).replace('-', '') +
      System.currentTimeMillis();
    User testUser = new User(
      ProfileId = standardProfile.Id,
      LastName = 'Lens',
      FirstName = 'Automation',
      Alias = 'allens',
      Email = 'automationlens.test@example.com',
      Username = 'automationlens.' + uniqueSuffix + '@example.com',
      TimeZoneSidKey = 'America/Los_Angeles',
      LocaleSidKey = 'en_US',
      EmailEncodingKey = 'UTF-8',
      LanguageLocaleKey = 'en_US'
    );
    insert testUser;
    insert new PermissionSetAssignment(
      AssigneeId = testUser.Id,
      PermissionSetId = adminPermissionSet.Id
    );
    cachedUser = testUser;
    return testUser;
  }

  /**
   * @description Wraps a JSON array of records in a Tooling query response.
   * @param recordsJson JSON array of records
   * @return Query response JSON
   */
  public static String records(String recordsJson) {
    return '{"size":1,"totalSize":1,"done":true,"records":' + recordsJson + '}';
  }

  /**
   * @description A query response holding one record with a Metadata body.
   * @param recordId Record Id
   * @param metadataJson Metadata JSON
   * @return Query response JSON
   */
  public static String metadataRecord(String recordId, String metadataJson) {
    return records(
      '[{"Id":"' + recordId + '","Metadata":' + metadataJson + '}]'
    );
  }

  public static final String FLOW_METADATA =
    '{"processType":"AutoLaunchedFlow",' +
    '"start":{"object":"Opportunity","triggerType":"RecordBeforeSave","recordTriggerType":"CreateAndUpdate",' +
    '"filters":[{"field":"StageName","operator":"EqualTo","value":{"stringValue":"Closed Won"}},{"field":"IsClosed","operator":"EqualTo","value":{"booleanValue":true}}],' +
    '"filterLogic":"and","doesRequireRecordChangedToMeetCriteria":true,' +
    '"connector":{"targetReference":"Set_Prob"},' +
    '"scheduledPaths":[{"name":"After_Close","label":"After close","offsetNumber":1,"offsetUnit":"Days","recordField":"CloseDate","timeSource":"RecordField","connector":{"targetReference":"Create_Task"}},' +
    '{"name":"Async","pathType":"AsyncAfterCommit","connector":{"targetReference":"Notify"}}]},' +
    '"assignments":[{"name":"Set_Prob","assignmentItems":[{"assignToReference":"$Record.Probability","operator":"Assign","value":{"numberValue":100}},' +
    '{"assignToReference":"$Record.Description","operator":"Assign","value":{"elementReference":"$Record.Account.Name"}}],"connector":{"targetReference":"Check"}}],' +
    '"decisions":[{"name":"Check","rules":[{"name":"Big","conditions":[{"leftValueReference":"$Record.Amount","operator":"GreaterThan","rightValue":{"numberValue":1000}}],"connector":{"targetReference":"Update_Acc"}}],"defaultConnector":{"targetReference":"Update_Self"}}],' +
    '"recordUpdates":[{"name":"Update_Acc","object":"Account","filters":[{"field":"Id","operator":"EqualTo","value":{"elementReference":"$Record.AccountId"}}],"inputAssignments":[{"field":"Rating","value":{"stringValue":"Hot"}}],"connector":{"targetReference":"Update_Self"}},' +
    '{"name":"Update_Self","inputReference":"$Record","inputAssignments":[{"field":"NextStep","value":{"stringValue":"Done"}}],"connector":{"targetReference":"Sub"}},' +
    '{"name":"Update_Coll","inputReference":"oppList"}],' +
    '"subflows":[{"name":"Sub","flowName":"Helper_Flow","connector":{"targetReference":"Apex_Call"}}],' +
    '"actionCalls":[{"name":"Apex_Call","actionType":"apex","actionName":"MyInvocable"},{"name":"Notify","actionType":"emailSimple","actionName":"emailSimple"}],' +
    '"recordCreates":[{"name":"Create_Task","object":"Task","inputAssignments":[{"field":"WhatId","value":{"elementReference":"$Record.Id"}}],"connector":{"targetReference":"Publish"}},' +
    '{"name":"Publish","inputReference":"evt"}],' +
    '"recordDeletes":[{"name":"Del","inputReference":"$Record"}],' +
    '"formulas":[{"name":"f1","expression":"{!$Record.Amount} * 2"}],' +
    '"variables":[{"name":"oppList","objectType":"Opportunity","dataType":"SObject"},{"name":"evt","objectType":"Order_Event__e","dataType":"SObject"}]}';

  public static final String PB_METADATA =
    '{"processType":"Workflow",' +
    '"processMetadataValues":[{"name":"ObjectType","value":{"stringValue":"Opportunity"}},{"name":"TriggerType","value":{"stringValue":"onAllChanges"}}],' +
    '"decisions":[{"name":"myDecision","rules":[{"name":"myRule_1","label":"Is Won","conditionLogic":"and",' +
    '"conditions":[{"leftValueReference":"myVariable_current.StageName","operator":"EqualTo","rightValue":{"stringValue":"Closed Won"}}],"connector":{"targetReference":"myRule_1_A1"}}]},' +
    '{"name":"myDecision2","rules":[{"name":"myRule_2","label":"Formula node","conditionLogic":"and","conditions":[{"leftValueReference":"formula_myRule_2","operator":"EqualTo","rightValue":{"booleanValue":true}}]}]}],' +
    '"formulas":[{"name":"formula_myRule_2","expression":"{!myVariable_current.Amount} > 100"}],' +
    '"recordUpdates":[{"name":"myRule_1_A1","object":"Opportunity","filters":[{"field":"Id","operator":"EqualTo","value":{"elementReference":"myVariable_current.Id"}}],"inputAssignments":[{"field":"NextStep","value":{"stringValue":"Celebrate"}}]},' +
    '{"name":"myRule_1_A2","object":"Account","filters":[{"field":"Id","operator":"EqualTo","value":{"elementReference":"myVariable_current.AccountId"}}],"inputAssignments":[{"field":"Rating","value":{"stringValue":"Hot"}}]}],' +
    '"recordCreates":[{"name":"myRule_1_A3","object":"Task"}],' +
    '"waits":[{"name":"myWait"}],' +
    '"actionCalls":[{"name":"myRule_1_A4","actionType":"emailAlert","actionName":"Opportunity.Won"}],' +
    '"variables":[{"name":"myVariable_current","objectType":"Opportunity","dataType":"SObject"}]}';

  /**
   * @description A Tooling API mock that answers every query a full Opportunity scan makes.
   * @return The mock, ready for Test.setMock
   */
  public static ToolingMock fullMock() {
    return new ToolingMock()
      .route(
        'FROM Flow WHERE Id = \'' + FLOW_VERSION_ID + '\'',
        metadataRecord(FLOW_VERSION_ID, FLOW_METADATA)
      )
      .route(
        'FROM Flow WHERE Id = \'' + PB_VERSION_ID + '\'',
        metadataRecord(PB_VERSION_ID, PB_METADATA)
      )
      .route(
        'FROM ValidationRule WHERE EntityDefinition',
        records(
          '[{"Id":"' +
            VR_ID +
            '","ValidationName":"Require_Close_Reason","Active":true,"NamespacePrefix":null,"ManageableState":"unmanaged",' +
            '"LastModifiedDate":"2026-12-01T10:00:00.000+0000","LastModifiedBy":{"Name":"Admin User"}}]'
        )
      )
      .route(
        'FROM ValidationRule WHERE Id',
        metadataRecord(
          VR_ID,
          '{"active":true,"errorConditionFormula":"AND(ISPICKVAL(StageName, \\"Closed Lost\\"), ISBLANK(Description), Account.Name = \'x\', Bogus__c > 1)","errorMessage":"Need a reason"}'
        )
      )
      .route(
        'FROM WorkflowRule WHERE TableEnumOrId',
        records(
          '[{"Id":"' +
            WF_ID +
            '","Name":"WF_Stage","TableEnumOrId":"Opportunity","NamespacePrefix":null,"ManageableState":"unmanaged"}]'
        )
      )
      .route(
        'FROM WorkflowFieldUpdate WHERE SourceTableEnumOrId',
        records('[{"Id":"' + FU_ID + '","Name":"Set_Stage"}]')
      )
      .route(
        'FROM WorkflowRule WHERE Id',
        metadataRecord(
          WF_ID,
          '{"active":true,"triggerType":"onCreateOrTriggeringUpdate","criteriaItems":[{"field":"Opportunity.Amount","operation":"greaterThan","value":"1000"}],' +
            '"actions":[{"name":"Set_Stage","type":"FieldUpdate"},{"name":"Notify_ERP","type":"OutboundMessage"},{"name":"Follow_Up","type":"Task"},{"name":"Mail","type":"Alert"},{"name":"Missing","type":"FieldUpdate"}],' +
            '"workflowTimeTriggers":[{"timeLength":"1","workflowTimeTriggerUnit":"Days","offsetFromField":"Opportunity.CloseDate","actions":[{"name":"Set_Stage","type":"FieldUpdate"}]}]}'
        )
      )
      .route(
        'FROM WorkflowFieldUpdate WHERE Id',
        metadataRecord(
          FU_ID,
          '{"field":"StageName","operation":"Literal","literalValue":"Negotiation/Review"}'
        )
      )
      .route(
        'FROM CustomField WHERE Id',
        metadataRecord(
          ROLLUP_ID,
          '{"summaryForeignKey":"Opportunity.AccountId","summaryOperation":"sum","summarizedField":"Opportunity.Amount",' +
          '"summaryFilterItems":[{"field":"Opportunity.StageName","operation":"equals","value":"Closed Won"}]}'
        )
      )
      .route(
        'FROM ApexClass LIMIT 1',
        records('[{"Id":"01p000000000001AAA"}]')
      );
  }

  /**
   * @description A record-triggered flow source item that matches FLOW_METADATA.
   * @return The source item
   */
  public static AL_SourceItem flowItem() {
    AL_SourceItem sourceItem = new AL_SourceItem(
      'Flow',
      '300000000000001AAA',
      'Opp_SetDefaults',
      'Opp Set Defaults'
    );
    sourceItem.collectorClass = 'AL_FlowCollector';
    sourceItem.objectApiName = 'Opportunity';
    sourceItem.put('versionId', FLOW_VERSION_ID)
      .put('triggerType', 'RecordBeforeSave')
      .put('recordTriggerType', 'CreateAndUpdate')
      .put('triggerOrder', 10);
    return sourceItem;
  }

  /**
   * @description A Process Builder source item that matches PB_METADATA.
   * @return The source item
   */
  public static AL_SourceItem pbItem() {
    AL_SourceItem sourceItem = new AL_SourceItem(
      'Process Builder',
      '300000000000002AAA',
      'PB_Opportunity_Legacy',
      'PB Opportunity Legacy'
    );
    sourceItem.collectorClass = 'AL_FlowCollector';
    sourceItem.objectApiName = 'Opportunity';
    sourceItem.put('versionId', PB_VERSION_ID).put('processType', 'Workflow');
    return sourceItem;
  }

  // ------------------------------------------------------------------ seeded conflict scenario

  /**
   * @description Inserts a scan for all four events.
   * @param objectApiName Object scanned
   * @param status Scan status
   * @return The inserted scan
   */
  public static AL_Scan__c newScan(String objectApiName, String status) {
    AL_Scan__c scan = new AL_Scan__c(
      Object_API_Name__c = objectApiName,
      Events__c = 'Insert;Update;Delete;Undelete',
      Status__c = status
    );
    insert scan;
    return scan;
  }

  /**
   * @description Builds (does not insert) an active, fully parsed automation row.
   * @param scanId Parent scan
   * @param automationType Type__c value
   * @param developerName Developer name, also used as label and name
   * @param phaseCode AL_Phases code
   * @param events Events__c value
   * @param entryCondition Entry_Condition__c value
   * @return The automation row
   */
  public static AL_Automation__c automation(
    Id scanId,
    String automationType,
    String developerName,
    String phaseCode,
    String events,
    String entryCondition
  ) {
    AL_Automation__c automationRecord = new AL_Automation__c(
      Scan__c = scanId,
      Name = developerName,
      Type__c = automationType,
      Label__c = developerName,
      Developer_Name__c = developerName,
      Is_Active__c = true,
      Events__c = events,
      Entry_Condition__c = entryCondition,
      Parse_Confidence__c = 'Certain',
      Setup_URL__c = 'https://example.com/' + developerName
    );
    AL_Phases.apply(automationRecord, phaseCode);
    return automationRecord;
  }

  /**
   * @description Builds (does not insert) an Opportunity field touch for an inserted automation.
   * @param automationRecord Inserted automation
   * @param fieldName Opportunity field
   * @param access Read or Write
   * @param confidence Confidence__c value
   * @return The field touch row
   */
  public static AL_Field_Touch__c touch(
    AL_Automation__c automationRecord,
    String fieldName,
    String access,
    String confidence
  ) {
    return new AL_Field_Touch__c(
      Automation__c = automationRecord.Id,
      Scan__c = automationRecord.Scan__c,
      Object_API_Name__c = 'Opportunity',
      Field_API_Name__c = fieldName,
      Access__c = access,
      Confidence__c = confidence,
      Source_Element__c = 'element',
      Value_Expression__c = access == 'Write' ? '\'x\'' : null
    );
  }

  /**
   * @description An Opportunity scan where all 6 rules fire, plus a completed Account scan that updates
   * Opportunity (for CASCADE_LOOP).
   * @return The Opportunity scan
   */
  public static AL_Scan__c seedConflictScan() {
    AL_Scan__c accountScan = newScan('Account', 'Complete');
    AL_Automation__c accountFlow = automation(
      accountScan.Id,
      'Flow',
      'Acc_Sync',
      AL_Phases.AFTER_SAVE_FLOW,
      'Update',
      'Rating = \'Hot\''
    );
    insert accountFlow;
    insert new AL_Object_Action__c(
      Automation__c = accountFlow.Id,
      Target_Object__c = 'Opportunity',
      Action__c = 'Update',
      Confidence__c = 'Certain',
      Source_Element__c = 'Update_Opps'
    );

    AL_Scan__c scan = newScan('Opportunity', 'Analyzing');
    AL_Automation__c setDefaultsFlow = automation(
      scan.Id,
      'Flow',
      'Opp_SetDefaults',
      AL_Phases.BEFORE_SAVE_FLOW,
      'Insert;Update',
      null
    );
    AL_Automation__c opportunityTrigger = automation(
      scan.Id,
      'Apex Trigger',
      'OppTrigger',
      AL_Phases.BEFORE_TRIGGER,
      'Insert;Update',
      'Trigger context: before insert, update'
    );
    opportunityTrigger.Parse_Confidence__c = 'Likely';
    AL_Automation__c validationRule = automation(
      scan.Id,
      'Validation Rule',
      'Require_Close_Reason',
      AL_Phases.VALIDATION_RULES,
      'Insert;Update',
      'ISPICKVAL(StageName, "Closed Lost")'
    );
    AL_Automation__c workflowRule = automation(
      scan.Id,
      'Workflow Rule',
      'WF_Stage',
      AL_Phases.WORKFLOW_RULES,
      'Insert;Update',
      'Amount greaterThan \'1000\''
    );
    AL_Automation__c processBuilder = automation(
      scan.Id,
      'Process Builder',
      'PB_Opportunity_Legacy',
      AL_Phases.PROCESS_BUILDER,
      'Insert;Update',
      'Is Won: StageName = \'Closed Won\''
    );
    AL_Automation__c syncFlow = automation(
      scan.Id,
      'Flow',
      'Opp_Sync',
      AL_Phases.AFTER_SAVE_FLOW,
      'Insert;Update',
      'StageName = \'Closed Won\''
    );
    AL_Automation__c lostFlow = automation(
      scan.Id,
      'Flow',
      'Opp_Lost',
      AL_Phases.AFTER_SAVE_FLOW,
      'Update',
      'StageName = \'Closed Lost\''
    );
    AL_Automation__c managedTrigger = automation(
      scan.Id,
      'Apex Trigger',
      'pkg_OppTrigger',
      AL_Phases.AFTER_TRIGGER,
      'Update',
      null
    );
    managedTrigger.Is_Managed__c = true;
    managedTrigger.Namespace__c = 'pkg';
    managedTrigger.Parse_Confidence__c = 'Not parsed';
    insert new List<AL_Automation__c>{
      setDefaultsFlow,
      opportunityTrigger,
      validationRule,
      workflowRule,
      processBuilder,
      syncFlow,
      lostFlow,
      managedTrigger
    };

    insert new List<AL_Field_Touch__c>{
      touch(setDefaultsFlow, 'Probability', 'Write', 'Certain'),
      touch(opportunityTrigger, 'Probability', 'Write', 'Likely'),
      touch(validationRule, 'StageName', 'Read', 'Certain'),
      touch(workflowRule, 'StageName', 'Write', 'Certain'),
      touch(workflowRule, 'Amount', 'Read', 'Certain'),
      touch(processBuilder, 'StageName', 'Write', 'Certain'),
      touch(syncFlow, 'NextStep', 'Write', 'Certain'),
      touch(lostFlow, 'NextStep', 'Write', 'Certain')
    };
    insert new List<AL_Object_Action__c>{
      new AL_Object_Action__c(
        Automation__c = processBuilder.Id,
        Target_Object__c = 'Account',
        Action__c = 'Update',
        Confidence__c = 'Certain',
        Source_Element__c = 'myRule_1_A2'
      ),
      new AL_Object_Action__c(
        Automation__c = syncFlow.Id,
        Target_Object__c = 'Account',
        Action__c = 'Update',
        Confidence__c = 'Certain',
        Source_Element__c = 'Update_Acc'
      )
    };
    return scan;
  }

  /** Trigger that calls a before handler, an after handler and (from the after handler) a generic DML helper. */
  public static final String HANDLER_TRIGGER_BODY = String.join(
    new List<String>{
      'trigger OppTrigger on Opportunity (before insert, after update) {',
      '    if (Trigger.isBefore) {',
      '        new ALTestOppBeforeHandler().run(Trigger.new);',
      '    } else {',
      '        ALTestOppAfterHandler.run(Trigger.new, Trigger.oldMap);',
      '    }',
      '}'
    },
    '\n'
  );

  /**
   * @description Registers the handler bodies used by HANDLER_TRIGGER_BODY.
   */
  public static void addHandlerBodies() {
    AL_ApexScanner.mapTestBodiesByClassName.put(
      'ALTestOppBeforeHandler',
      'public class ALTestOppBeforeHandler {\n' +
        '    public void run(List<Opportunity> listOpportunities) {\n' +
        '        for (Opportunity opp : listOpportunities) { opp.Description = \'set\'; }\n' +
        '    }\n}'
    );
    AL_ApexScanner.mapTestBodiesByClassName.put(
      'ALTestOppAfterHandler',
      'public class ALTestOppAfterHandler {\n' +
        '    public static void run(List<Opportunity> listOpportunities, Map<Id, SObject> mapOldById) {\n' +
        '        Map<Id, List<Opportunity>> mapOppsByAccountId = new Map<Id, List<Opportunity>>();\n' +
        '        mapOppsByAccountId.put(null, listOpportunities);\n' +
        '        Account parentAccount = new Account();\n' +
        '        parentAccount.put(fieldName, 1);\n' +
        '        List<Account> listAccounts = new List<Account>{ parentAccount };\n' +
        '        update listAccounts;\n' +
        '        ALTestDmlHelper.save(listAccounts);\n' +
        '    }\n}'
    );
    AL_ApexScanner.mapTestBodiesByClassName.put(
      'ALTestDmlHelper',
      'public class ALTestDmlHelper {\n' +
        '    public static void save(List<SObject> listRecords) {\n' +
        '        update listRecords;\n' +
        '        insert listRecords;\n' +
        '    }\n}'
    );
  }
}
