@isTest
private class AL_WorkbenchControllerTest {
    @isTest
    static void readViews() {
        System.runAs(AL_TestSupport.user()) {
            AL_Scan__c scan = AL_TestSupport.seedConflictScan();
            AL_AnalysisService.analyze(scan.Id);

            List<AL_WorkbenchController.ScanRow> scans = AL_WorkbenchController.getScans();
            Assert.areEqual(2, scans.size());
            Assert.isTrue(scans[0].isLatest);
            Assert.areEqual('Opportunity', AL_WorkbenchController.getScan(scan.Id).objectApiName);
            Assert.isNull(AL_WorkbenchController.getScan(null));

            AL_WorkbenchController.TimelineView tl = AL_WorkbenchController.getTimeline(scan.Id, 'Update');
            Integer automationCount = 0;
            Integer lastSequence = -1;
            for (AL_WorkbenchController.PhaseView p : tl.phases) {
                Assert.isTrue(p.sequence >= lastSequence, 'Phases in execution order');
                lastSequence = p.sequence;
                automationCount += p.automations.size();
            }
            Assert.areEqual(8, automationCount, 'All Update automations on the timeline');
            Assert.isFalse(tl.hasPrevious);

            Assert.isTrue(AL_WorkbenchController.getTouchedFields(scan.Id).contains('StageName'));
            List<AL_WorkbenchController.FieldMapRow> rows = AL_WorkbenchController.getFieldMap(scan.Id, 'stage');
            Assert.areEqual(3, rows.size(), 'Validation rule read plus two writes');
            Assert.areEqual('Require_Close_Reason', rows[0].automationLabel, 'Execution order');
            Assert.isTrue(AL_WorkbenchController.getFieldMap(scan.Id, '').isEmpty());

            List<AL_WorkbenchController.FindingView> findings = AL_WorkbenchController.getFindings(scan.Id);
            Assert.areEqual('Critical', findings[0].severity, 'Most severe first');
            Assert.isFalse(AL_WorkbenchController.getObjectOptions().isEmpty());
        }
    }

    @isTest
    static void timelineComparesWithPreviousScan() {
        System.runAs(AL_TestSupport.user()) {
            AL_Scan__c previous = AL_TestSupport.newScan('Case', 'Complete');
            AL_Automation__c kept = AL_TestSupport.automation(previous.Id, 'Flow', 'Kept', AL_Phases.AFTER_SAVE_FLOW, 'Update', 'x');
            AL_Automation__c gone = AL_TestSupport.automation(previous.Id, 'Flow', 'Gone', AL_Phases.AFTER_SAVE_FLOW, 'Update', 'x');
            insert new List<AL_Automation__c>{ kept, gone };
            AL_Scan__c current = AL_TestSupport.newScan('Case', 'Complete');
            current.Previous_Scan__c = previous.Id;
            update current;
            AL_Automation__c keptNow = AL_TestSupport.automation(current.Id, 'Flow', 'Kept', AL_Phases.AFTER_SAVE_FLOW, 'Update', 'x');
            keptNow.Last_Modified__c = System.now();
            AL_Automation__c added = AL_TestSupport.automation(current.Id, 'Flow', 'Added', AL_Phases.AFTER_SAVE_FLOW, 'Update', 'x');
            AL_Automation__c orphan = AL_TestSupport.automation(current.Id, 'Flow', 'Orphan', null, 'Update', 'x');
            insert new List<AL_Automation__c>{ keptNow, added, orphan };

            AL_WorkbenchController.TimelineView tl = AL_WorkbenchController.getTimeline(current.Id, 'Update');
            Map<String, String> changes = new Map<String, String>();
            for (AL_WorkbenchController.PhaseView p : tl.phases) {
                for (AL_WorkbenchController.AutomationView a : p.automations) {
                    changes.put(a.developerName, a.change);
                }
            }
            Assert.areEqual('Changed', changes.get('Kept'));
            Assert.areEqual('Added', changes.get('Added'));
            Assert.areEqual(1, tl.removed.size());
            Assert.areEqual('Gone', tl.removed[0].developerName);
        }
    }

    @isTest
    static void actions() {
        System.runAs(AL_TestSupport.user()) {
            AL_Scan__c scan = AL_TestSupport.seedConflictScan();
            Integer count = AL_WorkbenchController.rerunAnalysis(scan.Id);
            Assert.isTrue(count > 0);
            AL_Finding__c f = [SELECT Id FROM AL_Finding__c WHERE Scan__c = :scan.Id LIMIT 1];
            AL_WorkbenchController.setFindingStatus(f.Id, 'Acknowledged');
            Assert.areEqual('Acknowledged', [SELECT Status__c FROM AL_Finding__c WHERE Id = :f.Id].Status__c);
            try {
                AL_WorkbenchController.setFindingStatus(f.Id, 'Bogus');
                Assert.fail('Expected an exception');
            } catch (AuraHandledException e) {
                Assert.isNotNull(e.getMessage());
            }

            Test.startTest();
            Id newId = AL_WorkbenchController.rescan(scan.Id);
            Id another = AL_WorkbenchController.startScan('Account', new List<String>{ 'Insert' });
            Test.stopTest();
            Assert.areNotEqual(scan.Id, newId);
            Assert.isNotNull(another);
            try {
                AL_WorkbenchController.startScan('Nope__x', null);
                Assert.fail('Expected an exception');
            } catch (AuraHandledException e) {
                Assert.isNotNull(e.getMessage());
            }

            AL_WorkbenchController.deleteScans(new List<Id>{ scan.Id });
            Assert.areEqual(0, [SELECT COUNT() FROM AL_Scan__c WHERE Id = :scan.Id]);
            Assert.areEqual(0, [SELECT COUNT() FROM AL_Automation__c WHERE Scan__c = :scan.Id], 'Children deleted with the scan');
        }
    }

    @isTest
    static void setupCheck() {
        System.runAs(AL_TestSupport.user()) {
            Test.setMock(HttpCalloutMock.class, AL_TestSupport.fullMock());
            Test.startTest();
            AL_WorkbenchController.SetupStatus ok = AL_WorkbenchController.checkSetup();
            Test.stopTest();
            Assert.isTrue(ok.ok, ok.message);
            Assert.areEqual('AL_Self', ok.namedCredential);
        }
    }

    @isTest
    static void setupCheckFails() {
        System.runAs(AL_TestSupport.user()) {
            Test.setMock(HttpCalloutMock.class, new AL_TestSupport.ToolingMock());
            Test.startTest();
            AL_WorkbenchController.SetupStatus s = AL_WorkbenchController.checkSetup();
            Test.stopTest();
            Assert.isFalse(s.ok);
            Assert.isTrue(s.message.contains('404'));
        }
    }

    @isTest
    static void dossier() {
        System.runAs(AL_TestSupport.user()) {
            AL_Scan__c scan = AL_TestSupport.seedConflictScan();
            AL_AnalysisService.analyze(scan.Id);
            String md = AL_DossierController.getMarkdown(scan.Id);
            Assert.isTrue(md.startsWith('# Automation dossier: Opportunity'));
            Assert.isTrue(md.contains('## Findings'));
            Assert.isTrue(md.contains('## Execution order: Update'));
            Assert.isTrue(md.contains('**Opportunity.StageName**'));

            String html = AL_Markdown.toHtml(md + '\n\nA `code` and a <script> | pipe');
            Assert.isTrue(html.contains('<h1>'));
            Assert.isTrue(html.contains('<table>'));
            Assert.isTrue(html.contains('<ul>'));
            Assert.isTrue(html.contains('<code>code</code>'));
            Assert.isFalse(html.contains('<script>'), 'Input is escaped');
            Assert.areEqual('', AL_Markdown.toHtml(null));

            PageReference page = Page.AL_DossierPdf;
            page.getParameters().put('scanId', scan.Id);
            Test.setCurrentPage(page);
            AL_DossierPdfController ctrl = new AL_DossierPdfController();
            Assert.isTrue(ctrl.html.contains('Automation dossier'));
            Assert.isTrue(ctrl.title.contains('Opportunity'));

            page.getParameters().put('scanId', 'bad');
            Assert.isTrue(new AL_DossierPdfController().html.contains('Could not build'));
            try {
                AL_DossierController.getMarkdown(null);
                Assert.fail('Expected an exception');
            } catch (AuraHandledException e) {
                Assert.isNotNull(e);
            }
        }
    }
}
