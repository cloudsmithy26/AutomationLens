/**
 * Turns Flow.Metadata (Tooling API JSON) into automation rows, field touches and object actions.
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

    private AL_SourceItem item;
    private Map<String, Object> md;
    private String obj;
    private Map<String, Map<String, Object>> elements = new Map<String, Map<String, Object>>();
    private Map<String, String> elementTypes = new Map<String, String>();
    private Map<String, String> varTypes = new Map<String, String>();

    public AL_FlowParser(AL_SourceItem item, Map<String, Object> md) {
        this.item = item;
        this.md = md == null ? new Map<String, Object>() : md;
        this.obj = item.objectApiName;
        for (String t : ELEMENT_TYPES) {
            for (Map<String, Object> el : AL_Json.maps(this.md, t)) {
                String n = (String) el.get('name');
                if (n != null) {
                    elements.put(n, el);
                    elementTypes.put(n, t);
                }
            }
        }
        for (Map<String, Object> v : AL_Json.maps(this.md, 'variables')) {
            if (v.get('objectType') != null && v.get('name') != null) {
                varTypes.put(((String) v.get('name')).toLowerCase(), (String) v.get('objectType'));
            }
        }
    }

    // ---------------------------------------------------------------- record-triggered flows

    public void parseRecordTriggered(AL_ParseResult result) {
        Map<String, Object> start = AL_Json.obj(md, 'start');
        AL_Automation__c a = AL_FlowCollector.baseFlowRow(item);
        a.Entry_Condition__c = entryCondition(start);
        AL_ParseResult.Entry main = result.add(a);

        for (Map<String, Object> f : AL_Json.maps(start, 'filters')) {
            String field = (String) f.get('field');
            if (String.isNotBlank(field)) {
                main.touchPath(obj, field, 'Read', 'Certain', 'Start: entry condition', null);
            }
        }
        if (start != null) {
            Map<String, Object> startCopy = start.clone();
            startCopy.remove('scheduledPaths');
            addRecordReads(main, startCopy, 'Start: entry condition', RECORD_REF);
        }
        for (Map<String, Object> f : AL_Json.maps(md, 'formulas')) {
            addRecordReads(main, f, 'Formula: ' + f.get('name'), RECORD_REF);
        }

        String startTarget = AL_Json.str(start, 'connector.targetReference');
        List<Map<String, Object>> paths = AL_Json.maps(start, 'scheduledPaths');
        Set<String> immediate = startTarget == null && paths.isEmpty() ? elements.keySet() : reach(startTarget);
        for (String name : immediate) {
            processFlowElement(main, name);
        }

        for (Map<String, Object> sp : paths) {
            Set<String> pathElements = reach(AL_Json.str(sp, 'connector.targetReference'));
            if (pathElements.isEmpty()) {
                continue;
            }
            String pathName = (String) sp.get('name');
            String pathLabel = sp.get('label') == null ? pathName : (String) sp.get('label');
            AL_Automation__c pa = AL_FlowCollector.baseFlowRow(item);
            pa.Name = AL_Util.trunc(item.label + ' > ' + pathLabel, 80);
            pa.Label__c = AL_Util.trunc(item.label + ' > ' + pathLabel, 255);
            pa.Developer_Name__c = AL_Util.trunc(item.developerName + '.' + pathName, 255);
            AL_Phases.apply(pa, AL_Phases.ASYNC_PATHS);
            pa.Entry_Condition__c = describePath(sp) + (String.isBlank(a.Entry_Condition__c) ? '' : '\nFlow entry condition: ' + a.Entry_Condition__c);
            AL_ParseResult.Entry pathEntry = result.add(pa);
            for (String name : pathElements) {
                processFlowElement(pathEntry, name);
            }
        }
    }

    private void processFlowElement(AL_ParseResult.Entry entry, String name) {
        Map<String, Object> el = elements.get(name);
        String type = elementTypes.get(name);
        if (el == null) {
            return;
        }
        if (type == 'assignments') {
            for (Map<String, Object> ai : AL_Json.maps(el, 'assignmentItems')) {
                String ref = (String) ai.get('assignToReference');
                if (ref != null && ref.startsWith('$Record.')) {
                    entry.touchPath(obj, ref.substring(8), 'Write', 'Certain', name, AL_Json.flowValue(ai.get('value')));
                }
            }
        } else if (type == 'recordUpdates') {
            handleUpdate(entry, name, el, '$Record', '$Record.Id');
        } else if (type == 'recordCreates') {
            String target = targetObject(el);
            if (target != null) {
                entry.action(target, target.endsWith('__e') ? 'Publish Event' : 'Create', 'Certain', name);
            }
        } else if (type == 'recordDeletes') {
            String target = '$Record'.equals(el.get('inputReference')) ? obj : targetObject(el);
            if (target != null) {
                entry.action(target, 'Delete', 'Certain', name);
            }
        } else if (type == 'subflows') {
            entry.note('Calls subflow ' + el.get('flowName') + ' in ' + name + '; its contents are not followed.');
        } else if (type == 'actionCalls' && 'apex'.equals(el.get('actionType'))) {
            entry.note('Calls Apex action ' + el.get('actionName') + ' in ' + name + '; field writes inside it are not detected.');
        }
        addRecordReads(entry, el, name, RECORD_REF);
    }

    /** recordUpdates: writes on the triggering record, or an object action on another object. */
    private void handleUpdate(AL_ParseResult.Entry entry, String name, Map<String, Object> el, String recordVar, String recordIdRef) {
        String ref = (String) el.get('inputReference');
        String target = (String) el.get('object');
        Boolean onRecord = recordVar.equals(ref) || (target != null && target.equalsIgnoreCase(obj) && filtersOnId(el, recordIdRef));
        if (onRecord) {
            for (Map<String, Object> ia : AL_Json.maps(el, 'inputAssignments')) {
                entry.touchPath(obj, (String) ia.get('field'), 'Write', 'Certain', name, AL_Json.flowValue(ia.get('value')));
            }
            return;
        }
        String resolved = targetObject(el);
        if (resolved != null) {
            entry.action(resolved, 'Update', 'Certain', name);
        } else {
            entry.note('Updates records of an unknown type in ' + name + '.');
        }
    }

    private String targetObject(Map<String, Object> el) {
        if (el.get('object') != null) {
            return (String) el.get('object');
        }
        String ref = (String) el.get('inputReference');
        if (ref == null) {
            return null;
        }
        if (ref.startsWith('$Record.')) {
            AL_Schema.Resolved r = AL_Schema.resolvePath(obj, ref.substring(8) + '.Id');
            return r == null || r.unknown ? null : r.objectName;
        }
        return varTypes.get(ref.toLowerCase());
    }

    private Boolean filtersOnId(Map<String, Object> el, String recordIdRef) {
        for (Map<String, Object> f : AL_Json.maps(el, 'filters')) {
            if ('Id'.equals(f.get('field')) && recordIdRef.equals(AL_Json.str(f, 'value.elementReference'))) {
                return true;
            }
        }
        return false;
    }

    private Set<String> reach(String startName) {
        Set<String> visited = new Set<String>();
        List<String> queue = new List<String>();
        if (startName != null) {
            queue.add(startName);
        }
        while (!queue.isEmpty()) {
            String name = queue.remove(0);
            if (visited.contains(name) || !elements.containsKey(name)) {
                continue;
            }
            visited.add(name);
            collectTargets(elements.get(name), queue);
        }
        return visited;
    }

    private void collectTargets(Object node, List<String> out) {
        if (node instanceof Map<String, Object>) {
            Map<String, Object> m = (Map<String, Object>) node;
            for (String key : m.keySet()) {
                Object v = m.get(key);
                if (key == 'targetReference' && v instanceof String) {
                    out.add((String) v);
                } else {
                    collectTargets(v, out);
                }
            }
        } else if (node instanceof List<Object>) {
            for (Object o : (List<Object>) node) {
                collectTargets(o, out);
            }
        }
    }

    private void addRecordReads(AL_ParseResult.Entry entry, Object node, String source, Pattern refPattern) {
        List<String> strs = new List<String>();
        AL_Json.strings(node, SKIP_READ_KEYS, strs);
        for (String s : strs) {
            Matcher m = refPattern.matcher(s);
            while (m.find()) {
                String path = m.group(1);
                if (path != 'Id') {
                    entry.touchPath(obj, path, 'Read', 'Certain', source, null);
                }
            }
        }
    }

    @TestVisible
    private static String entryCondition(Map<String, Object> start) {
        if (start == null) {
            return null;
        }
        List<String> parts = new List<String>();
        for (Map<String, Object> f : AL_Json.maps(start, 'filters')) {
            parts.add(formatCondition((String) f.get('field'), (String) f.get('operator'), f.get('value')));
        }
        String logic = (String) start.get('filterLogic');
        String cond;
        if (!parts.isEmpty()) {
            if (logic == null || logic.equalsIgnoreCase('and')) {
                cond = String.join(parts, ' AND ');
            } else if (logic.equalsIgnoreCase('or')) {
                cond = String.join(parts, ' OR ');
            } else {
                List<String> numbered = new List<String>();
                for (Integer i = 0; i < parts.size(); i++) {
                    numbered.add((i + 1) + ') ' + parts[i]);
                }
                cond = 'Custom logic ' + logic + ': ' + String.join(numbered, '; ');
            }
        } else if (String.isNotBlank((String) start.get('filterFormula'))) {
            cond = 'Formula: ' + start.get('filterFormula');
        }
        if (cond != null && AL_Json.bool(start, 'doesRequireRecordChangedToMeetCriteria')) {
            cond += ' (only when a record is updated to meet the condition)';
        }
        return cond;
    }

    private static String formatCondition(String field, String operator, Object value) {
        String op = OPERATORS.containsKey(operator) ? OPERATORS.get(operator) : operator;
        String v = AL_Json.flowValue(value);
        if (operator == 'IsChanged') {
            return field + ' IS CHANGED' + ('false'.equals(v) ? ' = false' : '');
        }
        if (operator == 'IsNull') {
            return field + ('false'.equals(v) ? ' IS NOT NULL' : ' IS NULL');
        }
        return field + ' ' + op + ' ' + v;
    }

    private static String describePath(Map<String, Object> sp) {
        if ('AsyncAfterCommit'.equals(sp.get('pathType'))) {
            return 'Runs asynchronously after the record is committed.';
        }
        String offset = AL_Json.str(sp, 'offsetNumber');
        String unit = AL_Json.str(sp, 'offsetUnit');
        String field = AL_Json.str(sp, 'recordField');
        String timeSource = AL_Json.str(sp, 'timeSource');
        String anchor = field != null ? field : (timeSource == 'RecordTriggerEvent' || timeSource == null ? 'the trigger time' : timeSource);
        Decimal n = offset == null ? 0 : Decimal.valueOf(offset);
        return 'Scheduled path: ' + Math.abs(n) + ' ' + unit + (n < 0 ? ' before ' : ' after ') + anchor + '.';
    }

    // ---------------------------------------------------------------- Process Builder

    public void parseProcess(AL_ParseResult result) {
        String pbObject;
        String pbTrigger;
        for (Map<String, Object> pmv : AL_Json.maps(md, 'processMetadataValues')) {
            if ('ObjectType'.equals(pmv.get('name'))) {
                pbObject = AL_Json.str(pmv, 'value.stringValue');
            } else if ('TriggerType'.equals(pmv.get('name'))) {
                pbTrigger = AL_Json.str(pmv, 'value.stringValue');
            }
        }
        if (pbObject == null || !pbObject.equalsIgnoreCase(obj)) {
            return;
        }
        AL_Automation__c a = item.newAutomation();
        a.Type__c = AL_FlowCollector.TYPE_PB;
        a.Events__c = pbTrigger == 'onCreateOnly' ? 'Insert' : 'Insert;Update';
        AL_Phases.apply(a, AL_Phases.PROCESS_BUILDER);
        String versionId = item.attr('versionId');
        a.Metadata_Id__c = versionId != null && versionId.length() <= 18 ? versionId : a.Metadata_Id__c;
        a.Setup_URL__c = AL_Util.baseUrl() + '/lightning/setup/ProcessAutomation/home';

        Map<String, String> formulas = new Map<String, String>();
        for (Map<String, Object> f : AL_Json.maps(md, 'formulas')) {
            formulas.put((String) f.get('name'), (String) f.get('expression'));
        }
        List<String> criteria = new List<String>();
        for (Map<String, Object> d : AL_Json.maps(md, 'decisions')) {
            for (Map<String, Object> rule : AL_Json.maps(d, 'rules')) {
                List<String> conds = new List<String>();
                for (Map<String, Object> c : AL_Json.maps(rule, 'conditions')) {
                    String left = (String) c.get('leftValueReference');
                    if (left != null && formulas.containsKey(left)) {
                        conds.add('Formula: ' + formulas.get(left));
                    } else if (left != null) {
                        conds.add(formatCondition(left.replace('myVariable_current.', ''), (String) c.get('operator'), c.get('rightValue')));
                    }
                }
                String logic = (String) rule.get('conditionLogic');
                String joined = String.join(conds, logic != null && logic.equalsIgnoreCase('or') ? ' OR ' : ' AND ');
                criteria.add((rule.get('label') == null ? (String) rule.get('name') : (String) rule.get('label')) + ': ' + (conds.isEmpty() ? 'No criteria (always)' : joined));
            }
        }
        a.Entry_Condition__c = criteria.isEmpty() ? null : String.join(criteria, '\n');
        AL_ParseResult.Entry entry = result.add(a);

        for (String name : elements.keySet()) {
            Map<String, Object> el = elements.get(name);
            String type = elementTypes.get(name);
            if (type == 'recordUpdates') {
                handleUpdate(entry, name, el, 'myVariable_current', 'myVariable_current.Id');
            } else if (type == 'recordCreates') {
                String target = targetObject(el);
                if (target != null) {
                    entry.action(target, target.endsWith('__e') ? 'Publish Event' : 'Create', 'Certain', name);
                }
            } else if (type == 'waits') {
                entry.note('Has scheduled actions (' + name + ').');
            } else if (type == 'actionCalls') {
                entry.note('Calls ' + el.get('actionType') + ' action ' + el.get('actionName') + ' in ' + name + '.');
            }
            addRecordReads(entry, el, name, PB_REF);
        }
        for (Map<String, Object> f : AL_Json.maps(md, 'formulas')) {
            addRecordReads(entry, f, 'Formula: ' + f.get('name'), PB_REF);
        }
    }
}
