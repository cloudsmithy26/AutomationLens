/**
 * @description Publishes AL_Scan_Progress__e so the workbench can show the current stage through empApi.
 */
public with sharing class AL_Progress {
    /**
     * @description Publishes one progress event. Never throws: progress is informational only.
     * @param scanId the scan being processed
     * @param stage the current stage code
     * @param message text shown under the progress bar
     * @param processedCount items processed so far
     * @param totalCount items in total
     */
    public static void publish(Id scanId, String stage, String message, Integer processedCount, Integer totalCount) {
        try {
            EventBus.publish(
                new AL_Scan_Progress__e(
                    Scan_Id__c = scanId,
                    Stage__c = stage,
                    Message__c = AL_Util.trunc(message, 255),
                    Processed__c = processedCount,
                    Total__c = totalCount
                )
            );
        } catch (Exception publishException) {
            // Progress is informational; never fail a scan because an event could not be published.
            // The workbench polls the scan record as a fallback, so the warning is only logged.
            System.debug(LoggingLevel.WARN, 'AutomationLens progress event not published: ' + publishException.getMessage());
        }
    }
}
