/**
 * @description Runs the active finding rules on a saved scan and stores the findings.
 * Ignored and Acknowledged statuses carry forward through Fingerprint__c, from an earlier run of the same scan
 * or from the previous scan of the object.
 */
public with sharing class AL_AnalysisService {
    /**
     * @description Runs every active rule and saves the findings.
     * @param scanId the scan to analyse
     * @return the number of findings
     */
    public static Integer analyze(Id scanId) {
        AL_AnalysisContext analysisContext = new AL_AnalysisContext(scanId);
        List<AL_Finding__c> listFreshFindings = new List<AL_Finding__c>();
        Set<String> setFingerprints = new Set<String>();
        for (AL_Finding_Rule__mdt ruleRecord : AL_Finding_Rule__mdt.getAll().values()) {
            if (!ruleRecord.Active__c || String.isBlank(ruleRecord.Apex_Class__c)) {
                continue;
            }
            Type ruleType = Type.forName(ruleRecord.Apex_Class__c);
            Object ruleInstance = ruleType == null ? null : ruleType.newInstance();
            if (!(ruleInstance instanceof AL_FindingRule)) {
                continue;
            }
            analysisContext.setRule(ruleRecord.Rule_Code__c);
            for (AL_Finding__c finding : ((AL_FindingRule) ruleInstance).evaluate(analysisContext)) {
                if (setFingerprints.add(finding.Fingerprint__c)) {
                    listFreshFindings.add(finding);
                }
            }
        }

        Map<String, String> mapCarriedStatusesByFingerprint = new Map<String, String>();
        if (analysisContext.scan.Previous_Scan__c != null) {
            for (AL_Finding__c previousFinding : [
                SELECT Fingerprint__c, Status__c
                FROM AL_Finding__c
                WHERE Scan__c = :analysisContext.scan.Previous_Scan__c AND Status__c != 'New'
                WITH USER_MODE
            ]) {
                mapCarriedStatusesByFingerprint.put(previousFinding.Fingerprint__c, previousFinding.Status__c);
            }
        }
        Map<String, AL_Finding__c> mapExistingByFingerprint = new Map<String, AL_Finding__c>();
        for (AL_Finding__c existingFinding : [
            SELECT Id, Fingerprint__c, Status__c
            FROM AL_Finding__c
            WHERE Scan__c = :scanId
            WITH USER_MODE
        ]) {
            mapExistingByFingerprint.put(existingFinding.Fingerprint__c, existingFinding);
        }

        List<AL_Finding__c> listToInsert = new List<AL_Finding__c>();
        List<AL_Finding__c> listToUpdate = new List<AL_Finding__c>();
        for (AL_Finding__c finding : listFreshFindings) {
            AL_Finding__c existingFinding = mapExistingByFingerprint.remove(finding.Fingerprint__c);
            if (existingFinding != null) {
                finding.Id = existingFinding.Id;
                finding.Status__c = existingFinding.Status__c;
                listToUpdate.add(stripMaster(finding));
            } else {
                if (mapCarriedStatusesByFingerprint.containsKey(finding.Fingerprint__c)) {
                    finding.Status__c = mapCarriedStatusesByFingerprint.get(finding.Fingerprint__c);
                }
                listToInsert.add(finding);
            }
        }
        if (!listToInsert.isEmpty()) {
            Database.insert(listToInsert, AccessLevel.USER_MODE);
        }
        if (!listToUpdate.isEmpty()) {
            Database.update(listToUpdate, AccessLevel.USER_MODE);
        }
        if (!mapExistingByFingerprint.isEmpty()) {
            // Findings that no longer fire after a rule change: housekeeping of app data, done in system mode.
            Database.delete(mapExistingByFingerprint.values(), false, AccessLevel.SYSTEM_MODE);
        }
        return listFreshFindings.size();
    }

    /** Copy without the master-detail field, which cannot be written on update. */
    private static AL_Finding__c stripMaster(AL_Finding__c finding) {
        return new AL_Finding__c(
            Id = finding.Id,
            Rule_Code__c = finding.Rule_Code__c,
            Severity__c = finding.Severity__c,
            Field_API_Name__c = finding.Field_API_Name__c,
            Event__c = finding.Event__c,
            Primary_Automation__c = finding.Primary_Automation__c,
            Secondary_Automation__c = finding.Secondary_Automation__c,
            Message__c = finding.Message__c,
            Detail__c = finding.Detail__c,
            Status__c = finding.Status__c,
            Fingerprint__c = finding.Fingerprint__c
        );
    }
}
