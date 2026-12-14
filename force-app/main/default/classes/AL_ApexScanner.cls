/**
 * @description Best-effort scan of Apex source with the regexes in AL_Apex_Pattern__mdt.
 * Comments and string contents are blanked first (keeping offsets so line numbers stay right),
 * then field assignments on variables typed as the scanned object and DML on typed variables are found.
 * Handler classes are followed up to AL_Setting__mdt.Apex_Follow_Depth levels, one query per level.
 * Source bodies are never stored: only field names, class names and line numbers.
 */
public with sharing class AL_ApexScanner {
    /**
     * @description One field assignment found in Apex.
     */
    public class Write {
        public String field;
        public String source;
        public String value;
        public Boolean unknown = false;
    }

    /**
     * @description One DML statement found in Apex.
     */
    public class Dml {
        public String targetObject;
        public String action;
        public String source;
    }

    /**
     * @description Everything found in a trigger and the classes it calls.
     */
    public class Result {
        public List<Write> listWrites = new List<Write>();
        public List<Dml> listDmls = new List<Dml>();
        public List<String> listHandlers = new List<String>();
        public List<String> listNotes = new List<String>();
        public Boolean isDynamic = false;
        public Set<String> setScannedUnits = new Set<String>();
        private Set<String> setWriteKeys = new Set<String>();
        private Set<String> setDmlKeys = new Set<String>();
    }

    private final String scannedObject;
    private final Integer maxDepth;
    private final Integer maxChars;
    private Map<String, List<Pattern>> mapPatternsByType = new Map<String, List<Pattern>>();

    /**
     * @description Scanner for one object, with patterns loaded from AL_Apex_Pattern__mdt.
     * @param objectApiName the object whose field writes are looked for
     */
    public AL_ApexScanner(String objectApiName) {
        scannedObject = objectApiName;
        maxDepth = AL_Settings.followDepth();
        maxChars = AL_Settings.maxApexChars();
        for (AL_Apex_Pattern__mdt patternRecord : AL_Apex_Pattern__mdt.getAll().values()) {
            if (patternRecord.Enabled__c && String.isNotBlank(patternRecord.Regex__c) && String.isNotBlank(patternRecord.Pattern_Type__c)) {
                String patternType = patternRecord.Pattern_Type__c.trim().toUpperCase();
                if (!mapPatternsByType.containsKey(patternType)) {
                    mapPatternsByType.put(patternType, new List<Pattern>());
                }
                mapPatternsByType.get(patternType).add(Pattern.compile(patternRecord.Regex__c));
            }
        }
    }

    /**
     * @description Scans a trigger body and follows the handler classes it calls.
     * @param triggerName the trigger name
     * @param body the trigger source
     * @return the writes, DML, handlers and notes found
     */
    public Result scanTrigger(String triggerName, String body) {
        Result scanResult = new Result();
        scanResult.setScannedUnits.add(triggerName.toLowerCase());
        Set<String> setFirstLevelCalls = scanUnit(triggerName, body, scanResult);
        followClasses(setFirstLevelCalls, 1, scanResult, true);
        return scanResult;
    }

    /** Scans one unit and returns the names it calls that might be classes. */
    private Set<String> scanUnit(String unitName, String body, Result scanResult) {
        Set<String> setCalls = new Set<String>();
        if (body == null) {
            return setCalls;
        }
        if (body.length() > maxChars) {
            scanResult.listNotes.add(unitName + ' is longer than ' + maxChars + ' characters and was skipped.');
            return setCalls;
        }
        String cleanBody = strip(body);
        List<Integer> listLineStarts = lineStarts(cleanBody);
        Map<String, String> mapTypesByVariable = new Map<String, String>();

        for (Pattern varPattern : patternsOf('VAR_TYPE')) {
            Matcher varMatcher = varPattern.matcher(cleanBody);
            while (varMatcher.find()) {
                if (varMatcher.groupCount() >= 2 && AL_Schema.isSObjectType(varMatcher.group(1))) {
                    mapTypesByVariable.put(varMatcher.group(2).toLowerCase(), AL_Schema.canonicalObject(varMatcher.group(1)));
                }
            }
        }

        for (Pattern assignPattern : patternsOf('FIELD_ASSIGN')) {
            Matcher assignMatcher = assignPattern.matcher(cleanBody);
            while (assignMatcher.find()) {
                if (assignMatcher.groupCount() < 2) {
                    continue;
                }
                String variableType = mapTypesByVariable.get(assignMatcher.group(1).toLowerCase());
                if (variableType == null || !variableType.equalsIgnoreCase(scannedObject)) {
                    continue;
                }
                String field = assignMatcher.group(2);
                String canonical = AL_Schema.canonicalField(scannedObject, field);
                String source = unitName + ':' + lineOf(listLineStarts, assignMatcher.start());
                if (!scanResult.setWriteKeys.add((field + '|' + source).toLowerCase())) {
                    continue;
                }
                Write fieldWrite = new Write();
                fieldWrite.field = canonical == null ? field : canonical;
                fieldWrite.unknown = canonical == null;
                fieldWrite.source = source;
                fieldWrite.value = valueAfter(body, assignMatcher.end());
                scanResult.listWrites.add(fieldWrite);
            }
        }

        for (Pattern dmlPattern : patternsOf('DML_VAR')) {
            Matcher dmlMatcher = dmlPattern.matcher(cleanBody);
            while (dmlMatcher.find()) {
                if (dmlMatcher.groupCount() < 2) {
                    continue;
                }
                String target = mapTypesByVariable.get(dmlMatcher.group(2).toLowerCase());
                addDml(scanResult, target, dmlMatcher.group(1), unitName + ':' + lineOf(listLineStarts, dmlMatcher.start()), dmlMatcher.group(2));
            }
        }
        for (Pattern dmlPattern : patternsOf('DML_NEW')) {
            Matcher dmlMatcher = dmlPattern.matcher(cleanBody);
            while (dmlMatcher.find()) {
                if (dmlMatcher.groupCount() >= 2 && AL_Schema.isSObjectType(dmlMatcher.group(2))) {
                    addDml(
                        scanResult,
                        AL_Schema.canonicalObject(dmlMatcher.group(2)),
                        dmlMatcher.group(1),
                        unitName + ':' + lineOf(listLineStarts, dmlMatcher.start()),
                        null
                    );
                }
            }
        }
        for (Pattern dynamicPattern : patternsOf('DYNAMIC')) {
            Matcher dynamicMatcher = dynamicPattern.matcher(cleanBody);
            if (dynamicMatcher.find()) {
                scanResult.isDynamic = true;
                scanResult.listNotes.add(
                    'Dynamic field write (put) in ' + unitName + ':' + lineOf(listLineStarts, dynamicMatcher.start()) + ' could not be resolved.'
                );
            }
        }
        for (Pattern handlerPattern : patternsOf('HANDLER_CALL')) {
            Matcher handlerMatcher = handlerPattern.matcher(cleanBody);
            while (handlerMatcher.find()) {
                if (handlerMatcher.groupCount() >= 1 && !AL_Schema.isSObjectType(handlerMatcher.group(1))) {
                    setCalls.add(handlerMatcher.group(1));
                }
            }
        }
        return setCalls;
    }

    private void addDml(Result scanResult, String target, String operation, String source, String variable) {
        if (target == null) {
            if (variable != null) {
                scanResult.listNotes.add('DML on ' + variable + ' at ' + source + ': type not resolved.');
            }
            return;
        }
        String action;
        switch on operation.toLowerCase() {
            when 'insert' {
                action = 'Create';
            }
            when 'delete' {
                action = 'Delete';
            }
            when 'publish' {
                action = 'Publish Event';
            }
            when else {
                action = 'Update';
            }
        }
        if (target.endsWith('__e')) {
            action = 'Publish Event';
        }
        if (scanResult.setDmlKeys.add((target + '|' + action + '|' + source).toLowerCase())) {
            Dml dmlStatement = new Dml();
            dmlStatement.targetObject = target;
            dmlStatement.action = action;
            dmlStatement.source = source;
            scanResult.listDmls.add(dmlStatement);
        }
    }

    /** One query per level, up to maxDepth levels. */
    private void followClasses(Set<String> setClassNames, Integer level, Result scanResult, Boolean isFirstLevel) {
        if (level > maxDepth || setClassNames.isEmpty()) {
            return;
        }
        Set<String> setWanted = new Set<String>();
        for (String className : setClassNames) {
            if (!scanResult.setScannedUnits.contains(className.toLowerCase())) {
                setWanted.add(className);
            }
        }
        if (setWanted.isEmpty()) {
            return;
        }
        Set<String> setNextLevel = new Set<String>();
        for (ApexClass apexClass : [
            SELECT Name, Body, LengthWithoutComments
            FROM ApexClass
            WHERE Name IN :setWanted AND NamespacePrefix = NULL
            ORDER BY Name
            LIMIT 50
        ]) {
            scanResult.setScannedUnits.add(apexClass.Name.toLowerCase());
            if (isFirstLevel) {
                scanResult.listHandlers.add(apexClass.Name);
            }
            if (apexClass.Body == null || apexClass.Body == '(hidden)') {
                continue;
            }
            setNextLevel.addAll(scanUnit(apexClass.Name, apexClass.Body, scanResult));
        }
        followClasses(setNextLevel, level + 1, scanResult, false);
    }

    private List<Pattern> patternsOf(String patternType) {
        return mapPatternsByType.containsKey(patternType) ? mapPatternsByType.get(patternType) : new List<Pattern>();
    }

    /** Text after an assignment up to the semicolon, from the original source. */
    private static String valueAfter(String body, Integer offset) {
        Integer semicolonIndex = body.indexOf(';', offset);
        if (semicolonIndex < 0) {
            return null;
        }
        return AL_Util.trunc(body.substring(offset, semicolonIndex).normalizeSpace(), 255);
    }

    /**
     * @description Replaces comments and string contents with spaces, keeping every offset and newline.
     * @param body the Apex source
     * @return the source with comments and string contents blanked
     */
    public static String strip(String body) {
        if (body == null) {
            return null;
        }
        List<String> listOutput = new List<String>();
        Integer position = 0;
        Integer bodyLength = body.length();
        while (position < bodyLength) {
            Integer blockCommentStart = body.indexOf('/*', position);
            Integer lineCommentStart = body.indexOf('//', position);
            Integer stringStart = body.indexOf('\'', position);
            Integer nextStart = minPositive(new List<Integer>{ blockCommentStart, lineCommentStart, stringStart });
            if (nextStart < 0) {
                listOutput.add(body.substring(position));
                break;
            }
            listOutput.add(body.substring(position, nextStart));
            Integer endPosition;
            if (nextStart == stringStart) {
                endPosition = endOfString(body, nextStart + 1);
                Boolean isClosed = endPosition - 1 > nextStart && body.substring(endPosition - 1, endPosition) == '\'';
                Integer contentEnd = isClosed ? endPosition - 1 : endPosition;
                listOutput.add('\'' + blank(body.substring(nextStart + 1, contentEnd)) + (isClosed ? '\'' : ''));
            } else if (nextStart == blockCommentStart) {
                Integer closeIndex = body.indexOf('*/', nextStart + 2);
                endPosition = closeIndex < 0 ? bodyLength : closeIndex + 2;
                listOutput.add(blank(body.substring(nextStart, endPosition)));
            } else {
                Integer newlineIndex = body.indexOf('\n', nextStart);
                endPosition = newlineIndex < 0 ? bodyLength : newlineIndex;
                listOutput.add(blank(body.substring(nextStart, endPosition)));
            }
            position = endPosition;
        }
        return String.join(listOutput, '');
    }

    private static Integer endOfString(String body, Integer startAt) {
        Integer position = startAt;
        Integer bodyLength = body.length();
        while (position < bodyLength) {
            Integer quoteIndex = body.indexOf('\'', position);
            Integer newlineIndex = body.indexOf('\n', position);
            if (quoteIndex < 0 || (newlineIndex >= 0 && newlineIndex < quoteIndex)) {
                return newlineIndex < 0 ? bodyLength : newlineIndex; // unterminated: stop at end of line
            }
            Integer backslashCount = 0;
            Integer lookBack = quoteIndex - 1;
            while (lookBack >= startAt && body.substring(lookBack, lookBack + 1) == '\\') {
                backslashCount++;
                lookBack--;
            }
            if (Math.mod(backslashCount, 2) == 0) {
                return quoteIndex + 1;
            }
            position = quoteIndex + 1;
        }
        return bodyLength;
    }

    private static String blank(String text) {
        return text.replaceAll('[^\\n]', ' ');
    }

    private static Integer minPositive(List<Integer> listValues) {
        Integer smallest = -1;
        for (Integer value : listValues) {
            if (value >= 0 && (smallest < 0 || value < smallest)) {
                smallest = value;
            }
        }
        return smallest;
    }

    private static List<Integer> lineStarts(String text) {
        List<Integer> listStarts = new List<Integer>{ 0 };
        Integer newlineIndex = text.indexOf('\n');
        while (newlineIndex >= 0) {
            listStarts.add(newlineIndex + 1);
            newlineIndex = text.indexOf('\n', newlineIndex + 1);
        }
        return listStarts;
    }

    private static Integer lineOf(List<Integer> listStarts, Integer offset) {
        Integer lowIndex = 0;
        Integer highIndex = listStarts.size() - 1;
        while (lowIndex < highIndex) {
            Integer middleIndex = (lowIndex + highIndex + 1) / 2;
            if (listStarts[middleIndex] <= offset) {
                lowIndex = middleIndex;
            } else {
                highIndex = middleIndex - 1;
            }
        }
        return lowIndex + 1;
    }
}
