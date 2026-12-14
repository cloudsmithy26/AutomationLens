/**
 * @description SAMPLE automation for AutomationLens demos. Overwrites Probability that the Opp_Set_Defaults
 * before-save flow also sets, and updates Accounts when the stage changes.
 */
public with sharing class OppTriggerHandler {
    private static final Decimal LARGE_DEAL_AMOUNT = 100000;
    private static final Decimal LARGE_DEAL_PROBABILITY = 20;

    /** Opportunities whose account update already ran in this transaction (recursion guard). */
    @TestVisible
    private static Set<Id> setProcessedOpportunityIds = new Set<Id>();

    /**
     * @description Entry point for OppTrigger.
     * @param listNewOpportunities Trigger.new
     * @param mapOldOpportunitiesById Trigger.oldMap (null on insert)
     * @param isBefore Trigger.isBefore
     */
    public static void handle(List<Opportunity> listNewOpportunities, Map<Id, Opportunity> mapOldOpportunitiesById, Boolean isBefore) {
        if (listNewOpportunities == null || listNewOpportunities.isEmpty()) {
            return;
        }
        if (isBefore) {
            setProbability(listNewOpportunities);
        } else {
            touchAccounts(listNewOpportunities, mapOldOpportunitiesById);
        }
    }

    private static void setProbability(List<Opportunity> listOpportunities) {
        for (Opportunity opportunityRecord : listOpportunities) {
            if (opportunityRecord.Amount != null && opportunityRecord.Amount > LARGE_DEAL_AMOUNT) {
                opportunityRecord.Probability = LARGE_DEAL_PROBABILITY;
            }
        }
    }

    private static void touchAccounts(List<Opportunity> listOpportunities, Map<Id, Opportunity> mapOldOpportunitiesById) {
        if (mapOldOpportunitiesById == null) {
            return;
        }
        Set<Id> setAccountIds = new Set<Id>();
        for (Opportunity opportunityRecord : listOpportunities) {
            if (setProcessedOpportunityIds.contains(opportunityRecord.Id)) {
                continue;
            }
            Opportunity oldOpportunity = mapOldOpportunitiesById.get(opportunityRecord.Id);
            if (opportunityRecord.AccountId != null && oldOpportunity != null && opportunityRecord.StageName != oldOpportunity.StageName) {
                setAccountIds.add(opportunityRecord.AccountId);
                setProcessedOpportunityIds.add(opportunityRecord.Id);
            }
        }
        if (setAccountIds.isEmpty()) {
            return;
        }
        List<Account> listAccounts = new List<Account>();
        for (Id accountId : setAccountIds) {
            listAccounts.add(new Account(Id = accountId, Description = 'Opportunity stage changed'));
        }
        update as user listAccounts;
    }
}
