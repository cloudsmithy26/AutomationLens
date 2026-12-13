/** Saved scan data and helpers shared by the finding rules. */
public with sharing class AL_AnalysisContext {
    public AL_Scan__c scan;
    public String objectApiName;
    public Set<String> events;
    public List<AL_Automation__c> automations = new List<AL_Automation__c>();
    public Map<Id, List<AL_Field_Touch__c>> touchesByAutomation = new Map<Id, List<AL_Field_Touch__c>>();
    public Map<Id, List<AL_Object_Action__c>> actionsByAutomation = new Map<Id, List<AL_Object_Action__c>>();
    public Map<String, String> severities = new Map<String, String>();
    private String currentRule;

    private static final Pattern EQ_QUOTED = Pattern.compile('([A-Za-z_][A-Za-z0-9_.]*)\\s*(?:=|==|equals)\\s*[\'"]([^\'"]*)[\'"]');
    private static final Pattern EQ_BOOL = Pattern.compile('(?i)([A-Za-z_][A-Za-z0-9_.]*)\\s*(?:=|==|equals)\\s*(true|false)\\b');
    private static final Pattern ISPICKVAL = Pattern.compile('(?i)ISPICKVAL\\s*\\(\\s*([A-Za-z_][A-Za-z0-9_.]*)\\s*,\\s*[\'"]([^\'"]*)[\'"]\\s*\\)');

    public AL_AnalysisContext(Id scanId) {
        scan = [
            SELECT Id, Object_API_Name__c, Events__c, Previous_Scan__c
            FROM AL_Scan__c
            WHERE Id = :scanId
            WITH USER_MODE
        ];
        objectApiName = scan.Object_API_Name__c;
        events = AL_Util.eventSet(scan.Events__c);
        automations = [
            SELECT
                Id,
                Name,
                Type__c,
                Label__c,
                Developer_Name__c,
                Metadata_Id__c,
                Is_Managed__c,
                Is_Active__c,
                Events__c,
                Phase__c,
                Phase_Sequence__c,
                Order_In_Phase__c,
                Entry_Condition__c,
                Parse_Confidence__c,
                (SELECT Id, Object_API_Name__c, Field_API_Name__c, Access__c, Confidence__c, Source_Element__c, Value_Expression__c FROM Field_Touches__r),
                (SELECT Id, Target_Object__c, Action__c, Confidence__c, Source_Element__c FROM Object_Actions__r)
            FROM AL_Automation__c
            WHERE Scan__c = :scanId
            WITH USER_MODE
            ORDER BY Phase_Sequence__c ASC NULLS LAST, Order_In_Phase__c ASC NULLS LAST, Label__c ASC
        ];
        for (AL_Automation__c a : automations) {
            touchesByAutomation.put(a.Id, a.Field_Touches__r);
            actionsByAutomation.put(a.Id, a.Object_Actions__r);
        }
        for (AL_Finding_Rule__mdt r : AL_Finding_Rule__mdt.getAll().values()) {
            severities.put(r.Rule_Code__c, r.Default_Severity__c);
        }
    }

    public void setRule(String ruleCode) {
        currentRule = ruleCode;
    }

    /** Active, readable automations that fire on the event, in execution order. */
    public List<AL_Automation__c> automationsFor(String event, Boolean includeManaged) {
        List<AL_Automation__c> result = new List<AL_Automation__c>();
        for (AL_Automation__c a : automations) {
            if (a.Is_Active__c && AL_Util.hasEvent(a.Events__c, event) && (includeManaged || !a.Is_Managed__c)) {
                result.add(a);
            }
        }
        return result;
    }

    public List<AL_Field_Touch__c> touches(AL_Automation__c a, String access) {
        List<AL_Field_Touch__c> result = new List<AL_Field_Touch__c>();
        List<AL_Field_Touch__c> all = touchesByAutomation.get(a.Id);
        if (all == null) {
            return result;
        }
        for (AL_Field_Touch__c t : all) {
            if (t.Access__c == access && t.Object_API_Name__c != null && t.Object_API_Name__c.equalsIgnoreCase(objectApiName)) {
                result.add(t);
            }
        }
        return result;
    }

    public List<AL_Object_Action__c> actions(AL_Automation__c a) {
        List<AL_Object_Action__c> result = actionsByAutomation.get(a.Id);
        return result == null ? new List<AL_Object_Action__c>() : result;
    }

    public String phaseLabel(AL_Automation__c a) {
        return AL_Phases.label(a.Phase__c);
    }

    /** Stable identity of an automation across scans (Ids change on every scan). */
    public static String automationKey(AL_Automation__c a) {
        return a == null ? '' : a.Type__c + '|' + a.Developer_Name__c + '|' + a.Phase__c;
    }

    public AL_Finding__c newFinding(
        AL_Automation__c primary,
        AL_Automation__c secondary,
        String field,
        String event,
        String message,
        String detail,
        Boolean likely
    ) {
        String severity = severities.containsKey(currentRule) ? severities.get(currentRule) : 'Warning';
        if (likely && severity == 'Critical') {
            severity = 'Warning';
        }
        String fingerprint = AL_Util.hash(
            currentRule + '|' + automationKey(primary) + '|' + automationKey(secondary) + '|' + (field == null ? '' : field.toLowerCase()) + '|' + (event == null ? '' : event)
        );
        return new AL_Finding__c(
            Scan__c = scan.Id,
            Rule_Code__c = currentRule,
            Severity__c = severity,
            Field_API_Name__c = AL_Util.trunc(field, 255),
            Event__c = AL_Util.trunc(event, 40),
            Primary_Automation__c = primary?.Id,
            Secondary_Automation__c = secondary?.Id,
            Message__c = AL_Util.trunc(message, 255),
            Detail__c = AL_Util.trunc(detail, 32000),
            Status__c = 'New',
            Fingerprint__c = fingerprint.left(80)
        );
    }

    /**
     * True when both entry conditions are plain AND conditions that test the same picklist or checkbox for different values.
     * Anything more complex is treated as "may overlap".
     */
    public Boolean mutuallyExclusive(AL_Automation__c a, AL_Automation__c b) {
        Map<String, String> ca = equalities(a.Entry_Condition__c);
        Map<String, String> cb = equalities(b.Entry_Condition__c);
        for (String field : ca.keySet()) {
            if (!cb.containsKey(field) || ca.get(field) == cb.get(field)) {
                continue;
            }
            Schema.DisplayType t = AL_Schema.fieldType(objectApiName, field);
            if (t == Schema.DisplayType.PICKLIST || t == Schema.DisplayType.BOOLEAN) {
                if (!ca.get(field).equals(cb.get(field))) {
                    return true;
                }
            }
        }
        return false;
    }

    @TestVisible
    private static Map<String, String> equalities(String condition) {
        Map<String, String> result = new Map<String, String>();
        if (String.isBlank(condition)) {
            return result;
        }
        String upper = condition.toUpperCase();
        if (upper.contains(' OR ') || upper.contains('OR(') || upper.contains('||') || upper.contains('CUSTOM LOGIC') || upper.contains('\n')) {
            return result;
        }
        for (Pattern p : new List<Pattern>{ EQ_QUOTED, EQ_BOOL, ISPICKVAL }) {
            Matcher m = p.matcher(condition);
            while (m.find()) {
                String field = m.group(1);
                if (field.toLowerCase().startsWith('$record.')) {
                    field = field.substring(8);
                }
                result.put(field.toLowerCase(), m.group(2).toLowerCase());
            }
        }
        return result;
    }
}
