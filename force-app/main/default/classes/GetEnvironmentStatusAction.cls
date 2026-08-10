public with sharing class GetEnvironmentStatusAction {
    public class Input {
        @InvocableVariable(label='Environment (Dev, QA, CI, SIT, UAT, PROD, Hotfix)' required=true)
        public String environment;
    }
    public class Output {
        @InvocableVariable(label='Environment Status Summary')
        public String envStatus;
    }
    @InvocableMethod(label='Get Environment Deployment Status' description='Summarise all pending, completed, and failed deployment steps for a specific environment such as Dev, QA, SIT, UAT, PROD, or Hotfix.')
    public static List<Output> execute(List<Input> inputs) {
        List<Output> results = new List<Output>();
        for (Input input : inputs) {
            String env = input.environment;
            List<Deployment_Step__c> steps = [
                SELECT Name, DevOps_Release__r.Name,
                       Pre_Deployment_Status__c, Post_Deployment_Status__c,
                       User_Story_Number__c
                FROM Deployment_Step__c
                WHERE Target_Environment__c = :env
                WITH SECURITY_ENFORCED
                ORDER BY DevOps_Release__r.Name, Name ASC
                LIMIT 100
            ];
            Output out = new Output();
            if (steps.isEmpty()) {
                out.envStatus = 'No deployment steps found for environment "' + env + '".';
            } else {
                Integer prePending = 0, preCompleted = 0, preFailed = 0;
                Integer postPending = 0, postCompleted = 0, postFailed = 0;
                for (Deployment_Step__c s : steps) {
                    String pre  = s.Pre_Deployment_Status__c  != null ? s.Pre_Deployment_Status__c  : 'Pending';
                    String post = s.Post_Deployment_Status__c != null ? s.Post_Deployment_Status__c : 'Pending';
                    if (pre  == 'Completed') preCompleted++;  else if (pre  == 'Failed') preFailed++;  else prePending++;
                    if (post == 'Completed') postCompleted++; else if (post == 'Failed') postFailed++; else postPending++;
                }
                out.envStatus = 'Environment: ' + env + ' — ' + steps.size() + ' total step(s)\n' +
                    'Pre-Deployment  → Completed: ' + preCompleted  + ' | Pending: ' + prePending  + ' | Failed: ' + preFailed  + '\n' +
                    'Post-Deployment → Completed: ' + postCompleted + ' | Pending: ' + postPending + ' | Failed: ' + postFailed;
            }
            results.add(out);
        }
        return results;
    }
}
