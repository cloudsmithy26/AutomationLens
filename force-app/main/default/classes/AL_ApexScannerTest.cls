@isTest
private class AL_ApexScannerTest {
    private static final String BODY = String.join(
        new List<String>{
            'trigger OppTrigger on Opportunity (before insert, before update, after update) {', // 1
            '    // Opportunity x; x.Bad__c = 1;', // 2
            '    /* block', // 3
            '       comment x.Other = 2; */', // 4
            '    for (Opportunity opp : Trigger.new) {', // 5
            '        opp.Probability = 50; // set', // 6
            '        opp.Description = \'It\\\'s // not a comment\';', // 7
            '        opp.Bogus__c = 1;', // 8
            '        if (opp.Amount == 3) {}', // 9
            '    }', // 10
            '    List<Account> accs = new List<Account>();', // 11
            '    update accs;', // 12
            '    insert new Task(Subject = \'x\');', // 13
            '    Opportunity o2 = new Opportunity();', // 14
            '    o2.put(fieldName, 1);', // 15
            '    EventBus.publish(evts);', // 16
            '    update unknownVar;', // 17
            '    OppHandlerThatDoesNotExist.run();', // 18
            '}'
        },
        '\n'
    );

    @isTest
    static void stripKeepsOffsets() {
        String clean = AL_ApexScanner.strip(BODY);
        Assert.areEqual(BODY.length(), clean.length(), 'Offsets preserved');
        Assert.areEqual(BODY.split('\n').size(), clean.split('\n').size(), 'Lines preserved');
        Assert.isFalse(clean.contains('Bad__c'), 'Line comment removed');
        Assert.isFalse(clean.contains('x.Other'), 'Block comment removed');
        Assert.isFalse(clean.contains('not a comment'), 'String contents removed');
        Assert.isTrue(clean.contains('opp.Bogus__c'), 'Code kept');
        Assert.areEqual('x = \'  \';', AL_ApexScanner.strip('x = \'ab\';'));
        Assert.areEqual('x = \'   ', AL_ApexScanner.strip('x = \'abc'), 'Unterminated string');
        Assert.isNull(AL_ApexScanner.strip(null));
    }

    @isTest
    static void scansWritesAndDml() {
        AL_ApexScanner.Result r = new AL_ApexScanner('Opportunity').scanTrigger('OppTrigger', BODY);

        Map<String, AL_ApexScanner.Write> writes = new Map<String, AL_ApexScanner.Write>();
        for (AL_ApexScanner.Write w : r.writes) {
            writes.put(w.field, w);
        }
        Assert.isTrue(writes.containsKey('Probability'), String.valueOf(writes.keySet()));
        Assert.areEqual('OppTrigger:6', writes.get('Probability').source);
        Assert.areEqual('50', writes.get('Probability').value);
        Assert.isTrue(writes.get('Description').value.contains('not a comment'), 'Value read from original source');
        Assert.isTrue(writes.get('Bogus__c').unknown);
        Assert.isFalse(writes.containsKey('Amount'), '== is a comparison, not an assignment');
        Assert.isFalse(writes.containsKey('Bad__c'));

        Set<String> dml = new Set<String>();
        for (AL_ApexScanner.Dml d : r.dmls) {
            dml.add(d.action + ' ' + d.targetObject);
        }
        Assert.isTrue(dml.contains('Update Account'), String.valueOf(dml));
        Assert.isTrue(dml.contains('Create Task'), String.valueOf(dml));
        Assert.isTrue(r.dynamic, 'put() detected');
        Assert.isTrue(String.join(r.notes, ' ').contains('unknownVar'), 'Unresolved DML noted');
        Assert.isTrue(r.handlers.isEmpty(), 'Non-existent classes are not handlers');
    }

    @isTest
    static void oversizedBodyIsSkipped() {
        AL_Settings.overrides.put('Max_Apex_Body_Chars', '10');
        AL_ApexScanner.Result r = new AL_ApexScanner('Opportunity').scanTrigger('OppTrigger', BODY);
        Assert.isTrue(r.writes.isEmpty());
        Assert.isTrue(String.join(r.notes, ' ').contains('skipped'));
    }
}
