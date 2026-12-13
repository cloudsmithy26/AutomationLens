@isTest
private class OppTriggerHandlerTest {
    @isTest
    static void sampleAutomationsRun() {
        Account acc = new Account(Name = 'Sample');
        insert acc;
        Opportunity opp = new Opportunity(Name = 'Big deal', AccountId = acc.Id, StageName = 'Prospecting', CloseDate = Date.today().addDays(30), Amount = 200000);
        insert opp;
        Assert.areEqual(20, [SELECT Probability FROM Opportunity WHERE Id = :opp.Id].Probability, 'Trigger overwrites the flow default');

        opp.StageName = 'Closed Won';
        update opp;
        Opportunity won = [SELECT NextStep, Description FROM Opportunity WHERE Id = :opp.Id];
        Assert.areEqual('Won and synced', won.Description);
        Assert.areEqual('Hot', [SELECT Rating FROM Account WHERE Id = :acc.Id].Rating);
    }
}
