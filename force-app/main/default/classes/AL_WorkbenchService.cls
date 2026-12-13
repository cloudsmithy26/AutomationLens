/**
 * @description Builds the workbench and dossier view models from saved scan data. The view classes live in
 * AL_WorkbenchController because they are the JSON contract with the LWC components.
 */
public with sharing class AL_WorkbenchService {
    private static final Integer MAX_SCAN_ROWS = 500;
    private static final Integer ENTITY_PAGE_SIZE = 200;
    private static final Integer MAX_ENTITY_PAGES = 25;
    private static final Map<String, Integer> SEVERITY_ORDER = new Map<String, Integer>{ 'Critical' => 0, 'Warning' => 1, 'Info' => 2 };

    // ------------------------------------------------------------------ scans

    /**
     * @description Recent scans; the newest scan per object is flagged as latest.
     * @return the scan rows
     */
    public static List<AL_WorkbenchController.ScanRow> scanRows() {
        List<AL_WorkbenchController.ScanRow> listRows = new List<AL_WorkbenchController.ScanRow>();
        Set<String> setSeenObjects = new Set<String>();
        for (AL_Scan__c scan : AL_ScanSelector.recentScans(MAX_SCAN_ROWS)) {
            listRows.add(toRow(scan, setSeenObjects.add(scan.Object_API_Name__c.toLowerCase())));
        }
        return listRows;
    }

    /**
     * @description One scan as a row.
     * @param scanId the scan
     * @return the row, or null when not found
     */
    public static AL_WorkbenchController.ScanRow scanRow(Id scanId) {
        AL_Scan__c scan = AL_ScanSelector.scanById(scanId);
        return scan == null ? null : toRow(scan, false);
    }

    private static AL_WorkbenchController.ScanRow toRow(AL_Scan__c scan, Boolean isLatest) {
        AL_WorkbenchController.ScanRow row = new AL_WorkbenchController.ScanRow();
        row.id = scan.Id;
        row.name = scan.Name;
        row.objectApiName = scan.Object_API_Name__c;
        row.events = scan.Events__c;
        row.status = scan.Status__c;
        row.startedAt = scan.Started_At__c;
        row.completedAt = scan.Completed_At__c;
        row.automationCount = scan.Automation_Count__c;
        row.openFindingCount = scan.Open_Finding_Count__c;
        row.itemsTotal = scan.Items_Total__c;
        row.itemsProcessed = scan.Items_Processed__c;
        row.errorMessage = scan.Error_Message__c;
        row.warnings = scan.Warnings__c;
        row.previousScanId = scan.Previous_Scan__c;
        row.isLatest = isLatest;
        return row;
    }

    /**
     * @description Objects that can have triggers, as label/value options sorted by label.
     * @return the options; AutomationLens's own objects are left out
     */
    public static List<AL_WorkbenchController.Option> objectOptions() {
        Map<String, AL_WorkbenchController.Option> mapOptionsByLabel = new Map<String, AL_WorkbenchController.Option>();
        // EntityDefinition does not support queryMore, so this pages by API name, one query per page,
        // up to MAX_ENTITY_PAGES pages.
        String lastApiName = '';
        for (Integer pageIndex = 0; pageIndex < MAX_ENTITY_PAGES; pageIndex++) {
            List<EntityDefinition> listEntities = [
                SELECT QualifiedApiName, Label
                FROM EntityDefinition
                WHERE IsApexTriggerable = TRUE AND IsCustomSetting = FALSE AND QualifiedApiName > :lastApiName
                ORDER BY QualifiedApiName
                LIMIT :ENTITY_PAGE_SIZE
            ];
            for (EntityDefinition entity : listEntities) {
                if (!entity.QualifiedApiName.startsWith('AL_')) {
                    String label = entity.Label + ' (' + entity.QualifiedApiName + ')';
                    mapOptionsByLabel.put(label.toLowerCase(), new AL_WorkbenchController.Option(label, entity.QualifiedApiName));
                }
            }
            if (listEntities.size() < ENTITY_PAGE_SIZE) {
                break;
            }
            lastApiName = listEntities[listEntities.size() - 1].QualifiedApiName;
        }
        List<String> listLabels = new List<String>(mapOptionsByLabel.keySet());
        listLabels.sort();
        List<AL_WorkbenchController.Option> listOptions = new List<AL_WorkbenchController.Option>();
        for (String label : listLabels) {
            listOptions.add(mapOptionsByLabel.get(label));
        }
        return listOptions;
    }

    // ------------------------------------------------------------------ timeline

    /**
     * @description Timelines for several events from one query, each compared with the previous scan.
     * @param scanId the scan
     * @param listEvents events to build; a blank event means all events
     * @return timelines keyed by event, in the order given
     */
    public static Map<String, AL_WorkbenchController.TimelineView> timelines(Id scanId, List<String> listEvents) {
        AL_Scan__c scan = AL_ScanSelector.scanById(scanId);
        if (scan == null) {
            throw new AL_ScanService.ScanException('Scan not found.');
        }
        Set<Id> setScanIds = new Set<Id>{ scanId };
        if (scan.Previous_Scan__c != null) {
            setScanIds.add(scan.Previous_Scan__c);
        }
        List<AL_Automation__c> listCurrent = new List<AL_Automation__c>();
        Map<String, AL_Automation__c> mapPreviousByKey = new Map<String, AL_Automation__c>();
        for (AL_Automation__c automation : AL_ScanSelector.automationsWithDetails(setScanIds)) {
            if (automation.Scan__c == scanId) {
                listCurrent.add(automation);
            } else {
                mapPreviousByKey.put(AL_AnalysisContext.automationKey(automation), automation);
            }
        }
        Map<String, AL_WorkbenchController.TimelineView> mapTimelinesByEvent = new Map<String, AL_WorkbenchController.TimelineView>();
        for (String eventName : listEvents) {
            mapTimelinesByEvent.put(eventName, buildTimeline(scan, eventName, listCurrent, mapPreviousByKey));
        }
        return mapTimelinesByEvent;
    }

    private static AL_WorkbenchController.TimelineView buildTimeline(
        AL_Scan__c scan,
        String eventName,
        List<AL_Automation__c> listCurrent,
        Map<String, AL_Automation__c> mapPreviousByKey
    ) {
        AL_WorkbenchController.TimelineView timeline = new AL_WorkbenchController.TimelineView();
        timeline.objectApiName = scan.Object_API_Name__c;
        timeline.event = eventName;
        timeline.hasPrevious = scan.Previous_Scan__c != null;

        Map<String, AL_WorkbenchController.PhaseView> mapPhaseViewsByCode = new Map<String, AL_WorkbenchController.PhaseView>();
        for (AL_Phases.Phase phase : AL_Phases.ordered()) {
            if (String.isBlank(eventName) || phase.setEvents.contains(eventName)) {
                AL_WorkbenchController.PhaseView phaseView = new AL_WorkbenchController.PhaseView();
                phaseView.code = phase.code;
                phaseView.label = phase.label;
                phaseView.sequence = phase.sequence;
                phaseView.notes = phase.notes;
                mapPhaseViewsByCode.put(phase.code, phaseView);
                timeline.phases.add(phaseView);
            }
        }
        Set<String> setCurrentKeys = new Set<String>();
        for (AL_Automation__c automation : listCurrent) {
            String automationKey = AL_AnalysisContext.automationKey(automation);
            setCurrentKeys.add(automationKey);
            if (String.isNotBlank(eventName) && !AL_Util.hasEvent(automation.Events__c, eventName)) {
                continue;
            }
            AL_WorkbenchController.AutomationView automationView = toView(automation);
            if (timeline.hasPrevious) {
                AL_Automation__c previous = mapPreviousByKey.get(automationKey);
                if (previous == null) {
                    automationView.change = 'Added';
                } else if (previous.Last_Modified__c != automation.Last_Modified__c || previous.Is_Active__c != automation.Is_Active__c) {
                    automationView.change = 'Changed';
                }
            }
            AL_WorkbenchController.PhaseView phaseView = mapPhaseViewsByCode.get(automation.Phase__c);
            if (phaseView == null) {
                phaseView = new AL_WorkbenchController.PhaseView();
                phaseView.code = automation.Phase__c;
                phaseView.label = String.isBlank(automation.Phase__c) ? 'Unknown phase' : AL_Phases.label(automation.Phase__c);
                phaseView.sequence = 999;
                mapPhaseViewsByCode.put(automation.Phase__c, phaseView);
                timeline.phases.add(phaseView);
            }
            phaseView.automations.add(automationView);
        }
        for (String automationKey : mapPreviousByKey.keySet()) {
            AL_Automation__c previous = mapPreviousByKey.get(automationKey);
            if (!setCurrentKeys.contains(automationKey) && (String.isBlank(eventName) || AL_Util.hasEvent(previous.Events__c, eventName))) {
                AL_WorkbenchController.AutomationView automationView = toView(previous);
                automationView.change = 'Removed';
                timeline.removed.add(automationView);
            }
        }
        return timeline;
    }

    private static AL_WorkbenchController.AutomationView toView(AL_Automation__c automation) {
        AL_WorkbenchController.AutomationView automationView = new AL_WorkbenchController.AutomationView();
        automationView.id = automation.Id;
        automationView.label = automation.Label__c;
        automationView.type = automation.Type__c;
        automationView.developerName = automation.Developer_Name__c;
        automationView.namespace = automation.Namespace__c;
        automationView.isActive = automation.Is_Active__c;
        automationView.isManaged = automation.Is_Managed__c;
        automationView.confidence = automation.Parse_Confidence__c;
        automationView.entryCondition = automation.Entry_Condition__c;
        automationView.handlerClass = automation.Handler_Class__c;
        automationView.setupUrl = automation.Setup_URL__c;
        automationView.orderInPhase = automation.Order_In_Phase__c;
        automationView.events = automation.Events__c;
        automationView.phase = automation.Phase__c;
        automationView.notes = automation.Parse_Notes__c;
        automationView.lastModified = automation.Last_Modified__c;
        automationView.lastModifiedBy = automation.Last_Modified_By__c;
        for (AL_Field_Touch__c fieldTouch : automation.Field_Touches__r) {
            AL_WorkbenchController.TouchView touchView = new AL_WorkbenchController.TouchView();
            touchView.id = fieldTouch.Id;
            touchView.objectApiName = fieldTouch.Object_API_Name__c;
            touchView.field = fieldTouch.Field_API_Name__c;
            touchView.access = fieldTouch.Access__c;
            touchView.confidence = fieldTouch.Confidence__c;
            touchView.source = fieldTouch.Source_Element__c;
            touchView.value = fieldTouch.Value_Expression__c;
            touchView.unknown = fieldTouch.Is_Unknown_Field__c;
            if (fieldTouch.Access__c == 'Write') {
                automationView.writes.add(touchView);
            } else {
                automationView.reads.add(touchView);
            }
        }
        for (AL_Object_Action__c objectAction : automation.Object_Actions__r) {
            AL_WorkbenchController.ActionView actionView = new AL_WorkbenchController.ActionView();
            actionView.targetObject = objectAction.Target_Object__c;
            actionView.action = objectAction.Action__c;
            actionView.confidence = objectAction.Confidence__c;
            actionView.source = objectAction.Source_Element__c;
            automationView.actions.add(actionView);
        }
        return automationView;
    }

    // ------------------------------------------------------------------ field write map

    /**
     * @description Fields written by any automation in the scan.
     * @param scanId the scan
     * @return field API names, sorted
     */
    public static List<String> touchedFields(Id scanId) {
        List<String> listFields = new List<String>();
        for (AggregateResult fieldGroup : [
            SELECT Field_API_Name__c fieldName
            FROM AL_Field_Touch__c
            WHERE Scan__c = :scanId AND Access__c = 'Write'
            WITH USER_MODE
            GROUP BY Field_API_Name__c
            ORDER BY Field_API_Name__c
            LIMIT 500
        ]) {
            listFields.add((String) fieldGroup.get('fieldName'));
        }
        return listFields;
    }

    /**
     * @description Every read and write of fields matching a search term, in execution order.
     * @param scanId the scan
     * @param fieldName part of a field name; wildcards are escaped
     * @return the rows; empty for a blank term
     */
    public static List<AL_WorkbenchController.FieldMapRow> fieldMap(Id scanId, String fieldName) {
        List<AL_WorkbenchController.FieldMapRow> listRows = new List<AL_WorkbenchController.FieldMapRow>();
        if (String.isBlank(fieldName)) {
            return listRows;
        }
        String searchTerm = '%' + fieldName.trim().replace('%', '').replace('_', '\\_') + '%';
        for (AL_Field_Touch__c fieldTouch : [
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
            WHERE Scan__c = :scanId AND Field_API_Name__c LIKE :searchTerm
            WITH USER_MODE
            ORDER BY
                Field_API_Name__c,
                Automation__r.Phase_Sequence__c ASC NULLS LAST,
                Automation__r.Order_In_Phase__c ASC NULLS LAST,
                Automation__r.Label__c,
                Access__c
            LIMIT 1000
        ]) {
            AL_WorkbenchController.FieldMapRow row = new AL_WorkbenchController.FieldMapRow();
            row.id = fieldTouch.Id;
            row.automationId = fieldTouch.Automation__c;
            row.automationLabel = fieldTouch.Automation__r.Label__c;
            row.automationType = fieldTouch.Automation__r.Type__c;
            row.phase = AL_Phases.label(fieldTouch.Automation__r.Phase__c);
            row.phaseSequence = fieldTouch.Automation__r.Phase_Sequence__c;
            row.orderInPhase = fieldTouch.Automation__r.Order_In_Phase__c;
            row.events = fieldTouch.Automation__r.Events__c;
            row.objectApiName = fieldTouch.Object_API_Name__c;
            row.field = fieldTouch.Field_API_Name__c;
            row.access = fieldTouch.Access__c;
            row.confidence = fieldTouch.Confidence__c;
            row.source = fieldTouch.Source_Element__c;
            row.value = fieldTouch.Value_Expression__c;
            row.unknown = fieldTouch.Is_Unknown_Field__c;
            row.isActive = fieldTouch.Automation__r.Is_Active__c;
            row.setupUrl = fieldTouch.Automation__r.Setup_URL__c;
            listRows.add(row);
        }
        return listRows;
    }

    // ------------------------------------------------------------------ findings

    /**
     * @description Findings sorted Critical, Warning, Info, then by rule.
     * @param scanId the scan
     * @return the finding views
     */
    public static List<AL_WorkbenchController.FindingView> findingViews(Id scanId) {
        List<List<AL_WorkbenchController.FindingView>> listBuckets = new List<List<AL_WorkbenchController.FindingView>>{
            new List<AL_WorkbenchController.FindingView>(),
            new List<AL_WorkbenchController.FindingView>(),
            new List<AL_WorkbenchController.FindingView>(),
            new List<AL_WorkbenchController.FindingView>()
        };
        for (AL_Finding__c finding : AL_ScanSelector.findings(scanId)) {
            AL_WorkbenchController.FindingView findingView = new AL_WorkbenchController.FindingView();
            findingView.id = finding.Id;
            findingView.name = finding.Name;
            findingView.ruleCode = finding.Rule_Code__c;
            findingView.severity = finding.Severity__c;
            findingView.field = finding.Field_API_Name__c;
            findingView.event = finding.Event__c;
            findingView.message = finding.Message__c;
            findingView.detail = finding.Detail__c;
            findingView.status = finding.Status__c;
            findingView.primaryId = finding.Primary_Automation__c;
            findingView.primaryLabel = finding.Primary_Automation__r?.Label__c;
            findingView.primaryUrl = finding.Primary_Automation__r?.Setup_URL__c;
            findingView.secondaryId = finding.Secondary_Automation__c;
            findingView.secondaryLabel = finding.Secondary_Automation__r?.Label__c;
            findingView.secondaryUrl = finding.Secondary_Automation__r?.Setup_URL__c;
            Integer bucketIndex = SEVERITY_ORDER.containsKey(finding.Severity__c) ? SEVERITY_ORDER.get(finding.Severity__c) : 3;
            listBuckets[bucketIndex].add(findingView);
        }
        List<AL_WorkbenchController.FindingView> listSorted = new List<AL_WorkbenchController.FindingView>();
        for (List<AL_WorkbenchController.FindingView> listBucket : listBuckets) {
            listSorted.addAll(listBucket);
        }
        return listSorted;
    }

    // ------------------------------------------------------------------ setup

    /**
     * @description Tries one Tooling API query through the Named Credential.
     * @return whether it worked, with the error when it did not
     */
    public static AL_WorkbenchController.SetupStatus setupStatus() {
        AL_WorkbenchController.SetupStatus status = new AL_WorkbenchController.SetupStatus();
        status.namedCredential = AL_Settings.namedCredential();
        status.orgUrl = AL_Util.baseUrl();
        status.apiVersion = AL_Settings.apiVersion();
        try {
            new AL_ToolingClient().query('SELECT Id FROM ApexClass LIMIT 1');
            status.ok = true;
            status.message = 'Tooling API reachable through ' + status.namedCredential + '.';
        } catch (Exception calloutException) {
            // The banner shows this message with a link to the Setup tab.
            status.ok = false;
            status.message = calloutException.getMessage();
        }
        return status;
    }
}
