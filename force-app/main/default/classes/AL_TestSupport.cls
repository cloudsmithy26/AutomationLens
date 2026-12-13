/** Shared fixtures for AutomationLens tests: a routing Tooling API mock, recorded JSON and a seeded conflict scenario. */
@isTest
public class AL_TestSupport {
    public static final String FLOW_VERSION_ID = '301000000000001AAA';
    public static final String PB_VERSION_ID = '301000000000002AAA';
    public static final String VR_ID = '03d000000000001AAA';
    public static final String WF_ID = '01Q000000000001AAA';
    public static final String FU_ID = '04Y000000000001AAA';
    public static final String ROLLUP_ID = '00N000000000001AAA';

    /** Answers Tooling queries by the first route whose key appears in the decoded endpoint. */
    public class ToolingMock implements HttpCalloutMock {
        public List<String> keys = new List<String>();
        public Map<String, String> bodies = new Map<String, String>();
        public Map<String, Integer> statuses = new Map<String, Integer>();
        public List<String> requested = new List<String>();

        public ToolingMock route(String key, String body) {
            return route(key, body, 200);
        }

        public ToolingMock route(String key, String body, Integer status) {
            keys.add(key);
            bodies.put(key, body);
            statuses.put(key, status);
            return this;
        }

        public HttpResponse respond(HttpRequest req) {
            String endpoint = EncodingUtil.urlDecode(req.getEndpoint(), 'UTF-8');
            requested.add(endpoint);
            HttpResponse res = new HttpResponse();
            res.setHeader('Content-Type', 'application/json');
            for (String key : keys) {
                if (endpoint.contains(key)) {
                    res.setStatusCode(statuses.get(key));
                    res.setBody(bodies.get(key));
                    return res;
                }
            }
            res.setStatusCode(404);
            res.setBody('[{"message":"no route","errorCode":"NOT_FOUND"}]');
            return res;
        }
    }

    private static User cachedUser;

    /**
     * A Standard User with the AutomationLens_Admin permission set. The app queries its objects WITH USER_MODE,
     * so tests must run as someone with field-level access, exactly like real users.
     */
    public static User user() {
        if (cachedUser != null) {
            return cachedUser;
        }
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String unique = String.valueOf(Crypto.getRandomInteger()).replace('-', '') + System.currentTimeMillis();
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Lens',
            FirstName = 'Automation',
            Alias = 'allens',
            Email = 'automationlens.test@example.com',
            Username = 'automationlens.' + unique + '@example.com',
            TimeZoneSidKey = 'America/Los_Angeles',
            LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US'
        );
        insert u;
        insert new PermissionSetAssignment(
            AssigneeId = u.Id,
            PermissionSetId = [SELECT Id FROM PermissionSet WHERE Name = 'AutomationLens_Admin' LIMIT 1].Id
        );
        cachedUser = u;
        return u;
    }

    public static String records(String recordsJson) {
        return '{"size":1,"totalSize":1,"done":true,"records":' + recordsJson + '}';
    }

    public static String metadataRecord(String id, String metadataJson) {
        return records('[{"Id":"' + id + '","Metadata":' + metadataJson + '}]');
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

    public static ToolingMock fullMock() {
        return new ToolingMock()
            .route('FROM Flow WHERE Id = \'' + FLOW_VERSION_ID + '\'', metadataRecord(FLOW_VERSION_ID, FLOW_METADATA))
            .route('FROM Flow WHERE Id = \'' + PB_VERSION_ID + '\'', metadataRecord(PB_VERSION_ID, PB_METADATA))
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
                records('[{"Id":"' + WF_ID + '","Name":"WF_Stage","TableEnumOrId":"Opportunity","NamespacePrefix":null,"ManageableState":"unmanaged"}]')
            )
            .route('FROM WorkflowFieldUpdate WHERE SourceTableEnumOrId', records('[{"Id":"' + FU_ID + '","Name":"Set_Stage"}]'))
            .route(
                'FROM WorkflowRule WHERE Id',
                metadataRecord(
                    WF_ID,
                    '{"active":true,"triggerType":"onCreateOrTriggeringUpdate","criteriaItems":[{"field":"Opportunity.Amount","operation":"greaterThan","value":"1000"}],' +
                        '"actions":[{"name":"Set_Stage","type":"FieldUpdate"},{"name":"Notify_ERP","type":"OutboundMessage"},{"name":"Follow_Up","type":"Task"},{"name":"Mail","type":"Alert"},{"name":"Missing","type":"FieldUpdate"}],' +
                        '"workflowTimeTriggers":[{"timeLength":"1","workflowTimeTriggerUnit":"Days","offsetFromField":"Opportunity.CloseDate","actions":[{"name":"Set_Stage","type":"FieldUpdate"}]}]}'
                )
            )
            .route('FROM WorkflowFieldUpdate WHERE Id', metadataRecord(FU_ID, '{"field":"StageName","operation":"Literal","literalValue":"Negotiation/Review"}'))
            .route(
                'FROM CustomField WHERE Id',
                metadataRecord(
                    ROLLUP_ID,
                    '{"summaryForeignKey":"Opportunity.AccountId","summaryOperation":"sum","summarizedField":"Opportunity.Amount",' +
                        '"summaryFilterItems":[{"field":"Opportunity.StageName","operation":"equals","value":"Closed Won"}]}'
                )
            )
            .route('FROM ApexClass LIMIT 1', records('[{"Id":"01p000000000001AAA"}]'));
    }

    public static AL_SourceItem flowItem() {
        AL_SourceItem item = new AL_SourceItem('Flow', '300000000000001AAA', 'Opp_SetDefaults', 'Opp Set Defaults');
        item.collectorClass = 'AL_FlowCollector';
        item.objectApiName = 'Opportunity';
        item.put('versionId', FLOW_VERSION_ID).put('triggerType', 'RecordBeforeSave').put('recordTriggerType', 'CreateAndUpdate').put('triggerOrder', 10);
        return item;
    }

    public static AL_SourceItem pbItem() {
        AL_SourceItem item = new AL_SourceItem('Process Builder', '300000000000002AAA', 'PB_Opportunity_Legacy', 'PB Opportunity Legacy');
        item.collectorClass = 'AL_FlowCollector';
        item.objectApiName = 'Opportunity';
        item.put('versionId', PB_VERSION_ID).put('processType', 'Workflow');
        return item;
    }

    // ------------------------------------------------------------------ seeded conflict scenario

    public static AL_Scan__c newScan(String obj, String status) {
        AL_Scan__c s = new AL_Scan__c(Object_API_Name__c = obj, Events__c = 'Insert;Update;Delete;Undelete', Status__c = status);
        insert s;
        return s;
    }

    public static AL_Automation__c automation(Id scanId, String type, String devName, String phase, String events, String condition) {
        AL_Automation__c a = new AL_Automation__c(
            Scan__c = scanId,
            Name = devName,
            Type__c = type,
            Label__c = devName,
            Developer_Name__c = devName,
            Is_Active__c = true,
            Events__c = events,
            Entry_Condition__c = condition,
            Parse_Confidence__c = 'Certain',
            Setup_URL__c = 'https://example.com/' + devName
        );
        AL_Phases.apply(a, phase);
        return a;
    }

    public static AL_Field_Touch__c touch(AL_Automation__c a, String field, String access, String confidence) {
        return new AL_Field_Touch__c(
            Automation__c = a.Id,
            Scan__c = a.Scan__c,
            Object_API_Name__c = 'Opportunity',
            Field_API_Name__c = field,
            Access__c = access,
            Confidence__c = confidence,
            Source_Element__c = 'element',
            Value_Expression__c = access == 'Write' ? '\'x\'' : null
        );
    }

    /**
     * An Opportunity scan where all 6 rules fire, plus a completed Account scan that updates Opportunity
     * (for CASCADE_LOOP). Returns the Opportunity scan.
     */
    public static AL_Scan__c seedConflictScan() {
        AL_Scan__c accountScan = newScan('Account', 'Complete');
        AL_Automation__c accFlow = automation(accountScan.Id, 'Flow', 'Acc_Sync', AL_Phases.AFTER_SAVE_FLOW, 'Update', 'Rating = \'Hot\'');
        insert accFlow;
        insert new AL_Object_Action__c(Automation__c = accFlow.Id, Target_Object__c = 'Opportunity', Action__c = 'Update', Confidence__c = 'Certain', Source_Element__c = 'Update_Opps');

        AL_Scan__c scan = newScan('Opportunity', 'Analyzing');
        AL_Automation__c setDefaults = automation(scan.Id, 'Flow', 'Opp_SetDefaults', AL_Phases.BEFORE_SAVE_FLOW, 'Insert;Update', null);
        AL_Automation__c trig = automation(scan.Id, 'Apex Trigger', 'OppTrigger', AL_Phases.BEFORE_TRIGGER, 'Insert;Update', 'Trigger context: before insert, update');
        trig.Parse_Confidence__c = 'Likely';
        AL_Automation__c vr = automation(scan.Id, 'Validation Rule', 'Require_Close_Reason', AL_Phases.VALIDATION_RULES, 'Insert;Update', 'ISPICKVAL(StageName, "Closed Lost")');
        AL_Automation__c wf = automation(scan.Id, 'Workflow Rule', 'WF_Stage', AL_Phases.WORKFLOW_RULES, 'Insert;Update', 'Amount greaterThan \'1000\'');
        AL_Automation__c pb = automation(scan.Id, 'Process Builder', 'PB_Opportunity_Legacy', AL_Phases.PROCESS_BUILDER, 'Insert;Update', 'Is Won: StageName = \'Closed Won\'');
        AL_Automation__c sync = automation(scan.Id, 'Flow', 'Opp_Sync', AL_Phases.AFTER_SAVE_FLOW, 'Insert;Update', 'StageName = \'Closed Won\'');
        AL_Automation__c other = automation(scan.Id, 'Flow', 'Opp_Lost', AL_Phases.AFTER_SAVE_FLOW, 'Update', 'StageName = \'Closed Lost\'');
        AL_Automation__c managed = automation(scan.Id, 'Apex Trigger', 'pkg_OppTrigger', AL_Phases.AFTER_TRIGGER, 'Update', null);
        managed.Is_Managed__c = true;
        managed.Namespace__c = 'pkg';
        managed.Parse_Confidence__c = 'Not parsed';
        insert new List<AL_Automation__c>{ setDefaults, trig, vr, wf, pb, sync, other, managed };

        insert new List<AL_Field_Touch__c>{
            touch(setDefaults, 'Probability', 'Write', 'Certain'),
            touch(trig, 'Probability', 'Write', 'Likely'),
            touch(vr, 'StageName', 'Read', 'Certain'),
            touch(wf, 'StageName', 'Write', 'Certain'),
            touch(wf, 'Amount', 'Read', 'Certain'),
            touch(pb, 'StageName', 'Write', 'Certain'),
            touch(sync, 'NextStep', 'Write', 'Certain'),
            touch(other, 'NextStep', 'Write', 'Certain')
        };
        insert new List<AL_Object_Action__c>{
            new AL_Object_Action__c(Automation__c = pb.Id, Target_Object__c = 'Account', Action__c = 'Update', Confidence__c = 'Certain', Source_Element__c = 'myRule_1_A2'),
            new AL_Object_Action__c(Automation__c = sync.Id, Target_Object__c = 'Account', Action__c = 'Update', Confidence__c = 'Certain', Source_Element__c = 'Update_Acc')
        };
        return scan;
    }
}
