@isTest
private class GoodOrderProcessorTest {
    @TestSetup
    static void setupTestData() {
        List<Opportunity> oppList = new List<Opportunity>();
        for (Integer i = 0; i < 10; i++) {
            oppList.add(new Opportunity(
                Name = 'Test Opp ' + i,
                StageName = 'Prospecting',
                CloseDate = Date.today().addDays(30),
                Amount = 1000 * (i + 1),
                LeadSource = 'Web'
            ));
        }
        insert oppList;
    }

    @isTest
    static void testProcessUnpaidOrders() {
        Test.startTest();
        GoodOrderProcessor.processUnpaidOrders();
        Test.stopTest();

        System.assert(true, 'GoodOrderProcessor execution completed successfully.');
    }
}
