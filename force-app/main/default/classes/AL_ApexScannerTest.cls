/**
 * @description AL_ApexScanner: comment and string stripping, field writes, DML and the size guard.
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
        Assert.areEqual(TRIGGER_BODY.length(), strippedBody.length(), 'Offsets preserved');
        Assert.areEqual(TRIGGER_BODY.split('\n').size(), strippedBody.split('\n').size(), 'Lines preserved');
        Assert.isFalse(strippedBody.contains('Bad__c'), 'Line comment removed');
        Assert.isFalse(strippedBody.contains('commented.Other'), 'Block comment removed');
        Assert.isFalse(strippedBody.contains('not a comment'), 'String contents removed');
        Assert.isTrue(strippedBody.contains('opp.Bogus__c'), 'Code kept');
        Assert.areEqual('value = \'  \';', AL_ApexScanner.strip('value = \'ab\';'));
        Assert.areEqual('value = \'   ', AL_ApexScanner.strip('value = \'abc'), 'Unterminated string');
        Assert.isNull(AL_ApexScanner.strip(null));
    }

    @isTest
    static void scansWritesAndDml() {
        AL_ApexScanner.Result scanResult = new AL_ApexScanner('Opportunity').scanTrigger('OppTrigger', TRIGGER_BODY);

        Map<String, AL_ApexScanner.Write> mapWritesByField = new Map<String, AL_ApexScanner.Write>();
        for (AL_ApexScanner.Write fieldWrite : scanResult.listWrites) {
            mapWritesByField.put(fieldWrite.field, fieldWrite);
        }
        Assert.isTrue(mapWritesByField.containsKey('Probability'), String.valueOf(mapWritesByField.keySet()));
        Assert.areEqual('OppTrigger:6', mapWritesByField.get('Probability').source);
        Assert.areEqual('50', mapWritesByField.get('Probability').value);
        Assert.isTrue(mapWritesByField.get('Description').value.contains('not a comment'), 'Value read from original source');
        Assert.isTrue(mapWritesByField.get('Bogus__c').unknown);
        Assert.isFalse(mapWritesByField.containsKey('Amount'), '== is a comparison, not an assignment');
        Assert.isFalse(mapWritesByField.containsKey('Bad__c'));

        Set<String> setDmlKeys = new Set<String>();
        for (AL_ApexScanner.Dml dmlStatement : scanResult.listDmls) {
            setDmlKeys.add(dmlStatement.action + ' ' + dmlStatement.targetObject);
        }
        Assert.isTrue(setDmlKeys.contains('Update Account'), String.valueOf(setDmlKeys));
        Assert.isTrue(setDmlKeys.contains('Create Task'), String.valueOf(setDmlKeys));
        Assert.isTrue(scanResult.isDynamic, 'put() detected');
        Assert.isTrue(String.join(scanResult.listNotes, ' ').contains('unknownVar'), 'Unresolved DML noted');
        Assert.isTrue(scanResult.listHandlers.isEmpty(), 'Non-existent classes are not handlers');
    }

    @isTest
    static void oversizedBodyIsSkipped() {
        AL_Settings.mapOverridesByName.put('Max_Apex_Body_Chars', '10');
        AL_ApexScanner.Result scanResult = new AL_ApexScanner('Opportunity').scanTrigger('OppTrigger', TRIGGER_BODY);
        Assert.isTrue(scanResult.listWrites.isEmpty());
        Assert.isTrue(String.join(scanResult.listNotes, ' ').contains('skipped'));
    }
}
