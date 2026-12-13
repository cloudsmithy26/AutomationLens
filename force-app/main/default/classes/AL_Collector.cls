/**
 * One collector per automation type. collect() finds the sources with a light query;
 * parse() turns one source into AL_Automation__c, AL_Field_Touch__c and AL_Object_Action__c rows.
 * Collectors are registered in AL_Setting__mdt.Collectors, so adding a type is one class plus one setting change.
 */
public interface AL_Collector {
    List<AL_SourceItem> collect(String objectApiName);
    AL_ParseResult parse(AL_SourceItem item);
}
