/**
 * @description Reads AL_Setting__mdt with built-in defaults. Tests can override values.
 */
public with sharing class AL_Settings {
    @TestVisible
    private static Map<String, String> mapOverridesByName = new Map<String, String>();
    private static Map<String, AL_Setting__mdt> mapSettingsByName;

    /**
     * @description Reads one setting.
     * @param settingName the AL_Setting__mdt developer name
     * @param defaultValue returned when the setting is missing or blank
     * @return the trimmed value, or the default
     */
    public static String get(String settingName, String defaultValue) {
        if (mapOverridesByName.containsKey(settingName)) {
            return mapOverridesByName.get(settingName);
        }
        if (mapSettingsByName == null) {
            mapSettingsByName = AL_Setting__mdt.getAll();
        }
        AL_Setting__mdt setting = mapSettingsByName.get(settingName);
        return setting == null || String.isBlank(setting.Value__c) ? defaultValue : setting.Value__c.trim();
    }

    /**
     * @description Reads one setting as an Integer.
     * @param settingName the AL_Setting__mdt developer name
     * @param defaultValue returned when the setting is missing or not a number
     * @return the value, or the default
     */
    public static Integer getInt(String settingName, Integer defaultValue) {
        String textValue = get(settingName, null);
        try {
            return String.isBlank(textValue) ? defaultValue : Integer.valueOf(textValue);
        } catch (TypeException conversionException) {
            return defaultValue;
        }
    }

    /**
     * @description Named Credential used for Tooling API callouts.
     * @return the Named Credential developer name
     */
    public static String namedCredential() {
        return get('Named_Credential', 'AL_Self');
    }

    /**
     * @description Tooling API version used for callouts.
     * @return a version such as 64.0
     */
    public static String apiVersion() {
        return get('Tooling_Api_Version', '64.0');
    }

    /**
     * @description How many levels of Apex handler classes to follow from a trigger.
     * @return the depth
     */
    public static Integer followDepth() {
        return getInt('Apex_Follow_Depth', 2);
    }

    /**
     * @description Finished scans kept per object before older ones are pruned.
     * @return the number of scans
     */
    public static Integer scansKept() {
        return getInt('Scans_Kept_Per_Object', 10);
    }

    /**
     * @description Sources parsed per Queueable job.
     * @return the batch size
     */
    public static Integer batchSize() {
        return getInt('Batch_Size', 50);
    }

    /**
     * @description Longest Apex body scanned; longer bodies are cut.
     * @return the number of characters
     */
    public static Integer maxApexChars() {
        return getInt('Max_Apex_Body_Chars', 1000000);
    }

    /**
     * @description Collector classes to run, in order.
     * @return the AL_Collector class names
     */
    public static List<String> collectors() {
        String collectorSetting = get(
            'Collectors',
            'AL_FlowCollector,AL_ApexTriggerCollector,AL_ValidationRuleCollector,AL_WorkflowRuleCollector,AL_DuplicateRuleCollector,AL_AssignmentRuleCollector,AL_RollupCollector'
        );
        List<String> listCollectorNames = new List<String>();
        for (String collectorName : collectorSetting.split(',')) {
            if (String.isNotBlank(collectorName)) {
                listCollectorNames.add(collectorName.trim());
            }
        }
        return listCollectorNames;
    }
}
