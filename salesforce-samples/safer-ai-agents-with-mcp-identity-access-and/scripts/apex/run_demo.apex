List<Case> cases = [SELECT Id, Status, Priority FROM Case WHERE IsClosed = false LIMIT 1];
if (!cases.isEmpty()) {
    EscalateCaseAction.Request req = new EscalateCaseAction.Request();
    req.caseId = cases[0].Id;
    req.reason = 'Agentforce 에이전트 자동 감지: VIP 고객 요청 긴급 에스컬레이션';

    List<EscalateCaseAction.Result> results = EscalateCaseAction.execute(new List<EscalateCaseAction.Request>{req});
    System.debug('에스컬레이션 성공 여부: ' + results[0].isSuccess);
    System.debug('결과 메시지: ' + results[0].message);
} else {
    System.debug('테스트할 오픈 상태의 Case가 없습니다.');
}
