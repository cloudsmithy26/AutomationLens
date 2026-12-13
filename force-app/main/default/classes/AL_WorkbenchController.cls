/** Apex for the alWorkbench LWC views. Read methods are cacheable and read only saved scan data. */
public with sharing class AL_WorkbenchController {
    // ------------------------------------------------------------------ view models

    public class ScanRow {
        @AuraEnabled
        public Id id;
        @AuraEnabled
        public String name;
        @AuraEnabled
        public String objectApiName;
        @AuraEnabled
        public String events;
        @AuraEnabled
        public String status;
        @AuraEnabled
        public Datetime startedAt;
        @AuraEnabled
        public Datetime completedAt;
        @AuraEnabled
        public Decimal automationCount;
        @AuraEnabled
        public Decimal openFindingCount;
        @AuraEnabled
        public Decimal itemsTotal;
        @AuraEnabled
        public Decimal itemsProcessed;
        @AuraEnabled
        public String errorMessage;
        @AuraEnabled
        public String warnings;
        @AuraEnabled
        public Id previousScanId;
        @AuraEnabled
        public Boolean isLatest = false;
    }

    public class TouchView {
        @AuraEnabled
        public Id id;
        @AuraEnabled
        public String objectApiName;
        @AuraEnabled
        public String field;
        @AuraEnabled
        public String access;
        @AuraEnabled
        public String confidence;
        @AuraEnabled
        public String source;
        @AuraEnabled
        public String value;
        @AuraEnabled
        public Boolean unknown;
    }

    public class ActionView {
        @AuraEnabled
        public String targetObject;
        @AuraEnabled
        public String action;
        @AuraEnabled
        public String confidence;
        @AuraEnabled
        public String source;
    }

    public class AutomationView {
        @AuraEnabled
        public Id id;
        @AuraEnabled
        public String label;
        @AuraEnabled
        public String type;
        @AuraEnabled
        public String developerName;
        @AuraEnabled
        public String namespace;
        @AuraEnabled
        public Boolean isActive;
        @AuraEnabled
        public Boolean isManaged;
        @AuraEnabled
        public String confidence;
        @AuraEnabled
        public String entryCondition;
        @AuraEnabled
        public String handlerClass;
        @AuraEnabled
        public String setupUrl;
        @AuraEnabled
        public Decimal orderInPhase;
        @AuraEnabled
        public String events;
        @AuraEnabled
        public String phase;
        @AuraEnabled
        public String notes;
        @AuraEnabled
        public Datetime lastModified;
        @AuraEnabled
        public String lastModifiedBy;
        @AuraEnabled
        public String change;
        @AuraEnabled
        public List<TouchView> writes = new List<TouchView>();
        @AuraEnabled
        public List<TouchView> reads = new List<TouchView>();
        @AuraEnabled
        public List<ActionView> actions = new List<ActionView>();
    }

    public class PhaseView {
        @AuraEnabled
        public String code;
        @AuraEnabled
        public String label;
        @AuraEnabled
        public Integer sequence;
        @AuraEnabled
        public String notes;
        @AuraEnabled
        public List<AutomationView> automations = new List<AutomationView>();
    }

    public class TimelineView {
        @AuraEnabled
        public String objectApiName;
        @AuraEnabled
        public String event;
        @AuraEnabled
        public Boolean hasPrevious = false;
        @AuraEnabled
        public List<PhaseView> phases = new List<PhaseView>();
        @AuraEnabled
        public List<AutomationView> removed = new List<AutomationView>();
    }

    public class FieldMapRow {
        @AuraEnabled
        public Id id;
        @AuraEnabled
        public Id automationId;
        @AuraEnabled
        public String automationLabel;
        @AuraEnabled
        public String automationType;
        @AuraEnabled
        public String phase;
        @AuraEnabled
        public Decimal phaseSequence;
        @AuraEnabled
        public Decimal orderInPhase;
        @AuraEnabled
        public String events;
        @AuraEnabled
        public String objectApiName;
        @AuraEnabled
        public String field;
        @AuraEnabled
        public String access;
        @AuraEnabled
        public String confidence;
        @AuraEnabled
        public String source;
        @AuraEnabled
        public String value;
        @AuraEnabled
        public Boolean unknown;
        @AuraEnabled
        public Boolean isActive;
        @AuraEnabled
        public String setupUrl;
    }

    public class FindingView {
        @AuraEnabled
        public Id id;
        @AuraEnabled
        public String name;
        @AuraEnabled
        public String ruleCode;
        @AuraEnabled
        public String severity;
        @AuraEnabled
        public String field;
        @AuraEnabled
        public String event;
        @AuraEnabled
        public String message;
        @AuraEnabled
        public String detail;
        @AuraEnabled
        public String status;
        @AuraEnabled
        public Id primaryId;
        @AuraEnabled
        public String primaryLabel;
        @AuraEnabled
        public String primaryUrl;
        @AuraEnabled
        public Id secondaryId;
        @AuraEnabled
        public String secondaryLabel;
        @AuraEnabled
        public String secondaryUrl;
    }

    public class SetupStatus {
        @AuraEnabled
        public Boolean ok = false;
        @AuraEnabled
        public String message;
        @AuraEnabled
        public String namedCredential;
        @AuraEnabled
        public String orgUrl;
        @AuraEnabled
        public String apiVersion;
    }

    public class Option {
        @AuraEnabled
        public String label;
        @AuraEnabled
        public String value;

        public Option(String label, String value) {
            this.label = label;
            this.value = value;
        }
    }

    // ------------------------------------------------------------------ scans

    @AuraEnabled(cacheable=true)
    public static List<ScanRow> getScans() {
        List<ScanRow> rows = new List<ScanRow>();
        Set<String> seenObjects = new Set<String>();
        for (AL_Scan__c s : [
            SELECT
                Id,
                Name,
                Object_API_Name__c,
                Events__c,
                Status__c,
                Started_At__c,
                Completed_At__c,
                Automation_Count__c,
                Open_Finding_Count__c,
                Items_Total__c,
                Items_Processed__c,
                Error_Message__c,
                Warnings__c,
                Previous_Scan__c
            FROM AL_Scan__c
            WITH USER_MODE
            ORDER BY CreatedDate DESC
            LIMIT 500
        ]) {
            rows.add(toRow(s, seenObjects.add(s.Object_API_Name__c.toLowerCase())));
        }
        return rows;
    }

    @AuraEnabled(cacheable=true)
    public static ScanRow getScan(Id scanId) {
        List<AL_Scan__c> scans = [
            SELECT
                Id,
                Name,
                Object_API_Name__c,
                Events__c,
                Status__c,
                Started_At__c,
                Completed_At__c,
                Automation_Count__c,
                Open_Finding_Count__c,
                Items_Total__c,
                Items_Processed__c,
                Error_Message__c,
                Warnings__c,
                Previous_Scan__c
            FROM AL_Scan__c
            WHERE Id = :scanId
            WITH USER_MODE
        ];
        return scans.isEmpty() ? null : toRow(scans[0], false);
    }

    private static ScanRow toRow(AL_Scan__c s, Boolean isLatest) {
        ScanRow r = new ScanRow();
        r.id = s.Id;
        r.name = s.Name;
        r.objectApiName = s.Object_API_Name__c;
        r.events = s.Events__c;
        r.status = s.Status__c;
        r.startedAt = s.Started_At__c;
        r.completedAt = s.Completed_At__c;
        r.automationCount = s.Automation_Count__c;
        r.openFindingCount = s.Open_Finding_Count__c;
        r.itemsTotal = s.Items_Total__c;
        r.itemsProcessed = s.Items_Processed__c;
        r.errorMessage = s.Error_Message__c;
        r.warnings = s.Warnings__c;
        r.previousScanId = s.Previous_Scan__c;
        r.isLatest = isLatest;
        return r;
    }

    @AuraEnabled(cacheable=true)
    public static List<Option> getObjectOptions() {
        Map<String, Option> byLabel = new Map<String, Option>();
        // EntityDefinition does not support queryMore, so page by API name in batches of 200.
        String last = '';
        for (Integer page = 0; page < 25; page++) {
            List<EntityDefinition> rows = [
                SELECT QualifiedApiName, Label
                FROM EntityDefinition
                WHERE IsApexTriggerable = TRUE AND IsCustomSetting = FALSE AND QualifiedApiName > :last
                ORDER BY QualifiedApiName
                LIMIT 200
            ];
            for (EntityDefinition ed : rows) {
                if (!ed.QualifiedApiName.startsWith('AL_')) {
                    String label = ed.Label + ' (' + ed.QualifiedApiName + ')';
                    byLabel.put(label.toLowerCase(), new Option(label, ed.QualifiedApiName));
                }
            }
            if (rows.size() < 200) {
                break;
            }
            last = rows[rows.size() - 1].QualifiedApiName;
        }
        List<String> keys = new List<String>(byLabel.keySet());
        keys.sort();
        List<Option> options = new List<Option>();
        for (String k : keys) {
            options.add(byLabel.get(k));
        }
        return options;
    }

    @AuraEnabled
    public static Id startScan(String objectApiName, List<String> events) {
        try {
            return AL_ScanService.startScan(objectApiName, events);
        } catch (Exception e) {
            throw auraError(e);
        }
    }

    @AuraEnabled
    public static Id rescan(Id scanId) {
        try {
            AL_Scan__c s = [SELECT Object_API_Name__c, Events__c FROM AL_Scan__c WHERE Id = :scanId WITH USER_MODE];
            return AL_ScanService.startScan(s.Object_API_Name__c, new List<String>(AL_Util.eventSet(s.Events__c)));
        } catch (Exception e) {
            throw auraError(e);
        }
    }

    @AuraEnabled
    public static void deleteScans(List<Id> scanIds) {
        try {
            List<AL_Scan__c> scans = new List<AL_Scan__c>();
            for (Id i : scanIds) {
                scans.add(new AL_Scan__c(Id = i));
            }
            Database.delete(scans, AccessLevel.USER_MODE);
        } catch (Exception e) {
            throw auraError(e);
        }
    }

    @AuraEnabled
    public static Integer rerunAnalysis(Id scanId) {
        try {
            return AL_AnalysisService.analyze(scanId);
        } catch (Exception e) {
            throw auraError(e);
        }
    }

    // ------------------------------------------------------------------ timeline

    @AuraEnabled(cacheable=true)
    public static TimelineView getTimeline(Id scanId, String eventName) {
        AL_Scan__c scan = [SELECT Id, Object_API_Name__c, Previous_Scan__c FROM AL_Scan__c WHERE Id = :scanId WITH USER_MODE];
        TimelineView view = new TimelineView();
        view.objectApiName = scan.Object_API_Name__c;
        view.event = eventName;
        view.hasPrevious = scan.Previous_Scan__c != null;

        Map<String, AL_Automation__c> previous = new Map<String, AL_Automation__c>();
        if (scan.Previous_Scan__c != null) {
            for (AL_Automation__c p : queryAutomations(scan.Previous_Scan__c)) {
                previous.put(AL_AnalysisContext.automationKey(p), p);
            }
        }

        Map<String, PhaseView> phases = new Map<String, PhaseView>();
        for (AL_Phases.Phase p : AL_Phases.ordered()) {
            if (String.isBlank(eventName) || p.events.contains(eventName)) {
                PhaseView pv = new PhaseView();
                pv.code = p.code;
                pv.label = p.label;
                pv.sequence = p.sequence;
                pv.notes = p.notes;
                phases.put(p.code, pv);
                view.phases.add(pv);
            }
        }
        Set<String> currentKeys = new Set<String>();
        for (AL_Automation__c a : queryAutomations(scanId)) {
            String key = AL_AnalysisContext.automationKey(a);
            currentKeys.add(key);
            if (String.isNotBlank(eventName) && !AL_Util.hasEvent(a.Events__c, eventName)) {
                continue;
            }
            AutomationView av = toView(a);
            if (view.hasPrevious) {
                AL_Automation__c p = previous.get(key);
                if (p == null) {
                    av.change = 'Added';
                } else if (p.Last_Modified__c != a.Last_Modified__c || p.Is_Active__c != a.Is_Active__c) {
                    av.change = 'Changed';
                }
            }
            PhaseView pv = phases.get(a.Phase__c);
            if (pv == null) {
                pv = new PhaseView();
                pv.code = a.Phase__c;
                pv.label = String.isBlank(a.Phase__c) ? 'Unknown phase' : AL_Phases.label(a.Phase__c);
                pv.sequence = 999;
                phases.put(a.Phase__c, pv);
                view.phases.add(pv);
            }
            pv.automations.add(av);
        }
        for (String key : previous.keySet()) {
            AL_Automation__c p = previous.get(key);
            if (!currentKeys.contains(key) && (String.isBlank(eventName) || AL_Util.hasEvent(p.Events__c, eventName))) {
                AutomationView av = toView(p);
                av.change = 'Removed';
                view.removed.add(av);
            }
        }
        return view;
    }

    private static List<AL_Automation__c> queryAutomations(Id scanId) {
        return [
            SELECT
                Id,
                Label__c,
                Type__c,
                Developer_Name__c,
                Namespace__c,
                Is_Active__c,
                Is_Managed__c,
                Parse_Confidence__c,
                Entry_Condition__c,
                Handler_Class__c,
                Setup_URL__c,
                Order_In_Phase__c,
                Events__c,
                Phase__c,
                Phase_Sequence__c,
                Parse_Notes__c,
                Last_Modified__c,
                Last_Modified_By__c,
                (
                    SELECT Id, Object_API_Name__c, Field_API_Name__c, Access__c, Confidence__c, Source_Element__c, Value_Expression__c, Is_Unknown_Field__c
                    FROM Field_Touches__r
                    ORDER BY Access__c DESC, Field_API_Name__c
                ),
                (SELECT Target_Object__c, Action__c, Confidence__c, Source_Element__c FROM Object_Actions__r ORDER BY Target_Object__c)
            FROM AL_Automation__c
            WHERE Scan__c = :scanId
            WITH USER_MODE
            ORDER BY Phase_Sequence__c ASC NULLS LAST, Order_In_Phase__c ASC NULLS LAST, Label__c ASC
        ];
    }

    private static AutomationView toView(AL_Automation__c a) {
        AutomationView av = new AutomationView();
        av.id = a.Id;
        av.label = a.Label__c;
        av.type = a.Type__c;
        av.developerName = a.Developer_Name__c;
        av.namespace = a.Namespace__c;
        av.isActive = a.Is_Active__c;
        av.isManaged = a.Is_Managed__c;
        av.confidence = a.Parse_Confidence__c;
        av.entryCondition = a.Entry_Condition__c;
        av.handlerClass = a.Handler_Class__c;
        av.setupUrl = a.Setup_URL__c;
        av.orderInPhase = a.Order_In_Phase__c;
        av.events = a.Events__c;
        av.phase = a.Phase__c;
        av.notes = a.Parse_Notes__c;
        av.lastModified = a.Last_Modified__c;
        av.lastModifiedBy = a.Last_Modified_By__c;
        for (AL_Field_Touch__c t : a.Field_Touches__r) {
            TouchView tv = new TouchView();
            tv.id = t.Id;
            tv.objectApiName = t.Object_API_Name__c;
            tv.field = t.Field_API_Name__c;
            tv.access = t.Access__c;
            tv.confidence = t.Confidence__c;
            tv.source = t.Source_Element__c;
            tv.value = t.Value_Expression__c;
            tv.unknown = t.Is_Unknown_Field__c;
            if (t.Access__c == 'Write') {
                av.writes.add(tv);
            } else {
                av.reads.add(tv);
            }
        }
        for (AL_Object_Action__c oa : a.Object_Actions__r) {
            ActionView v = new ActionView();
            v.targetObject = oa.Target_Object__c;
            v.action = oa.Action__c;
            v.confidence = oa.Confidence__c;
            v.source = oa.Source_Element__c;
            av.actions.add(v);
        }
        return av;
    }

    // ------------------------------------------------------------------ field write map

    @AuraEnabled(cacheable=true)
    public static List<String> getTouchedFields(Id scanId) {
        List<String> fields = new List<String>();
        for (AggregateResult ar : [
            SELECT Field_API_Name__c f
            FROM AL_Field_Touch__c
            WHERE Scan__c = :scanId AND Access__c = 'Write'
            WITH USER_MODE
            GROUP BY Field_API_Name__c
            ORDER BY Field_API_Name__c
            LIMIT 500
        ]) {
            fields.add((String) ar.get('f'));
        }
        return fields;
    }

    @AuraEnabled(cacheable=true)
    public static List<FieldMapRow> getFieldMap(Id scanId, String fieldName) {
        List<FieldMapRow> rows = new List<FieldMapRow>();
        if (String.isBlank(fieldName)) {
            return rows;
        }
        String term = '%' + fieldName.trim().replace('%', '').replace('_', '\\_') + '%';
        for (AL_Field_Touch__c t : [
            SELECT
                Id,
                Object_API_Name__c,
                Field_API_Name__c,
                Access__c,
                Confidence__c,
                Source_Element__c,
                Value_Expression__c,
                Is_Unknown_Field__c,
                Automation__c,
                Automation__r.Label__c,
                Automation__r.Type__c,
                Automation__r.Phase__c,
                Automation__r.Phase_Sequence__c,
                Automation__r.Order_In_Phase__c,
                Automation__r.Events__c,
                Automation__r.Is_Active__c,
                Automation__r.Setup_URL__c
            FROM AL_Field_Touch__c
            WHERE Scan__c = :scanId AND Field_API_Name__c LIKE :term
            WITH USER_MODE
            ORDER BY
                Field_API_Name__c,
                Automation__r.Phase_Sequence__c ASC NULLS LAST,
                Automation__r.Order_In_Phase__c ASC NULLS LAST,
                Automation__r.Label__c,
                Access__c
            LIMIT 1000
        ]) {
            FieldMapRow r = new FieldMapRow();
            r.id = t.Id;
            r.automationId = t.Automation__c;
            r.automationLabel = t.Automation__r.Label__c;
            r.automationType = t.Automation__r.Type__c;
            r.phase = AL_Phases.label(t.Automation__r.Phase__c);
            r.phaseSequence = t.Automation__r.Phase_Sequence__c;
            r.orderInPhase = t.Automation__r.Order_In_Phase__c;
            r.events = t.Automation__r.Events__c;
            r.objectApiName = t.Object_API_Name__c;
            r.field = t.Field_API_Name__c;
            r.access = t.Access__c;
            r.confidence = t.Confidence__c;
            r.source = t.Source_Element__c;
            r.value = t.Value_Expression__c;
            r.unknown = t.Is_Unknown_Field__c;
            r.isActive = t.Automation__r.Is_Active__c;
            r.setupUrl = t.Automation__r.Setup_URL__c;
            rows.add(r);
        }
        return rows;
    }

    // ------------------------------------------------------------------ findings

    @AuraEnabled(cacheable=true)
    public static List<FindingView> getFindings(Id scanId) {
        List<FindingView> rows = new List<FindingView>();
        Map<String, Integer> severityOrder = new Map<String, Integer>{ 'Critical' => 0, 'Warning' => 1, 'Info' => 2 };
        List<List<FindingView>> buckets = new List<List<FindingView>>{
            new List<FindingView>(),
            new List<FindingView>(),
            new List<FindingView>(),
            new List<FindingView>()
        };
        for (AL_Finding__c f : [
            SELECT
                Id,
                Name,
                Rule_Code__c,
                Severity__c,
                Field_API_Name__c,
                Event__c,
                Message__c,
                Detail__c,
                Status__c,
                Primary_Automation__c,
                Primary_Automation__r.Label__c,
                Primary_Automation__r.Setup_URL__c,
                Secondary_Automation__c,
                Secondary_Automation__r.Label__c,
                Secondary_Automation__r.Setup_URL__c
            FROM AL_Finding__c
            WHERE Scan__c = :scanId
            WITH USER_MODE
            ORDER BY Rule_Code__c, Name
        ]) {
            FindingView v = new FindingView();
            v.id = f.Id;
            v.name = f.Name;
            v.ruleCode = f.Rule_Code__c;
            v.severity = f.Severity__c;
            v.field = f.Field_API_Name__c;
            v.event = f.Event__c;
            v.message = f.Message__c;
            v.detail = f.Detail__c;
            v.status = f.Status__c;
            v.primaryId = f.Primary_Automation__c;
            v.primaryLabel = f.Primary_Automation__r?.Label__c;
            v.primaryUrl = f.Primary_Automation__r?.Setup_URL__c;
            v.secondaryId = f.Secondary_Automation__c;
            v.secondaryLabel = f.Secondary_Automation__r?.Label__c;
            v.secondaryUrl = f.Secondary_Automation__r?.Setup_URL__c;
            Integer idx = severityOrder.containsKey(f.Severity__c) ? severityOrder.get(f.Severity__c) : 3;
            buckets[idx].add(v);
        }
        for (List<FindingView> b : buckets) {
            rows.addAll(b);
        }
        return rows;
    }

    @AuraEnabled
    public static void setFindingStatus(Id findingId, String status) {
        if (status != 'New' && status != 'Acknowledged' && status != 'Ignored') {
            throw new AuraHandledException('Unknown status: ' + status);
        }
        try {
            Database.update(new AL_Finding__c(Id = findingId, Status__c = status), AccessLevel.USER_MODE);
        } catch (Exception e) {
            throw auraError(e);
        }
    }

    // ------------------------------------------------------------------ setup

    @AuraEnabled
    public static SetupStatus checkSetup() {
        SetupStatus s = new SetupStatus();
        s.namedCredential = AL_Settings.namedCredential();
        s.orgUrl = AL_Util.baseUrl();
        s.apiVersion = AL_Settings.apiVersion();
        try {
            new AL_ToolingClient().query('SELECT Id FROM ApexClass LIMIT 1');
            s.ok = true;
            s.message = 'Tooling API reachable through ' + s.namedCredential + '.';
        } catch (Exception e) {
            s.ok = false;
            s.message = e.getMessage();
        }
        return s;
    }

    private static AuraHandledException auraError(Exception e) {
        AuraHandledException ae = new AuraHandledException(e.getMessage());
        ae.setMessage(e.getMessage());
        return ae;
    }
}
