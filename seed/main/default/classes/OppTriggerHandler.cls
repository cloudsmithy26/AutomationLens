/**
 * SAMPLE automation for AutomationLens demos. Overwrites Probability that the Opp_Set_Defaults
 * before-save flow also sets, and updates Accounts when the stage changes.
 */
public with sharing class OppTriggerHandler {
    public static void handle(List<Opportunity> newList, Map<Id, Opportunity> oldMap, Boolean isBefore) {
        if (isBefore) {
            setProbability(newList);
        } else {
            touchAccounts(newList, oldMap);
        }
    }

    private static void setProbability(List<Opportunity> opps) {
        for (Opportunity opp : opps) {
            if (opp.Amount != null && opp.Amount > 100000) {
                opp.Probability = 20;
            }
        }
    }

    private static void touchAccounts(List<Opportunity> opps, Map<Id, Opportunity> oldMap) {
        Set<Id> accountIds = new Set<Id>();
        for (Opportunity opp : opps) {
            Opportunity old = oldMap == null ? null : oldMap.get(opp.Id);
            if (opp.AccountId != null && old != null && opp.StageName != old.StageName) {
                accountIds.add(opp.AccountId);
            }
        }
        List<Account> accs = new List<Account>();
        for (Id accountId : accountIds) {
            accs.add(new Account(Id = accountId, Description = 'Opportunity stage changed'));
        }
        if (!accs.isEmpty()) {
            update accs;
        }
    }
}
