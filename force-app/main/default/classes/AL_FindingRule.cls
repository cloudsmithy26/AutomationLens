/**
 * One analysis rule. Rules read only saved scan data (no callouts) and are switched on or off in AL_Finding_Rule__mdt.
 * Build findings with ctx.newFinding so severity capping and fingerprints are applied consistently.
 */
public interface AL_FindingRule {
    List<AL_Finding__c> evaluate(AL_AnalysisContext ctx);
}
