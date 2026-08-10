public with sharing class GetStepsByUserStoryAction {
    public class Input {
        @InvocableVariable(label='User Story Number' required=true)
        public String userStoryNumber;
        @InvocableVariable(label='Step Type Filter (pre, post, or leave blank for all)')
        public String stepType;
    }
    public class Output {
        @InvocableVariable(label='Steps for User Story')
        public String storySteps;
    }
    @InvocableMethod(label='Get Steps by User Story Number' description='Retrieve all deployment steps associated with a specific user story number across all releases.')
    public static List<Output> execute(List<Input> inputs) {
        List<Output> results = new List<Output>();
        for (Input input : inputs) {
            String term = '%' + input.userStoryNumber + '%';
            List<Deployment_Step__c> steps = [
                SELECT Name, User_Story_Number__c, Step_Order__c, Target_Environment__c,
                       DevOps_Release__r.Name,
                       Pre_Deployment_Step__c, Pre_Deployment_Status__c,
                       Post_Deployment_Step__c, Post_Deployment_Status__c
                FROM Deployment_Step__c
                WHERE User_Story_Number__c LIKE :term
                WITH SECURITY_ENFORCED
                ORDER BY DevOps_Release__r.Name, Step_Order__c ASC NULLS LAST
                LIMIT 50
            ];
            // Filter by step type if specified
            Boolean filterPre  = String.isNotBlank(input.stepType) && input.stepType.toLowerCase() == 'pre';
            Boolean filterPost = String.isNotBlank(input.stepType) && input.stepType.toLowerCase() == 'post';

            Output out = new Output();
            if (steps.isEmpty()) {
                out.storySteps = 'No steps found for user story "' + input.userStoryNumber + '".';
            } else {
                String typeLabel = filterPre ? 'pre-deployment' : filterPost ? 'post-deployment' : 'all';
                List<String> lines = new List<String>();
                for (Deployment_Step__c s : steps) {
                    Boolean hasPre  = String.isNotBlank(s.Pre_Deployment_Step__c);
                    Boolean hasPost = String.isNotBlank(s.Post_Deployment_Step__c);
                    // Skip if filtering and the relevant field is empty
                    if (filterPre  && !hasPre)  continue;
                    if (filterPost && !hasPost) continue;
                    String line = '\n• ' + s.Name +
                        ' | Release: ' + (s.DevOps_Release__r != null ? s.DevOps_Release__r.Name : 'N/A') +
                        ' | Env: ' + (s.Target_Environment__c != null ? s.Target_Environment__c : 'N/A');
                    if (!filterPost && hasPre) {
                        line += '\n  PRE: ' + s.Pre_Deployment_Step__c +
                                ' [' + (s.Pre_Deployment_Status__c != null ? s.Pre_Deployment_Status__c : 'Pending') + ']';
                    }
                    if (!filterPre && hasPost) {
                        line += '\n  POST: ' + s.Post_Deployment_Step__c +
                                ' [' + (s.Post_Deployment_Status__c != null ? s.Post_Deployment_Status__c : 'Pending') + ']';
                    }
                    lines.add(line);
                }
                if (lines.isEmpty()) {
                    out.storySteps = 'No ' + typeLabel + ' steps found for user story "' + input.userStoryNumber + '".';
                } else {
                    out.storySteps = 'Found ' + lines.size() + ' ' + typeLabel + ' step(s) for user story "' + input.userStoryNumber + '":\n' + String.join(lines, '');
                }
            }
            results.add(out);
        }
        return results;
    }
}
