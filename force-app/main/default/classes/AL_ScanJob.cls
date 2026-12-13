/**
 * @description A scan is a chain of Queueable jobs:
 *   START    sets Collecting (DML only, so the callouts that follow run in a clean transaction)
 *   COLLECT  runs every collector's light list query (callouts first, DML at the end)
 *   PARSE    parses up to Batch_Size items per job, chaining until done
 *   ANALYZE  runs the finding rules on the saved records (no callouts) and completes the scan
 */
public with sharing class AL_ScanJob implements Queueable, Database.AllowsCallouts {
    public static final String STAGE_START = 'START';
    public static final String STAGE_COLLECT = 'COLLECT_ITEMS';
    public static final String STAGE_PARSE = 'PARSE_ITEMS';
    public static final String STAGE_ANALYZE = 'ANALYZE_SCAN';

    public Id scanId;
    public String stage = STAGE_START;
    public List<AL_SourceItem> listItems = new List<AL_SourceItem>();
    public Integer nextIndex = 0;
    public Integer collectorIndex = 0;

    /** Tests run one stage at a time: chained jobs are captured here instead of enqueued. */
    @TestVisible
    private static List<AL_ScanJob> listCaptured = new List<AL_ScanJob>();

    @TestVisible
    private static Boolean captureInTests = false;

    private static final Integer CALLOUT_HEADROOM = 10;

    /**
     * @description A job at the START stage.
     * @param scanId the scan to run
     */
    public AL_ScanJob(Id scanId) {
        this.scanId = scanId;
    }

    /**
     * @description Queues a job. In tests, chained jobs are captured instead so each stage can be run on its own.
     * @param job the job to queue
     */
    public static void enqueue(AL_ScanJob job) {
        if (Test.isRunningTest() && (captureInTests || System.isQueueable())) {
            listCaptured.add(job);
            return;
        }
        System.enqueueJob(job);
    }

    /**
     * @description Runs the current stage. Any exception marks the scan Failed.
     * @param queueableContext the job context; null when called directly from a test
     */
    public void execute(QueueableContext queueableContext) {
        if (queueableContext != null) {
            System.attachFinalizer(new AL_ScanFinalizer(scanId));
        }
        try {
            if (stage == STAGE_START) {
                runStart();
            } else if (stage == STAGE_COLLECT) {
                runCollect();
            } else if (stage == STAGE_PARSE) {
                runParse();
            } else if (stage == STAGE_ANALYZE) {
                runAnalyze();
            }
        } catch (Exception stageException) {
            fail(scanId, stageException.getMessage() + '\n' + stageException.getStackTraceString());
        }
    }

    private AL_Scan__c loadScan() {
        return AL_ScanSelector.scanById(scanId);
    }

    private void runStart() {
        AL_Scan__c scan = new AL_Scan__c(Id = scanId, Status__c = 'Collecting', Started_At__c = System.now(), Items_Processed__c = 0);
        Database.update(scan, AccessLevel.USER_MODE);
        AL_Progress.publish(scanId, 'Collecting', 'Finding automations', 0, 0);
        chain(STAGE_COLLECT);
    }

    private void runCollect() {
        AL_Scan__c scan = loadScan();
        List<String> listCollectorNames = AL_Settings.collectors();
        List<String> listWarnings = new List<String>();
        while (collectorIndex < listCollectorNames.size()) {
            if (Limits.getCallouts() > Limits.getLimitCallouts() - CALLOUT_HEADROOM) {
                break;
            }
            String collectorName = listCollectorNames[collectorIndex];
            collectorIndex++;
            AL_Collector collector = instantiate(collectorName);
            if (collector == null) {
                listWarnings.add('Collector ' + collectorName + ' not found or does not implement AL_Collector.');
                continue;
            }
            try {
                for (AL_SourceItem sourceItem : collector.collect(scan.Object_API_Name__c)) {
                    sourceItem.collectorClass = collectorName;
                    sourceItem.objectApiName = scan.Object_API_Name__c;
                    listItems.add(sourceItem);
                }
            } catch (Exception collectException) {
                // One collector failing (for example no Named Credential) must not stop the others.
                listWarnings.add(collectorName + ': ' + collectException.getMessage());
            }
        }
        Boolean isDone = collectorIndex >= listCollectorNames.size();
        AL_Scan__c scanUpdate = new AL_Scan__c(Id = scanId, Items_Total__c = listItems.size());
        scanUpdate.Warnings__c = appendWarnings(scan.Warnings__c, listWarnings);
        if (isDone) {
            scanUpdate.Status__c = 'Parsing';
        }
        Database.update(scanUpdate, AccessLevel.USER_MODE);
        AL_Progress.publish(scanId, isDone ? 'Parsing' : 'Collecting', listItems.size() + ' automations found', 0, listItems.size());
        chain(isDone ? STAGE_PARSE : STAGE_COLLECT);
    }

    private void runParse() {
        AL_Scan__c scan = loadScan();
        Integer batchSize = AL_Settings.batchSize();
        Integer processedInJob = 0;
        List<AL_ParseResult.Entry> listEntries = new List<AL_ParseResult.Entry>();
        List<String> listWarnings = new List<String>();
        Map<String, AL_Collector> mapCollectorsByName = new Map<String, AL_Collector>();
        while (nextIndex < listItems.size() && processedInJob < batchSize) {
            if (Limits.getCallouts() > Limits.getLimitCallouts() - CALLOUT_HEADROOM) {
                break;
            }
            if (Limits.getHeapSize() > Limits.getLimitHeapSize() * 0.6) {
                break;
            }
            if (Limits.getCpuTime() > Limits.getLimitCpuTime() * 0.6) {
                break;
            }
            AL_SourceItem sourceItem = listItems[nextIndex];
            nextIndex++;
            processedInJob++;
            try {
                if (!mapCollectorsByName.containsKey(sourceItem.collectorClass)) {
                    mapCollectorsByName.put(sourceItem.collectorClass, instantiate(sourceItem.collectorClass));
                }
                AL_ParseResult parseResult = mapCollectorsByName.get(sourceItem.collectorClass).parse(sourceItem);
                listEntries.addAll(parseResult.listEntries);
                listWarnings.addAll(parseResult.listWarnings);
            } catch (Exception parseException) {
                // The item is still saved, as "Not parsed" with the reason, so nothing is silently dropped.
                listEntries.add(AL_CollectorSupport.notParsed(sourceItem, parseException.getMessage()));
            }
        }
        persist(listEntries);
        Boolean isDone = nextIndex >= listItems.size();
        AL_Scan__c scanUpdate = new AL_Scan__c(Id = scanId, Items_Processed__c = nextIndex, Status__c = isDone ? 'Analyzing' : 'Parsing');
        scanUpdate.Warnings__c = appendWarnings(scan.Warnings__c, listWarnings);
        Database.update(scanUpdate, AccessLevel.USER_MODE);
        AL_Progress.publish(
            scanId,
            isDone ? 'Analyzing' : 'Parsing',
            'Parsed ' + nextIndex + ' of ' + listItems.size(),
            nextIndex,
            listItems.size()
        );
        if (isDone) {
            listItems = new List<AL_SourceItem>();
        }
        chain(isDone ? STAGE_ANALYZE : STAGE_PARSE);
    }

    private void runAnalyze() {
        AL_Scan__c scan = loadScan();
        Integer findingCount = AL_AnalysisService.analyze(scanId);
        Database.update(new AL_Scan__c(Id = scanId, Status__c = 'Complete', Completed_At__c = System.now()), AccessLevel.USER_MODE);
        AL_ScanService.prune(scan.Object_API_Name__c, scanId);
        AL_Progress.publish(
            scanId,
            'Complete',
            findingCount + ' findings',
            Integer.valueOf(scan.Items_Total__c),
            Integer.valueOf(scan.Items_Total__c)
        );
    }

    private void persist(List<AL_ParseResult.Entry> listEntries) {
        if (listEntries.isEmpty()) {
            return;
        }
        List<AL_Automation__c> listAutomations = new List<AL_Automation__c>();
        for (AL_ParseResult.Entry entry : listEntries) {
            entry.automation.Scan__c = scanId;
            if (String.isBlank(entry.automation.Name)) {
                entry.automation.Name = AL_Util.trunc(entry.automation.Label__c, 80);
            }
            listAutomations.add(entry.automation);
        }
        Database.insert(listAutomations, AccessLevel.USER_MODE);
        List<AL_Field_Touch__c> listTouches = new List<AL_Field_Touch__c>();
        List<AL_Object_Action__c> listActions = new List<AL_Object_Action__c>();
        for (AL_ParseResult.Entry entry : listEntries) {
            for (AL_Field_Touch__c fieldTouch : entry.listTouches) {
                fieldTouch.Automation__c = entry.automation.Id;
                fieldTouch.Scan__c = scanId;
                listTouches.add(fieldTouch);
            }
            for (AL_Object_Action__c objectAction : entry.listActions) {
                objectAction.Automation__c = entry.automation.Id;
                listActions.add(objectAction);
            }
        }
        if (!listTouches.isEmpty()) {
            Database.insert(listTouches, AccessLevel.USER_MODE);
        }
        if (!listActions.isEmpty()) {
            Database.insert(listActions, AccessLevel.USER_MODE);
        }
    }

    private void chain(String nextStage) {
        AL_ScanJob nextJob = new AL_ScanJob(scanId);
        nextJob.stage = nextStage;
        nextJob.listItems = listItems;
        nextJob.nextIndex = nextIndex;
        nextJob.collectorIndex = collectorIndex;
        enqueue(nextJob);
    }

    private static AL_Collector instantiate(String className) {
        Type collectorType = Type.forName(className);
        if (collectorType == null) {
            return null;
        }
        Object instance = collectorType.newInstance();
        return instance instanceof AL_Collector ? (AL_Collector) instance : null;
    }

    private static String appendWarnings(String existing, List<String> listWarnings) {
        String combined = existing;
        for (String warning : listWarnings) {
            combined = AL_Util.appendLine(combined, warning, 32000);
        }
        return combined;
    }

    /**
     * @description Marks a scan Failed with the error and publishes a Failed progress event.
     * @param scanId the scan
     * @param message the error shown to the user
     */
    public static void fail(Id scanId, String message) {
        try {
            Database.update(
                new AL_Scan__c(
                    Id = scanId,
                    Status__c = 'Failed',
                    Completed_At__c = System.now(),
                    Error_Message__c = AL_Util.trunc(message, 32000)
                ),
                AccessLevel.USER_MODE
            );
        } catch (Exception updateException) {
            // Nothing else can record the failure; the progress event below still tells the UI.
            System.debug(LoggingLevel.ERROR, 'AutomationLens could not mark scan failed: ' + updateException.getMessage());
        }
        AL_Progress.publish(scanId, 'Failed', message, 0, 0);
    }
}
