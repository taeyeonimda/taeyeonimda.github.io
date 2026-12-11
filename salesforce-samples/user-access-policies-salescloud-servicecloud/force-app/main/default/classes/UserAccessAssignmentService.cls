public without sharing class UserAccessAssignmentService {
    public static void assignPermissionSetGroupBulk(Set<Id> userIds, Id permSetGroupId) {
        if (userIds.isEmpty() || permSetGroupId == null) return;

        // 1. 이미 할당된 사용자를 한 번의 SOQL로 필터링하여 중복 DML 방지
        Set<Id> alreadyAssigned = new Set<Id>();
        for (PermissionSetAssignment psa : [
            SELECT AssigneeId 
            FROM PermissionSetAssignment 
            WHERE PermissionSetGroupId = :permSetGroupId 
              AND AssigneeId IN :userIds
        ]) {
            alreadyAssigned.add(psa.AssigneeId);
        }

        List<PermissionSetAssignment> newAssignments = new List<PermissionSetAssignment>();
        for (Id uId : userIds) {
            if (!alreadyAssigned.contains(uId)) {
                newAssignments.add(new PermissionSetAssignment(
                    AssigneeId = uId,
                    PermissionSetGroupId = permSetGroupId
                ));
            }
        }

        // 2. 부분 실패 허용 처리 및 Governor Limit 방어
        if (!newAssignments.isEmpty()) {
            Database.SaveResult[] results = Database.insert(newAssignments, false);
            // 에러 로깅 핸들링
            for (Database.SaveResult sr : results) {
                if (!sr.isSuccess()) {
                    for (Database.Error err : sr.getErrors()) {
                        System.debug(LoggingLevel.WARN, 'Assignment error: ' + err.getMessage());
                    }
                }
            }
        }
    }
}
