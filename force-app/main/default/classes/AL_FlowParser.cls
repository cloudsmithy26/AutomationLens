/**
 * @description Turns Flow.Metadata (Tooling API JSON) into automation rows, field touches and object actions.
 * Record-triggered flows: one row for the immediate path and one per async or scheduled path.
 * Process Builder: one row per process whose ObjectType is the scanned object.
 */
public with sharing class AL_FlowParser {
    private static final Pattern RECORD_REF = Pattern.compile('\\$Record(?:__Prior)?\\.([A-Za-z0-9_]+(?:\\.[A-Za-z0-9_]+)*)');
    private static final Pattern PB_REF = Pattern.compile('myVariable_(?:current|old)\\.([A-Za-z0-9_]+(?:\\.[A-Za-z0-9_]+)*)');
    private static final List<String> ELEMENT_TYPES = new List<String>{
        'actionCalls',
        'assignments',
        'collectionProcessors',
        'customErrors',
        'decisions',
        'loops',
        'recordCreates',
        'recordDeletes',
        'recordLookups',
        'recordRollbacks',
        'recordUpdates',
        'subflows',
        'transforms',
        'waits'
    };
    private static final Set<String> SKIP_READ_KEYS = new Set<String>{
        'assignToReference',
        'connector',
        'defaultConnector',
        'faultConnector',
        'nextValueConnector',
        'noMoreValuesConnector',
        'name',
        'label',
        'description',
        'processMetadataValues'
    };
    private static final Map<String, String> OPERATORS = new Map<String, String>{
        'EqualTo' => '=',
        'NotEqualTo' => '!=',
        'GreaterThan' => '>',
        'LessThan' => '<',
        'GreaterThanOrEqualTo' => '>=',
        'LessThanOrEqualTo' => '<=',
        'Contains' => 'CONTAINS',
        'StartsWith' => 'STARTS WITH',
        'EndsWith' => 'ENDS WITH',
        'IsChanged' => 'IS CHANGED',
        'IsNull' => 'IS NULL',
        'In' => 'IN',
        'NotIn' => 'NOT IN'
    };

    private AL_SourceItem sourceItem;
    private Map<String, Object> mapMetadataByKey;
    private String objectName;
    private Map<String, Map<String, Object>> mapElementsByName = new Map<String, Map<String, Object>>();
    private Map<String, String> mapElementTypesByName = new Map<String, String>();
    private Map<String, String> mapObjectTypesByVariable = new Map<String, String>();

    /**
     * @description Indexes the flow's elements and record variables.
     * @param sourceItem the flow or process being parsed
     * @param mapMetadataByKey the Flow.Metadata JSON; null is treated as empty
     */
    public AL_FlowParser(AL_SourceItem sourceItem, Map<String, Object> mapMetadataByKey) {
        this.sourceItem = sourceItem;
        this.mapMetadataByKey = mapMetadataByKey == null ? new Map<String, Object>() : mapMetadataByKey;
        this.objectName = sourceItem.objectApiName;
        for (String elementType : ELEMENT_TYPES) {
            for (Map<String, Object> mapElementByKey : AL_Json.maps(this.mapMetadataByKey, elementType)) {
                String elementName = (String) mapElementByKey.get('name');
                if (elementName != null) {
                    mapElementsByName.put(elementName, mapElementByKey);
                    mapElementTypesByName.put(elementName, elementType);
                }
            }
        }
        for (Map<String, Object> mapVariableByKey : AL_Json.maps(this.mapMetadataByKey, 'variables')) {
            if (mapVariableByKey.get('objectType') != null && mapVariableByKey.get('name') != null) {
                mapObjectTypesByVariable.put(((String) mapVariableByKey.get('name')).toLowerCase(), (String) mapVariableByKey.get('objectType'));
            }
        }
    }

    // ---------------------------------------------------------------- record-triggered flows

    /**
     * @description Parses a record-triggered flow: one row for the immediate path, one per async or scheduled path.
     * @param result receives the rows
     */
    public void parseRecordTriggered(AL_ParseResult result) {
        Map<String, Object> mapStartByKey = AL_Json.obj(mapMetadataByKey, 'start');
        AL_Automation__c automation = AL_FlowCollector.baseFlowRow(sourceItem);
        automation.Entry_Condition__c = entryCondition(mapStartByKey);
        AL_ParseResult.Entry mainEntry = result.add(automation);

        for (Map<String, Object> mapFilterByKey : AL_Json.maps(mapStartByKey, 'filters')) {
            String field = (String) mapFilterByKey.get('field');
            if (String.isNotBlank(field)) {
                mainEntry.touchPath(objectName, field, 'Read', 'Certain', 'Start: entry condition', null);
            }
        }
        if (mapStartByKey != null) {
            Map<String, Object> mapStartWithoutPaths = mapStartByKey.clone();
            mapStartWithoutPaths.remove('scheduledPaths');
            addRecordReads(mainEntry, mapStartWithoutPaths, 'Start: entry condition', RECORD_REF);
        }
        for (Map<String, Object> mapFormulaByKey : AL_Json.maps(mapMetadataByKey, 'formulas')) {
            addRecordReads(mainEntry, mapFormulaByKey, 'Formula: ' + mapFormulaByKey.get('name'), RECORD_REF);
        }

        String startTarget = AL_Json.str(mapStartByKey, 'connector.targetReference');
        List<Map<String, Object>> listScheduledPaths = AL_Json.maps(mapStartByKey, 'scheduledPaths');
        Set<String> setImmediateElements = startTarget == null && listScheduledPaths.isEmpty()
            ? mapElementsByName.keySet()
            : reach(startTarget);
        for (String elementName : setImmediateElements) {
            processFlowElement(mainEntry, elementName);
        }

        for (Map<String, Object> mapPathByKey : listScheduledPaths) {
            Set<String> setPathElements = reach(AL_Json.str(mapPathByKey, 'connector.targetReference'));
            if (setPathElements.isEmpty()) {
                continue;
            }
            String pathName = (String) mapPathByKey.get('name');
            String pathLabel = mapPathByKey.get('label') == null ? pathName : (String) mapPathByKey.get('label');
            AL_Automation__c pathAutomation = AL_FlowCollector.baseFlowRow(sourceItem);
            pathAutomation.Name = AL_Util.trunc(sourceItem.label + ' > ' + pathLabel, 80);
            pathAutomation.Label__c = AL_Util.trunc(sourceItem.label + ' > ' + pathLabel, 255);
            pathAutomation.Developer_Name__c = AL_Util.trunc(sourceItem.developerName + '.' + pathName, 255);
            AL_Phases.apply(pathAutomation, AL_Phases.ASYNC_PATHS);
            pathAutomation.Entry_Condition__c =
                describePath(mapPathByKey) +
                (String.isBlank(automation.Entry_Condition__c) ? '' : '\nFlow entry condition: ' + automation.Entry_Condition__c);
            AL_ParseResult.Entry pathEntry = result.add(pathAutomation);
            for (String elementName : setPathElements) {
                processFlowElement(pathEntry, elementName);
            }
        }
    }

    private void processFlowElement(AL_ParseResult.Entry entry, String elementName) {
        Map<String, Object> mapElementByKey = mapElementsByName.get(elementName);
        String elementType = mapElementTypesByName.get(elementName);
        if (mapElementByKey == null) {
            return;
        }
        if (elementType == 'assignments') {
            for (Map<String, Object> mapAssignmentByKey : AL_Json.maps(mapElementByKey, 'assignmentItems')) {
                String reference = (String) mapAssignmentByKey.get('assignToReference');
                if (reference != null && reference.startsWith('$Record.')) {
                    entry.touchPath(
                        objectName,
                        reference.substring(8),
                        'Write',
                        'Certain',
                        elementName,
                        AL_Json.flowValue(mapAssignmentByKey.get('value'))
                    );
                }
            }
        } else if (elementType == 'recordUpdates') {
            handleUpdate(entry, elementName, mapElementByKey, '$Record', '$Record.Id');
        } else if (elementType == 'recordCreates') {
            String target = targetObject(mapElementByKey);
            if (target != null) {
                entry.action(target, target.endsWith('__e') ? 'Publish Event' : 'Create', 'Certain', elementName);
            }
        } else if (elementType == 'recordDeletes') {
            String target = '$Record'.equals(mapElementByKey.get('inputReference')) ? objectName : targetObject(mapElementByKey);
            if (target != null) {
                entry.action(target, 'Delete', 'Certain', elementName);
            }
        } else if (elementType == 'subflows') {
            entry.note('Calls subflow ' + mapElementByKey.get('flowName') + ' in ' + elementName + '; its contents are not followed.');
        } else if (elementType == 'actionCalls' && 'apex'.equals(mapElementByKey.get('actionType'))) {
            entry.note(
                'Calls Apex action ' + mapElementByKey.get('actionName') + ' in ' + elementName + '; field writes inside it are not detected.'
            );
        }
        addRecordReads(entry, mapElementByKey, elementName, RECORD_REF);
    }

    /** recordUpdates: writes on the triggering record, or an object action on another object. */
    private void handleUpdate(
        AL_ParseResult.Entry entry,
        String elementName,
        Map<String, Object> mapElementByKey,
        String recordVariable,
        String recordIdReference
    ) {
        String inputReference = (String) mapElementByKey.get('inputReference');
        String target = (String) mapElementByKey.get('object');
        Boolean isOnRecord =
            recordVariable.equals(inputReference) ||
            (target != null && target.equalsIgnoreCase(objectName) && filtersOnId(mapElementByKey, recordIdReference));
        if (isOnRecord) {
            for (Map<String, Object> mapInputByKey : AL_Json.maps(mapElementByKey, 'inputAssignments')) {
                entry.touchPath(
                    objectName,
                    (String) mapInputByKey.get('field'),
                    'Write',
                    'Certain',
                    elementName,
                    AL_Json.flowValue(mapInputByKey.get('value'))
                );
            }
            return;
        }
        String resolvedTarget = targetObject(mapElementByKey);
        if (resolvedTarget != null) {
            entry.action(resolvedTarget, 'Update', 'Certain', elementName);
        } else {
            entry.note('Updates records of an unknown type in ' + elementName + '.');
        }
    }

    private String targetObject(Map<String, Object> mapElementByKey) {
        if (mapElementByKey.get('object') != null) {
            return (String) mapElementByKey.get('object');
        }
        String inputReference = (String) mapElementByKey.get('inputReference');
        if (inputReference == null) {
            return null;
        }
        if (inputReference.startsWith('$Record.')) {
            AL_Schema.Resolved resolved = AL_Schema.resolvePath(objectName, inputReference.substring(8) + '.Id');
            return resolved == null || resolved.unknown ? null : resolved.objectName;
        }
        return mapObjectTypesByVariable.get(inputReference.toLowerCase());
    }

    private Boolean filtersOnId(Map<String, Object> mapElementByKey, String recordIdReference) {
        for (Map<String, Object> mapFilterByKey : AL_Json.maps(mapElementByKey, 'filters')) {
            if ('Id'.equals(mapFilterByKey.get('field')) && recordIdReference.equals(AL_Json.str(mapFilterByKey, 'value.elementReference'))) {
                return true;
            }
        }
        return false;
    }

    /** Element names reachable from a start element (breadth-first). */
    private Set<String> reach(String startName) {
        Set<String> setVisited = new Set<String>();
        List<String> listQueue = new List<String>();
        if (startName != null) {
            listQueue.add(startName);
        }
        while (!listQueue.isEmpty()) {
            String elementName = listQueue.remove(0);
            if (setVisited.contains(elementName) || !mapElementsByName.containsKey(elementName)) {
                continue;
            }
            setVisited.add(elementName);
            collectTargets(mapElementsByName.get(elementName), listQueue);
        }
        return setVisited;
    }

    private void collectTargets(Object node, List<String> listTargets) {
        if (node instanceof Map<String, Object>) {
            Map<String, Object> mapValuesByKey = (Map<String, Object>) node;
            for (String key : mapValuesByKey.keySet()) {
                Object value = mapValuesByKey.get(key);
                if (key == 'targetReference' && value instanceof String) {
                    listTargets.add((String) value);
                } else {
                    collectTargets(value, listTargets);
                }
            }
        } else if (node instanceof List<Object>) {
            for (Object child : (List<Object>) node) {
                collectTargets(child, listTargets);
            }
        }
    }

    private void addRecordReads(AL_ParseResult.Entry entry, Object node, String source, Pattern referencePattern) {
        List<String> listStrings = new List<String>();
        AL_Json.strings(node, SKIP_READ_KEYS, listStrings);
        for (String text : listStrings) {
            Matcher referenceMatcher = referencePattern.matcher(text);
            while (referenceMatcher.find()) {
                String path = referenceMatcher.group(1);
                if (path != 'Id') {
                    entry.touchPath(objectName, path, 'Read', 'Certain', source, null);
                }
            }
        }
    }

    @TestVisible
    private static String entryCondition(Map<String, Object> mapStartByKey) {
        if (mapStartByKey == null) {
            return null;
        }
        List<String> listConditions = new List<String>();
        for (Map<String, Object> mapFilterByKey : AL_Json.maps(mapStartByKey, 'filters')) {
            listConditions.add(
                formatCondition((String) mapFilterByKey.get('field'), (String) mapFilterByKey.get('operator'), mapFilterByKey.get('value'))
            );
        }
        String filterLogic = (String) mapStartByKey.get('filterLogic');
        String condition;
        if (!listConditions.isEmpty()) {
            if (filterLogic == null || filterLogic.equalsIgnoreCase('and')) {
                condition = String.join(listConditions, ' AND ');
            } else if (filterLogic.equalsIgnoreCase('or')) {
                condition = String.join(listConditions, ' OR ');
            } else {
                List<String> listNumbered = new List<String>();
                for (Integer conditionIndex = 0; conditionIndex < listConditions.size(); conditionIndex++) {
                    listNumbered.add((conditionIndex + 1) + ') ' + listConditions[conditionIndex]);
                }
                condition = 'Custom logic ' + filterLogic + ': ' + String.join(listNumbered, '; ');
            }
        } else if (String.isNotBlank((String) mapStartByKey.get('filterFormula'))) {
            condition = 'Formula: ' + mapStartByKey.get('filterFormula');
        }
        if (condition != null && AL_Json.bool(mapStartByKey, 'doesRequireRecordChangedToMeetCriteria')) {
            condition += ' (only when a record is updated to meet the condition)';
        }
        return condition;
    }

    private static String formatCondition(String field, String operator, Object value) {
        String operatorText = OPERATORS.containsKey(operator) ? OPERATORS.get(operator) : operator;
        String valueText = AL_Json.flowValue(value);
        if (operator == 'IsChanged') {
            return field + ' IS CHANGED' + ('false'.equals(valueText) ? ' = false' : '');
        }
        if (operator == 'IsNull') {
            return field + ('false'.equals(valueText) ? ' IS NOT NULL' : ' IS NULL');
        }
        return field + ' ' + operatorText + ' ' + valueText;
    }

    private static String describePath(Map<String, Object> mapPathByKey) {
        if ('AsyncAfterCommit'.equals(mapPathByKey.get('pathType'))) {
            return 'Runs asynchronously after the record is committed.';
        }
        String offsetText = AL_Json.str(mapPathByKey, 'offsetNumber');
        String offsetUnit = AL_Json.str(mapPathByKey, 'offsetUnit');
        String recordField = AL_Json.str(mapPathByKey, 'recordField');
        String timeSource = AL_Json.str(mapPathByKey, 'timeSource');
        String anchor = recordField != null
            ? recordField
            : (timeSource == 'RecordTriggerEvent' || timeSource == null ? 'the trigger time' : timeSource);
        Decimal offsetNumber = offsetText == null ? 0 : Decimal.valueOf(offsetText);
        return 'Scheduled path: ' + Math.abs(offsetNumber) + ' ' + offsetUnit + (offsetNumber < 0 ? ' before ' : ' after ') + anchor + '.';
    }

    // ---------------------------------------------------------------- Process Builder

    /**
     * @description Parses a Process Builder process when its object is the scanned object.
     * @param result receives one row; nothing is added for processes on other objects
     */
    public void parseProcess(AL_ParseResult result) {
        String processObject;
        String processTrigger;
        for (Map<String, Object> mapProcessValueByKey : AL_Json.maps(mapMetadataByKey, 'processMetadataValues')) {
            if ('ObjectType'.equals(mapProcessValueByKey.get('name'))) {
                processObject = AL_Json.str(mapProcessValueByKey, 'value.stringValue');
            } else if ('TriggerType'.equals(mapProcessValueByKey.get('name'))) {
                processTrigger = AL_Json.str(mapProcessValueByKey, 'value.stringValue');
            }
        }
        if (processObject == null || !processObject.equalsIgnoreCase(objectName)) {
            return;
        }
        AL_Automation__c automation = sourceItem.newAutomation();
        automation.Type__c = AL_FlowCollector.TYPE_PB;
        automation.Events__c = processTrigger == 'onCreateOnly' ? 'Insert' : 'Insert;Update';
        AL_Phases.apply(automation, AL_Phases.PROCESS_BUILDER);
        String versionId = sourceItem.attr('versionId');
        automation.Metadata_Id__c = versionId != null && versionId.length() <= 18 ? versionId : automation.Metadata_Id__c;
        automation.Setup_URL__c = AL_Util.baseUrl() + '/lightning/setup/ProcessAutomation/home';

        Map<String, String> mapExpressionsByFormula = new Map<String, String>();
        for (Map<String, Object> mapFormulaByKey : AL_Json.maps(mapMetadataByKey, 'formulas')) {
            mapExpressionsByFormula.put((String) mapFormulaByKey.get('name'), (String) mapFormulaByKey.get('expression'));
        }
        List<String> listCriteria = new List<String>();
        for (Map<String, Object> mapDecisionByKey : AL_Json.maps(mapMetadataByKey, 'decisions')) {
            for (Map<String, Object> mapRuleByKey : AL_Json.maps(mapDecisionByKey, 'rules')) {
                List<String> listConditions = new List<String>();
                for (Map<String, Object> mapConditionByKey : AL_Json.maps(mapRuleByKey, 'conditions')) {
                    String leftReference = (String) mapConditionByKey.get('leftValueReference');
                    if (leftReference != null && mapExpressionsByFormula.containsKey(leftReference)) {
                        listConditions.add('Formula: ' + mapExpressionsByFormula.get(leftReference));
                    } else if (leftReference != null) {
                        listConditions.add(
                            formatCondition(
                                leftReference.replace('myVariable_current.', ''),
                                (String) mapConditionByKey.get('operator'),
                                mapConditionByKey.get('rightValue')
                            )
                        );
                    }
                }
                String conditionLogic = (String) mapRuleByKey.get('conditionLogic');
                String joined = String.join(listConditions, conditionLogic != null && conditionLogic.equalsIgnoreCase('or') ? ' OR ' : ' AND ');
                String ruleLabel = mapRuleByKey.get('label') == null ? (String) mapRuleByKey.get('name') : (String) mapRuleByKey.get('label');
                listCriteria.add(ruleLabel + ': ' + (listConditions.isEmpty() ? 'No criteria (always)' : joined));
            }
        }
        automation.Entry_Condition__c = listCriteria.isEmpty() ? null : String.join(listCriteria, '\n');
        AL_ParseResult.Entry entry = result.add(automation);

        for (String elementName : mapElementsByName.keySet()) {
            Map<String, Object> mapElementByKey = mapElementsByName.get(elementName);
            String elementType = mapElementTypesByName.get(elementName);
            if (elementType == 'recordUpdates') {
                handleUpdate(entry, elementName, mapElementByKey, 'myVariable_current', 'myVariable_current.Id');
            } else if (elementType == 'recordCreates') {
                String target = targetObject(mapElementByKey);
                if (target != null) {
                    entry.action(target, target.endsWith('__e') ? 'Publish Event' : 'Create', 'Certain', elementName);
                }
            } else if (elementType == 'waits') {
                entry.note('Has scheduled actions (' + elementName + ').');
            } else if (elementType == 'actionCalls') {
                entry.note('Calls ' + mapElementByKey.get('actionType') + ' action ' + mapElementByKey.get('actionName') + ' in ' + elementName + '.');
            }
            addRecordReads(entry, mapElementByKey, elementName, PB_REF);
        }
        for (Map<String, Object> mapFormulaByKey : AL_Json.maps(mapMetadataByKey, 'formulas')) {
            addRecordReads(entry, mapFormulaByKey, 'Formula: ' + mapFormulaByKey.get('name'), PB_REF);
        }
    }
}
