/**
 * @description The sample Opportunity automations: trigger, flows and the recursion guard.
 */
@isTest
private class OppTriggerHandlerTest {
    private static final Integer BULK_SIZE = 200;

    @isTest
    static void sampleAutomationsRun() {
        Account accountRecord = new Account(Name = 'Sample');
        insert accountRecord;
        Opportunity opportunityRecord = new Opportunity(
            Name = 'Big deal',
            AccountId = accountRecord.Id,
            StageName = 'Prospecting',
            CloseDate = Date.today().addDays(30),
            Amount = 200000
        );
        insert opportunityRecord;
        Assert.areEqual(
            20,
            [SELECT Probability FROM Opportunity WHERE Id = :opportunityRecord.Id].Probability,
            'Trigger overwrites the flow default'
        );

        opportunityRecord.StageName = 'Closed Won';
        update opportunityRecord;
        Opportunity wonOpportunity = [SELECT NextStep, Description FROM Opportunity WHERE Id = :opportunityRecord.Id];
        Assert.areEqual('Won and synced', wonOpportunity.Description);
        Assert.areEqual('Hot', [SELECT Rating FROM Account WHERE Id = :accountRecord.Id].Rating);
    }

    @isTest
    static void bulkStageChangeUpdatesAccountsOnce() {
        List<Account> listAccounts = new List<Account>();
        for (Integer accountIndex = 0; accountIndex < BULK_SIZE; accountIndex++) {
            listAccounts.add(new Account(Name = 'Bulk ' + accountIndex));
        }
        insert listAccounts;
        List<Opportunity> listOpportunities = new List<Opportunity>();
        for (Account accountRecord : listAccounts) {
            listOpportunities.add(
                new Opportunity(
                    Name = 'Bulk deal',
                    AccountId = accountRecord.Id,
                    StageName = 'Prospecting',
                    CloseDate = Date.today().addDays(30),
                    Amount = 150000
                )
            );
        }
        insert listOpportunities;

        for (Opportunity opportunityRecord : listOpportunities) {
            opportunityRecord.StageName = 'Qualification';
        }
        Test.startTest();
        update listOpportunities;
        Test.stopTest();

        Assert.areEqual(
            BULK_SIZE,
            [SELECT COUNT() FROM Opportunity WHERE Id IN :listOpportunities AND Probability = 20],
            'Every large deal gets the trigger probability'
        );
        Integer updatedAccountCount = 0;
        for (Account accountRecord : [SELECT Description FROM Account WHERE Id IN :listAccounts]) {
            if (accountRecord.Description == 'Opportunity stage changed') {
                updatedAccountCount++;
            }
        }
        Assert.areEqual(BULK_SIZE, updatedAccountCount, 'Every parent account updated');
        Assert.areEqual(BULK_SIZE, OppTriggerHandler.setProcessedOpportunityIds.size(), 'Each opportunity processed once');
    }

    @isTest
    static void emptyInputIsIgnored() {
        OppTriggerHandler.handle(new List<Opportunity>(), null, false);
        Assert.isTrue(OppTriggerHandler.setProcessedOpportunityIds.isEmpty(), 'Nothing processed');
    }
}
