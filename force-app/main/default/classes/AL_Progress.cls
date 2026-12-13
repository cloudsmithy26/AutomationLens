/** Publishes AL_Scan_Progress__e so the workbench can show the current stage through empApi. */
public with sharing class AL_Progress {
    public static void publish(Id scanId, String stage, String message, Integer processed, Integer total) {
        try {
            EventBus.publish(
                new AL_Scan_Progress__e(
                    Scan_Id__c = scanId,
                    Stage__c = stage,
                    Message__c = AL_Util.trunc(message, 255),
                    Processed__c = processed,
                    Total__c = total
                )
            );
        } catch (Exception e) {
            // Progress is informational; never fail a scan because an event could not be published.
            System.debug(LoggingLevel.WARN, 'AutomationLens progress event not published: ' + e.getMessage());
        }
    }
}
