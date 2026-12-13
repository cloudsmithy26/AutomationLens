/**
 * @description Marks the scan failed when a job dies from an uncatchable error, such as a governor limit.
 */
public with sharing class AL_ScanFinalizer implements Finalizer {
    private final Id scanId;

    /**
     * @description Creates a finalizer for one scan.
     * @param scanId the AL_Scan__c the job works on
     */
    public AL_ScanFinalizer(Id scanId) {
        this.scanId = scanId;
    }

    /**
     * @description Fails the scan when the parent job ended with an unhandled exception.
     * @param finalizerContext context with the job result and exception
     */
    public void execute(FinalizerContext finalizerContext) {
        if (finalizerContext.getResult() == ParentJobResult.UNHANDLED_EXCEPTION) {
            Exception jobException = finalizerContext.getException();
            AL_ScanJob.fail(
                scanId,
                jobException == null ? 'Scan job failed.' : jobException.getTypeName() + ': ' + jobException.getMessage()
            );
        }
    }
}
