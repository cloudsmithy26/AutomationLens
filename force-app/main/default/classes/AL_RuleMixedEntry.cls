/**
 * @description MIXED_ENTRY: the object has both an Apex trigger and record-triggered flows on the same event.
 */
public with sharing class AL_RuleMixedEntry implements AL_FindingRule {
  private static final Set<String> FLOW_PHASES = new Set<String>{
    AL_Phases.BEFORE_SAVE_FLOW,
    AL_Phases.AFTER_SAVE_FLOW,
    AL_Phases.BEFORE_DELETE_FLOW
  };

  /**
   * @description Raises one finding per event that has both Apex triggers and record-triggered flows.
   * @param analysisContext the scan being analysed
   * @return the findings
   */
  public List<AL_Finding__c> evaluate(AL_AnalysisContext analysisContext) {
    List<AL_Finding__c> listFindings = new List<AL_Finding__c>();
    for (String event : AL_Util.ALL_EVENTS) {
      if (!analysisContext.setEvents.contains(event)) {
        continue;
      }
      List<String> listTriggerNames = new List<String>();
      List<String> listFlowLabels = new List<String>();
      AL_Automation__c firstTrigger;
      AL_Automation__c firstFlow;
      for (
        AL_Automation__c automation : analysisContext.automationsFor(
          event,
          true
        )
      ) {
        if (automation.Type__c == 'Apex Trigger') {
          if (
            !listTriggerNames.contains(
              AL_AnalysisContext.bold(automation.Developer_Name__c)
            )
          ) {
            listTriggerNames.add(
              AL_AnalysisContext.bold(automation.Developer_Name__c)
            );
          }
          firstTrigger = firstTrigger == null ? automation : firstTrigger;
        } else if (
          automation.Type__c == 'Flow' &&
          FLOW_PHASES.contains(automation.Phase__c)
        ) {
          listFlowLabels.add(AL_AnalysisContext.bold(automation.Label__c));
          firstFlow = firstFlow == null ? automation : firstFlow;
        }
      }
      if (firstTrigger == null || firstFlow == null) {
        continue;
      }
      String message =
        analysisContext.objectApiName +
        ' ' +
        event +
        ' uses both Apex and Flow as entry points';
      String detail =
        'Apex triggers: ' +
        String.join(listTriggerNames, ', ') +
        '\nRecord-triggered flows: ' +
        String.join(listFlowLabels, ', ') +
        '\nThe order between flows and triggers follows the order of execution, which makes the combined behaviour hard to follow.\n' +
        'Fix: use one entry point per object and event, or document which tool owns which fields.';
      listFindings.add(
        analysisContext.newFinding(
          firstTrigger,
          firstFlow,
          null,
          event,
          message,
          detail,
          false
        )
      );
    }
    return listFindings;
  }
}
