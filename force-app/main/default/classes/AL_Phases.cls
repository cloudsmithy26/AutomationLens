/** Order of execution phases, read from AL_Phase__mdt. */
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

    public class Phase {
        @AuraEnabled
        public String code;
        @AuraEnabled
        public String label;
        @AuraEnabled
        public Integer sequence;
        @AuraEnabled
        public String notes;
        public Set<String> events = new Set<String>();
    }

    private static Map<String, Phase> cache;

    public static Map<String, Phase> byCode() {
        if (cache == null) {
            cache = new Map<String, Phase>();
            for (AL_Phase__mdt m : AL_Phase__mdt.getAll().values()) {
                Phase p = new Phase();
                p.code = String.isBlank(m.Phase_Code__c) ? m.DeveloperName : m.Phase_Code__c;
                p.label = m.MasterLabel;
                p.sequence = m.Sequence__c == null ? 999 : m.Sequence__c.intValue();
                p.notes = m.Notes__c;
                p.events = AL_Util.eventSet(m.Events__c);
                cache.put(p.code, p);
            }
        }
        return cache;
    }

    public static List<Phase> ordered() {
        Map<Integer, List<Phase>> bySeq = new Map<Integer, List<Phase>>();
        for (Phase p : byCode().values()) {
            if (!bySeq.containsKey(p.sequence)) {
                bySeq.put(p.sequence, new List<Phase>());
            }
            bySeq.get(p.sequence).add(p);
        }
        List<Integer> seqs = new List<Integer>(bySeq.keySet());
        seqs.sort();
        List<Phase> result = new List<Phase>();
        for (Integer s : seqs) {
            result.addAll(bySeq.get(s));
        }
        return result;
    }

    public static String label(String code) {
        Phase p = byCode().get(code);
        return p == null ? code : p.label;
    }

    /** Sets Phase__c and Phase_Sequence__c on an automation row. */
    public static void apply(AL_Automation__c a, String code) {
        Phase p = byCode().get(code);
        a.Phase__c = code;
        a.Phase_Sequence__c = p == null ? 999 : p.sequence;
    }
}
