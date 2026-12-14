/**
 * @description The Queueable chain, one stage per test (callouts cannot follow DML in one test transaction).
 */
@isTest
private class AL_ScanJobTest {
    @isTest
    static void startScanRunsStartStage() {
        System.runAs(AL_TestSupport.user()) {
            Test.startTest();
            Id scanId = AL_ScanService.startScan('opportunity', new List<String>{ 'Update' });
            Test.stopTest();
            AL_Scan__c scan = [SELECT Object_API_Name__c, Status__c, Events__c, Started_At__c FROM AL_Scan__c WHERE Id = :scanId];
            Assert.areEqual('Opportunity', scan.Object_API_Name__c, 'Name is canonicalised');
            Assert.areEqual('Collecting', scan.Status__c);
            Assert.areEqual('Update', scan.Events__c);
            Assert.isNotNull(scan.Started_At__c);
            Assert.areEqual(1, AL_ScanJob.listCaptured.size(), 'Collect stage chained');
            Assert.areEqual(AL_ScanJob.STAGE_COLLECT, AL_ScanJob.listCaptured[0].stage);
        }
    }

    @isTest
    static void startScanRejectsUnknownObject() {
        System.runAs(AL_TestSupport.user()) {
            try {
                AL_ScanService.startScan('Not_An_Object__c', null);
                Assert.fail('Expected an exception');
            } catch (AL_ScanService.ScanException scanException) {
                Assert.isTrue(scanException.getMessage().contains('Not_An_Object__c'));
            }
        }
    }

    @isTest
    static void collectStage() {
        System.runAs(AL_TestSupport.user()) {
            AL_Scan__c scan = AL_TestSupport.newScan('Opportunity', 'Collecting');
            AL_Settings.mapOverridesByName.put(
                'Collectors',
                'AL_ValidationRuleCollector,AL_WorkflowRuleCollector,AL_DuplicateRuleCollector,AL_NoSuchCollector'
            );
            Test.setMock(HttpCalloutMock.class, AL_TestSupport.fullMock());
            AL_ScanJob.captureInTests = true;
            AL_ScanJob scanJob = new AL_ScanJob(scan.Id);
            scanJob.stage = AL_ScanJob.STAGE_COLLECT;
            Test.startTest();
            scanJob.execute(null);
            Test.stopTest();

            AL_Scan__c updatedScan = [SELECT Status__c, Items_Total__c, Warnings__c FROM AL_Scan__c WHERE Id = :scan.Id];
            Assert.areEqual('Parsing', updatedScan.Status__c);
            Assert.isTrue(updatedScan.Items_Total__c >= 2, 'Validation rule and workflow rule found');
            Assert.isTrue(updatedScan.Warnings__c.contains('AL_NoSuchCollector'), 'Unknown collector recorded as a warning');
            AL_ScanJob nextJob = AL_ScanJob.listCaptured[0];
            Assert.areEqual(AL_ScanJob.STAGE_PARSE, nextJob.stage);
            Assert.areEqual('Opportunity', nextJob.listItems[0].objectApiName);
        }
    }

    @isTest
    static void parseStageInBatches() {
        System.runAs(AL_TestSupport.user()) {
            AL_Scan__c scan = AL_TestSupport.newScan('Opportunity', 'Parsing');
            AL_Settings.mapOverridesByName.put('Batch_Size', '2');
            Test.setMock(HttpCalloutMock.class, AL_TestSupport.fullMock());
            AL_ScanJob.captureInTests = true;
            AL_SourceItem brokenItem = new AL_SourceItem('Validation Rule', '03d000000000099AAA', 'Broken', 'Broken');
            brokenItem.collectorClass = 'AL_NoSuchCollector';
            brokenItem.objectApiName = 'Opportunity';
            AL_ScanJob scanJob = new AL_ScanJob(scan.Id);
            scanJob.stage = AL_ScanJob.STAGE_PARSE;
            scanJob.listItems = new List<AL_SourceItem>{ AL_TestSupport.flowItem(), brokenItem, AL_TestSupport.pbItem() };
            Test.startTest();
            scanJob.execute(null);
            Test.stopTest();

            Assert.areEqual(4, [SELECT COUNT() FROM AL_Automation__c WHERE Scan__c = :scan.Id], '3 flow rows plus a Not parsed row');
            Assert.areEqual(1, [SELECT COUNT() FROM AL_Automation__c WHERE Scan__c = :scan.Id AND Parse_Confidence__c = 'Not parsed']);
            Assert.isTrue([SELECT COUNT() FROM AL_Field_Touch__c WHERE Scan__c = :scan.Id] > 0, 'Field touches saved');
            AL_Scan__c updatedScan = [SELECT Status__c, Items_Processed__c FROM AL_Scan__c WHERE Id = :scan.Id];
            Assert.areEqual('Parsing', updatedScan.Status__c);
            Assert.areEqual(2, updatedScan.Items_Processed__c);
            Assert.areEqual(AL_ScanJob.STAGE_PARSE, AL_ScanJob.listCaptured[0].stage);
            Assert.areEqual(2, AL_ScanJob.listCaptured[0].nextIndex);
        }
    }

    @isTest
    static void lastParseBatchMovesToAnalyze() {
        System.runAs(AL_TestSupport.user()) {
            AL_Scan__c scan = AL_TestSupport.newScan('Lead', 'Parsing');
            AL_ScanJob.captureInTests = true;
            AL_SourceItem sourceItem = new AL_SourceItem('Assignment Rule', '01Q000000000009AAA', 'Std', 'Std');
            sourceItem.collectorClass = 'AL_AssignmentRuleCollector';
            sourceItem.objectApiName = 'Lead';
            AL_ScanJob scanJob = new AL_ScanJob(scan.Id);
            scanJob.stage = AL_ScanJob.STAGE_PARSE;
            scanJob.listItems = new List<AL_SourceItem>{ sourceItem };
            scanJob.execute(null);
            Assert.areEqual('Analyzing', [SELECT Status__c FROM AL_Scan__c WHERE Id = :scan.Id].Status__c);
            Assert.areEqual(AL_ScanJob.STAGE_ANALYZE, AL_ScanJob.listCaptured[0].stage);
        }
    }

    @isTest
    static void analyzeStageCompletesAndPrunes() {
        System.runAs(AL_TestSupport.user()) {
            AL_Settings.mapOverridesByName.put('Scans_Kept_Per_Object', '2');
            List<AL_Scan__c> listOldScans = new List<AL_Scan__c>();
            for (Integer scanIndex = 0; scanIndex < 3; scanIndex++) {
                listOldScans.add(new AL_Scan__c(Object_API_Name__c = 'Opportunity', Status__c = 'Complete'));
            }
            insert listOldScans;
            AL_Scan__c scan = AL_TestSupport.seedConflictScan();
            AL_ScanJob scanJob = new AL_ScanJob(scan.Id);
            scanJob.stage = AL_ScanJob.STAGE_ANALYZE;
            Test.startTest();
            scanJob.execute(null);
            Test.stopTest();
            AL_Scan__c updatedScan = [SELECT Status__c, Completed_At__c, Open_Finding_Count__c FROM AL_Scan__c WHERE Id = :scan.Id];
            Assert.areEqual('Complete', updatedScan.Status__c);
            Assert.isTrue(updatedScan.Open_Finding_Count__c > 0, 'Findings counted');
            Assert.areEqual(
                1,
                [SELECT COUNT() FROM AL_Scan__c WHERE Object_API_Name__c = 'Opportunity' AND Id != :scan.Id],
                'Older scans pruned'
            );
        }
    }

    @isTest
    static void failureMarksScanFailed() {
        System.runAs(AL_TestSupport.user()) {
            AL_Scan__c scan = AL_TestSupport.newScan('Opportunity', 'Collecting');
            AL_ScanJob scanJob = new AL_ScanJob(scan.Id);
            scanJob.stage = AL_ScanJob.STAGE_PARSE;
            scanJob.listItems = null; // forces an exception inside the stage
            scanJob.execute(null);
            AL_Scan__c updatedScan = [SELECT Status__c, Error_Message__c FROM AL_Scan__c WHERE Id = :scan.Id];
            Assert.areEqual('Failed', updatedScan.Status__c);
            Assert.isNotNull(updatedScan.Error_Message__c);
        }
    }

    private class FakeFinalizerContext implements FinalizerContext {
        public Id getAsyncApexJobId() {
            return null;
        }
        public String getRequestId() {
            return 'request';
        }
        public ParentJobResult getResult() {
            return ParentJobResult.UNHANDLED_EXCEPTION;
        }
        public Exception getException() {
            return new DmlException('limit');
        }
    }

    @isTest
    static void finalizerMarksFailed() {
        System.runAs(AL_TestSupport.user()) {
            AL_Scan__c scan = AL_TestSupport.newScan('Opportunity', 'Parsing');
            new AL_ScanFinalizer(scan.Id).execute(new FakeFinalizerContext());
            Assert.areEqual('Failed', [SELECT Status__c FROM AL_Scan__c WHERE Id = :scan.Id].Status__c);
        }
    }
}
