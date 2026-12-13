/** Helpers shared by collectors. */
public with sharing class AL_CollectorSupport {
    /** Tooling API dates come back as ISO strings such as 2026-12-13T19:44:57.000+0000. */
    public static Datetime toDatetime(Object value) {
        if (value == null) {
            return null;
        }
        if (value instanceof Datetime) {
            return (Datetime) value;
        }
        try {
            String s = String.valueOf(value).replace('+0000', 'Z');
            return (Datetime) JSON.deserialize('"' + s + '"', Datetime.class);
        } catch (Exception e) {
            return null;
        }
    }

    /** Row for a source that failed to parse, so it is still shown and never silently dropped. */
    public static AL_ParseResult.Entry notParsed(AL_SourceItem item, String reason) {
        AL_ParseResult holder = new AL_ParseResult();
        AL_Automation__c a = item.newAutomation();
        a.Parse_Confidence__c = 'Not parsed';
        String phase = defaultPhase(item.automationType);
        if (phase != null) {
            AL_Phases.apply(a, phase);
        }
        AL_ParseResult.Entry e = holder.add(a);
        e.note('Could not parse: ' + reason);
        return e;
    }

    private static String defaultPhase(String type) {
        switch on type {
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
