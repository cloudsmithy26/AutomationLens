/** Null-safe navigation of JSON.deserializeUntyped results. */
public with sharing class AL_Json {
    public static Object get(Object root, String path) {
        Object current = root;
        for (String key : path.split('\\.')) {
            if (!(current instanceof Map<String, Object>)) {
                return null;
            }
            current = ((Map<String, Object>) current).get(key);
        }
        return current;
    }

    public static String str(Object root, String path) {
        Object o = get(root, path);
        return o == null ? null : String.valueOf(o);
    }

    public static Boolean bool(Object root, String path) {
        Object o = get(root, path);
        return o instanceof Boolean ? (Boolean) o : false;
    }

    public static Map<String, Object> obj(Object root, String path) {
        Object o = get(root, path);
        return o instanceof Map<String, Object> ? (Map<String, Object>) o : null;
    }

    /** A list of maps; a single map becomes a one-item list, null becomes empty. */
    public static List<Map<String, Object>> maps(Object root, String path) {
        Object o = path == null ? root : get(root, path);
        List<Map<String, Object>> result = new List<Map<String, Object>>();
        if (o instanceof List<Object>) {
            for (Object item : (List<Object>) o) {
                if (item instanceof Map<String, Object>) {
                    result.add((Map<String, Object>) item);
                }
            }
        } else if (o instanceof Map<String, Object>) {
            result.add((Map<String, Object>) o);
        }
        return result;
    }

    /** Collects every string value under a node, skipping the given keys. */
    public static void strings(Object node, Set<String> skipKeys, List<String> out) {
        if (node instanceof String) {
            out.add((String) node);
        } else if (node instanceof Map<String, Object>) {
            Map<String, Object> m = (Map<String, Object>) node;
            for (String key : m.keySet()) {
                if (!skipKeys.contains(key)) {
                    strings(m.get(key), skipKeys, out);
                }
            }
        } else if (node instanceof List<Object>) {
            for (Object item : (List<Object>) node) {
                strings(item, skipKeys, out);
            }
        }
    }

    /** Flow and Process Builder value: {stringValue | numberValue | booleanValue | elementReference | ...}. */
    public static String flowValue(Object value) {
        if (!(value instanceof Map<String, Object>)) {
            return null;
        }
        Map<String, Object> v = (Map<String, Object>) value;
        if (v.get('elementReference') != null) {
            return '{!' + v.get('elementReference') + '}';
        }
        if (v.get('stringValue') != null) {
            return '\'' + v.get('stringValue') + '\'';
        }
        for (String key : new List<String>{ 'numberValue', 'booleanValue', 'dateValue', 'dateTimeValue', 'formulaExpression' }) {
            if (v.get(key) != null) {
                return String.valueOf(v.get(key));
            }
        }
        return null;
    }
}
