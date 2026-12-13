/**
 * @description Helpers shared by collectors.
 */
public with sharing class AL_CollectorSupport {
    /**
     * @description Converts a Tooling API date, an ISO string such as 2026-12-13T19:44:57.000+0000.
     * @param value a Datetime or an ISO date string
     * @return the Datetime, or null when it cannot be read
     */
    public static Datetime toDatetime(Object value) {
        if (value == null) {
            return null;
        }
        if (value instanceof Datetime) {
            return (Datetime) value;
        }
        try {
            String isoText = String.valueOf(value).replace('+0000', 'Z');
            return (Datetime) JSON.deserialize('"' + isoText + '"', Datetime.class);
        } catch (JSONException parseException) {
            // A missing modified date only hides "last modified" in the UI; it never stops a scan.
            return null;
        }
    }

    /**
     * @description Row for a source that failed to parse, so it is still shown and never silently dropped.
     * @param sourceItem the source that failed
     * @param reason why parsing failed
     * @return the entry holding the "Not parsed" automation
     */
    public static AL_ParseResult.Entry notParsed(AL_SourceItem sourceItem, String reason) {
        AL_ParseResult holder = new AL_ParseResult();
        AL_Automation__c automation = sourceItem.newAutomation();
        automation.Parse_Confidence__c = 'Not parsed';
        String phase = defaultPhase(sourceItem.automationType);
        if (phase != null) {
            AL_Phases.apply(automation, phase);
        }
        AL_ParseResult.Entry entry = holder.add(automation);
        entry.note('Could not parse: ' + reason);
        return entry;
    }

    private static String defaultPhase(String automationType) {
        switch on automationType {
            when 'Flow' {
                return AL_Phases.AFTER_SAVE_FLOW;
            }
            when 'Apex Trigger' {
                return AL_Phases.BEFORE_TRIGGER;
            }
            when 'Validation Rule' {
                return AL_Phases.VALIDATION_RULES;
            }
            when 'Workflow Rule' {
                return AL_Phases.WORKFLOW_RULES;
            }
            when 'Process Builder' {
                return AL_Phases.PROCESS_BUILDER;
            }
            when 'Duplicate Rule' {
                return AL_Phases.DUPLICATE_RULES;
            }
            when 'Assignment Rule' {
                return AL_Phases.ASSIGNMENT_RULES;
            }
            when 'Roll-up Summary' {
                return AL_Phases.ROLLUP_SUMMARY;
            }
            when else {
                return null;
            }
        }
    }
}
