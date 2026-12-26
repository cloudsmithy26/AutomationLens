/**
 * @description AL_ApexScanner: comment and string stripping, field writes, DML, the size guard, large bodies,
 * Map.put, generic SObject DML and before/after contexts of handler classes.
 */
@isTest
private class AL_ApexScannerTest {
  private static final String TRIGGER_BODY = String.join(
    new List<String>{
      'trigger OppTrigger on Opportunity (before insert, before update, after update) {', // 1
      '    // Opportunity commented; commented.Bad__c = 1;', // 2
      '    /* block', // 3
      '       comment commented.Other = 2; */', // 4
      '    for (Opportunity opp : Trigger.new) {', // 5
      '        opp.Probability = 50; // set', // 6
      '        opp.Description = \'It\\\'s // not a comment\';', // 7
      '        opp.Bogus__c = 1;', // 8
      '        if (opp.Amount == 3) {}', // 9
      '    }', // 10
      '    List<Account> listAccounts = new List<Account>();', // 11
      '    update as user listAccounts;', // 12
      '    insert as user new Task(Subject = \'Follow up\');', // 13
      '    Opportunity otherOpportunity = new Opportunity();', // 14
      '    otherOpportunity.put(fieldName, 1);', // 15
      '    EventBus.publish(listEvents);', // 16
      '    update unknownVar;', // 17
      '    OppHandlerThatDoesNotExist.run();', // 18
      '}'
    },
    '\n'
  );

  @isTest
  static void stripKeepsOffsets() {
    String strippedBody = AL_ApexScanner.strip(TRIGGER_BODY);
    Assert.areEqual(
      TRIGGER_BODY.length(),
      strippedBody.length(),
      'Offsets preserved'
    );
    Assert.areEqual(
      TRIGGER_BODY.split('\n').size(),
      strippedBody.split('\n').size(),
      'Lines preserved'
    );
    Assert.isFalse(strippedBody.contains('Bad__c'), 'Line comment removed');
    Assert.isFalse(
      strippedBody.contains('commented.Other'),
      'Block comment removed'
    );
    Assert.isFalse(
      strippedBody.contains('not a comment'),
      'String contents removed'
    );
    Assert.isTrue(strippedBody.contains('opp.Bogus__c'), 'Code kept');
    Assert.areEqual('value = \'  \';', AL_ApexScanner.strip('value = \'ab\';'));
    Assert.areEqual(
      'value = \'   ',
      AL_ApexScanner.strip('value = \'abc'),
      'Unterminated string'
    );
    Assert.isNull(AL_ApexScanner.strip(null));
  }

  @isTest
  static void scansWritesAndDml() {
    AL_ApexScanner.Result scanResult = new AL_ApexScanner('Opportunity')
      .scanTrigger('OppTrigger', TRIGGER_BODY);

    Map<String, AL_ApexScanner.Write> mapWritesByField = new Map<String, AL_ApexScanner.Write>();
    for (AL_ApexScanner.Write fieldWrite : scanResult.listWrites) {
      mapWritesByField.put(fieldWrite.field, fieldWrite);
    }
    Assert.isTrue(
      mapWritesByField.containsKey('Probability'),
      String.valueOf(mapWritesByField.keySet())
    );
    Assert.areEqual('OppTrigger:6', mapWritesByField.get('Probability').source);
    Assert.areEqual('50', mapWritesByField.get('Probability').value);
    Assert.isTrue(
      mapWritesByField.get('Description').value.contains('not a comment'),
      'Value read from original source'
    );
    Assert.isTrue(mapWritesByField.get('Bogus__c').unknown);
    Assert.isFalse(
      mapWritesByField.containsKey('Amount'),
      '== is a comparison, not an assignment'
    );
    Assert.isFalse(mapWritesByField.containsKey('Bad__c'));

    Set<String> setDmlKeys = new Set<String>();
    for (AL_ApexScanner.Dml dmlStatement : scanResult.listDmls) {
      setDmlKeys.add(dmlStatement.action + ' ' + dmlStatement.targetObject);
    }
    Assert.isTrue(
      setDmlKeys.contains('Update Account'),
      String.valueOf(setDmlKeys)
    );
    Assert.isTrue(
      setDmlKeys.contains('Create Task'),
      String.valueOf(setDmlKeys)
    );
    Assert.isTrue(scanResult.isDynamic, 'put() detected');
    Assert.isTrue(
      String.join(scanResult.noteTexts(), ' ').contains('unknownVar'),
      'Unresolved DML noted'
    );
    Assert.isTrue(
      scanResult.listHandlers.isEmpty(),
      'Non-existent classes are not handlers'
    );
  }

  @isTest
  static void largeBodyDoesNotHitRegexLimit() {
    List<String> listLines = new List<String>{
      'trigger BigTrigger on Opportunity (before insert) {'
    };
    for (Integer lineIndex = 1; lineIndex <= 1500; lineIndex++) {
      listLines.add(
        '        Opportunity opp' +
          lineIndex +
          ' = Trigger.new[0]; opp' +
          lineIndex +
          '.Description = \'value\';'
      );
    }
    listLines.add('}');
    String body = String.join(listLines, '\n');
    Assert.isTrue(
      body.length() > 100000,
      'Body is large enough to have broken one Matcher'
    );

    AL_ApexScanner.Result scanResult = new AL_ApexScanner('Opportunity')
      .scanTrigger('BigTrigger', body);

    Assert.areEqual(
      1500,
      scanResult.listWrites.size(),
      'Every write found across segments'
    );
    Assert.areEqual(
      'BigTrigger:1501',
      scanResult.listWrites[1499].source,
      'Line numbers stay right across segments'
    );
  }

  @isTest
  static void segmentsEndAfterStatements() {
    String body = 'Integer value = 1;\n'.repeat(2000);
    List<Integer> listStarts = AL_ApexScanner.segmentStarts(body);
    Assert.isTrue(listStarts.size() > 1, 'Long body is split');
    Assert.areEqual(0, listStarts[0]);
    for (
      Integer segmentIndex = 1; segmentIndex < listStarts.size(); segmentIndex++
    ) {
      Assert.areEqual(
        ';\n',
        body.substring(listStarts[segmentIndex] - 2, listStarts[segmentIndex]),
        'Cut after a statement'
      );
    }
    Assert.areEqual(
      1,
      AL_ApexScanner.segmentStarts('short;').size(),
      'Short body is one segment'
    );
  }

  @isTest
  static void contextFromClassName() {
    Assert.areEqual(
      AL_ApexScanner.CONTEXT_BEFORE,
      AL_ApexScanner.contextFromName('ContactBeforeHandler')
    );
    Assert.areEqual(
      AL_ApexScanner.CONTEXT_AFTER,
      AL_ApexScanner.contextFromName('ContactAfterHandler')
    );
    Assert.isNull(
      AL_ApexScanner.contextFromName('ContactBeforeAfterHandler'),
      'Both words: no context'
    );
    Assert.isNull(AL_ApexScanner.contextFromName('ContactTriggerHandler'));
    Assert.isNull(AL_ApexScanner.contextFromName(null));
  }

  @isTest
  static void handlersGetContextsAndHelperNotesAreGrouped() {
    AL_TestSupport.addHandlerBodies();
    AL_ApexScanner.Result scanResult = new AL_ApexScanner('Opportunity')
      .scanTrigger('OppTrigger', AL_TestSupport.HANDLER_TRIGGER_BODY);

    Assert.areEqual(
      new List<String>{ 'ALTestOppAfterHandler', 'ALTestOppBeforeHandler' },
      scanResult.listHandlers
    );
    Assert.areEqual(
      AL_ApexScanner.CONTEXT_BEFORE,
      scanResult.contextOf('ALTestOppBeforeHandler')
    );
    Assert.areEqual(
      AL_ApexScanner.CONTEXT_AFTER,
      scanResult.contextOf('ALTestOppAfterHandler')
    );
    Assert.areEqual(
      AL_ApexScanner.CONTEXT_AFTER,
      scanResult.contextOf('ALTestDmlHelper'),
      'Helper inherits its caller context'
    );
    Assert.areEqual(
      AL_ApexScanner.CONTEXT_BOTH,
      scanResult.contextOf('OppTrigger')
    );
    Assert.areEqual(
      AL_ApexScanner.CONTEXT_BOTH,
      scanResult.contextOf('NeverScanned')
    );

    Assert.areEqual(
      1,
      scanResult.listWrites.size(),
      String.valueOf(scanResult.noteTexts())
    );
    Assert.areEqual('ALTestOppBeforeHandler', scanResult.listWrites[0].unit);
    Assert.areEqual('Update', scanResult.listDmls[0].action);
    Assert.areEqual('ALTestOppAfterHandler', scanResult.listDmls[0].unit);

    Assert.isFalse(
      scanResult.isDynamic,
      'Map.put and put on another object are not dynamic field writes'
    );
    Assert.areEqual(
      1,
      scanResult.listNotes.size(),
      String.valueOf(scanResult.noteTexts())
    );
    Assert.areEqual('ALTestDmlHelper', scanResult.listNotes[0].unit);
    Assert.areEqual(
      1,
      scanResult.listReferences.size(),
      'Only the helper is below the handlers'
    );
    Assert.areEqual(
      'ALTestDmlHelper (used by ALTestOppAfterHandler)',
      scanResult.listReferences[0].describe()
    );
    Assert.isTrue(
      scanResult.listNotes[0].text.contains('lines 3, 4'),
      scanResult.listNotes[0].text
    );
  }

  @isTest
  static void dynamicPutsAreResolved() {
    String body = String.join(
      new List<String>{
        'public class ALTestPutHandler {', // 1
        '    static final String FIELD_STAGE = \'StageName\';', // 2
        '    public static void run(List<Opportunity> listOpportunities, Map<Id, Opportunity> mapOppsById, Map<Id, Map<String, Object>> mapValuesById) {', // 3
        '        for (Opportunity opp : listOpportunities) {', // 4
        '            opp.put(\'Description\', \'From put\');', // 5
        '            opp.put(FIELD_STAGE, \'Closed Won\');', // 6
        '            opp.put(Opportunity.Amount, Math.max(1, 2));', // 7
        '            mapOppsById.get(opp.Id).put(Schema.Opportunity.NextStep, \'Call\');', // 8
        '            mapValuesById.get(opp.Id).put(\'Anything\', 1);', // 9
        '            listOpportunities[0].put(computedName(), 1);', // 10
        '            unknownRecord.put(\'Probability\', 5);', // 11
        '            unknownRecord.put(\'NoSuchField__c\', 5);', // 12
        '            opp.put(fieldName, 1);', // 13
        '        }',
        '    }',
        '}'
      },
      '\n'
    );
    AL_ApexScanner.Result scanResult = new AL_ApexScanner('Opportunity')
      .scanTrigger('ALTestPutHandler', body);

    Map<String, AL_ApexScanner.Write> mapWritesByField = new Map<String, AL_ApexScanner.Write>();
    for (AL_ApexScanner.Write fieldWrite : scanResult.listWrites) {
      mapWritesByField.put(fieldWrite.field, fieldWrite);
    }
    Assert.areEqual(
      new Set<String>{
        'Description',
        'StageName',
        'Amount',
        'NextStep',
        'Probability'
      },
      mapWritesByField.keySet(),
      'Literal, constant, token and Map.get() receivers resolve'
    );
    Assert.areEqual(
      'ALTestPutHandler:5',
      mapWritesByField.get('Description').source
    );
    Assert.areEqual('\'From put\'', mapWritesByField.get('Description').value);
    Assert.areEqual('\'Closed Won\'', mapWritesByField.get('StageName').value);
    Assert.areEqual(
      'Math.max(1, 2)',
      mapWritesByField.get('Amount').value,
      'Value stops at the closing parenthesis of put()'
    );
    Assert.areEqual(
      'ALTestPutHandler:8',
      mapWritesByField.get('NextStep').source
    );
    Assert.isTrue(scanResult.isDynamic, 'Computed names stay unresolved');
    Assert.areEqual(
      1,
      scanResult.listNotes.size(),
      String.valueOf(scanResult.noteTexts())
    );
    String noteText = scanResult.listNotes[0].text;
    Assert.isTrue(noteText.contains('line 10'), noteText);
    Assert.isTrue(noteText.contains('line 13 (fieldName)'), noteText);
    Assert.isFalse(noteText.contains('line 9'), 'put() on a nested Map');
    Assert.isFalse(noteText.contains('line 12'), 'Not a field of the object');
  }

  @isTest
  static void oversizedBodyIsSkipped() {
    AL_Settings.mapOverridesByName.put('Max_Apex_Body_Chars', '10');
    AL_ApexScanner.Result scanResult = new AL_ApexScanner('Opportunity')
      .scanTrigger('OppTrigger', TRIGGER_BODY);
    Assert.isTrue(scanResult.listWrites.isEmpty());
    Assert.isTrue(String.join(scanResult.noteTexts(), ' ').contains('skipped'));
  }
}
