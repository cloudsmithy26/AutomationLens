/**
 * @description What a parser returns for one source item: zero or more automation rows,
 * each with the fields it reads or writes and the DML it does on other objects.
 */
public with sharing class AL_ParseResult {
    public List<Entry> listEntries = new List<Entry>();
    public List<String> listWarnings = new List<String>();

    /**
     * @description Adds an automation row.
     * @param automation the unsaved automation
     * @return the entry, for adding touches and actions
     */
    public Entry add(AL_Automation__c automation) {
        Entry entry = new Entry(automation);
        listEntries.add(entry);
        return entry;
    }

    /**
     * @description One automation row with its field touches and object actions.
     */
    public class Entry {
        public AL_Automation__c automation;
        public List<AL_Field_Touch__c> listTouches = new List<AL_Field_Touch__c>();
        public List<AL_Object_Action__c> listActions = new List<AL_Object_Action__c>();
        private Set<String> setTouchKeys = new Set<String>();
        private Set<String> setActionKeys = new Set<String>();

        /**
         * @description Wraps an automation row.
         * @param automation the unsaved automation
         */
        public Entry(AL_Automation__c automation) {
            this.automation = automation;
        }

        /**
         * @description Adds a field write.
         * @param objectApiName the object of the field
         * @param field the field API name
         * @param confidence Certain or Likely
         * @param source the element that writes it
         * @param value the value expression, or null
         * @return this entry
         */
        public Entry write(String objectApiName, String field, String confidence, String source, String value) {
            return touch(objectApiName, field, 'Write', confidence, source, value, false);
        }

        /**
         * @description Adds a field read.
         * @param objectApiName the object of the field
         * @param field the field API name
         * @param confidence Certain or Likely
         * @param source the element that reads it
         * @return this entry
         */
        public Entry read(String objectApiName, String field, String confidence, String source) {
            return touch(objectApiName, field, 'Read', confidence, source, null, false);
        }

        /**
         * @description Adds a touch once per object, field, access and source element.
         * @param objectApiName the object of the field
         * @param field the field API name; blank is ignored
         * @param access Read or Write
         * @param confidence Certain or Likely
         * @param source the element that touches it
         * @param value the value expression, or null
         * @param isUnknown true when the field is not in the schema
         * @return this entry
         */
        public Entry touch(
            String objectApiName,
            String field,
            String access,
            String confidence,
            String source,
            String value,
            Boolean isUnknown
        ) {
            if (String.isBlank(field)) {
                return this;
            }
            String touchKey = (objectApiName + '|' + field + '|' + access + '|' + source).toLowerCase();
            if (!setTouchKeys.add(touchKey)) {
                return this;
            }
            listTouches.add(
                new AL_Field_Touch__c(
                    Object_API_Name__c = AL_Util.trunc(objectApiName, 255),
                    Field_API_Name__c = AL_Util.trunc(field, 255),
                    Access__c = access,
                    Confidence__c = confidence,
                    Source_Element__c = AL_Util.trunc(source, 255),
                    Value_Expression__c = AL_Util.trunc(value, 255),
                    Is_Unknown_Field__c = isUnknown == true
                )
            );
            return this;
        }

        /**
         * @description Adds a touch for a field path resolved against the schema; unknown names are kept and flagged.
         * @param baseObject the object the path starts from
         * @param path a field or relationship path such as Account.Rating
         * @param access Read or Write
         * @param confidence Certain or Likely
         * @param source the element that touches it
         * @param value the value expression, or null
         * @return this entry
         */
        public Entry touchPath(String baseObject, String path, String access, String confidence, String source, String value) {
            AL_Schema.Resolved resolved = AL_Schema.resolvePath(baseObject, path);
            if (resolved == null) {
                return this;
            }
            if (resolved.unknown) {
                note('Unknown field ' + path + ' (' + source + ')');
            }
            return touch(resolved.objectName, resolved.fieldName, access, confidence, source, value, resolved.unknown);
        }

        /**
         * @description Adds DML on another object, once per target, action and source element.
         * @param targetObject the object changed; blank is ignored
         * @param action Create, Update, Delete, Publish Event or Outbound Message
         * @param confidence Certain or Likely
         * @param source the element that does it
         * @return this entry
         */
        public Entry action(String targetObject, String action, String confidence, String source) {
            if (String.isBlank(targetObject)) {
                return this;
            }
            String actionKey = (targetObject + '|' + action + '|' + source).toLowerCase();
            if (!setActionKeys.add(actionKey)) {
                return this;
            }
            listActions.add(
                new AL_Object_Action__c(
                    Target_Object__c = AL_Util.trunc(targetObject, 255),
                    Action__c = action,
                    Confidence__c = confidence,
                    Source_Element__c = AL_Util.trunc(source, 255)
                )
            );
            return this;
        }

        /**
         * @description Appends a line to the automation's parse notes.
         * @param message the note
         * @return this entry
         */
        public Entry note(String message) {
            automation.Parse_Notes__c = AL_Util.appendLine(automation.Parse_Notes__c, message, 32000);
            return this;
        }
    }
}
