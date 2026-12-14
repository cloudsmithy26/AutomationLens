/**
 * @description Null-safe navigation of JSON.deserializeUntyped results.
 */
public with sharing class AL_Json {
    /**
     * @description Reads a dotted path such as LastModifiedBy.Name.
     * @param root the parsed JSON
     * @param path keys separated by dots
     * @return the value, or null when any step is missing
     */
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

    /**
     * @description Reads a path as text.
     * @param root the parsed JSON
     * @param path keys separated by dots
     * @return the text, or null
     */
    public static String str(Object root, String path) {
        Object value = get(root, path);
        return value == null ? null : String.valueOf(value);
    }

    /**
     * @description Reads a path as a Boolean.
     * @param root the parsed JSON
     * @param path keys separated by dots
     * @return the value; false when missing or not a Boolean
     */
    public static Boolean bool(Object root, String path) {
        Object value = get(root, path);
        return value instanceof Boolean ? (Boolean) value : false;
    }

    /**
     * @description Reads a path as an object.
     * @param root the parsed JSON
     * @param path keys separated by dots
     * @return the map, or null
     */
    public static Map<String, Object> obj(Object root, String path) {
        Object value = get(root, path);
        return value instanceof Map<String, Object> ? (Map<String, Object>) value : null;
    }

    /**
     * @description A list of maps; a single map becomes a one-item list, null becomes empty.
     * @param root the parsed JSON
     * @param path keys separated by dots; null reads root itself
     * @return the maps
     */
    public static List<Map<String, Object>> maps(Object root, String path) {
        Object value = path == null ? root : get(root, path);
        List<Map<String, Object>> listMaps = new List<Map<String, Object>>();
        if (value instanceof List<Object>) {
            for (Object item : (List<Object>) value) {
                if (item instanceof Map<String, Object>) {
                    listMaps.add((Map<String, Object>) item);
                }
            }
        } else if (value instanceof Map<String, Object>) {
            listMaps.add((Map<String, Object>) value);
        }
        return listMaps;
    }

    /**
     * @description Collects every string value under a node, skipping the given keys.
     * @param node the node to walk
     * @param setSkipKeys keys whose values are not collected
     * @param listOutput receives the strings
     */
    public static void strings(Object node, Set<String> setSkipKeys, List<String> listOutput) {
        if (node instanceof String) {
            listOutput.add((String) node);
        } else if (node instanceof Map<String, Object>) {
            Map<String, Object> mapValuesByKey = (Map<String, Object>) node;
            for (String key : mapValuesByKey.keySet()) {
                if (!setSkipKeys.contains(key)) {
                    strings(mapValuesByKey.get(key), setSkipKeys, listOutput);
                }
            }
        } else if (node instanceof List<Object>) {
            for (Object item : (List<Object>) node) {
                strings(item, setSkipKeys, listOutput);
            }
        }
    }

    /**
     * @description Flow and Process Builder value: {stringValue | numberValue | booleanValue | elementReference | ...}.
     * @param value the value node
     * @return a readable value such as 'Hot' or {!var}, or null
     */
    public static String flowValue(Object value) {
        if (!(value instanceof Map<String, Object>)) {
            return null;
        }
        Map<String, Object> mapValuesByType = (Map<String, Object>) value;
        if (mapValuesByType.get('elementReference') != null) {
            return '{!' + mapValuesByType.get('elementReference') + '}';
        }
        if (mapValuesByType.get('stringValue') != null) {
            return '\'' + mapValuesByType.get('stringValue') + '\'';
        }
        for (String valueType : new List<String>{ 'numberValue', 'booleanValue', 'dateValue', 'dateTimeValue', 'formulaExpression' }) {
            if (mapValuesByType.get(valueType) != null) {
                return String.valueOf(mapValuesByType.get(valueType));
            }
        }
        return null;
    }
}
