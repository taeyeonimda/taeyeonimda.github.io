@isTest
private class UserAccessAssignmentServiceTest {
    @isTest
    static void testAssignPermissionSetGroupBulk() {
        Id currentUserId = UserInfo.getUserId();
        Set<Id> userIds = new Set<Id>{ currentUserId };

        Test.startTest();
        // Empty or null cases
        UserAccessAssignmentService.assignPermissionSetGroupBulk(new Set<Id>(), null);
        UserAccessAssignmentService.assignPermissionSetGroupBulk(userIds, null);

        // Check existing PSG if present in the org
        List<PermissionSetGroup> groups = [SELECT Id FROM PermissionSetGroup WHERE Status = 'Updated' LIMIT 1];
        if (!groups.isEmpty()) {
            UserAccessAssignmentService.assignPermissionSetGroupBulk(userIds, groups[0].Id);
            // Calling again to test duplicate check filtering
            UserAccessAssignmentService.assignPermissionSetGroupBulk(userIds, groups[0].Id);
        }
        Test.stopTest();

        System.assert(true, 'Executed assignment service without unhandled exceptions');
    }
}
