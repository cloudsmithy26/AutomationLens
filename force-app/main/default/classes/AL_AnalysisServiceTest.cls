@isTest
private class AL_AnalysisServiceTest {
    private static Map<String, List<AL_Finding__c>> byRule(Id scanId) {
        Map<String, List<AL_Finding__c>> result = new Map<String, List<AL_Finding__c>>();
        for (AL_Finding__c f : [
            SELECT Rule_Code__c, Severity__c, Status__c, Message__c, Field_API_Name__c, Fingerprint__c, Event__c
            FROM AL_Finding__c
            WHERE Scan__c = :scanId
        ]) {
            if (!result.containsKey(f.Rule_Code__c)) {
                result.put(f.Rule_Code__c, new List<AL_Finding__c>());
            }
            result.get(f.Rule_Code__c).add(f);
        }
        return result;
    }

    @isTest
    static void allSixRulesFire() {
        System.runAs(AL_TestSupport.user()) {
            AL_Scan__c scan = AL_TestSupport.seedConflictScan();
            Test.startTest();
            Integer count = AL_AnalysisService.analyze(scan.Id);
            Test.stopTest();

            Map<String, List<AL_Finding__c>> rules = byRule(scan.Id);
            for (String code : new List<String>{ 'FIELD_OVERWRITE', 'VR_AFTER_WRITE', 'CASCADE_LOOP', 'MIXED_ENTRY', 'NO_ENTRY_CRITERIA', 'LEGACY_AUTOMATION' }) {
                Assert.isTrue(rules.containsKey(code), code + ' should fire. Got ' + rules.keySet());
            }
            Assert.isTrue(count > 6);

            // FIELD_OVERWRITE: Probability (Apex = Likely, capped at Warning) and StageName (Critical); NextStep is excluded by Closed Won vs Closed Lost on Update.
            Map<String, AL_Finding__c> overwrites = new Map<String, AL_Finding__c>();
            for (AL_Finding__c f : rules.get('FIELD_OVERWRITE')) {
                overwrites.put(f.Field_API_Name__c, f);
            }
            Assert.areEqual('Warning', overwrites.get('Probability').Severity__c, 'Likely writes are capped at Warning');
            Assert.areEqual('Critical', overwrites.get('StageName').Severity__c);
            Assert.isFalse(overwrites.containsKey('NextStep'), 'Mutually exclusive entry conditions are skipped');

            Assert.areEqual(2, rules.get('VR_AFTER_WRITE').size(), 'Workflow and Process Builder both write StageName after validation');
            Assert.areEqual(2, rules.get('CASCADE_LOOP').size());
            Assert.areEqual(2, rules.get('MIXED_ENTRY').size(), 'Insert and Update');
            Assert.areEqual(1, rules.get('NO_ENTRY_CRITERIA').size());
            Assert.isTrue(rules.get('LEGACY_AUTOMATION')[0].Message__c.startsWith('1 Process Builder and 1 workflow rule'));
        }
    }

    @isTest
    static void statusesCarryForward() {
        System.runAs(AL_TestSupport.user()) {
            AL_Scan__c first = AL_TestSupport.seedConflictScan();
            AL_AnalysisService.analyze(first.Id);
            AL_Finding__c legacy = [SELECT Id, Fingerprint__c FROM AL_Finding__c WHERE Scan__c = :first.Id AND Rule_Code__c = 'LEGACY_AUTOMATION'];
            legacy.Status__c = 'Ignored';
            update legacy;

            // Re-running on the same scan keeps the status.
            AL_AnalysisService.analyze(first.Id);
            Assert.areEqual('Ignored', [SELECT Status__c FROM AL_Finding__c WHERE Id = :legacy.Id].Status__c);

            // A new scan of the same object inherits it through the fingerprint.
            first.Status__c = 'Complete';
            update first;
            AL_Scan__c second = AL_TestSupport.newScan('Opportunity', 'Analyzing');
            second.Previous_Scan__c = first.Id;
            update second;
            List<AL_Automation__c> copies = new List<AL_Automation__c>();
            for (AL_Automation__c a : [
                SELECT Type__c, Developer_Name__c, Phase__c, Phase_Sequence__c, Events__c, Is_Active__c, Label__c
                FROM AL_Automation__c
                WHERE Scan__c = :first.Id AND Type__c IN ('Process Builder', 'Workflow Rule')
            ]) {
                AL_Automation__c c = a.clone(false, true);
                c.Scan__c = second.Id;
                c.Name = a.Developer_Name__c;
                copies.add(c);
            }
            insert copies;
            Test.startTest();
            AL_AnalysisService.analyze(second.Id);
            Test.stopTest();
            AL_Finding__c carried = [SELECT Status__c, Fingerprint__c FROM AL_Finding__c WHERE Scan__c = :second.Id AND Rule_Code__c = 'LEGACY_AUTOMATION'];
            Assert.areEqual(legacy.Fingerprint__c, carried.Fingerprint__c);
            Assert.areEqual('Ignored', carried.Status__c);
        }
    }

    @isTest
    static void staleFindingsAreRemoved() {
        System.runAs(AL_TestSupport.user()) {
            AL_Scan__c scan = AL_TestSupport.seedConflictScan();
            insert new AL_Finding__c(Scan__c = scan.Id, Rule_Code__c = 'OLD', Fingerprint__c = 'stale', Severity__c = 'Info', Status__c = 'New');
            AL_AnalysisService.analyze(scan.Id);
            Assert.areEqual(0, [SELECT COUNT() FROM AL_Finding__c WHERE Scan__c = :scan.Id AND Fingerprint__c = 'stale']);
        }
    }

    @isTest
    static void conditionParsing() {
        System.runAs(AL_TestSupport.user()) {
            Map<String, String> eq = AL_AnalysisContext.equalities('StageName = \'Closed Won\' AND IsClosed = true AND ISPICKVAL(Type, "New")');
            Assert.areEqual('closed won', eq.get('stagename'));
            Assert.areEqual('true', eq.get('isclosed'));
            Assert.areEqual('new', eq.get('type'));
            Assert.isTrue(AL_AnalysisContext.equalities('A = \'1\' OR B = \'2\'').isEmpty(), 'OR is not simple');
            Assert.isTrue(AL_AnalysisContext.equalities(null).isEmpty());
        }
    }
}
