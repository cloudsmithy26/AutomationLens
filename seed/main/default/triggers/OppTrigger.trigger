trigger OppTrigger on Opportunity(before insert, before update, after update) {
    OppTriggerHandler.handle(Trigger.new, Trigger.oldMap, Trigger.isBefore);
}
