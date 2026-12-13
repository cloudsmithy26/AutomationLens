/** Reads AL_Setting__mdt with built-in defaults. Tests can override values. */
public with sharing class AL_Settings {
    @TestVisible
    private static Map<String, String> overrides = new Map<String, String>();
    private static Map<String, AL_Setting__mdt> records;

    public static String get(String name, String defaultValue) {
        if (overrides.containsKey(name)) {
            return overrides.get(name);
        }
        if (records == null) {
            records = AL_Setting__mdt.getAll();
        }
        AL_Setting__mdt rec = records.get(name);
        return rec == null || String.isBlank(rec.Value__c) ? defaultValue : rec.Value__c.trim();
    }

    public static Integer getInt(String name, Integer defaultValue) {
        String v = get(name, null);
        try {
            return String.isBlank(v) ? defaultValue : Integer.valueOf(v);
        } catch (Exception e) {
            return defaultValue;
        }
    }

    public static String namedCredential() {
        return get('Named_Credential', 'AL_Self');
    }

    public static String apiVersion() {
        return get('Tooling_Api_Version', '64.0');
    }

    public static Integer followDepth() {
        return getInt('Apex_Follow_Depth', 2);
    }

    public static Integer scansKept() {
        return getInt('Scans_Kept_Per_Object', 10);
    }

    public static Integer batchSize() {
        return getInt('Batch_Size', 50);
    }

    public static Integer maxApexChars() {
        return getInt('Max_Apex_Body_Chars', 1000000);
    }

    public static List<String> collectors() {
        String v = get(
            'Collectors',
            'AL_FlowCollector,AL_ApexTriggerCollector,AL_ValidationRuleCollector,AL_WorkflowRuleCollector,AL_DuplicateRuleCollector,AL_AssignmentRuleCollector,AL_RollupCollector'
        );
        List<String> result = new List<String>();
        for (String s : v.split(',')) {
            if (String.isNotBlank(s)) {
                result.add(s.trim());
            }
        }
        return result;
    }
}
