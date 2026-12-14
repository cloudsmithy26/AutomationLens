/**
 * @description Cached describes and field-name resolution against the scanned object and its parents.
 */
public with sharing class AL_Schema {
    private static Map<String, Schema.DescribeSObjectResult> mapDescribesByObject = new Map<String, Schema.DescribeSObjectResult>();
    private static Map<String, Map<String, Schema.SObjectField>> mapFieldMapsByObject = new Map<String, Map<String, Schema.SObjectField>>();
    private static Map<String, Map<String, String>> mapRelationshipsByObject = new Map<String, Map<String, String>>();
    private static Set<String> setGlobalNames;

    /**
     * @description A field path resolved to its object and field.
     */
    public class Resolved {
        public String objectName;
        public String fieldName;
        public Boolean unknown = false;
    }

    /**
     * @description Checks that an object exists in this org.
     * @param objectName the API name, any case
     * @return true when it exists
     */
    public static Boolean isSObjectType(String objectName) {
        if (String.isBlank(objectName)) {
            return false;
        }
        if (setGlobalNames == null) {
            setGlobalNames = Schema.getGlobalDescribe().keySet();
        }
        return setGlobalNames.contains(objectName.toLowerCase());
    }

    /**
     * @description Cached object describe.
     * @param objectName the API name, any case
     * @return the describe, or null when the object does not exist
     */
    public static Schema.DescribeSObjectResult describe(String objectName) {
        if (!isSObjectType(objectName)) {
            return null;
        }
        String objectKey = objectName.toLowerCase();
        if (!mapDescribesByObject.containsKey(objectKey)) {
            List<Schema.DescribeSObjectResult> listResults = Schema.describeSObjects(
                new List<String>{ objectName },
                SObjectDescribeOptions.DEFERRED
            );
            mapDescribesByObject.put(objectKey, listResults.isEmpty() ? null : listResults[0]);
        }
        return mapDescribesByObject.get(objectKey);
    }

    /**
     * @description Correctly cased API name.
     * @param objectName the API name, any case
     * @return the API name, or null when the object does not exist
     */
    public static String canonicalObject(String objectName) {
        Schema.DescribeSObjectResult objectDescribe = describe(objectName);
        return objectDescribe == null ? null : objectDescribe.getName();
    }

    private static Map<String, Schema.SObjectField> fieldMap(String objectName) {
        String objectKey = objectName.toLowerCase();
        if (!mapFieldMapsByObject.containsKey(objectKey)) {
            Schema.DescribeSObjectResult objectDescribe = describe(objectName);
            mapFieldMapsByObject.put(
                objectKey,
                objectDescribe == null ? new Map<String, Schema.SObjectField>() : objectDescribe.fields.getMap()
            );
        }
        return mapFieldMapsByObject.get(objectKey);
    }

    /**
     * @description Correctly cased field API name.
     * @param objectName the object
     * @param fieldName the field, any case
     * @return the field API name, or null when unknown
     */
    public static String canonicalField(String objectName, String fieldName) {
        if (String.isBlank(objectName) || String.isBlank(fieldName)) {
            return null;
        }
        Schema.SObjectField sobjectField = fieldMap(objectName).get(fieldName.toLowerCase());
        return sobjectField == null ? null : sobjectField.getDescribe().getName();
    }

    /**
     * @description Data type of a field.
     * @param objectName the object
     * @param fieldName the field, any case
     * @return the type, or null when unknown
     */
    public static Schema.DisplayType fieldType(String objectName, String fieldName) {
        Schema.SObjectField sobjectField = fieldMap(objectName).get(fieldName == null ? '' : fieldName.toLowerCase());
        return sobjectField == null ? null : sobjectField.getDescribe().getType();
    }

    /**
     * @description Object a relationship name (Account, Parent__r) points to.
     * @param objectName the object holding the relationship
     * @param relationshipName the relationship name, any case
     * @return the first referenced object, or null
     */
    public static String relationshipTarget(String objectName, String relationshipName) {
        String objectKey = objectName.toLowerCase();
        if (!mapRelationshipsByObject.containsKey(objectKey)) {
            Map<String, String> mapTargetsByRelationship = new Map<String, String>();
            for (Schema.SObjectField sobjectField : fieldMap(objectName).values()) {
                Schema.DescribeFieldResult fieldDescribe = sobjectField.getDescribe();
                if (fieldDescribe.getRelationshipName() != null && !fieldDescribe.getReferenceTo().isEmpty()) {
                    mapTargetsByRelationship.put(
                        fieldDescribe.getRelationshipName().toLowerCase(),
                        fieldDescribe.getReferenceTo()[0].getDescribe().getName()
                    );
                }
            }
            mapRelationshipsByObject.put(objectKey, mapTargetsByRelationship);
        }
        return mapRelationshipsByObject.get(objectKey).get(relationshipName.toLowerCase());
    }

    /**
     * @description Parents through master-detail fields (where roll-up summaries can live).
     * @param objectName the child object
     * @return the parent object names
     */
    public static Set<String> masterDetailParents(String objectName) {
        Set<String> setParents = new Set<String>();
        for (Schema.SObjectField sobjectField : fieldMap(objectName).values()) {
            Schema.DescribeFieldResult fieldDescribe = sobjectField.getDescribe();
            if (fieldDescribe.getRelationshipOrder() != null && !fieldDescribe.getReferenceTo().isEmpty()) {
                setParents.add(fieldDescribe.getReferenceTo()[0].getDescribe().getName());
            }
        }
        return setParents;
    }

    /**
     * @description Resolves StageName, Account.Name or Owner.Profile.Name from a base object.
     * Unknown names are returned with unknown = true so they can be kept with a warning.
     * @param baseObject the object the path starts from
     * @param path the field path
     * @return the resolved object and field, or null for a blank path
     */
    public static Resolved resolvePath(String baseObject, String path) {
        if (String.isBlank(path)) {
            return null;
        }
        List<String> listParts = path.trim().split('\\.');
        String currentObject = canonicalObject(baseObject) == null ? baseObject : canonicalObject(baseObject);
        Resolved resolved = new Resolved();
        for (Integer partIndex = 0; partIndex < listParts.size() - 1; partIndex++) {
            String target = currentObject == null ? null : relationshipTarget(currentObject, listParts[partIndex]);
            if (target == null) {
                resolved.objectName = currentObject;
                resolved.fieldName = path;
                resolved.unknown = true;
                return resolved;
            }
            currentObject = target;
        }
        String field = listParts[listParts.size() - 1];
        String canonical = canonicalField(currentObject, field);
        resolved.objectName = currentObject;
        resolved.fieldName = canonical == null ? field : canonical;
        resolved.unknown = canonical == null;
        return resolved;
    }

    /**
     * @description Values TableEnumOrId can hold for the object: its API name, and the 01I Id for custom objects.
     * @param objectName the object
     * @return the possible values
     */
    public static Set<String> tableEnumOrIds(String objectName) {
        Set<String> setTableIds = new Set<String>{ objectName };
        for (EntityDefinition entityDefinition : [
            SELECT DurableId
            FROM EntityDefinition
            WHERE QualifiedApiName = :objectName
            LIMIT 1
        ]) {
            setTableIds.add(entityDefinition.DurableId);
        }
        return setTableIds;
    }
}
