/**
 * @description FIELD_OVERWRITE: 2 or more automations write the same field for the same event and their entry
 * conditions do not obviously exclude each other. One finding per consecutive pair of writers and field.
 */
public with sharing class AL_RuleFieldOverwrite implements AL_FindingRule {
    private class WriterPair {
        AL_Automation__c firstWriter;
        AL_Automation__c secondWriter;
        AL_Field_Touch__c firstTouch;
        AL_Field_Touch__c secondTouch;
        String field;
        List<String> listEvents = new List<String>();
    }

    /**
     * @description Finds fields written by consecutive automations on Insert or Update.
     * @param analysisContext the scan being analysed
     * @return one finding per writer pair and field
     */
    public List<AL_Finding__c> evaluate(AL_AnalysisContext analysisContext) {
        Map<String, WriterPair> mapPairsByKey = new Map<String, WriterPair>();
        List<String> listPairKeys = new List<String>();
        for (String event : new List<String>{ 'Insert', 'Update' }) {
            if (!analysisContext.setEvents.contains(event)) {
                continue;
            }
            Map<String, List<AL_Automation__c>> mapWritersByField = new Map<String, List<AL_Automation__c>>();
            Map<String, AL_Field_Touch__c> mapTouchesByKey = new Map<String, AL_Field_Touch__c>();
            List<String> listFieldOrder = new List<String>();
            for (AL_Automation__c automation : analysisContext.automationsFor(event, false)) {
                for (AL_Field_Touch__c fieldTouch : analysisContext.touches(automation, 'Write')) {
                    String field = fieldTouch.Field_API_Name__c.toLowerCase();
                    String touchKey = automation.Id + '|' + field;
                    if (mapTouchesByKey.containsKey(touchKey)) {
                        continue;
                    }
                    mapTouchesByKey.put(touchKey, fieldTouch);
                    if (!mapWritersByField.containsKey(field)) {
                        mapWritersByField.put(field, new List<AL_Automation__c>());
                        listFieldOrder.add(field);
                    }
                    mapWritersByField.get(field).add(automation);
                }
            }
            for (String field : listFieldOrder) {
                List<AL_Automation__c> listWriters = mapWritersByField.get(field);
                for (Integer writerIndex = 0; writerIndex < listWriters.size() - 1; writerIndex++) {
                    AL_Automation__c firstWriter = listWriters[writerIndex];
                    AL_Automation__c secondWriter = listWriters[writerIndex + 1];
                    if (analysisContext.mutuallyExclusive(firstWriter, secondWriter)) {
                        continue;
                    }
                    String pairKey = firstWriter.Id + '|' + secondWriter.Id + '|' + field;
                    if (!mapPairsByKey.containsKey(pairKey)) {
                        WriterPair writerPair = new WriterPair();
                        writerPair.firstWriter = firstWriter;
                        writerPair.secondWriter = secondWriter;
                        writerPair.firstTouch = mapTouchesByKey.get(firstWriter.Id + '|' + field);
                        writerPair.secondTouch = mapTouchesByKey.get(secondWriter.Id + '|' + field);
                        writerPair.field = writerPair.firstTouch.Field_API_Name__c;
                        mapPairsByKey.put(pairKey, writerPair);
                        listPairKeys.add(pairKey);
                    }
                    mapPairsByKey.get(pairKey).listEvents.add(event);
                }
            }
        }

        List<AL_Finding__c> listFindings = new List<AL_Finding__c>();
        for (String pairKey : listPairKeys) {
            WriterPair writerPair = mapPairsByKey.get(pairKey);
            Boolean isLikely = writerPair.firstTouch.Confidence__c == 'Likely' || writerPair.secondTouch.Confidence__c == 'Likely';
            String message =
                writerPair.field +
                ' is set by ' +
                writerPair.firstWriter.Label__c +
                ' (' +
                analysisContext.phaseLabel(writerPair.firstWriter) +
                '), then overwritten by ' +
                writerPair.secondWriter.Label__c +
                ' (' +
                analysisContext.phaseLabel(writerPair.secondWriter) +
                ')';
            String detail =
                'Events: ' +
                String.join(writerPair.listEvents, ', ') +
                '\n' +
                writerPair.firstWriter.Label__c +
                ' sets ' +
                writerPair.field +
                valueText(writerPair.firstTouch) +
                ' in ' +
                writerPair.firstTouch.Source_Element__c +
                '.\n' +
                writerPair.secondWriter.Label__c +
                ' then sets it' +
                valueText(writerPair.secondTouch) +
                ' in ' +
                writerPair.secondTouch.Source_Element__c +
                ', so the first value is lost when both run.\n' +
                'Fix: let one automation own ' +
                writerPair.field +
                ', or give the two entry conditions mutually exclusive criteria.' +
                (isLikely ? '\nApex writes are best-effort (Likely); confirm in the code.' : '');
            listFindings.add(
                analysisContext.newFinding(
                    writerPair.firstWriter,
                    writerPair.secondWriter,
                    writerPair.field,
                    String.join(writerPair.listEvents, ';'),
                    message,
                    detail,
                    isLikely
                )
            );
        }
        return listFindings;
    }

    private static String valueText(AL_Field_Touch__c fieldTouch) {
        return String.isBlank(fieldTouch.Value_Expression__c) ? '' : ' to ' + fieldTouch.Value_Expression__c;
    }
}
