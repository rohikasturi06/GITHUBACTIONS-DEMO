public with sharing class DeploymentStepController {

    @AuraEnabled(cacheable=true)
    public static List<Deployment_Step__c> getStepsForRelease(String releaseId) {
        return [
            SELECT Id, Name, User_Story_Number__c, Step_Order__c, Target_Environment__c,
                   Added_By__c, Added_By__r.Name, Date_Added__c,
                   Dependent_Step__c, Dependent_Step__r.Name,
                   Pre_Deployment_Step__c, Pre_Deployment_Status__c,
                   Pre_Deployment_Notes__c, Pre_Deployment_Screenshots__c,
                   Post_Deployment_Step__c, Post_Deployment_Status__c,
                   Post_Deployment_Notes__c, Post_Deployment_Screenshots__c
            FROM Deployment_Step__c
            WHERE DevOps_Release__c = :releaseId
            WITH SECURITY_ENFORCED
            ORDER BY Step_Order__c ASC NULLS LAST, Name ASC
        ];
    }

    @AuraEnabled
    public static void updateStepStatus(String stepId, String status) {
        Deployment_Step__c step = new Deployment_Step__c(
            Id = stepId,
            Pre_Deployment_Status__c = status,
            Post_Deployment_Status__c = status
        );
        update step;
    }

    @AuraEnabled
    public static void updatePreStatus(String stepId, String status) {
        Deployment_Step__c step = new Deployment_Step__c(
            Id = stepId,
            Pre_Deployment_Status__c = status
        );
        update step;
    }

    @AuraEnabled
    public static void updatePostStatus(String stepId, String status) {
        Deployment_Step__c step = new Deployment_Step__c(
            Id = stepId,
            Post_Deployment_Status__c = status
        );
        update step;
    }

    @AuraEnabled
    public static void saveNotes(String stepId, String preNotes, String postNotes) {
        Deployment_Step__c step = new Deployment_Step__c(
            Id = stepId,
            Pre_Deployment_Notes__c = preNotes,
            Post_Deployment_Notes__c = postNotes
        );
        update step;
    }

    @AuraEnabled(cacheable=true)
    public static String chatGetReleaseDetails(String searchTerm) {
        String term = '%' + searchTerm + '%';
        List<DevOps_Release__c> releases = [
            SELECT Name, Release_Version__c, Release_Status__c, Release_Date__c, Release_Description__c
            FROM DevOps_Release__c
            WHERE Name LIKE :term OR Release_Version__c LIKE :term
            WITH SECURITY_ENFORCED ORDER BY Release_Date__c DESC NULLS LAST LIMIT 5
        ];
        if (releases.isEmpty()) return 'No release found matching "' + searchTerm + '".';
        String resp = 'Found ' + releases.size() + ' release(s):\n';
        for (DevOps_Release__c r : releases) {
            resp += '\n• ' + r.Name +
                    ' | Version: ' + (r.Release_Version__c != null ? r.Release_Version__c : 'N/A') +
                    ' | Status: ' + (r.Release_Status__c != null ? r.Release_Status__c : 'N/A') +
                    ' | Date: ' + (r.Release_Date__c != null ? String.valueOf(r.Release_Date__c) : 'N/A') +
                    (r.Release_Description__c != null ? '\n  ' + r.Release_Description__c : '');
        }
        return resp;
    }

    @AuraEnabled(cacheable=true)
    public static String chatGetDeploymentSteps(String releaseName, String stepType, String environment) {
        String term = '%' + releaseName + '%';
        List<DevOps_Release__c> releases = [
            SELECT Id, Name FROM DevOps_Release__c
            WHERE Name LIKE :term OR Release_Version__c LIKE :term
            WITH SECURITY_ENFORCED LIMIT 1
        ];
        if (releases.isEmpty()) return 'No release found matching "' + releaseName + '".';
        Id releaseId = releases[0].Id;
        Boolean filterPre  = stepType == 'pre';
        Boolean filterPost = stepType == 'post';
        String q = 'SELECT Name, User_Story_Number__c, Step_Order__c, Target_Environment__c, ' +
                   'Pre_Deployment_Step__c, Pre_Deployment_Status__c, ' +
                   'Post_Deployment_Step__c, Post_Deployment_Status__c ' +
                   'FROM Deployment_Step__c WHERE DevOps_Release__c = :releaseId ';
        if (String.isNotBlank(environment)) q += 'AND Target_Environment__c = :environment ';
        q += 'WITH SECURITY_ENFORCED ORDER BY Step_Order__c ASC NULLS LAST LIMIT 50';
        List<Deployment_Step__c> steps = Database.query(q);
        if (steps.isEmpty()) return 'No steps found for release "' + releases[0].Name + '".';
        List<String> lines = new List<String>();
        for (Deployment_Step__c s : steps) {
            Boolean hasPre  = String.isNotBlank(s.Pre_Deployment_Step__c);
            Boolean hasPost = String.isNotBlank(s.Post_Deployment_Step__c);
            if (filterPre  && !hasPre)  continue;
            if (filterPost && !hasPost) continue;
            String line = '\n• ' + s.Name + ' | Env: ' + (s.Target_Environment__c != null ? s.Target_Environment__c : 'N/A') + ' | Story: ' + (s.User_Story_Number__c != null ? s.User_Story_Number__c : 'N/A');
            if (!filterPost && hasPre)  line += '\n  PRE: '  + s.Pre_Deployment_Step__c  + ' [' + (s.Pre_Deployment_Status__c  != null ? s.Pre_Deployment_Status__c  : 'Pending') + ']';
            if (!filterPre  && hasPost) line += '\n  POST: ' + s.Post_Deployment_Step__c + ' [' + (s.Post_Deployment_Status__c != null ? s.Post_Deployment_Status__c : 'Pending') + ']';
            lines.add(line);
        }
        if (lines.isEmpty()) return 'No ' + (String.isNotBlank(stepType) ? stepType + '-deployment' : '') + ' steps found for "' + releases[0].Name + '".';
        return (String.isNotBlank(stepType) ? stepType.capitalize() + '-deployment' : 'Deployment') + ' steps for "' + releases[0].Name + '" (' + lines.size() + '):\n' + String.join(lines, '');
    }

    @AuraEnabled(cacheable=true)
    public static String chatGetStepsByUserStory(String userStoryNumber, String stepType) {
        String term = '%' + userStoryNumber + '%';
        Boolean filterPre  = stepType == 'pre';
        Boolean filterPost = stepType == 'post';
        List<Deployment_Step__c> steps = [
            SELECT Name, User_Story_Number__c, Step_Order__c, Target_Environment__c,
                   DevOps_Release__r.Name,
                   Pre_Deployment_Step__c, Pre_Deployment_Status__c,
                   Post_Deployment_Step__c, Post_Deployment_Status__c
            FROM Deployment_Step__c WHERE User_Story_Number__c LIKE :term
            WITH SECURITY_ENFORCED ORDER BY DevOps_Release__r.Name, Step_Order__c ASC NULLS LAST LIMIT 50
        ];
        if (steps.isEmpty()) return 'No steps found for user story "' + userStoryNumber + '".';
        List<String> lines = new List<String>();
        for (Deployment_Step__c s : steps) {
            Boolean hasPre  = String.isNotBlank(s.Pre_Deployment_Step__c);
            Boolean hasPost = String.isNotBlank(s.Post_Deployment_Step__c);
            if (filterPre  && !hasPre)  continue;
            if (filterPost && !hasPost) continue;
            String line = '\n• ' + s.Name + ' | Release: ' + (s.DevOps_Release__r != null ? s.DevOps_Release__r.Name : 'N/A') + ' | Env: ' + (s.Target_Environment__c != null ? s.Target_Environment__c : 'N/A');
            if (!filterPost && hasPre)  line += '\n  PRE: '  + s.Pre_Deployment_Step__c  + ' [' + (s.Pre_Deployment_Status__c  != null ? s.Pre_Deployment_Status__c  : 'Pending') + ']';
            if (!filterPre  && hasPost) line += '\n  POST: ' + s.Post_Deployment_Step__c + ' [' + (s.Post_Deployment_Status__c != null ? s.Post_Deployment_Status__c : 'Pending') + ']';
            lines.add(line);
        }
        if (lines.isEmpty()) return 'No ' + (String.isNotBlank(stepType) ? stepType + '-deployment' : '') + ' steps found for user story "' + userStoryNumber + '".';
        return 'Found ' + lines.size() + ' step(s) for user story "' + userStoryNumber + '":\n' + String.join(lines, '');
    }

    @AuraEnabled(cacheable=true)
    public static String chatGetEnvironmentStatus(String environment) {
        List<Deployment_Step__c> steps = [
            SELECT Pre_Deployment_Status__c, Post_Deployment_Status__c
            FROM Deployment_Step__c WHERE Target_Environment__c = :environment
            WITH SECURITY_ENFORCED LIMIT 100
        ];
        if (steps.isEmpty()) return 'No steps found for environment "' + environment + '".';
        Integer prePending = 0, preCompleted = 0, preFailed = 0;
        Integer postPending = 0, postCompleted = 0, postFailed = 0;
        for (Deployment_Step__c s : steps) {
            String pre  = s.Pre_Deployment_Status__c  != null ? s.Pre_Deployment_Status__c  : 'Pending';
            String post = s.Post_Deployment_Status__c != null ? s.Post_Deployment_Status__c : 'Pending';
            if (pre  == 'Completed') preCompleted++;  else if (pre  == 'Failed') preFailed++;  else prePending++;
            if (post == 'Completed') postCompleted++; else if (post == 'Failed') postFailed++; else postPending++;
        }
        return 'Environment: ' + environment + ' — ' + steps.size() + ' total step(s)\n' +
            'Pre-Deployment  → Completed: ' + preCompleted  + ' | Pending: ' + prePending  + ' | Failed: ' + preFailed  + '\n' +
            'Post-Deployment → Completed: ' + postCompleted + ' | Pending: ' + postPending + ' | Failed: ' + postFailed;
    }

    @AuraEnabled(cacheable=true)
    public static Map<String, Object> getReleaseSummary(String releaseId) {
        List<Deployment_Step__c> steps = [
            SELECT Pre_Deployment_Status__c, Post_Deployment_Status__c
            FROM Deployment_Step__c
            WHERE DevOps_Release__c = :releaseId
            WITH SECURITY_ENFORCED
        ];
        Integer totalPre = 0, completedPre = 0, failedPre = 0;
        Integer totalPost = 0, completedPost = 0, failedPost = 0;
        for (Deployment_Step__c s : steps) {
            if (String.isNotBlank(s.Pre_Deployment_Step__c) || s.Pre_Deployment_Status__c != null) {
                totalPre++;
                if (s.Pre_Deployment_Status__c == 'Completed') completedPre++;
                if (s.Pre_Deployment_Status__c == 'Failed') failedPre++;
            }
            if (String.isNotBlank(s.Post_Deployment_Step__c) || s.Post_Deployment_Status__c != null) {
                totalPost++;
                if (s.Post_Deployment_Status__c == 'Completed') completedPost++;
                if (s.Post_Deployment_Status__c == 'Failed') failedPost++;
            }
        }
        return new Map<String, Object>{
            'totalSteps'   => steps.size(),
            'totalPre'     => totalPre,
            'completedPre' => completedPre,
            'failedPre'    => failedPre,
            'totalPost'    => totalPost,
            'completedPost'=> completedPost,
            'failedPost'   => failedPost
        };
    }
}
