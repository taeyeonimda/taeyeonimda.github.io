Task_Request__c req = new Task_Request__c(Name = '테스트 요청 사항', Slack_Thread_Ts__c = '1710000000.000100');
insert req;

req.Assignee__c = UserInfo.getUserId();
update req;
System.debug('Task Request Assignee Updated: ' + req.Id);
