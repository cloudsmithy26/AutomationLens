/**
 * @description Order of execution phases, read from AL_Phase__mdt.
 */
public with sharing class AL_Phases {
    public static final String BEFORE_DELETE_FLOW = 'BEFORE_DELETE_FLOW';
    public static final String BEFORE_SAVE_FLOW = 'BEFORE_SAVE_FLOW';
    public static final String BEFORE_TRIGGER = 'BEFORE_TRIGGER';
    public static final String VALIDATION_RULES = 'VALIDATION_RULES';
    public static final String DUPLICATE_RULES = 'DUPLICATE_RULES';
    public static final String AFTER_TRIGGER = 'AFTER_TRIGGER';
    public static final String ASSIGNMENT_RULES = 'ASSIGNMENT_RULES';
    public static final String WORKFLOW_RULES = 'WORKFLOW_RULES';
    public static final String PROCESS_BUILDER = 'PROCESS_BUILDER';
    public static final String AFTER_SAVE_FLOW = 'AFTER_SAVE_FLOW';
    public static final String ROLLUP_SUMMARY = 'ROLLUP_SUMMARY';
    public static final String ASYNC_PATHS = 'ASYNC_PATHS';

    /**
     * @description One order-of-execution phase.
     */
    public class Phase {
        @AuraEnabled
        public String code;
        @AuraEnabled
        public String label;
        @AuraEnabled
        public Integer sequence;
        @AuraEnabled
        public String notes;
        public Set<String> setEvents = new Set<String>();
    }

    private static Map<String, Phase> mapPhasesByCode;

    /**
     * @description All phases, cached per transaction.
     * @return phases keyed by phase code
     */
    public static Map<String, Phase> byCode() {
        if (mapPhasesByCode == null) {
            mapPhasesByCode = new Map<String, Phase>();
            for (AL_Phase__mdt phaseRecord : AL_Phase__mdt.getAll().values()) {
                Phase phase = new Phase();
                phase.code = String.isBlank(phaseRecord.Phase_Code__c) ? phaseRecord.DeveloperName : phaseRecord.Phase_Code__c;
                phase.label = phaseRecord.MasterLabel;
                phase.sequence = phaseRecord.Sequence__c == null ? 999 : phaseRecord.Sequence__c.intValue();
                phase.notes = phaseRecord.Notes__c;
                phase.setEvents = AL_Util.eventSet(phaseRecord.Events__c);
                mapPhasesByCode.put(phase.code, phase);
            }
        }
        return mapPhasesByCode;
    }

    /**
     * @description All phases in order of execution.
     * @return phases sorted by sequence
     */
    public static List<Phase> ordered() {
        Map<Integer, List<Phase>> mapPhasesBySequence = new Map<Integer, List<Phase>>();
        for (Phase phase : byCode().values()) {
            if (!mapPhasesBySequence.containsKey(phase.sequence)) {
                mapPhasesBySequence.put(phase.sequence, new List<Phase>());
            }
            mapPhasesBySequence.get(phase.sequence).add(phase);
        }
        List<Integer> listSequences = new List<Integer>(mapPhasesBySequence.keySet());
        listSequences.sort();
        List<Phase> listOrderedPhases = new List<Phase>();
        for (Integer sequence : listSequences) {
            listOrderedPhases.addAll(mapPhasesBySequence.get(sequence));
        }
        return listOrderedPhases;
    }

    /**
     * @description Display label of a phase.
     * @param code the phase code
     * @return the label, or the code when unknown
     */
    public static String label(String code) {
        Phase phase = byCode().get(code);
        return phase == null ? code : phase.label;
    }

    /**
     * @description Sets Phase__c and Phase_Sequence__c on an automation row.
     * @param automation the row to update
     * @param code the phase code
     */
    public static void apply(AL_Automation__c automation, String code) {
        Phase phase = byCode().get(code);
        automation.Phase__c = code;
        automation.Phase_Sequence__c = phase == null ? 999 : phase.sequence;
    }
}
