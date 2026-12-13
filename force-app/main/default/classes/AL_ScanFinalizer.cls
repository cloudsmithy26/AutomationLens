/** Marks the scan failed when a job dies from an uncatchable error, such as a governor limit. */
public with sharing class AL_ScanFinalizer implements Finalizer {
    private final Id scanId;

    public AL_ScanFinalizer(Id scanId) {
        this.scanId = scanId;
    }

    public void execute(FinalizerContext ctx) {
        if (ctx.getResult() == ParentJobResult.UNHANDLED_EXCEPTION) {
            Exception e = ctx.getException();
            AL_ScanJob.fail(scanId, e == null ? 'Scan job failed.' : e.getTypeName() + ': ' + e.getMessage());
        }
    }
}
