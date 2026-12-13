@isTest
private class AL_UtilTest {
    @isTest
    static void formulaParser() {
        List<String> fields = AL_FormulaParser.mergeFields(
            'AND(ISPICKVAL(StageName, "Closed Won"), Amount > 100, NOT(ISBLANK(Account.Name)), $User.Id != OwnerId, TRUE, \'Amount\' = Text__c) /* Probability */'
        );
        Assert.isTrue(fields.contains('StageName'));
        Assert.isTrue(fields.contains('Amount'));
        Assert.isTrue(fields.contains('Account.Name'));
        Assert.isTrue(fields.contains('OwnerId'));
        Assert.isTrue(fields.contains('Text__c'));
        Assert.isFalse(fields.contains('ISPICKVAL'), 'Functions skipped');
        Assert.isFalse(fields.contains('$User.Id'), 'Globals skipped');
        Assert.isFalse(fields.contains('TRUE'));
        Assert.isFalse(fields.contains('Probability'), 'Comments skipped');
        Assert.areEqual(1, AL_FormulaParser.mergeFields('Amount + Amount').size(), 'Deduplicated');
        Assert.isTrue(AL_FormulaParser.mergeFields(null).isEmpty());
    }

    @isTest
    static void schemaResolution() {
        Assert.areEqual('Opportunity', AL_Schema.canonicalObject('opportunity'));
        Assert.isNull(AL_Schema.canonicalObject('Nope__c'));
        Assert.areEqual('StageName', AL_Schema.canonicalField('Opportunity', 'stagename'));
        AL_Schema.Resolved r = AL_Schema.resolvePath('Opportunity', 'Account.Owner.Name');
        Assert.areEqual('User', r.objectName);
        Assert.areEqual('Name', r.fieldName);
        Assert.isFalse(r.unknown);
        Assert.isTrue(AL_Schema.resolvePath('Opportunity', 'Nope__r.Name').unknown);
        Assert.isTrue(AL_Schema.resolvePath('Opportunity', 'Nope__c').unknown);
        Assert.isNull(AL_Schema.resolvePath('Opportunity', ''));
        Assert.isTrue(AL_Schema.tableEnumOrIds('Opportunity').contains('Opportunity'));
        Assert.isNotNull(AL_Schema.masterDetailParents('OpportunityLineItem'));
        Assert.areEqual(Schema.DisplayType.PICKLIST, AL_Schema.fieldType('Opportunity', 'StageName'));
    }

    @isTest
    static void utilAndSettings() {
        Assert.areEqual('abc', AL_Util.trunc('abc', 5));
        Assert.areEqual('ab...', AL_Util.trunc('abcdefgh', 5));
        Assert.areEqual('a\nb', AL_Util.appendLine('a', 'b', 100));
        Assert.areEqual('a', AL_Util.appendLine('a', '', 100));
        Assert.areEqual('Insert;Delete', AL_Util.eventsString(new Set<String>{ 'Delete', 'Insert' }));
        Assert.isNull(AL_Util.eventsString(new Set<String>()));
        Assert.isTrue(AL_Util.hasEvent('Insert;Update', 'Update'));
        Assert.areEqual('(\'a\',\'b\')', AL_Util.inList(new Set<String>{ 'a', 'b' }));
        Assert.areEqual(64, AL_Util.hash('x').length());
        Assert.isNull(AL_Util.str(null));

        Assert.areEqual(2, AL_Settings.followDepth());
        Assert.areEqual('AL_Self', AL_Settings.namedCredential());
        Assert.isTrue(AL_Settings.collectors().contains('AL_FlowCollector'));
        Assert.areEqual(50, AL_Settings.batchSize());
        AL_Settings.overrides.put('Batch_Size', 'abc');
        Assert.areEqual(50, AL_Settings.batchSize(), 'Bad values fall back to the default');
        Assert.areEqual(7, AL_Settings.getInt('Missing_Setting', 7));

        Assert.isFalse(AL_Phases.ordered().isEmpty());
        Assert.areEqual('Before-save flows', AL_Phases.label(AL_Phases.BEFORE_SAVE_FLOW));
        Assert.areEqual('NOPE', AL_Phases.label('NOPE'));
        AL_Automation__c a = new AL_Automation__c();
        AL_Phases.apply(a, 'NOPE');
        Assert.areEqual(999, a.Phase_Sequence__c);
    }

    @isTest
    static void jsonHelpers() {
        Map<String, Object> root = (Map<String, Object>) JSON.deserializeUntyped('{"a":{"b":[{"c":1}],"d":{"e":"x"},"t":true}}');
        Assert.areEqual('x', AL_Json.str(root, 'a.d.e'));
        Assert.isTrue(AL_Json.bool(root, 'a.t'));
        Assert.isFalse(AL_Json.bool(root, 'a.missing'));
        Assert.areEqual(1, AL_Json.maps(root, 'a.b').size());
        Assert.areEqual(1, AL_Json.maps(root, 'a.d').size(), 'A single map becomes a list');
        Assert.isNull(AL_Json.get(root, 'a.d.e.f'));
        Assert.isNull(AL_Json.obj(root, 'a.b'));
        Assert.areEqual('{!x}', AL_Json.flowValue(new Map<String, Object>{ 'elementReference' => 'x' }));
        Assert.areEqual('true', AL_Json.flowValue(new Map<String, Object>{ 'booleanValue' => true }));
        Assert.isNull(AL_Json.flowValue('notamap'));
        Assert.isNull(AL_Json.flowValue(new Map<String, Object>()));
    }

    @isTest
    static void flowEntryConditions() {
        Map<String, Object> start = (Map<String, Object>) JSON.deserializeUntyped(
            '{"filterLogic":"1 OR 2","filters":[{"field":"A","operator":"IsChanged","value":{"booleanValue":true}},{"field":"B","operator":"IsNull","value":{"booleanValue":false}}]}'
        );
        String cond = AL_FlowParser.entryCondition(start);
        Assert.isTrue(cond.startsWith('Custom logic 1 OR 2'), cond);
        Assert.isTrue(cond.contains('A IS CHANGED'));
        Assert.isTrue(cond.contains('B IS NOT NULL'));
        start.put('filterLogic', 'or');
        Assert.isTrue(AL_FlowParser.entryCondition(start).contains(' OR '));
        Assert.areEqual('Formula: X', AL_FlowParser.entryCondition(new Map<String, Object>{ 'filterFormula' => 'X' }));
        Assert.isNull(AL_FlowParser.entryCondition(null));
        Assert.isNull(AL_FlowParser.entryCondition(new Map<String, Object>()));
    }
}
