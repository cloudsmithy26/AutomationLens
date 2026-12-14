/**
 * @description One analysis rule. Rules read only saved scan data (no callouts) and are switched on or off
 * in AL_Finding_Rule__mdt. Build findings with analysisContext.newFinding so severity capping and
 * fingerprints are applied consistently.
 */
public interface AL_FindingRule {
    /**
     * @description Evaluates the rule against one scan.
     * @param analysisContext saved automations, field touches and helpers for the scan
     * @return the findings this rule raises; an empty list when none
     */
    List<AL_Finding__c> evaluate(AL_AnalysisContext analysisContext);
}
