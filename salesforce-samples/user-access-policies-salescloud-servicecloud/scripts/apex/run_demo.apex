List<PermissionSetGroup> psgList = [SELECT Id, DeveloperName FROM PermissionSetGroup WHERE Status = 'Updated' LIMIT 1];
if (!psgList.isEmpty()) {
    Set<Id> targetUserIds = new Set<Id>{ UserInfo.getUserId() };
    UserAccessAssignmentService.assignPermissionSetGroupBulk(targetUserIds, psgList[0].Id);
    System.debug('UserAccessAssignmentService execution completed for PSG: ' + psgList[0].DeveloperName);
} else {
    System.debug('No active PermissionSetGroup found in Org. Create one in Setup to test execution.');
}
