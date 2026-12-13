/**
 * Calls the Tooling API of this org through the AL_Self Named Credential.
 * Only collectors use it; everything after collection works on saved records.
 */
public with sharing class AL_ToolingClient {
    public class ToolingException extends Exception {
    }

    private final String base;

    public AL_ToolingClient() {
        base = 'callout:' + AL_Settings.namedCredential();
    }

    public static String apiVersion() {
        return AL_Settings.apiVersion();
    }

    /** Runs a Tooling SOQL query and follows nextRecordsUrl. */
    public List<Map<String, Object>> query(String soql) {
        List<Map<String, Object>> records = new List<Map<String, Object>>();
        String path = '/services/data/v' + apiVersion() + '/tooling/query/?q=' + EncodingUtil.urlEncode(soql, 'UTF-8');
        while (path != null) {
            Map<String, Object> body = get(path);
            for (Object o : (List<Object>) body.get('records')) {
                records.add((Map<String, Object>) o);
            }
            Boolean done = body.get('done') == null || (Boolean) body.get('done');
            path = done ? null : (String) body.get('nextRecordsUrl');
        }
        return records;
    }

    /** First record of a query, or null. Use for Metadata queries, which return one row. */
    public Map<String, Object> queryOne(String soql) {
        List<Map<String, Object>> records = query(soql);
        return records.isEmpty() ? null : records[0];
    }

    /** The Metadata of one Tooling record by Id. */
    public Map<String, Object> metadata(String sobjectType, String recordId) {
        Map<String, Object> rec = queryOne(
            'SELECT Id, Metadata FROM ' + sobjectType + ' WHERE Id = ' + AL_Util.quote(recordId)
        );
        return rec == null ? null : (Map<String, Object>) rec.get('Metadata');
    }

    private Map<String, Object> get(String path) {
        HttpRequest req = new HttpRequest();
        req.setEndpoint(base + path);
        req.setMethod('GET');
        req.setHeader('Accept', 'application/json');
        req.setTimeout(120000);
        HttpResponse res;
        try {
            res = new Http().send(req);
        } catch (Exception e) {
            throw new ToolingException(
                'Tooling API callout failed. Check the ' + AL_Settings.namedCredential() + ' Named Credential: ' + e.getMessage()
            );
        }
        if (res.getStatusCode() != 200) {
            throw new ToolingException('Tooling API returned ' + res.getStatusCode() + ': ' + AL_Util.trunc(res.getBody(), 500));
        }
        return (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
    }
}
