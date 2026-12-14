/**
 * @description Calls the Tooling API of this org through the AL_Self Named Credential.
 * Only collectors use it; everything after collection works on saved records.
 */
public with sharing class AL_ToolingClient {
    /**
     * @description Raised when a Tooling API callout fails or returns an error.
     */
    public class ToolingException extends Exception {
    }

    private final String calloutBase;

    /**
     * @description Client using the Named Credential from AL_Settings.
     */
    public AL_ToolingClient() {
        calloutBase = 'callout:' + AL_Settings.namedCredential();
    }

    /**
     * @description Tooling API version used for callouts.
     * @return a version such as 64.0
     */
    public static String apiVersion() {
        return AL_Settings.apiVersion();
    }

    /**
     * @description Runs a Tooling SOQL query and follows nextRecordsUrl.
     * @param soql the query; escape any values with AL_Util.quote
     * @return every record, as untyped maps
     */
    public List<Map<String, Object>> query(String soql) {
        List<Map<String, Object>> listRecords = new List<Map<String, Object>>();
        String path = '/services/data/v' + apiVersion() + '/tooling/query/?q=' + EncodingUtil.urlEncode(soql, 'UTF-8');
        while (path != null) {
            Map<String, Object> mapBodyByKey = get(path);
            for (Object recordObject : (List<Object>) mapBodyByKey.get('records')) {
                listRecords.add((Map<String, Object>) recordObject);
            }
            Boolean isDone = mapBodyByKey.get('done') == null || (Boolean) mapBodyByKey.get('done');
            path = isDone ? null : (String) mapBodyByKey.get('nextRecordsUrl');
        }
        return listRecords;
    }

    /**
     * @description First record of a query. Use for Metadata queries, which return one row.
     * @param soql the query
     * @return the first record, or null
     */
    public Map<String, Object> queryOne(String soql) {
        List<Map<String, Object>> listRecords = query(soql);
        return listRecords.isEmpty() ? null : listRecords[0];
    }

    /**
     * @description The Metadata of one Tooling record by Id.
     * @param sobjectType the Tooling object, such as Flow
     * @param recordId the record Id
     * @return the Metadata map, or null when not found
     */
    public Map<String, Object> metadata(String sobjectType, String recordId) {
        Map<String, Object> mapRecordByField = queryOne(
            'SELECT Id, Metadata FROM ' + sobjectType + ' WHERE Id = ' + AL_Util.quote(recordId)
        );
        return mapRecordByField == null ? null : (Map<String, Object>) mapRecordByField.get('Metadata');
    }

    private Map<String, Object> get(String path) {
        HttpRequest request = new HttpRequest();
        request.setEndpoint(calloutBase + path);
        request.setMethod('GET');
        request.setHeader('Accept', 'application/json');
        request.setTimeout(120000);
        HttpResponse response;
        try {
            response = new Http().send(request);
        } catch (Exception calloutException) {
            throw new ToolingException(
                'Tooling API callout failed. Check the ' +
                    AL_Settings.namedCredential() +
                    ' Named Credential: ' +
                    calloutException.getMessage()
            );
        }
        if (response.getStatusCode() != 200) {
            throw new ToolingException(
                'Tooling API returned ' + response.getStatusCode() + ': ' + AL_Util.trunc(response.getBody(), 500)
            );
        }
        return (Map<String, Object>) JSON.deserializeUntyped(response.getBody());
    }
}
