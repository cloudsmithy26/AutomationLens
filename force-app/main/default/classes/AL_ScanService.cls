/** Starts scans and cleans up old ones. */
public with sharing class AL_ScanService {
    public class ScanException extends Exception {
    }

    public static Id startScan(String objectApiName, List<String> events) {
        String obj = AL_Schema.canonicalObject(objectApiName);
        if (obj == null) {
            throw new ScanException('Unknown object: ' + objectApiName);
        }
        Set<String> eventSet = new Set<String>();
        if (events != null) {
            eventSet.addAll(events);
        }
        if (eventSet.isEmpty()) {
            eventSet.addAll(AL_Util.ALL_EVENTS);
        }
        List<AL_Scan__c> previous = [
            SELECT Id
            FROM AL_Scan__c
            WHERE Object_API_Name__c = :obj AND Status__c = 'Complete'
            WITH USER_MODE
            ORDER BY CreatedDate DESC
            LIMIT 1
        ];
        AL_Scan__c scan = new AL_Scan__c(
            Object_API_Name__c = obj,
            Events__c = AL_Util.eventsString(eventSet),
            Status__c = 'Queued',
            API_Version__c = AL_Settings.apiVersion(),
            Previous_Scan__c = previous.isEmpty() ? null : previous[0].Id
        );
        Database.insert(scan, AccessLevel.USER_MODE);
        AL_ScanJob.enqueue(new AL_ScanJob(scan.Id));
        return scan.Id;
    }

    /** Keeps the newest N finished scans per object. Runs in system mode: this is housekeeping of app data. */
    public static void prune(String objectApiName, Id keepId) {
        Integer keep = Math.max(AL_Settings.scansKept(), 2);
        List<AL_Scan__c> scans = [
            SELECT Id
            FROM AL_Scan__c
            WHERE Object_API_Name__c = :objectApiName AND Status__c IN ('Complete', 'Failed') AND Id != :keepId
            WITH SYSTEM_MODE
            ORDER BY CreatedDate DESC
            LIMIT 200
        ];
        List<AL_Scan__c> toDelete = new List<AL_Scan__c>();
        for (Integer i = keep - 1; i < scans.size(); i++) {
            toDelete.add(scans[i]);
        }
        if (!toDelete.isEmpty()) {
            Database.delete(toDelete, false, AccessLevel.SYSTEM_MODE);
        }
    }
}
