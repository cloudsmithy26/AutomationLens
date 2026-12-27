/**
 * @description NO_ENTRY_CRITERIA: a record-triggered flow on Update has no entry condition, so it runs on every edit.
 */
public with sharing class AL_RuleNoEntryCriteria implements AL_FindingRule {
  /**
   * @description Flags save flows on Update without entry criteria.
   * @param analysisContext the scan being analysed
   * @return one finding per flow without entry criteria
   */
  public List<AL_Finding__c> evaluate(AL_AnalysisContext analysisContext) {
    List<AL_Finding__c> listFindings = new List<AL_Finding__c>();
    if (!analysisContext.setEvents.contains('Update')) {
      return listFindings;
    }
    for (
      AL_Automation__c automation : analysisContext.automationsFor(
        'Update',
        false
      )
    ) {
      Boolean isSavePhase =
        automation.Phase__c == AL_Phases.BEFORE_SAVE_FLOW ||
        automation.Phase__c == AL_Phases.AFTER_SAVE_FLOW;
      if (
        automation.Type__c != 'Flow' ||
        !isSavePhase ||
        String.isNotBlank(automation.Entry_Condition__c)
      ) {
        continue;
      }
      String message =
        AL_AnalysisContext.quoted(automation.Label__c) +
        ' runs on every update; add entry criteria';
      String detail =
        AL_AnalysisContext.bold(automation.Label__c) +
        ' (' +
        analysisContext.phaseLabel(automation) +
        ') has no entry condition, so it runs on every edit of every ' +
        analysisContext.objectApiName +
        ' record, including updates made by other automations.\n' +
        'Fix: add entry conditions, ideally with "Only when a record is updated to meet the condition requirements".';
      listFindings.add(
        analysisContext.newFinding(
          automation,
          null,
          null,
          'Update',
          message,
          detail,
          false
        )
      );
    }
    return listFindings;
  }
}
