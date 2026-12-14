/**
 * @description VR_AFTER_WRITE: a validation rule reads a field that an automation writes in a later phase,
 * so the rule checks a value the record will not end with.
 */
public with sharing class AL_RuleVrAfterWrite implements AL_FindingRule {
    /**
     * @description Finds validation rules whose fields are written after validation.
     * @param analysisContext the scan being analysed
     * @return one finding per rule, later writer and field
     */
    public List<AL_Finding__c> evaluate(AL_AnalysisContext analysisContext) {
        List<AL_Finding__c> listFindings = new List<AL_Finding__c>();
        Set<String> setReported = new Set<String>();
        for (AL_Automation__c validationRule : analysisContext.listAutomations) {
            if (validationRule.Type__c != 'Validation Rule' || !validationRule.Is_Active__c) {
                continue;
            }
            Set<String> setReadFields = new Set<String>();
            for (AL_Field_Touch__c readTouch : analysisContext.touches(validationRule, 'Read')) {
                setReadFields.add(readTouch.Field_API_Name__c.toLowerCase());
            }
            if (setReadFields.isEmpty()) {
                continue;
            }
            for (AL_Automation__c writer : analysisContext.listAutomations) {
                if (
                    writer.Id == validationRule.Id ||
                    !writer.Is_Active__c ||
                    writer.Is_Managed__c ||
                    writer.Phase_Sequence__c == null ||
                    validationRule.Phase_Sequence__c == null ||
                    writer.Phase_Sequence__c <= validationRule.Phase_Sequence__c ||
                    !sharesEvent(validationRule, writer, analysisContext)
                ) {
                    continue;
                }
                for (AL_Field_Touch__c writeTouch : analysisContext.touches(writer, 'Write')) {
                    String field = writeTouch.Field_API_Name__c;
                    String reportKey = validationRule.Id + '|' + writer.Id + '|' + field.toLowerCase();
                    if (!setReadFields.contains(field.toLowerCase()) || !setReported.add(reportKey)) {
                        continue;
                    }
                    String message =
                        validationRule.Label__c + ' checks ' + field + ', which ' + writer.Label__c + ' changes after validation';
                    String detail =
                        validationRule.Label__c +
                        ' runs in "' +
                        analysisContext.phaseLabel(validationRule) +
                        '". ' +
                        writer.Label__c +
                        ' writes ' +
                        field +
                        (String.isBlank(writeTouch.Value_Expression__c) ? '' : ' (' + writeTouch.Value_Expression__c + ')') +
                        ' later, in "' +
                        analysisContext.phaseLabel(writer) +
                        '".\n' +
                        (writer.Type__c == 'Workflow Rule'
                            ? 'Validation rules do not run again after workflow field updates, so the saved value is never validated.\n'
                            : 'The value the rule checks is not the value the record ends with.\n') +
                        'Fix: move the write before validation (before-save flow or before trigger), or validate in the automation that writes the field.';
                    listFindings.add(
                        analysisContext.newFinding(
                            validationRule,
                            writer,
                            field,
                            null,
                            message,
                            detail,
                            writeTouch.Confidence__c == 'Likely'
                        )
                    );
                }
            }
        }
        return listFindings;
    }

    private static Boolean sharesEvent(
        AL_Automation__c firstAutomation,
        AL_Automation__c secondAutomation,
        AL_AnalysisContext analysisContext
    ) {
        for (String event : AL_Util.eventSet(firstAutomation.Events__c)) {
            if (AL_Util.hasEvent(secondAutomation.Events__c, event) && analysisContext.setEvents.contains(event)) {
                return true;
            }
        }
        return false;
    }
}
