public with sharing class GetDeploymentStepsAction {
    public class Input {
        @InvocableVariable(label='Release Name or Version' required=true)
        public String releaseName;
        @InvocableVariable(label='Environment Filter (optional, e.g. QA, UAT, PROD)')
        public String environment;
        @InvocableVariable(label='Step Type Filter (pre, post, or leave blank for all)')
        public String stepType;
    }
    public class Output {
        @InvocableVariable(label='Deployment Steps Summary')
        public String stepsSummary;
    }
    @InvocableMethod(label='Get Deployment Steps for Release' description='Retrieve all pre and post deployment steps for a given release name or version, optionally filtered by environment.')
    public static List<Output> execute(List<Input> inputs) {
        List<Output> results = new List<Output>();
        for (Input input : inputs) {
            String term = '%' + input.releaseName + '%';
            List<DevOps_Release__c> releases = [
                SELECT Id, Name FROM DevOps_Release__c
                WHERE Name LIKE :term OR Release_Version__c LIKE :term
                WITH SECURITY_ENFORCED LIMIT 1
            ];
            Output out = new Output();
            if (releases.isEmpty()) {
                out.stepsSummary = 'No release found matching "' + input.releaseName + '".';
                results.add(out);
                continue;
            }
            Id releaseId = releases[0].Id;
            String q = 'SELECT Name, User_Story_Number__c, Step_Order__c, Target_Environment__c, ' +
                       'Pre_Deployment_Step__c, Pre_Deployment_Status__c, ' +
                       'Post_Deployment_Step__c, Post_Deployment_Status__c ' +
                       'FROM Deployment_Step__c WHERE DevOps_Release__c = :releaseId ';
            if (String.isNotBlank(input.environment)) {
                String env = input.environment;
                q += 'AND Target_Environment__c = :env ';
            }
            q += 'WITH SECURITY_ENFORCED ORDER BY Step_Order__c ASC NULLS LAST LIMIT 50';
            List<Deployment_Step__c> steps = Database.query(q);
            Boolean filterPre  = String.isNotBlank(input.stepType) && input.stepType.toLowerCase() == 'pre';
            Boolean filterPost = String.isNotBlank(input.stepType) && input.stepType.toLowerCase() == 'post';
            if (steps.isEmpty()) {
                out.stepsSummary = 'No steps found for release "' + releases[0].Name + '"' +
                    (String.isNotBlank(input.environment) ? ' in ' + input.environment : '') + '.';
            } else {
                List<String> lines = new List<String>();
                for (Deployment_Step__c s : steps) {
                    Boolean hasPre  = String.isNotBlank(s.Pre_Deployment_Step__c);
                    Boolean hasPost = String.isNotBlank(s.Post_Deployment_Step__c);
                    if (filterPre  && !hasPre)  continue;
                    if (filterPost && !hasPost) continue;
                    String line = '\n• Step ' + (s.Step_Order__c != null ? String.valueOf(Integer.valueOf(s.Step_Order__c)) : '?') +
                        ': ' + s.Name + ' | Env: ' + (s.Target_Environment__c != null ? s.Target_Environment__c : 'N/A') +
                        ' | Story: ' + (s.User_Story_Number__c != null ? s.User_Story_Number__c : 'N/A');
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
                String typeLabel = filterPre ? 'pre-deployment' : filterPost ? 'post-deployment' : 'all';
                if (lines.isEmpty()) {
                    out.stepsSummary = 'No ' + typeLabel + ' steps found for release "' + releases[0].Name + '"' +
                        (String.isNotBlank(input.environment) ? ' in ' + input.environment : '') + '.';
                } else {
                    out.stepsSummary = typeLabel.capitalize() + ' steps for "' + releases[0].Name + '" (' + lines.size() + '):\n' + String.join(lines, '');
                }
            }
            results.add(out);
        }
        return results;
    }
}
