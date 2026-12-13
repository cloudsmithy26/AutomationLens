/** Small shared helpers. */
public with sharing class AL_Util {
    public static final List<String> ALL_EVENTS = new List<String>{ 'Insert', 'Update', 'Delete', 'Undelete' };

    public static String trunc(String s, Integer max) {
        if (s == null || s.length() <= max) {
            return s;
        }
        return s.left(max - 3) + '...';
    }

    public static String appendLine(String existing, String line, Integer max) {
        if (String.isBlank(line)) {
            return existing;
        }
        String result = String.isBlank(existing) ? line : existing + '\n' + line;
        return trunc(result, max);
    }

    public static String hash(String s) {
        return EncodingUtil.convertToHex(Crypto.generateDigest('SHA-256', Blob.valueOf(s == null ? '' : s)));
    }

    public static String baseUrl() {
        return URL.getOrgDomainUrl().toExternalForm();
    }

    /** Events in the canonical order, as a multi-select picklist value. */
    public static String eventsString(Set<String> events) {
        List<String> ordered = new List<String>();
        for (String e : ALL_EVENTS) {
            if (events != null && events.contains(e)) {
                ordered.add(e);
            }
        }
        return ordered.isEmpty() ? null : String.join(ordered, ';');
    }

    public static Set<String> eventSet(String multi) {
        Set<String> result = new Set<String>();
        if (String.isNotBlank(multi)) {
            for (String e : multi.split(';')) {
                if (String.isNotBlank(e)) {
                    result.add(e.trim());
                }
            }
        }
        return result;
    }

    public static Boolean hasEvent(String multi, String event) {
        return eventSet(multi).contains(event);
    }

    public static String str(Object o) {
        return o == null ? null : String.valueOf(o);
    }

    public static String quote(String s) {
        return '\'' + String.escapeSingleQuotes(s == null ? '' : s) + '\'';
    }

    /** Builds a SOQL IN list of quoted values. */
    public static String inList(Set<String> values) {
        List<String> quoted = new List<String>();
        for (String v : values) {
            if (v != null) {
                quoted.add(quote(v));
            }
        }
        return '(' + String.join(quoted, ',') + ')';
    }
}
