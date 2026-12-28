trigger TaskRequestTrigger on Task_Request__c (after update) {
    List<Request_Assigned__e> eventList = new List<Request_Assigned__e>();
    
    for (Task_Request__c req : Trigger.new) {
        Task_Request__c oldReq = Trigger.oldMap.get(req.Id);
        
        if (oldReq.Assignee__c == null && req.Assignee__c != null) {
            eventList.add(new Request_Assigned__e(
                Request_Id__c = req.Id,
                Assignee_Id__c = req.Assignee__c,
                Slack_Thread_Ts__c = req.Slack_Thread_Ts__c,
                Subject__c = req.Name
            ));
        }
    }
    
    if (!eventList.isEmpty()) {
        List<Database.SaveResult> results = EventBus.publish(eventList);
        for (Database.SaveResult sr : results) {
            if (!sr.isSuccess()) {
                for (Database.Error err : sr.getErrors()) {
                    System.debug(LoggingLevel.ERROR, 'Platform Event Publish Error: ' + err.getMessage());
                }
            }
        }
    }
}
