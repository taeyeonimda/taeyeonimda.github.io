public with sharing class OpportunityController {
    @AuraEnabled(cacheable=true)
    public static List<Opportunity> getOppList(Id accountId) {
        if (accountId != null) {
            return [SELECT Id, Name, StageName, Amount FROM Opportunity WHERE AccountId = :accountId LIMIT 50];
        }
        return [SELECT Id, Name, StageName, Amount FROM Opportunity LIMIT 20];
    }
}
