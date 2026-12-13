/**
 * @description Starts scans and cleans up old ones.
 */
public with sharing class AL_ScanService {
    /**
     * @description Raised when a scan cannot start.
     */
    public class ScanException extends Exception {
    }

    /**
     * @description Creates a scan record and queues the first job.
     * @param objectApiName the object to scan; matched case-insensitively
     * @param listEvents events to scan; all events when empty
     * @return the new AL_Scan__c Id
     */
    public static Id startScan(String objectApiName, List<String> listEvents) {
        String canonicalObjectName = AL_Schema.canonicalObject(objectApiName);
        if (canonicalObjectName == null) {
            throw new ScanException('Unknown object: ' + objectApiName);
        }
        Set<String> setEvents = new Set<String>();
        if (listEvents != null) {
            setEvents.addAll(listEvents);
        }
        if (setEvents.isEmpty()) {
            setEvents.addAll(AL_Util.ALL_EVENTS);
        }
        List<AL_Scan__c> listPreviousScans = [
            SELECT Id
            FROM AL_Scan__c
            WHERE Object_API_Name__c = :canonicalObjectName AND Status__c = 'Complete'
            WITH USER_MODE
            ORDER BY CreatedDate DESC
            LIMIT 1
        ];
        AL_Scan__c scan = new AL_Scan__c(
            Object_API_Name__c = canonicalObjectName,
            Events__c = AL_Util.eventsString(setEvents),
            Status__c = 'Queued',
            API_Version__c = AL_Settings.apiVersion(),
            Previous_Scan__c = listPreviousScans.isEmpty() ? null : listPreviousScans[0].Id
        );
        Database.insert(scan, AccessLevel.USER_MODE);
        AL_ScanJob.enqueue(new AL_ScanJob(scan.Id));
        return scan.Id;
    }

    /**
     * @description Keeps the newest finished scans per object and deletes the rest.
     * Runs in system mode: this is housekeeping of the app's own data, not user-requested deletion.
     * @param objectApiName the object whose scans are pruned
     * @param keepScanId a scan that is never deleted (the one just finished)
     */
    public static void prune(String objectApiName, Id keepScanId) {
        Integer scansToKeep = Math.max(AL_Settings.scansKept(), 2);
        List<AL_Scan__c> listScans = [
            SELECT Id
            FROM AL_Scan__c
            WHERE Object_API_Name__c = :objectApiName AND Status__c IN ('Complete', 'Failed') AND Id != :keepScanId
            WITH SYSTEM_MODE
            ORDER BY CreatedDate DESC
            LIMIT 200
        ];
        List<AL_Scan__c> listScansToDelete = new List<AL_Scan__c>();
        for (Integer scanIndex = scansToKeep - 1; scanIndex < listScans.size(); scanIndex++) {
            listScansToDelete.add(listScans[scanIndex]);
        }
        if (!listScansToDelete.isEmpty()) {
            Database.delete(listScansToDelete, false, AccessLevel.SYSTEM_MODE);
        }
    }
}
