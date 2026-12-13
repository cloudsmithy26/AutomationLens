/** Cached describes and field-name resolution against the scanned object and its parents. */
public with sharing class AL_Schema {
    private static Map<String, Schema.DescribeSObjectResult> describes = new Map<String, Schema.DescribeSObjectResult>();
    private static Map<String, Map<String, Schema.SObjectField>> fieldMaps = new Map<String, Map<String, Schema.SObjectField>>();
    private static Map<String, Map<String, String>> relationshipMaps = new Map<String, Map<String, String>>();
    private static Set<String> globalNames;

    public class Resolved {
        public String objectName;
        public String fieldName;
        public Boolean unknown = false;
    }

    public static Boolean isSObjectType(String name) {
        if (String.isBlank(name)) {
            return false;
        }
        if (globalNames == null) {
            globalNames = Schema.getGlobalDescribe().keySet();
        }
        return globalNames.contains(name.toLowerCase());
    }

    public static Schema.DescribeSObjectResult describe(String objectName) {
        if (!isSObjectType(objectName)) {
            return null;
        }
        String key = objectName.toLowerCase();
        if (!describes.containsKey(key)) {
            List<Schema.DescribeSObjectResult> results = Schema.describeSObjects(
                new List<String>{ objectName },
                SObjectDescribeOptions.DEFERRED
            );
            describes.put(key, results.isEmpty() ? null : results[0]);
        }
        return describes.get(key);
    }

    /** Correctly cased API name, or null when the object does not exist. */
    public static String canonicalObject(String objectName) {
        Schema.DescribeSObjectResult d = describe(objectName);
        return d == null ? null : d.getName();
    }

    private static Map<String, Schema.SObjectField> fieldMap(String objectName) {
        String key = objectName.toLowerCase();
        if (!fieldMaps.containsKey(key)) {
            Schema.DescribeSObjectResult d = describe(objectName);
            fieldMaps.put(key, d == null ? new Map<String, Schema.SObjectField>() : d.fields.getMap());
        }
        return fieldMaps.get(key);
    }

    /** Correctly cased field API name, or null when unknown. */
    public static String canonicalField(String objectName, String fieldName) {
        if (String.isBlank(objectName) || String.isBlank(fieldName)) {
            return null;
        }
        Schema.SObjectField f = fieldMap(objectName).get(fieldName.toLowerCase());
        return f == null ? null : f.getDescribe().getName();
    }

    public static Schema.DisplayType fieldType(String objectName, String fieldName) {
        Schema.SObjectField f = fieldMap(objectName).get(fieldName == null ? '' : fieldName.toLowerCase());
        return f == null ? null : f.getDescribe().getType();
    }

    /** Relationship name (Account, Parent__r) to the first object it points to. */
    public static String relationshipTarget(String objectName, String relationshipName) {
        String key = objectName.toLowerCase();
        if (!relationshipMaps.containsKey(key)) {
            Map<String, String> rels = new Map<String, String>();
            for (Schema.SObjectField f : fieldMap(objectName).values()) {
                Schema.DescribeFieldResult dfr = f.getDescribe();
                if (dfr.getRelationshipName() != null && !dfr.getReferenceTo().isEmpty()) {
                    rels.put(dfr.getRelationshipName().toLowerCase(), dfr.getReferenceTo()[0].getDescribe().getName());
                }
            }
            relationshipMaps.put(key, rels);
        }
        return relationshipMaps.get(key).get(relationshipName.toLowerCase());
    }

    /** Parents through master-detail fields (where roll-up summaries can live). */
    public static Set<String> masterDetailParents(String objectName) {
        Set<String> parents = new Set<String>();
        for (Schema.SObjectField f : fieldMap(objectName).values()) {
            Schema.DescribeFieldResult dfr = f.getDescribe();
            if (dfr.getRelationshipOrder() != null && !dfr.getReferenceTo().isEmpty()) {
                parents.add(dfr.getReferenceTo()[0].getDescribe().getName());
            }
        }
        return parents;
    }

    /**
     * Resolves StageName, Account.Name or Owner.Profile.Name from a base object.
     * Unknown names are returned with unknown = true so they can be kept with a warning.
     */
    public static Resolved resolvePath(String baseObject, String path) {
        if (String.isBlank(path)) {
            return null;
        }
        List<String> parts = path.trim().split('\\.');
        String currentObject = canonicalObject(baseObject) == null ? baseObject : canonicalObject(baseObject);
        Resolved r = new Resolved();
        for (Integer i = 0; i < parts.size() - 1; i++) {
            String target = currentObject == null ? null : relationshipTarget(currentObject, parts[i]);
            if (target == null) {
                r.objectName = currentObject;
                r.fieldName = path;
                r.unknown = true;
                return r;
            }
            currentObject = target;
        }
        String field = parts[parts.size() - 1];
        String canonical = canonicalField(currentObject, field);
        r.objectName = currentObject;
        r.fieldName = canonical == null ? field : canonical;
        r.unknown = canonical == null;
        return r;
    }

    /** Values TableEnumOrId can hold for the object: its API name, and the 01I Id for custom objects. */
    public static Set<String> tableEnumOrIds(String objectName) {
        Set<String> ids = new Set<String>{ objectName };
        for (EntityDefinition ed : [
            SELECT DurableId
            FROM EntityDefinition
            WHERE QualifiedApiName = :objectName
            LIMIT 1
        ]) {
            ids.add(ed.DurableId);
        }
        return ids;
    }
}
