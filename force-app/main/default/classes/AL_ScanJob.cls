/**
 * A scan is a chain of Queueable jobs:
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
    public List<AL_SourceItem> items = new List<AL_SourceItem>();
    public Integer nextIndex = 0;
    public Integer collectorIndex = 0;

    /** Tests run one stage at a time: chained jobs are captured here instead of enqueued. */
    @TestVisible
    private static List<AL_ScanJob> captured = new List<AL_ScanJob>();

    private static final Integer CALLOUT_HEADROOM = 10;

    public AL_ScanJob(Id scanId) {
        this.scanId = scanId;
    }

    @TestVisible
    private static Boolean captureInTests = false;

    public static void enqueue(AL_ScanJob job) {
        if (Test.isRunningTest() && (captureInTests || System.isQueueable())) {
            captured.add(job);
            return;
        }
        System.enqueueJob(job);
    }

    public void execute(QueueableContext ctx) {
        if (ctx != null) {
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
        } catch (Exception e) {
            fail(scanId, e.getMessage() + '\n' + e.getStackTraceString());
        }
    }

    private AL_Scan__c loadScan() {
        return [
            SELECT Id, Object_API_Name__c, Events__c, Status__c, Warnings__c, Items_Total__c, Items_Processed__c
            FROM AL_Scan__c
            WHERE Id = :scanId
            WITH USER_MODE
        ];
    }

    private void runStart() {
        AL_Scan__c scan = new AL_Scan__c(Id = scanId, Status__c = 'Collecting', Started_At__c = System.now(), Items_Processed__c = 0);
        Database.update(scan, AccessLevel.USER_MODE);
        AL_Progress.publish(scanId, 'Collecting', 'Finding automations', 0, 0);
        chain(STAGE_COLLECT);
    }

    private void runCollect() {
        AL_Scan__c scan = loadScan();
        List<String> collectors = AL_Settings.collectors();
        List<String> warnings = new List<String>();
        while (collectorIndex < collectors.size()) {
            if (Limits.getCallouts() > Limits.getLimitCallouts() - CALLOUT_HEADROOM) {
                break;
            }
            String name = collectors[collectorIndex];
            collectorIndex++;
            AL_Collector c = instantiate(name);
            if (c == null) {
                warnings.add('Collector ' + name + ' not found or does not implement AL_Collector.');
                continue;
            }
            try {
                for (AL_SourceItem item : c.collect(scan.Object_API_Name__c)) {
                    item.collectorClass = name;
                    item.objectApiName = scan.Object_API_Name__c;
                    items.add(item);
                }
            } catch (Exception e) {
                warnings.add(name + ': ' + e.getMessage());
            }
        }
        Boolean done = collectorIndex >= collectors.size();
        AL_Scan__c upd = new AL_Scan__c(Id = scanId, Items_Total__c = items.size());
        upd.Warnings__c = appendWarnings(scan.Warnings__c, warnings);
        if (done) {
            upd.Status__c = 'Parsing';
        }
        Database.update(upd, AccessLevel.USER_MODE);
        AL_Progress.publish(scanId, done ? 'Parsing' : 'Collecting', items.size() + ' automations found', 0, items.size());
        chain(done ? STAGE_PARSE : STAGE_COLLECT);
    }

    private void runParse() {
        AL_Scan__c scan = loadScan();
        Integer batch = AL_Settings.batchSize();
        Integer processed = 0;
        List<AL_ParseResult.Entry> entries = new List<AL_ParseResult.Entry>();
        List<String> warnings = new List<String>();
        Map<String, AL_Collector> collectors = new Map<String, AL_Collector>();
        while (nextIndex < items.size() && processed < batch) {
            if (Limits.getCallouts() > Limits.getLimitCallouts() - CALLOUT_HEADROOM) {
                break;
            }
            if (Limits.getHeapSize() > Limits.getLimitHeapSize() * 0.6) {
                break;
            }
            if (Limits.getCpuTime() > Limits.getLimitCpuTime() * 0.6) {
                break;
            }
            AL_SourceItem item = items[nextIndex];
            nextIndex++;
            processed++;
            try {
                if (!collectors.containsKey(item.collectorClass)) {
                    collectors.put(item.collectorClass, instantiate(item.collectorClass));
                }
                AL_ParseResult r = collectors.get(item.collectorClass).parse(item);
                entries.addAll(r.entries);
                warnings.addAll(r.warnings);
            } catch (Exception e) {
                entries.add(AL_CollectorSupport.notParsed(item, e.getMessage()));
            }
        }
        persist(entries);
        Boolean done = nextIndex >= items.size();
        AL_Scan__c upd = new AL_Scan__c(Id = scanId, Items_Processed__c = nextIndex, Status__c = done ? 'Analyzing' : 'Parsing');
        upd.Warnings__c = appendWarnings(scan.Warnings__c, warnings);
        Database.update(upd, AccessLevel.USER_MODE);
        AL_Progress.publish(scanId, done ? 'Analyzing' : 'Parsing', 'Parsed ' + nextIndex + ' of ' + items.size(), nextIndex, items.size());
        if (done) {
            items = new List<AL_SourceItem>();
        }
        chain(done ? STAGE_ANALYZE : STAGE_PARSE);
    }

    private void runAnalyze() {
        AL_Scan__c scan = loadScan();
        Integer findings = AL_AnalysisService.analyze(scanId);
        Database.update(new AL_Scan__c(Id = scanId, Status__c = 'Complete', Completed_At__c = System.now()), AccessLevel.USER_MODE);
        AL_ScanService.prune(scan.Object_API_Name__c, scanId);
        AL_Progress.publish(scanId, 'Complete', findings + ' findings', Integer.valueOf(scan.Items_Total__c), Integer.valueOf(scan.Items_Total__c));
    }

    private void persist(List<AL_ParseResult.Entry> entries) {
        if (entries.isEmpty()) {
            return;
        }
        List<AL_Automation__c> automations = new List<AL_Automation__c>();
        for (AL_ParseResult.Entry e : entries) {
            e.automation.Scan__c = scanId;
            if (String.isBlank(e.automation.Name)) {
                e.automation.Name = AL_Util.trunc(e.automation.Label__c, 80);
            }
            automations.add(e.automation);
        }
        Database.insert(automations, AccessLevel.USER_MODE);
        List<AL_Field_Touch__c> touches = new List<AL_Field_Touch__c>();
        List<AL_Object_Action__c> actions = new List<AL_Object_Action__c>();
        for (AL_ParseResult.Entry e : entries) {
            for (AL_Field_Touch__c t : e.touches) {
                t.Automation__c = e.automation.Id;
                t.Scan__c = scanId;
                touches.add(t);
            }
            for (AL_Object_Action__c a : e.actions) {
                a.Automation__c = e.automation.Id;
                actions.add(a);
            }
        }
        if (!touches.isEmpty()) {
            Database.insert(touches, AccessLevel.USER_MODE);
        }
        if (!actions.isEmpty()) {
            Database.insert(actions, AccessLevel.USER_MODE);
        }
    }

    private void chain(String nextStage) {
        AL_ScanJob next = new AL_ScanJob(scanId);
        next.stage = nextStage;
        next.items = items;
        next.nextIndex = nextIndex;
        next.collectorIndex = collectorIndex;
        enqueue(next);
    }

    private static AL_Collector instantiate(String className) {
        Type t = Type.forName(className);
        if (t == null) {
            return null;
        }
        Object o = t.newInstance();
        return o instanceof AL_Collector ? (AL_Collector) o : null;
    }

    private static String appendWarnings(String existing, List<String> warnings) {
        String result = existing;
        for (String w : warnings) {
            result = AL_Util.appendLine(result, w, 32000);
        }
        return result;
    }

    public static void fail(Id scanId, String message) {
        try {
            Database.update(
                new AL_Scan__c(Id = scanId, Status__c = 'Failed', Completed_At__c = System.now(), Error_Message__c = AL_Util.trunc(message, 32000)),
                AccessLevel.USER_MODE
            );
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'AutomationLens could not mark scan failed: ' + e.getMessage());
        }
        AL_Progress.publish(scanId, 'Failed', message, 0, 0);
    }
}
