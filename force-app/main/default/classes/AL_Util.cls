/**
 * @description Small shared helpers.
 */
public with sharing class AL_Util {
    public static final List<String> ALL_EVENTS = new List<String>{ 'Insert', 'Update', 'Delete', 'Undelete' };

    /**
     * @description Shortens text to a field length, ending with "...".
     * @param text the text
     * @param maxLength the longest result
     * @return the text, shortened when needed
     */
    public static String trunc(String text, Integer maxLength) {
        if (text == null || text.length() <= maxLength) {
            return text;
        }
        return text.left(maxLength - 3) + '...';
    }

    /**
     * @description Appends a line to multi-line text, keeping it within a length.
     * @param existing the current text
     * @param line the line to add; blank lines are ignored
     * @param maxLength the longest result
     * @return the combined text
     */
    public static String appendLine(String existing, String line, Integer maxLength) {
        if (String.isBlank(line)) {
            return existing;
        }
        String combined = String.isBlank(existing) ? line : existing + '\n' + line;
        return trunc(combined, maxLength);
    }

    /**
     * @description SHA-256 hash as hex.
     * @param text the text to hash; null hashes as empty
     * @return the hex digest
     */
    public static String hash(String text) {
        return EncodingUtil.convertToHex(Crypto.generateDigest('SHA-256', Blob.valueOf(text == null ? '' : text)));
    }

    /**
     * @description This org's My Domain URL.
     * @return the URL without a trailing slash
     */
    public static String baseUrl() {
        return URL.getOrgDomainUrl().toExternalForm();
    }

    /**
     * @description Events in the canonical order, as a multi-select picklist value.
     * @param setEvents the events
     * @return a value such as Insert;Update, or null when empty
     */
    public static String eventsString(Set<String> setEvents) {
        List<String> listOrderedEvents = new List<String>();
        for (String event : ALL_EVENTS) {
            if (setEvents != null && setEvents.contains(event)) {
                listOrderedEvents.add(event);
            }
        }
        return listOrderedEvents.isEmpty() ? null : String.join(listOrderedEvents, ';');
    }

    /**
     * @description Splits a multi-select picklist value.
     * @param multiSelectValue a value such as Insert;Update
     * @return the events
     */
    public static Set<String> eventSet(String multiSelectValue) {
        Set<String> setEvents = new Set<String>();
        if (String.isNotBlank(multiSelectValue)) {
            for (String event : multiSelectValue.split(';')) {
                if (String.isNotBlank(event)) {
                    setEvents.add(event.trim());
                }
            }
        }
        return setEvents;
    }

    /**
     * @description Checks a multi-select picklist value for one event.
     * @param multiSelectValue a value such as Insert;Update
     * @param event the event to look for
     * @return true when present
     */
    public static Boolean hasEvent(String multiSelectValue, String event) {
        return eventSet(multiSelectValue).contains(event);
    }

    /**
     * @description Null-safe String.valueOf.
     * @param value any value
     * @return the text, or null
     */
    public static String str(Object value) {
        return value == null ? null : String.valueOf(value);
    }

    /**
     * @description Quotes and escapes a value for dynamic SOQL.
     * @param value the value
     * @return the quoted value
     */
    public static String quote(String value) {
        return '\'' + String.escapeSingleQuotes(value == null ? '' : value) + '\'';
    }

    /**
     * @description Builds a SOQL IN list of quoted, escaped values.
     * @param setValues the values; nulls are skipped
     * @return a list such as ('a','b')
     */
    public static String inList(Set<String> setValues) {
        List<String> listQuoted = new List<String>();
        for (String value : setValues) {
            if (value != null) {
                listQuoted.add(quote(value));
            }
        }
        return '(' + String.join(listQuoted, ',') + ')';
    }
}
