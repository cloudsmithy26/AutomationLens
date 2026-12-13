/**
 * What a parser returns for one source item: zero or more automation rows,
 * each with the fields it reads or writes and the DML it does on other objects.
 */
public with sharing class AL_ParseResult {
    public List<Entry> entries = new List<Entry>();
    public List<String> warnings = new List<String>();

    public Entry add(AL_Automation__c automation) {
        Entry e = new Entry(automation);
        entries.add(e);
        return e;
    }

    public class Entry {
        public AL_Automation__c automation;
        public List<AL_Field_Touch__c> touches = new List<AL_Field_Touch__c>();
        public List<AL_Object_Action__c> actions = new List<AL_Object_Action__c>();
        private Set<String> touchKeys = new Set<String>();
        private Set<String> actionKeys = new Set<String>();

        public Entry(AL_Automation__c automation) {
            this.automation = automation;
        }

        public Entry write(String objectApiName, String field, String confidence, String source, String value) {
            return touch(objectApiName, field, 'Write', confidence, source, value, false);
        }

        public Entry read(String objectApiName, String field, String confidence, String source) {
            return touch(objectApiName, field, 'Read', confidence, source, null, false);
        }

        /** Adds a touch once per object, field, access and source element. */
        public Entry touch(
            String objectApiName,
            String field,
            String access,
            String confidence,
            String source,
            String value,
            Boolean unknown
        ) {
            if (String.isBlank(field)) {
                return this;
            }
            String key = (objectApiName + '|' + field + '|' + access + '|' + source).toLowerCase();
            if (touchKeys.contains(key)) {
                return this;
            }
            touchKeys.add(key);
            touches.add(
                new AL_Field_Touch__c(
                    Object_API_Name__c = AL_Util.trunc(objectApiName, 255),
                    Field_API_Name__c = AL_Util.trunc(field, 255),
                    Access__c = access,
                    Confidence__c = confidence,
                    Source_Element__c = AL_Util.trunc(source, 255),
                    Value_Expression__c = AL_Util.trunc(value, 255),
                    Is_Unknown_Field__c = unknown == true
                )
            );
            return this;
        }

        /** Adds a touch for a field path resolved against the schema; unknown names are kept and flagged. */
        public Entry touchPath(String baseObject, String path, String access, String confidence, String source, String value) {
            AL_Schema.Resolved r = AL_Schema.resolvePath(baseObject, path);
            if (r == null) {
                return this;
            }
            if (r.unknown) {
                note('Unknown field ' + path + ' (' + source + ')');
            }
            return touch(r.objectName, r.fieldName, access, confidence, source, value, r.unknown);
        }

        public Entry action(String targetObject, String action, String confidence, String source) {
            if (String.isBlank(targetObject)) {
                return this;
            }
            String key = (targetObject + '|' + action + '|' + source).toLowerCase();
            if (actionKeys.contains(key)) {
                return this;
            }
            actionKeys.add(key);
            actions.add(
                new AL_Object_Action__c(
                    Target_Object__c = AL_Util.trunc(targetObject, 255),
                    Action__c = action,
                    Confidence__c = confidence,
                    Source_Element__c = AL_Util.trunc(source, 255)
                )
            );
            return this;
        }

        public Entry note(String message) {
            automation.Parse_Notes__c = AL_Util.appendLine(automation.Parse_Notes__c, message, 32000);
            return this;
        }
    }
}
