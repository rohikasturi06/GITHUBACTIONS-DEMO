public with sharing class ReleaseTrackerAgentActions {
    public class GetReleaseInput {
        @InvocableVariable(label='Release Name or Version' required=true)
        public String searchTerm;
    }
    public class GetReleaseOutput {
        @InvocableVariable(label='Release Details')
        public String releaseDetails;
    }
    @InvocableMethod(label='Get Release Details' description='Look up a DevOps Release record by name or version and return its status, date, and description.')
    public static List<GetReleaseOutput> getReleaseDetails(List<GetReleaseInput> inputs) {
        List<GetReleaseOutput> results = new List<GetReleaseOutput>();
        for (GetReleaseInput input : inputs) {
            String term = '%' + input.searchTerm + '%';
            List<DevOps_Release__c> releases = [
                SELECT Name, Release_Version__c, Release_Status__c, Release_Date__c, Release_Description__c
                FROM DevOps_Release__c
                WHERE Name LIKE :term OR Release_Version__c LIKE :term
                WITH SECURITY_ENFORCED
                ORDER BY Release_Date__c DESC NULLS LAST
                LIMIT 5
            ];
            GetReleaseOutput out = new GetReleaseOutput();
            if (releases.isEmpty()) {
                out.releaseDetails = 'No release found matching "' + input.searchTerm + '".';
            } else {
                String resp = 'Found ' + releases.size() + ' release(s):\n';
                for (DevOps_Release__c r : releases) {
                    resp += '\n• ' + r.Name +
                            ' | Version: ' + (r.Release_Version__c != null ? r.Release_Version__c : 'N/A') +
                            ' | Status: ' + (r.Release_Status__c != null ? r.Release_Status__c : 'N/A') +
                            ' | Date: ' + (r.Release_Date__c != null ? String.valueOf(r.Release_Date__c) : 'N/A') +
                            ' | Description: ' + (r.Release_Description__c != null ? r.Release_Description__c : 'N/A');
                }
                out.releaseDetails = resp;
            }
            results.add(out);
        }
        return results;
    }
}
