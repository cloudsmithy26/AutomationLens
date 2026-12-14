/**
 * @description Apex for the alWorkbench LWC views. Thin: validates input, calls AL_WorkbenchService or
 * AL_ScanService, and turns errors into AuraHandledException. Read methods are cacheable and read only saved
 * scan data. The view classes below are the JSON contract with the LWC; their property names stay as they are.
 */
public with sharing class AL_WorkbenchController {
    // ------------------------------------------------------------------ view models

    /**
     * @description One scan in the scan list.
     */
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

    /**
     * @description One field read or write of an automation.
     */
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

    /**
     * @description DML an automation does on another object.
     */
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

    /**
     * @description One automation in the timeline. Collections keep their JSON names for the LWC.
     */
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

    /**
     * @description One order-of-execution phase with its automations.
     */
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

    /**
     * @description Automations for one event, by phase, compared with the previous scan.
     */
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

    /**
     * @description One row of the field write map.
     */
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

    /**
     * @description One finding with links to the automations involved.
     */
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

    /**
     * @description Result of the Tooling API connection check.
     */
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

    /**
     * @description A label/value pair for a combobox.
     */
    public class Option {
        @AuraEnabled
        public String label;
        @AuraEnabled
        public String value;

        /**
         * @description Creates an option.
         * @param label the text shown
         * @param value the value returned
         */
        public Option(String label, String value) {
            this.label = label;
            this.value = value;
        }
    }

    // ------------------------------------------------------------------ scans

    /**
     * @description Recent scans for the scan list.
     * @return the scan rows, newest first
     */
    @AuraEnabled(cacheable=true)
    public static List<ScanRow> getScans() {
        return AL_WorkbenchService.scanRows();
    }

    /**
     * @description One scan.
     * @param scanId the scan
     * @return the scan row, or null when not found
     */
    @AuraEnabled(cacheable=true)
    public static ScanRow getScan(Id scanId) {
        return AL_WorkbenchService.scanRow(scanId);
    }

    /**
     * @description Objects that can be scanned.
     * @return label/value options sorted by label
     */
    @AuraEnabled(cacheable=true)
    public static List<Option> getObjectOptions() {
        return AL_WorkbenchService.objectOptions();
    }

    /**
     * @description Starts a scan.
     * @param objectApiName the object to scan
     * @param listEvents the events to scan; all when empty
     * @return the new scan Id
     */
    @AuraEnabled
    public static Id startScan(String objectApiName, List<String> listEvents) {
        if (String.isBlank(objectApiName)) {
            throw auraError('Choose an object to scan.');
        }
        try {
            return AL_ScanService.startScan(objectApiName, listEvents);
        } catch (Exception startException) {
            throw auraError(startException.getMessage());
        }
    }

    /**
     * @description Starts a new scan of the same object and events.
     * @param scanId the scan to repeat
     * @return the new scan Id
     */
    @AuraEnabled
    public static Id rescan(Id scanId) {
        try {
            AL_Scan__c scan = AL_ScanSelector.scanById(scanId);
            if (scan == null) {
                throw new AL_ScanService.ScanException('Scan not found.');
            }
            return AL_ScanService.startScan(scan.Object_API_Name__c, new List<String>(AL_Util.eventSet(scan.Events__c)));
        } catch (Exception rescanException) {
            throw auraError(rescanException.getMessage());
        }
    }

    /**
     * @description Deletes scans the user can delete.
     * @param listScanIds the scans
     */
    @AuraEnabled
    public static void deleteScans(List<Id> listScanIds) {
        if (listScanIds == null || listScanIds.isEmpty()) {
            return;
        }
        try {
            List<AL_Scan__c> listScans = new List<AL_Scan__c>();
            for (Id scanId : listScanIds) {
                listScans.add(new AL_Scan__c(Id = scanId));
            }
            Database.delete(listScans, AccessLevel.USER_MODE);
        } catch (Exception deleteException) {
            throw auraError(deleteException.getMessage());
        }
    }

    /**
     * @description Runs the finding rules again on a saved scan.
     * @param scanId the scan
     * @return the number of findings
     */
    @AuraEnabled
    public static Integer rerunAnalysis(Id scanId) {
        try {
            return AL_AnalysisService.analyze(scanId);
        } catch (Exception analysisException) {
            throw auraError(analysisException.getMessage());
        }
    }

    // ------------------------------------------------------------------ timeline

    /**
     * @description Timeline for one event.
     * @param scanId the scan
     * @param eventName Insert, Update, Delete or Undelete; blank for all
     * @return the timeline
     */
    @AuraEnabled(cacheable=true)
    public static TimelineView getTimeline(Id scanId, String eventName) {
        try {
            return AL_WorkbenchService.timelines(scanId, new List<String>{ eventName }).get(eventName);
        } catch (Exception timelineException) {
            throw auraError(timelineException.getMessage());
        }
    }

    // ------------------------------------------------------------------ field write map

    /**
     * @description Fields written in the scan, for the field picker.
     * @param scanId the scan
     * @return field API names
     */
    @AuraEnabled(cacheable=true)
    public static List<String> getTouchedFields(Id scanId) {
        return AL_WorkbenchService.touchedFields(scanId);
    }

    /**
     * @description Reads and writes of fields matching a search term.
     * @param scanId the scan
     * @param fieldName part of a field name
     * @return the rows in execution order
     */
    @AuraEnabled(cacheable=true)
    public static List<FieldMapRow> getFieldMap(Id scanId, String fieldName) {
        return AL_WorkbenchService.fieldMap(scanId, fieldName);
    }

    // ------------------------------------------------------------------ findings

    /**
     * @description Findings of a scan, most severe first.
     * @param scanId the scan
     * @return the findings
     */
    @AuraEnabled(cacheable=true)
    public static List<FindingView> getFindings(Id scanId) {
        return AL_WorkbenchService.findingViews(scanId);
    }

    /**
     * @description Sets a finding's status.
     * @param findingId the finding
     * @param status New, Acknowledged or Ignored
     */
    @AuraEnabled
    public static void setFindingStatus(Id findingId, String status) {
        if (status != 'New' && status != 'Acknowledged' && status != 'Ignored') {
            throw auraError('Unknown status: ' + status);
        }
        try {
            Database.update(new AL_Finding__c(Id = findingId, Status__c = status), AccessLevel.USER_MODE);
        } catch (Exception updateException) {
            throw auraError(updateException.getMessage());
        }
    }

    // ------------------------------------------------------------------ setup

    /**
     * @description Checks that the Named Credential reaches the Tooling API.
     * @return the status shown by the setup banner
     */
    @AuraEnabled
    public static SetupStatus checkSetup() {
        return AL_WorkbenchService.setupStatus();
    }

    private static AuraHandledException auraError(String message) {
        AuraHandledException auraException = new AuraHandledException(message);
        auraException.setMessage(message);
        return auraException;
    }
}
