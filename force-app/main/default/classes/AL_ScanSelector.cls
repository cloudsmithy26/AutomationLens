/**
 * @description SOQL on the AutomationLens objects that more than one class needs. All queries run in user mode.
 */
public with sharing class AL_ScanSelector {
    /**
     * @description Most recent scans, newest first.
     * @param maxRows the most rows to return
     * @return the scans
     */
    public static List<AL_Scan__c> recentScans(Integer maxRows) {
        return [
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
            LIMIT :maxRows
        ];
    }

    /**
     * @description One scan with every field the app reads.
     * @param scanId the scan
     * @return the scan, or null when not found or not visible
     */
    public static AL_Scan__c scanById(Id scanId) {
        List<AL_Scan__c> listScans = [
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
        return listScans.isEmpty() ? null : listScans[0];
    }

    /**
     * @description Automations of the given scans with their field touches and object actions, in execution order.
     * @param setScanIds the scans
     * @return the automations
     */
    public static List<AL_Automation__c> automationsWithDetails(Set<Id> setScanIds) {
        if (setScanIds == null || setScanIds.isEmpty()) {
            return new List<AL_Automation__c>();
        }
        return [
            SELECT
                Id,
                Name,
                Scan__c,
                Label__c,
                Type__c,
                Developer_Name__c,
                Metadata_Id__c,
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
                    SELECT
                        Id,
                        Object_API_Name__c,
                        Field_API_Name__c,
                        Access__c,
                        Confidence__c,
                        Source_Element__c,
                        Value_Expression__c,
                        Is_Unknown_Field__c
                    FROM Field_Touches__r
                    ORDER BY Access__c DESC, Field_API_Name__c
                ),
                (SELECT Id, Target_Object__c, Action__c, Confidence__c, Source_Element__c FROM Object_Actions__r ORDER BY Target_Object__c)
            FROM AL_Automation__c
            WHERE Scan__c IN :setScanIds
            WITH USER_MODE
            ORDER BY Phase_Sequence__c ASC NULLS LAST, Order_In_Phase__c ASC NULLS LAST, Label__c ASC
        ];
    }

    /**
     * @description Field writes of a scan, ordered by field and then execution order.
     * @param scanId the scan
     * @param maxRows the most rows to return
     * @return the write touches with their automation's label and phase
     */
    public static List<AL_Field_Touch__c> writeTouches(Id scanId, Integer maxRows) {
        return [
            SELECT
                Object_API_Name__c,
                Field_API_Name__c,
                Confidence__c,
                Value_Expression__c,
                Automation__r.Label__c,
                Automation__r.Phase__c
            FROM AL_Field_Touch__c
            WHERE Scan__c = :scanId AND Access__c = 'Write'
            WITH USER_MODE
            ORDER BY
                Object_API_Name__c,
                Field_API_Name__c,
                Automation__r.Phase_Sequence__c ASC NULLS LAST,
                Automation__r.Order_In_Phase__c ASC NULLS LAST
            LIMIT :maxRows
        ];
    }

    /**
     * @description Findings of a scan with their automations' labels and links.
     * @param scanId the scan
     * @return the findings, ordered by rule and number
     */
    public static List<AL_Finding__c> findings(Id scanId) {
        return [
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
        ];
    }
}
