/**
 * @description Small helpers: formula parsing, schema resolution, utilities, settings, phases, JSON and flow conditions.
 */
@isTest
private class AL_UtilTest {
    @isTest
    static void formulaParser() {
        List<String> listMergeFields = AL_FormulaParser.mergeFields(
            'AND(ISPICKVAL(StageName, "Closed Won"), Amount > 100, NOT(ISBLANK(Account.Name)), $User.Id != OwnerId, TRUE, \'Amount\' = Text__c) /* Probability */'
        );
        Assert.isTrue(listMergeFields.contains('StageName'));
        Assert.isTrue(listMergeFields.contains('Amount'));
        Assert.isTrue(listMergeFields.contains('Account.Name'));
        Assert.isTrue(listMergeFields.contains('OwnerId'));
        Assert.isTrue(listMergeFields.contains('Text__c'));
        Assert.isFalse(listMergeFields.contains('ISPICKVAL'), 'Functions skipped');
        Assert.isFalse(listMergeFields.contains('$User.Id'), 'Globals skipped');
        Assert.isFalse(listMergeFields.contains('TRUE'));
        Assert.isFalse(listMergeFields.contains('Probability'), 'Comments skipped');
        Assert.areEqual(1, AL_FormulaParser.mergeFields('Amount + Amount').size(), 'Deduplicated');
        Assert.isTrue(AL_FormulaParser.mergeFields(null).isEmpty());
    }

    @isTest
    static void schemaResolution() {
        Assert.areEqual('Opportunity', AL_Schema.canonicalObject('opportunity'));
        Assert.isNull(AL_Schema.canonicalObject('Nope__c'));
        Assert.areEqual('StageName', AL_Schema.canonicalField('Opportunity', 'stagename'));
        AL_Schema.Resolved resolvedPath = AL_Schema.resolvePath('Opportunity', 'Account.Owner.Name');
        Assert.areEqual('User', resolvedPath.objectName);
        Assert.areEqual('Name', resolvedPath.fieldName);
        Assert.isFalse(resolvedPath.unknown);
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
        Assert.areEqual('first\nsecond', AL_Util.appendLine('first', 'second', 100));
        Assert.areEqual('first', AL_Util.appendLine('first', '', 100));
        Assert.areEqual('Insert;Delete', AL_Util.eventsString(new Set<String>{ 'Delete', 'Insert' }));
        Assert.isNull(AL_Util.eventsString(new Set<String>()));
        Assert.isTrue(AL_Util.hasEvent('Insert;Update', 'Update'));
        Assert.areEqual('(\'a\',\'b\')', AL_Util.inList(new Set<String>{ 'a', 'b' }));
        Assert.areEqual(64, AL_Util.hash('text').length());
        Assert.isNull(AL_Util.str(null));

        Assert.areEqual(2, AL_Settings.followDepth());
        Assert.areEqual('AL_Self', AL_Settings.namedCredential());
        Assert.isTrue(AL_Settings.collectors().contains('AL_FlowCollector'));
        Assert.areEqual(50, AL_Settings.batchSize());
        AL_Settings.mapOverridesByName.put('Batch_Size', 'abc');
        Assert.areEqual(50, AL_Settings.batchSize(), 'Bad values fall back to the default');
        Assert.areEqual(7, AL_Settings.getInt('Missing_Setting', 7));

        Assert.isFalse(AL_Phases.ordered().isEmpty());
        Assert.areEqual('Before-save flows', AL_Phases.label(AL_Phases.BEFORE_SAVE_FLOW));
        Assert.areEqual('NOPE', AL_Phases.label('NOPE'));
        AL_Automation__c automationRecord = new AL_Automation__c();
        AL_Phases.apply(automationRecord, 'NOPE');
        Assert.areEqual(999, automationRecord.Phase_Sequence__c, 'Unknown phases sort last');
    }

    @isTest
    static void jsonHelpers() {
        Map<String, Object> mapRootByKey = (Map<String, Object>) JSON.deserializeUntyped(
            '{"a":{"b":[{"c":1}],"d":{"e":"x"},"t":true}}'
        );
        Assert.areEqual('x', AL_Json.str(mapRootByKey, 'a.d.e'));
        Assert.isTrue(AL_Json.bool(mapRootByKey, 'a.t'));
        Assert.isFalse(AL_Json.bool(mapRootByKey, 'a.missing'));
        Assert.areEqual(1, AL_Json.maps(mapRootByKey, 'a.b').size());
        Assert.areEqual(1, AL_Json.maps(mapRootByKey, 'a.d').size(), 'A single map becomes a list');
        Assert.isNull(AL_Json.get(mapRootByKey, 'a.d.e.f'));
        Assert.isNull(AL_Json.obj(mapRootByKey, 'a.b'));
        Assert.areEqual('{!x}', AL_Json.flowValue(new Map<String, Object>{ 'elementReference' => 'x' }));
        Assert.areEqual('true', AL_Json.flowValue(new Map<String, Object>{ 'booleanValue' => true }));
        Assert.isNull(AL_Json.flowValue('notamap'));
        Assert.isNull(AL_Json.flowValue(new Map<String, Object>()));
    }

    @isTest
    static void flowEntryConditions() {
        Map<String, Object> mapStartByKey = (Map<String, Object>) JSON.deserializeUntyped(
            '{"filterLogic":"1 OR 2","filters":[{"field":"A","operator":"IsChanged","value":{"booleanValue":true}},{"field":"B","operator":"IsNull","value":{"booleanValue":false}}]}'
        );
        String entryCondition = AL_FlowParser.entryCondition(mapStartByKey);
        Assert.isTrue(entryCondition.startsWith('Custom logic 1 OR 2'), entryCondition);
        Assert.isTrue(entryCondition.contains('A IS CHANGED'));
        Assert.isTrue(entryCondition.contains('B IS NOT NULL'));
        mapStartByKey.put('filterLogic', 'or');
        Assert.isTrue(AL_FlowParser.entryCondition(mapStartByKey).contains(' OR '));
        Assert.areEqual('Formula: X', AL_FlowParser.entryCondition(new Map<String, Object>{ 'filterFormula' => 'X' }));
        Assert.isNull(AL_FlowParser.entryCondition(null));
        Assert.isNull(AL_FlowParser.entryCondition(new Map<String, Object>()));
    }
}
