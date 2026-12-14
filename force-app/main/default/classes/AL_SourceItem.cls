/**
 * @description A light reference to one automation source, found by a collector and parsed later.
 * Kept small because the list travels in the state of the chained Queueable jobs.
 */
public with sharing class AL_SourceItem {
    public String collectorClass;
    public String objectApiName;
    public String automationType;
    public String sourceId;
    public String developerName;
    public String label;
    public String namespace;
    public Boolean isManaged = false;
    public Boolean isActive = true;
    public Datetime lastModified;
    public String lastModifiedBy;
    public Map<String, String> mapAttributesByName = new Map<String, String>();

    /**
     * @description Empty item, filled in by the caller.
     */
    public AL_SourceItem() {
    }

    /**
     * @description Item with the fields every collector sets.
     * @param automationType the AL_Automation__c.Type__c value
     * @param sourceId the metadata Id
     * @param developerName the API name
     * @param label the display label; defaults to the API name
     */
    public AL_SourceItem(String automationType, String sourceId, String developerName, String label) {
        this.automationType = automationType;
        this.sourceId = sourceId;
        this.developerName = developerName;
        this.label = String.isBlank(label) ? developerName : label;
    }

    /**
     * @description Reads a collector-specific attribute.
     * @param attributeName the attribute name
     * @return the value, or null
     */
    public String attr(String attributeName) {
        return mapAttributesByName.get(attributeName);
    }

    /**
     * @description Stores a collector-specific attribute as text.
     * @param attributeName the attribute name
     * @param value the value; null clears it
     * @return this item, for chaining
     */
    public AL_SourceItem put(String attributeName, Object value) {
        mapAttributesByName.put(attributeName, value == null ? null : String.valueOf(value));
        return this;
    }

    /**
     * @description A fresh AL_Automation__c with the fields every type shares.
     * @return the unsaved automation row
     */
    public AL_Automation__c newAutomation() {
        return new AL_Automation__c(
            Name = AL_Util.trunc(label, 80),
            Type__c = automationType,
            Label__c = AL_Util.trunc(label, 255),
            Developer_Name__c = AL_Util.trunc(developerName, 255),
            Metadata_Id__c = sourceId != null && sourceId.length() <= 18 ? sourceId : null,
            Namespace__c = AL_Util.trunc(namespace, 15),
            Is_Managed__c = isManaged == true,
            Is_Active__c = isActive == true,
            Last_Modified__c = lastModified,
            Last_Modified_By__c = AL_Util.trunc(lastModifiedBy, 255),
            Parse_Confidence__c = 'Certain'
        );
    }
}
