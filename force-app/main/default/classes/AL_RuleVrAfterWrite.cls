/**
 * VR_AFTER_WRITE: a validation rule reads a field that an automation writes in a later phase,
 * so the rule checks a value the record will not end with.
 */
public with sharing class AL_RuleVrAfterWrite implements AL_FindingRule {
    public List<AL_Finding__c> evaluate(AL_AnalysisContext ctx) {
        List<AL_Finding__c> findings = new List<AL_Finding__c>();
        Set<String> done = new Set<String>();
        for (AL_Automation__c vr : ctx.automations) {
            if (vr.Type__c != 'Validation Rule' || !vr.Is_Active__c) {
                continue;
            }
            Set<String> readFields = new Set<String>();
            for (AL_Field_Touch__c t : ctx.touches(vr, 'Read')) {
                readFields.add(t.Field_API_Name__c.toLowerCase());
            }
            if (readFields.isEmpty()) {
                continue;
            }
            for (AL_Automation__c writer : ctx.automations) {
                if (
                    writer.Id == vr.Id ||
                    !writer.Is_Active__c ||
                    writer.Is_Managed__c ||
                    writer.Phase_Sequence__c == null ||
                    vr.Phase_Sequence__c == null ||
                    writer.Phase_Sequence__c <= vr.Phase_Sequence__c ||
                    !sharesEvent(vr, writer, ctx)
                ) {
                    continue;
                }
                for (AL_Field_Touch__c w : ctx.touches(writer, 'Write')) {
                    String field = w.Field_API_Name__c;
                    String key = vr.Id + '|' + writer.Id + '|' + field.toLowerCase();
                    if (!readFields.contains(field.toLowerCase()) || done.contains(key)) {
                        continue;
                    }
                    done.add(key);
                    String message = vr.Label__c + ' checks ' + field + ', which ' + writer.Label__c + ' changes after validation';
                    String detail =
                        vr.Label__c +
                        ' runs in "' +
                        ctx.phaseLabel(vr) +
                        '". ' +
                        writer.Label__c +
                        ' writes ' +
                        field +
                        (String.isBlank(w.Value_Expression__c) ? '' : ' (' + w.Value_Expression__c + ')') +
                        ' later, in "' +
                        ctx.phaseLabel(writer) +
                        '".\n' +
                        (writer.Type__c == 'Workflow Rule'
                            ? 'Validation rules do not run again after workflow field updates, so the saved value is never validated.\n'
                            : 'The value the rule checks is not the value the record ends with.\n') +
                        'Fix: move the write before validation (before-save flow or before trigger), or validate in the automation that writes the field.';
                    findings.add(ctx.newFinding(vr, writer, field, null, message, detail, w.Confidence__c == 'Likely'));
                }
            }
        }
        return findings;
    }

    private static Boolean sharesEvent(AL_Automation__c a, AL_Automation__c b, AL_AnalysisContext ctx) {
        for (String e : AL_Util.eventSet(a.Events__c)) {
            if (AL_Util.hasEvent(b.Events__c, e) && ctx.events.contains(e)) {
                return true;
            }
        }
        return false;
    }
}
