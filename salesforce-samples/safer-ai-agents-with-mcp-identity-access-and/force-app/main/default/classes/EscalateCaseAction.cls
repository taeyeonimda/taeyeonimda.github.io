global with sharing class EscalateCaseAction {

    global class Request {
        @InvocableVariable(label='Case ID' required=true)
        global Id caseId;

        @InvocableVariable(label='Escalation Reason' required=true)
        global String reason;
    }

    global class Result {
        @InvocableVariable(label='Case ID')
        global Id caseId;

        @InvocableVariable(label='Success')
        global Boolean isSuccess;

        @InvocableVariable(label='Message')
        global String message;
    }

    @InvocableMethod(
        label='Escalate Case'
        description='오픈 상태인 Case의 우선순위를 High로 변경하고 사유를 기록합니다. (종료된 건 불가)'
    )
    global static List<Result> execute(List<Request> requests) {
        List<Result> results = new List<Result>();
        Set<Id> caseIds = new Set<Id>();

        for (Request req : requests) {
            if (req.caseId != null) {
                caseIds.add(req.caseId);
            }
        }

        Map<Id, Case> caseMap = new Map<Id, Case>([
            SELECT Id, Status, Priority, IsClosed, Description 
            FROM Case 
            WHERE Id IN :caseIds 
            WITH USER_MODE
        ]);

        List<Case> casesToUpdate = new List<Case>();
        Map<Id, Request> reqByCaseId = new Map<Id, Request>();
        for (Request req : requests) {
            if (req.caseId != null) {
                reqByCaseId.put(req.caseId, req);
            }
        }

        for (Id cId : caseMap.keySet()) {
            Case targetCase = caseMap.get(cId);
            Request req = reqByCaseId.get(cId);

            if (targetCase.IsClosed) {
                Result r = new Result();
                r.caseId = cId;
                r.isSuccess = false;
                r.message = '이미 종료된 Case는 에스컬레이션할 수 없습니다.';
                results.add(r);
            } else {
                targetCase.Priority = 'High';
                targetCase.Description = req != null ? req.reason : 'Escalated by AI Agent';
                casesToUpdate.add(targetCase);
            }
        }

        if (!casesToUpdate.isEmpty()) {
            Database.SaveResult[] srList = Database.update(casesToUpdate, false, AccessLevel.USER_MODE);
            for (Integer i = 0; i < srList.size(); i++) {
                Result r = new Result();
                r.caseId = casesToUpdate[i].Id;
                if (srList[i].isSuccess()) {
                    r.isSuccess = true;
                    r.message = '정상적으로 에스컬레이션되었습니다.';
                } else {
                    r.isSuccess = false;
                    r.message = srList[i].getErrors()[0].getMessage();
                }
                results.add(r);
            }
        }

        return results;
    }
}
