/**
 * Best-effort scan of Apex source with the regexes in AL_Apex_Pattern__mdt.
 * Comments and string contents are blanked first (keeping offsets so line numbers stay right),
 * then field assignments on variables typed as the scanned object and DML on typed variables are found.
 * Handler classes are followed up to AL_Setting__mdt.Apex_Follow_Depth levels.
 * Source bodies are never stored: only field names, class names and line numbers.
 */
public with sharing class AL_ApexScanner {
    public class Write {
        public String field;
        public String source;
        public String value;
        public Boolean unknown = false;
    }

    public class Dml {
        public String targetObject;
        public String action;
        public String source;
    }

    public class Result {
        public List<Write> writes = new List<Write>();
        public List<Dml> dmls = new List<Dml>();
        public List<String> handlers = new List<String>();
        public List<String> notes = new List<String>();
        public Boolean dynamic = false;
        public Set<String> scannedUnits = new Set<String>();
        private Set<String> writeKeys = new Set<String>();
        private Set<String> dmlKeys = new Set<String>();
    }

    private final String obj;
    private final Integer maxDepth;
    private final Integer maxChars;
    private Map<String, List<Pattern>> patterns = new Map<String, List<Pattern>>();

    public AL_ApexScanner(String objectApiName) {
        obj = objectApiName;
        maxDepth = AL_Settings.followDepth();
        maxChars = AL_Settings.maxApexChars();
        for (AL_Apex_Pattern__mdt p : AL_Apex_Pattern__mdt.getAll().values()) {
            if (p.Enabled__c && String.isNotBlank(p.Regex__c) && String.isNotBlank(p.Pattern_Type__c)) {
                String type = p.Pattern_Type__c.trim().toUpperCase();
                if (!patterns.containsKey(type)) {
                    patterns.put(type, new List<Pattern>());
                }
                patterns.get(type).add(Pattern.compile(p.Regex__c));
            }
        }
    }

    public Result scanTrigger(String triggerName, String body) {
        Result r = new Result();
        r.scannedUnits.add(triggerName.toLowerCase());
        Set<String> firstLevel = scanUnit(triggerName, body, r);
        followClasses(firstLevel, 1, r, true);
        return r;
    }

    /** Scans one unit and returns the names it calls that might be classes. */
    private Set<String> scanUnit(String unitName, String body, Result r) {
        Set<String> calls = new Set<String>();
        if (body == null) {
            return calls;
        }
        if (body.length() > maxChars) {
            r.notes.add(unitName + ' is longer than ' + maxChars + ' characters and was skipped.');
            return calls;
        }
        String clean = strip(body);
        List<Integer> lineStarts = lineStarts(clean);
        Map<String, String> varTypes = new Map<String, String>();

        for (Pattern p : patternsOf('VAR_TYPE')) {
            Matcher m = p.matcher(clean);
            while (m.find()) {
                if (m.groupCount() >= 2 && AL_Schema.isSObjectType(m.group(1))) {
                    varTypes.put(m.group(2).toLowerCase(), AL_Schema.canonicalObject(m.group(1)));
                }
            }
        }

        for (Pattern p : patternsOf('FIELD_ASSIGN')) {
            Matcher m = p.matcher(clean);
            while (m.find()) {
                if (m.groupCount() < 2) {
                    continue;
                }
                String varType = varTypes.get(m.group(1).toLowerCase());
                if (varType == null || !varType.equalsIgnoreCase(obj)) {
                    continue;
                }
                String field = m.group(2);
                String canonical = AL_Schema.canonicalField(obj, field);
                String source = unitName + ':' + lineOf(lineStarts, m.start());
                String key = (field + '|' + source).toLowerCase();
                if (r.writeKeys.contains(key)) {
                    continue;
                }
                r.writeKeys.add(key);
                Write w = new Write();
                w.field = canonical == null ? field : canonical;
                w.unknown = canonical == null;
                w.source = source;
                w.value = valueAfter(body, m.end());
                r.writes.add(w);
            }
        }

        for (Pattern p : patternsOf('DML_VAR')) {
            Matcher m = p.matcher(clean);
            while (m.find()) {
                if (m.groupCount() < 2) {
                    continue;
                }
                String target = varTypes.get(m.group(2).toLowerCase());
                addDml(r, target, m.group(1), unitName + ':' + lineOf(lineStarts, m.start()), m.group(2));
            }
        }
        for (Pattern p : patternsOf('DML_NEW')) {
            Matcher m = p.matcher(clean);
            while (m.find()) {
                if (m.groupCount() >= 2 && AL_Schema.isSObjectType(m.group(2))) {
                    addDml(r, AL_Schema.canonicalObject(m.group(2)), m.group(1), unitName + ':' + lineOf(lineStarts, m.start()), null);
                }
            }
        }
        for (Pattern p : patternsOf('DYNAMIC')) {
            Matcher m = p.matcher(clean);
            if (m.find()) {
                r.dynamic = true;
                r.notes.add('Dynamic field write (put) in ' + unitName + ':' + lineOf(lineStarts, m.start()) + ' could not be resolved.');
            }
        }
        for (Pattern p : patternsOf('HANDLER_CALL')) {
            Matcher m = p.matcher(clean);
            while (m.find()) {
                if (m.groupCount() >= 1 && !AL_Schema.isSObjectType(m.group(1))) {
                    calls.add(m.group(1));
                }
            }
        }
        return calls;
    }

    private void addDml(Result r, String target, String op, String source, String variable) {
        if (target == null) {
            if (variable != null) {
                r.notes.add('DML on ' + variable + ' at ' + source + ': type not resolved.');
            }
            return;
        }
        String action;
        switch on op.toLowerCase() {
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
        String key = (target + '|' + action + '|' + source).toLowerCase();
        if (r.dmlKeys.add(key)) {
            Dml d = new Dml();
            d.targetObject = target;
            d.action = action;
            d.source = source;
            r.dmls.add(d);
        }
    }

    private void followClasses(Set<String> names, Integer level, Result r, Boolean isFirstLevel) {
        if (level > maxDepth || names.isEmpty()) {
            return;
        }
        Set<String> wanted = new Set<String>();
        for (String n : names) {
            if (!r.scannedUnits.contains(n.toLowerCase())) {
                wanted.add(n);
            }
        }
        if (wanted.isEmpty()) {
            return;
        }
        Set<String> next = new Set<String>();
        for (ApexClass c : [
            SELECT Name, Body, LengthWithoutComments
            FROM ApexClass
            WHERE Name IN :wanted AND NamespacePrefix = NULL
            ORDER BY Name
            LIMIT 50
        ]) {
            r.scannedUnits.add(c.Name.toLowerCase());
            if (isFirstLevel) {
                r.handlers.add(c.Name);
            }
            if (c.Body == null || c.Body == '(hidden)') {
                continue;
            }
            next.addAll(scanUnit(c.Name, c.Body, r));
        }
        followClasses(next, level + 1, r, false);
    }

    private List<Pattern> patternsOf(String type) {
        return patterns.containsKey(type) ? patterns.get(type) : new List<Pattern>();
    }

    /** Text after an assignment up to the semicolon, from the original source. */
    private static String valueAfter(String body, Integer offset) {
        Integer semi = body.indexOf(';', offset);
        if (semi < 0) {
            return null;
        }
        String v = body.substring(offset, semi).normalizeSpace();
        return AL_Util.trunc(v, 255);
    }

    /** Replaces comments and string contents with spaces, keeping every offset and newline. */
    public static String strip(String body) {
        if (body == null) {
            return null;
        }
        List<String> out = new List<String>();
        Integer pos = 0;
        Integer len = body.length();
        while (pos < len) {
            Integer block = body.indexOf('/*', pos);
            Integer line = body.indexOf('//', pos);
            Integer str = body.indexOf('\'', pos);
            Integer next = minPositive(new List<Integer>{ block, line, str });
            if (next < 0) {
                out.add(body.substring(pos));
                break;
            }
            out.add(body.substring(pos, next));
            Integer endPos;
            if (next == str) {
                endPos = endOfString(body, next + 1);
                Boolean closed = endPos - 1 > next && body.substring(endPos - 1, endPos) == '\'';
                Integer contentEnd = closed ? endPos - 1 : endPos;
                out.add('\'' + blank(body.substring(next + 1, contentEnd)) + (closed ? '\'' : ''));
            } else if (next == block) {
                Integer close = body.indexOf('*/', next + 2);
                endPos = close < 0 ? len : close + 2;
                out.add(blank(body.substring(next, endPos)));
            } else {
                Integer nl = body.indexOf('\n', next);
                endPos = nl < 0 ? len : nl;
                out.add(blank(body.substring(next, endPos)));
            }
            pos = endPos;
        }
        return String.join(out, '');
    }

    private static Integer endOfString(String body, Integer startAt) {
        Integer i = startAt;
        Integer len = body.length();
        while (i < len) {
            Integer q = body.indexOf('\'', i);
            Integer nl = body.indexOf('\n', i);
            if (q < 0 || (nl >= 0 && nl < q)) {
                return nl < 0 ? len : nl; // unterminated: stop at end of line
            }
            Integer backslashes = 0;
            Integer k = q - 1;
            while (k >= startAt && body.substring(k, k + 1) == '\\') {
                backslashes++;
                k--;
            }
            if (Math.mod(backslashes, 2) == 0) {
                return q + 1;
            }
            i = q + 1;
        }
        return len;
    }

    private static String blank(String s) {
        return s.replaceAll('[^\\n]', ' ');
    }

    private static Integer minPositive(List<Integer> values) {
        Integer best = -1;
        for (Integer v : values) {
            if (v >= 0 && (best < 0 || v < best)) {
                best = v;
            }
        }
        return best;
    }

    private static List<Integer> lineStarts(String s) {
        List<Integer> starts = new List<Integer>{ 0 };
        Integer i = s.indexOf('\n');
        while (i >= 0) {
            starts.add(i + 1);
            i = s.indexOf('\n', i + 1);
        }
        return starts;
    }

    private static Integer lineOf(List<Integer> starts, Integer offset) {
        Integer lo = 0;
        Integer hi = starts.size() - 1;
        while (lo < hi) {
            Integer mid = (lo + hi + 1) / 2;
            if (starts[mid] <= offset) {
                lo = mid;
            } else {
                hi = mid - 1;
            }
        }
        return lo + 1;
    }
}
