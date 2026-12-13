/**
 * FIELD_OVERWRITE: 2 or more automations write the same field for the same event and their entry
 * conditions do not obviously exclude each other. One finding per consecutive pair of writers and field.
 */
public with sharing class AL_RuleFieldOverwrite implements AL_FindingRule {
    private class Pair {
        AL_Automation__c first;
        AL_Automation__c second;
        AL_Field_Touch__c firstTouch;
        AL_Field_Touch__c secondTouch;
        String field;
        List<String> events = new List<String>();
    }

    public List<AL_Finding__c> evaluate(AL_AnalysisContext ctx) {
        Map<String, Pair> pairs = new Map<String, Pair>();
        List<String> keys = new List<String>();
        for (String event : new List<String>{ 'Insert', 'Update' }) {
            if (!ctx.events.contains(event)) {
                continue;
            }
            Map<String, List<AL_Automation__c>> writersByField = new Map<String, List<AL_Automation__c>>();
            Map<String, AL_Field_Touch__c> touchByKey = new Map<String, AL_Field_Touch__c>();
            List<String> fieldOrder = new List<String>();
            for (AL_Automation__c a : ctx.automationsFor(event, false)) {
                for (AL_Field_Touch__c t : ctx.touches(a, 'Write')) {
                    String field = t.Field_API_Name__c.toLowerCase();
                    String key = a.Id + '|' + field;
                    if (touchByKey.containsKey(key)) {
                        continue;
                    }
                    touchByKey.put(key, t);
                    if (!writersByField.containsKey(field)) {
                        writersByField.put(field, new List<AL_Automation__c>());
                        fieldOrder.add(field);
                    }
                    writersByField.get(field).add(a);
                }
            }
            for (String field : fieldOrder) {
                List<AL_Automation__c> writers = writersByField.get(field);
                for (Integer i = 0; i < writers.size() - 1; i++) {
                    AL_Automation__c a = writers[i];
                    AL_Automation__c b = writers[i + 1];
                    if (ctx.mutuallyExclusive(a, b)) {
                        continue;
                    }
                    String pairKey = a.Id + '|' + b.Id + '|' + field;
                    if (!pairs.containsKey(pairKey)) {
                        Pair p = new Pair();
                        p.first = a;
                        p.second = b;
                        p.firstTouch = touchByKey.get(a.Id + '|' + field);
                        p.secondTouch = touchByKey.get(b.Id + '|' + field);
                        p.field = p.firstTouch.Field_API_Name__c;
                        pairs.put(pairKey, p);
                        keys.add(pairKey);
                    }
                    pairs.get(pairKey).events.add(event);
                }
            }
        }

        List<AL_Finding__c> findings = new List<AL_Finding__c>();
        for (String key : keys) {
            Pair p = pairs.get(key);
            Boolean likely = p.firstTouch.Confidence__c == 'Likely' || p.secondTouch.Confidence__c == 'Likely';
            String message =
                p.field +
                ' is set by ' +
                p.first.Label__c +
                ' (' +
                ctx.phaseLabel(p.first) +
                '), then overwritten by ' +
                p.second.Label__c +
                ' (' +
                ctx.phaseLabel(p.second) +
                ')';
            String detail =
                'Events: ' +
                String.join(p.events, ', ') +
                '\n' +
                p.first.Label__c +
                ' sets ' +
                p.field +
                valueText(p.firstTouch) +
                ' in ' +
                p.firstTouch.Source_Element__c +
                '.\n' +
                p.second.Label__c +
                ' then sets it' +
                valueText(p.secondTouch) +
                ' in ' +
                p.secondTouch.Source_Element__c +
                ', so the first value is lost when both run.\n' +
                'Fix: let one automation own ' +
                p.field +
                ', or give the two entry conditions mutually exclusive criteria.' +
                (likely ? '\nApex writes are best-effort (Likely); confirm in the code.' : '');
            findings.add(ctx.newFinding(p.first, p.second, p.field, String.join(p.events, ';'), message, detail, likely));
        }
        return findings;
    }

    private static String valueText(AL_Field_Touch__c t) {
        return String.isBlank(t.Value_Expression__c) ? '' : ' to ' + t.Value_Expression__c;
    }
}
