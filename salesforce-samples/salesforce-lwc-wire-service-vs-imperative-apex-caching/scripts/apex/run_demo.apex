// Developer Console에서 OpportunityController 및 OpportunityService 검증
List<Opportunity> oppList = OpportunityController.getOppList(null);
System.debug('Wired Opp List Count: ' + oppList.size());

if (!oppList.isEmpty()) {
    Opportunity updatedOpp = OpportunityService.updateStageStatus(oppList[0].Id, 'Prospecting');
    System.debug('Updated Opp Stage: ' + updatedOpp.StageName);
}
