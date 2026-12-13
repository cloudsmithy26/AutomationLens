/**
 * Runs the active finding rules on a saved scan and stores the findings.
 * Ignored and Acknowledged statuses carry forward through Fingerprint__c, from an earlier run of the same scan
 * or from the previous scan of the object.
 */
public with sharing class AL_AnalysisService {
    public static Integer analyze(Id scanId) {
        AL_AnalysisContext ctx = new AL_AnalysisContext(scanId);
        List<AL_Finding_Rule__mdt> rules = AL_Finding_Rule__mdt.getAll().values();
        List<AL_Finding__c> fresh = new List<AL_Finding__c>();
        Map<String, AL_Finding__c> byFingerprint = new Map<String, AL_Finding__c>();
        for (AL_Finding_Rule__mdt rule : rules) {
            if (!rule.Active__c || String.isBlank(rule.Apex_Class__c)) {
                continue;
            }
            Type t = Type.forName(rule.Apex_Class__c);
            Object instance = t == null ? null : t.newInstance();
            if (!(instance instanceof AL_FindingRule)) {
                continue;
            }
            ctx.setRule(rule.Rule_Code__c);
            for (AL_Finding__c f : ((AL_FindingRule) instance).evaluate(ctx)) {
                if (!byFingerprint.containsKey(f.Fingerprint__c)) {
                    byFingerprint.put(f.Fingerprint__c, f);
                    fresh.add(f);
                }
            }
        }

        Map<String, String> carried = new Map<String, String>();
        if (ctx.scan.Previous_Scan__c != null) {
            for (AL_Finding__c f : [
                SELECT Fingerprint__c, Status__c
                FROM AL_Finding__c
                WHERE Scan__c = :ctx.scan.Previous_Scan__c AND Status__c != 'New'
                WITH USER_MODE
            ]) {
                carried.put(f.Fingerprint__c, f.Status__c);
            }
        }
        Map<String, AL_Finding__c> existing = new Map<String, AL_Finding__c>();
        for (AL_Finding__c f : [SELECT Id, Fingerprint__c, Status__c FROM AL_Finding__c WHERE Scan__c = :scanId WITH USER_MODE]) {
            existing.put(f.Fingerprint__c, f);
        }

        List<AL_Finding__c> toInsert = new List<AL_Finding__c>();
        List<AL_Finding__c> toUpdate = new List<AL_Finding__c>();
        for (AL_Finding__c f : fresh) {
            AL_Finding__c old = existing.remove(f.Fingerprint__c);
            if (old != null) {
                f.Id = old.Id;
                f.Status__c = old.Status__c;
                toUpdate.add(stripMaster(f));
            } else {
                if (carried.containsKey(f.Fingerprint__c)) {
                    f.Status__c = carried.get(f.Fingerprint__c);
                }
                toInsert.add(f);
            }
        }
        if (!toInsert.isEmpty()) {
            Database.insert(toInsert, AccessLevel.USER_MODE);
        }
        if (!toUpdate.isEmpty()) {
            Database.update(toUpdate, AccessLevel.USER_MODE);
        }
        if (!existing.isEmpty()) {
            // Findings that no longer fire after a rule change: housekeeping, done in system mode.
            Database.delete(existing.values(), false, AccessLevel.SYSTEM_MODE);
        }
        return fresh.size();
    }

    /** Copy without the master-detail field, which cannot be written on update. */
    private static AL_Finding__c stripMaster(AL_Finding__c f) {
        return new AL_Finding__c(
            Id = f.Id,
            Rule_Code__c = f.Rule_Code__c,
            Severity__c = f.Severity__c,
            Field_API_Name__c = f.Field_API_Name__c,
            Event__c = f.Event__c,
            Primary_Automation__c = f.Primary_Automation__c,
            Secondary_Automation__c = f.Secondary_Automation__c,
            Message__c = f.Message__c,
            Detail__c = f.Detail__c,
            Status__c = f.Status__c,
            Fingerprint__c = f.Fingerprint__c
        );
    }
}
