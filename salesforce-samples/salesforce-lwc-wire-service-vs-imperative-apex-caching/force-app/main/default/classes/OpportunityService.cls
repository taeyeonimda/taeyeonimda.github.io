public with sharing class OpportunityService {
    @AuraEnabled
    public static Opportunity updateStageStatus(Id opportunityId, String newStage) {
        if (opportunityId == null) {
            throw new AuraHandledException('Opportunity ID is required.');
        }
        Opportunity opp = [SELECT Id, Name, StageName FROM Opportunity WHERE Id = :opportunityId LIMIT 1];
        if (String.isNotBlank(newStage)) {
            opp.StageName = newStage;
            update opp;
        }
        return opp;
    }
}
