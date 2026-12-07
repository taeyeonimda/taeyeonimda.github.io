public with sharing class GoodOrderProcessor {
    public static void processUnpaidOrders() {
        // 개선 1: 긍정 조건(IN) 리스트로 변경하여 인덱스 탐색 활성화 (표준 Opportunity 객체 호환)
        Set<String> targetStatuses = new Set<String>{'Prospecting', 'Qualification', 'Needs Analysis'};
        
        // 개선 2: Deterministic한 표준 Datetime 필드(CreatedDate) 범위 조건으로 변경
        Datetime startOfDay = Datetime.newInstance(Date.today(), Time.newInstance(0, 0, 0, 0));
        Datetime endOfDay = Datetime.newInstance(Date.today(), Time.newInstance(23, 59, 59, 999));

        Map<String, Decimal> totalByLeadSource = new Map<String, Decimal>();

        // 개선 3: SOQL For Loop (200건 청크 단위 이터레이션)
        // 힙 메모리에 대량 레코드를 한 번에 올리지 않고 가비지 컬렉터가 즉각 회수 가능
        for (List<Opportunity> orderChunk : [
            SELECT Id, Amount, LeadSource 
            FROM Opportunity 
            WHERE StageName IN :targetStatuses 
              AND CreatedDate >= :startOfDay 
              AND CreatedDate <= :endOfDay
        ]) {
            for (Opportunity ord : orderChunk) {
                if (String.isBlank(ord.LeadSource)) {
                    continue;
                }
                Decimal current = totalByLeadSource.containsKey(ord.LeadSource) 
                                  ? totalByLeadSource.get(ord.LeadSource) : 0;
                totalByLeadSource.put(ord.LeadSource, current + (ord.Amount != null ? ord.Amount : 0));
            }
        }
    }
}
