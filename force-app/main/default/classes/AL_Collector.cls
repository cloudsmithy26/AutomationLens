/**
 * @description One collector per automation type. collect() finds the sources with a light query;
 * parse() turns one source into AL_Automation__c, AL_Field_Touch__c and AL_Object_Action__c rows.
 * Collectors are registered in AL_Setting__mdt.Collectors, so adding a type is one class plus one setting change.
 */
public interface AL_Collector {
    /**
     * @description Finds the automations of this type on one object.
     * @param objectApiName API name of the scanned object, such as Opportunity
     * @return one light source item per automation
     */
    List<AL_SourceItem> collect(String objectApiName);

    /**
     * @description Reads one source in full and turns it into automation rows and field touches.
     * @param sourceItem the item returned by collect()
     * @return the parsed rows
     */
    AL_ParseResult parse(AL_SourceItem sourceItem);
}
