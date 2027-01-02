/**
 * @description AL_AnalysisService: every finding rule against the seeded conflict scan, status carry-over and cleanup.
 */
@isTest
private class AL_AnalysisServiceTest {
  private static Map<String, List<AL_Finding__c>> findingsByRule(Id scanId) {
    Map<String, List<AL_Finding__c>> mapFindingsByRuleCode = new Map<String, List<AL_Finding__c>>();
    for (AL_Finding__c finding : [
      SELECT
        Rule_Code__c,
        Severity__c,
        Status__c,
        Message__c,
        Detail__c,
        Field_API_Name__c,
        Fingerprint__c,
        Event__c
      FROM AL_Finding__c
      WHERE Scan__c = :scanId
    ]) {
      if (!mapFindingsByRuleCode.containsKey(finding.Rule_Code__c)) {
        mapFindingsByRuleCode.put(
          finding.Rule_Code__c,
          new List<AL_Finding__c>()
        );
      }
      mapFindingsByRuleCode.get(finding.Rule_Code__c).add(finding);
    }
    return mapFindingsByRuleCode;
  }

  @isTest
  static void allSixRulesFire() {
    System.runAs(AL_TestSupport.user()) {
      AL_Scan__c scan = AL_TestSupport.seedConflictScan();
      Test.startTest();
      Integer findingCount = AL_AnalysisService.analyze(scan.Id);
      Test.stopTest();

      Map<String, List<AL_Finding__c>> mapFindingsByRuleCode = findingsByRule(
        scan.Id
      );
      List<String> listRuleCodes = new List<String>{
        'FIELD_OVERWRITE',
        'VR_AFTER_WRITE',
        'CASCADE_LOOP',
        'MIXED_ENTRY',
        'NO_ENTRY_CRITERIA',
        'LEGACY_AUTOMATION'
      };
      for (String ruleCode : listRuleCodes) {
        Assert.isTrue(
          mapFindingsByRuleCode.containsKey(ruleCode),
          ruleCode + ' should fire. Got ' + mapFindingsByRuleCode.keySet()
        );
      }
      Assert.isTrue(findingCount > 6, 'At least one finding per rule');

      // FIELD_OVERWRITE: Probability (Apex = Likely, capped at Warning) and StageName (Critical);
      // NextStep is excluded by Closed Won vs Closed Lost on Update.
      Map<String, AL_Finding__c> mapOverwritesByField = new Map<String, AL_Finding__c>();
      for (
        AL_Finding__c finding : mapFindingsByRuleCode.get('FIELD_OVERWRITE')
      ) {
        mapOverwritesByField.put(finding.Field_API_Name__c, finding);
      }
      Assert.areEqual(
        'Warning',
        mapOverwritesByField.get('Probability').Severity__c,
        'Likely writes are capped at Warning'
      );
      Assert.areEqual(
        'Critical',
        mapOverwritesByField.get('StageName').Severity__c
      );
      Assert.isFalse(
        mapOverwritesByField.containsKey('NextStep'),
        'Mutually exclusive entry conditions are skipped'
      );
      AL_Finding__c stageOverwrite = mapOverwritesByField.get('StageName');
      Assert.areEqual(
        4,
        stageOverwrite.Message__c.countMatches('"'),
        'Message quotes both automation names: ' + stageOverwrite.Message__c
      );
      Assert.isTrue(
        stageOverwrite.Message__c.contains(' is set by "'),
        stageOverwrite.Message__c
      );
      Assert.areEqual(
        4,
        stageOverwrite.Detail__c.countMatches('**'),
        'Detail marks both automation names bold: ' + stageOverwrite.Detail__c
      );

      Assert.areEqual(
        2,
        mapFindingsByRuleCode.get('VR_AFTER_WRITE').size(),
        'Workflow and Process Builder both write StageName after validation'
      );
      Assert.areEqual(2, mapFindingsByRuleCode.get('CASCADE_LOOP').size());
      Assert.areEqual(
        2,
        mapFindingsByRuleCode.get('MIXED_ENTRY').size(),
        'Insert and Update'
      );
      Assert.areEqual(1, mapFindingsByRuleCode.get('NO_ENTRY_CRITERIA').size());
      Assert.isTrue(
        mapFindingsByRuleCode.get('LEGACY_AUTOMATION')[0]
          .Message__c.startsWith('1 Process Builder and 1 workflow rule')
      );
    }
  }

  @isTest
  static void statusesCarryForward() {
    System.runAs(AL_TestSupport.user()) {
      AL_Scan__c firstScan = AL_TestSupport.seedConflictScan();
      AL_AnalysisService.analyze(firstScan.Id);
      AL_Finding__c legacyFinding = [
        SELECT Id, Fingerprint__c
        FROM AL_Finding__c
        WHERE Scan__c = :firstScan.Id AND Rule_Code__c = 'LEGACY_AUTOMATION'
      ];
      legacyFinding.Status__c = 'Ignored';
      update legacyFinding;

      // Re-running on the same scan keeps the status.
      AL_AnalysisService.analyze(firstScan.Id);
      Assert.areEqual(
        'Ignored',
        [SELECT Status__c FROM AL_Finding__c WHERE Id = :legacyFinding.Id]
        .Status__c
      );

      // A new scan of the same object inherits it through the fingerprint.
      firstScan.Status__c = 'Complete';
      update firstScan;
      AL_Scan__c secondScan = AL_TestSupport.newScan(
        'Opportunity',
        'Analyzing'
      );
      secondScan.Previous_Scan__c = firstScan.Id;
      update secondScan;
      List<AL_Automation__c> listCopies = new List<AL_Automation__c>();
      for (AL_Automation__c automationRecord : [
        SELECT
          Type__c,
          Developer_Name__c,
          Phase__c,
          Phase_Sequence__c,
          Events__c,
          Is_Active__c,
          Label__c
        FROM AL_Automation__c
        WHERE
          Scan__c = :firstScan.Id
          AND Type__c IN ('Process Builder', 'Workflow Rule')
      ]) {
        AL_Automation__c automationCopy = automationRecord.clone(false, true);
        automationCopy.Scan__c = secondScan.Id;
        automationCopy.Name = automationRecord.Developer_Name__c;
        listCopies.add(automationCopy);
      }
      insert listCopies;
      Test.startTest();
      AL_AnalysisService.analyze(secondScan.Id);
      Test.stopTest();
      AL_Finding__c carriedFinding = [
        SELECT Status__c, Fingerprint__c
        FROM AL_Finding__c
        WHERE Scan__c = :secondScan.Id AND Rule_Code__c = 'LEGACY_AUTOMATION'
      ];
      Assert.areEqual(
        legacyFinding.Fingerprint__c,
        carriedFinding.Fingerprint__c
      );
      Assert.areEqual('Ignored', carriedFinding.Status__c);
    }
  }

  @isTest
  static void staleFindingsAreRemoved() {
    System.runAs(AL_TestSupport.user()) {
      AL_Scan__c scan = AL_TestSupport.seedConflictScan();
      insert new AL_Finding__c(
        Scan__c = scan.Id,
        Rule_Code__c = 'OLD',
        Fingerprint__c = 'stale',
        Severity__c = 'Info',
        Status__c = 'New'
      );
      AL_AnalysisService.analyze(scan.Id);
      Assert.areEqual(
        0,
        [
          SELECT COUNT()
          FROM AL_Finding__c
          WHERE Scan__c = :scan.Id AND Fingerprint__c = 'stale'
        ]
      );
    }
  }

  @isTest
  static void missingScanFails() {
    System.runAs(AL_TestSupport.user()) {
      AL_Scan__c scan = AL_TestSupport.newScan('Opportunity', 'Analyzing');
      Id deletedScanId = scan.Id;
      delete scan;
      try {
        AL_AnalysisService.analyze(deletedScanId);
        Assert.fail('Expected an exception');
      } catch (AL_ScanService.ScanException scanException) {
        Assert.isTrue(
          scanException.getMessage().contains('Scan not found'),
          scanException.getMessage()
        );
      }
    }
  }

  @isTest
  static void conditionParsing() {
    System.runAs(AL_TestSupport.user()) {
      Map<String, String> mapValuesByField = AL_AnalysisContext.equalities(
        'StageName = \'Closed Won\' AND IsClosed = true AND ISPICKVAL(Type, "New")'
      );
      Assert.areEqual('closed won', mapValuesByField.get('stagename'));
      Assert.areEqual('true', mapValuesByField.get('isclosed'));
      Assert.areEqual('new', mapValuesByField.get('type'));
      Assert.isTrue(
        AL_AnalysisContext.equalities('A = \'1\' OR B = \'2\'').isEmpty(),
        'OR is not simple'
      );
      Assert.isTrue(AL_AnalysisContext.equalities(null).isEmpty());
    }
  }
}
