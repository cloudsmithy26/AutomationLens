/**
 * @description AL_WorkbenchController, AL_WorkbenchService and the dossier: read views, actions, setup check and exports.
 */
@isTest
private class AL_WorkbenchControllerTest {
    @isTest
    static void readViews() {
        System.runAs(AL_TestSupport.user()) {
            AL_Scan__c scan = AL_TestSupport.seedConflictScan();
            AL_AnalysisService.analyze(scan.Id);

            List<AL_WorkbenchController.ScanRow> listScanRows = AL_WorkbenchController.getScans();
            Assert.areEqual(2, listScanRows.size());
            Assert.isTrue(listScanRows[0].isLatest, 'Newest scan per object is flagged');
            Assert.areEqual('Opportunity', AL_WorkbenchController.getScan(scan.Id).objectApiName);
            Assert.isNull(AL_WorkbenchController.getScan(null));

            AL_WorkbenchController.TimelineView timeline = AL_WorkbenchController.getTimeline(scan.Id, 'Update');
            Integer automationCount = 0;
            Integer lastSequence = -1;
            for (AL_WorkbenchController.PhaseView phaseView : timeline.phases) {
                Assert.isTrue(phaseView.sequence >= lastSequence, 'Phases in execution order');
                lastSequence = phaseView.sequence;
                automationCount += phaseView.automations.size();
            }
            Assert.areEqual(8, automationCount, 'All Update automations on the timeline');
            Assert.isFalse(timeline.hasPrevious);

            Assert.isTrue(AL_WorkbenchController.getTouchedFields(scan.Id).contains('StageName'));
            List<AL_WorkbenchController.FieldMapRow> listFieldMapRows = AL_WorkbenchController.getFieldMap(scan.Id, 'stage');
            Assert.areEqual(3, listFieldMapRows.size(), 'Validation rule read plus two writes');
            Assert.areEqual('Require_Close_Reason', listFieldMapRows[0].automationLabel, 'Execution order');
            Assert.isTrue(AL_WorkbenchController.getFieldMap(scan.Id, '').isEmpty());

            List<AL_WorkbenchController.FindingView> listFindingViews = AL_WorkbenchController.getFindings(scan.Id);
            Assert.areEqual('Critical', listFindingViews[0].severity, 'Most severe first');
            Assert.isFalse(AL_WorkbenchController.getObjectOptions().isEmpty());
        }
    }

    @isTest
    static void timelineComparesWithPreviousScan() {
        System.runAs(AL_TestSupport.user()) {
            AL_Scan__c previousScan = AL_TestSupport.newScan('Case', 'Complete');
            AL_Automation__c keptBefore = AL_TestSupport.automation(previousScan.Id, 'Flow', 'Kept', AL_Phases.AFTER_SAVE_FLOW, 'Update', 'Status = \'New\'');
            AL_Automation__c removedFlow = AL_TestSupport.automation(previousScan.Id, 'Flow', 'Gone', AL_Phases.AFTER_SAVE_FLOW, 'Update', 'Status = \'New\'');
            insert new List<AL_Automation__c>{ keptBefore, removedFlow };
            AL_Scan__c currentScan = AL_TestSupport.newScan('Case', 'Complete');
            currentScan.Previous_Scan__c = previousScan.Id;
            update currentScan;
            AL_Automation__c keptNow = AL_TestSupport.automation(currentScan.Id, 'Flow', 'Kept', AL_Phases.AFTER_SAVE_FLOW, 'Update', 'Status = \'New\'');
            keptNow.Last_Modified__c = System.now();
            AL_Automation__c addedFlow = AL_TestSupport.automation(currentScan.Id, 'Flow', 'Added', AL_Phases.AFTER_SAVE_FLOW, 'Update', 'Status = \'New\'');
            AL_Automation__c orphanFlow = AL_TestSupport.automation(currentScan.Id, 'Flow', 'Orphan', null, 'Update', 'Status = \'New\'');
            insert new List<AL_Automation__c>{ keptNow, addedFlow, orphanFlow };

            AL_WorkbenchController.TimelineView timeline = AL_WorkbenchController.getTimeline(currentScan.Id, 'Update');
            Map<String, String> mapChangesByDeveloperName = new Map<String, String>();
            for (AL_WorkbenchController.PhaseView phaseView : timeline.phases) {
                for (AL_WorkbenchController.AutomationView automationView : phaseView.automations) {
                    mapChangesByDeveloperName.put(automationView.developerName, automationView.change);
                }
            }
            Assert.isTrue(timeline.hasPrevious);
            Assert.areEqual('Changed', mapChangesByDeveloperName.get('Kept'));
            Assert.areEqual('Added', mapChangesByDeveloperName.get('Added'));
            Assert.areEqual(1, timeline.removed.size());
            Assert.areEqual('Gone', timeline.removed[0].developerName);
        }
    }

    @isTest
    static void timelineForMissingScanFails() {
        System.runAs(AL_TestSupport.user()) {
            AL_Scan__c scan = AL_TestSupport.newScan('Case', 'Complete');
            Id deletedScanId = scan.Id;
            delete scan;
            try {
                AL_WorkbenchController.getTimeline(deletedScanId, 'Update');
                Assert.fail('Expected an exception');
            } catch (AuraHandledException auraException) {
                Assert.isNotNull(auraException.getMessage());
            }
        }
    }

    @isTest
    static void actions() {
        System.runAs(AL_TestSupport.user()) {
            AL_Scan__c scan = AL_TestSupport.seedConflictScan();
            Integer findingCount = AL_WorkbenchController.rerunAnalysis(scan.Id);
            Assert.isTrue(findingCount > 0, 'Analysis creates findings');
            AL_Finding__c finding = [SELECT Id FROM AL_Finding__c WHERE Scan__c = :scan.Id LIMIT 1];
            AL_WorkbenchController.setFindingStatus(finding.Id, 'Acknowledged');
            Assert.areEqual('Acknowledged', [SELECT Status__c FROM AL_Finding__c WHERE Id = :finding.Id].Status__c);
            try {
                AL_WorkbenchController.setFindingStatus(finding.Id, 'Bogus');
                Assert.fail('Expected an exception');
            } catch (AuraHandledException auraException) {
                Assert.isNotNull(auraException.getMessage());
            }

            Test.startTest();
            Id rescanId = AL_WorkbenchController.rescan(scan.Id);
            Id accountScanId = AL_WorkbenchController.startScan('Account', new List<String>{ 'Insert' });
            Test.stopTest();
            Assert.areNotEqual(scan.Id, rescanId);
            Assert.isNotNull(accountScanId);
            try {
                AL_WorkbenchController.startScan('Nope__x', null);
                Assert.fail('Expected an exception');
            } catch (AuraHandledException auraException) {
                Assert.isNotNull(auraException.getMessage());
            }

            AL_WorkbenchController.deleteScans(new List<Id>{ scan.Id });
            Assert.areEqual(0, [SELECT COUNT() FROM AL_Scan__c WHERE Id = :scan.Id]);
            Assert.areEqual(0, [SELECT COUNT() FROM AL_Automation__c WHERE Scan__c = :scan.Id], 'Children deleted with the scan');
        }
    }

    @isTest
    static void bulkDeleteScans() {
        System.runAs(AL_TestSupport.user()) {
            List<AL_Scan__c> listScans = new List<AL_Scan__c>();
            for (Integer scanIndex = 0; scanIndex < 200; scanIndex++) {
                listScans.add(new AL_Scan__c(Object_API_Name__c = 'Opportunity', Status__c = 'Complete'));
            }
            insert listScans;
            List<Id> listScanIds = new List<Id>(new Map<Id, AL_Scan__c>(listScans).keySet());
            Test.startTest();
            AL_WorkbenchController.deleteScans(listScanIds);
            Test.stopTest();
            Assert.areEqual(0, [SELECT COUNT() FROM AL_Scan__c WHERE Id IN :listScanIds], 'All 200 scans deleted');
        }
    }

    @isTest
    static void readersWithoutPermissionAreBlocked() {
        Profile standardProfile = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User userWithoutAccess = new User(
            ProfileId = standardProfile.Id,
            LastName = 'NoAccess',
            Alias = 'noaccess',
            Email = 'automationlens.noaccess@example.com',
            Username = 'automationlens.noaccess.' + System.currentTimeMillis() + '@example.com',
            TimeZoneSidKey = 'America/Los_Angeles',
            LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US'
        );
        insert userWithoutAccess;
        System.runAs(userWithoutAccess) {
            try {
                AL_WorkbenchController.getScans();
                Assert.fail('Expected an exception without the AutomationLens permission set');
            } catch (Exception accessException) {
                Assert.isNotNull(accessException.getMessage());
            }
        }
    }

    @isTest
    static void setupCheck() {
        System.runAs(AL_TestSupport.user()) {
            Test.setMock(HttpCalloutMock.class, AL_TestSupport.fullMock());
            Test.startTest();
            AL_WorkbenchController.SetupStatus setupStatus = AL_WorkbenchController.checkSetup();
            Test.stopTest();
            Assert.isTrue(setupStatus.ok, setupStatus.message);
            Assert.areEqual('AL_Self', setupStatus.namedCredential);
        }
    }

    @isTest
    static void setupCheckFails() {
        System.runAs(AL_TestSupport.user()) {
            Test.setMock(HttpCalloutMock.class, new AL_TestSupport.ToolingMock());
            Test.startTest();
            AL_WorkbenchController.SetupStatus setupStatus = AL_WorkbenchController.checkSetup();
            Test.stopTest();
            Assert.isFalse(setupStatus.ok);
            Assert.isTrue(setupStatus.message.contains('404'), setupStatus.message);
        }
    }

    @isTest
    static void dossier() {
        System.runAs(AL_TestSupport.user()) {
            AL_Scan__c scan = AL_TestSupport.seedConflictScan();
            AL_AnalysisService.analyze(scan.Id);
            String markdown = AL_DossierController.getMarkdown(scan.Id);
            Assert.isTrue(markdown.startsWith('# Automation dossier: Opportunity'));
            Assert.isTrue(markdown.contains('## Findings'));
            Assert.isTrue(markdown.contains('## Execution order: Update'));
            Assert.isTrue(markdown.contains('**Opportunity.StageName**'));

            String html = AL_Markdown.toHtml(markdown + '\n\nA `code` and a <script> | pipe');
            Assert.isTrue(html.contains('<h1>'));
            Assert.isTrue(html.contains('<table>'));
            Assert.isTrue(html.contains('<ul>'));
            Assert.isTrue(html.contains('<code>code</code>'));
            Assert.isFalse(html.contains('<script>'), 'Input is escaped');
            Assert.areEqual('', AL_Markdown.toHtml(null));

            PageReference dossierPage = Page.AL_DossierPdf;
            dossierPage.getParameters().put('scanId', scan.Id);
            Test.setCurrentPage(dossierPage);
            AL_DossierPdfController pdfController = new AL_DossierPdfController();
            Assert.isTrue(pdfController.html.contains('Automation dossier'));
            Assert.isTrue(pdfController.title.contains('Opportunity'));

            dossierPage.getParameters().put('scanId', 'bad');
            Assert.isTrue(new AL_DossierPdfController().html.contains('Could not build'));
            try {
                AL_DossierController.getMarkdown(null);
                Assert.fail('Expected an exception');
            } catch (AuraHandledException auraException) {
                Assert.isNotNull(auraException.getMessage());
            }
        }
    }
}
