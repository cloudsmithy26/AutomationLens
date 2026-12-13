/** Extracts merge-field references from Salesforce formulas (validation rules, workflow criteria, flow formulas). */
public with sharing class AL_FormulaParser {
    private static final Pattern LITERALS = Pattern.compile('"(?:[^"\\\\]|\\\\.)*"|\'(?:[^\'\\\\]|\\\\.)*\'|/\\*[\\s\\S]*?\\*/');
    private static final Pattern TOKEN = Pattern.compile('(\\$?[A-Za-z_][A-Za-z0-9_]*(?:\\.[A-Za-z_][A-Za-z0-9_]*)*)(\\s*\\()?');
    private static final Set<String> KEYWORDS = new Set<String>{ 'true', 'false', 'null', 'and', 'or', 'not' };

    /** Field paths such as StageName or Account.Name. Functions, literals and $globals are skipped. */
    public static List<String> mergeFields(String formula) {
        List<String> result = new List<String>();
        if (String.isBlank(formula)) {
            return result;
        }
        String cleaned = LITERALS.matcher(formula).replaceAll(' ');
        Set<String> seen = new Set<String>();
        Matcher m = TOKEN.matcher(cleaned);
        while (m.find()) {
            String token = m.group(1);
            Boolean isFunction = m.group(2) != null;
            if (isFunction || token.startsWith('$') || KEYWORDS.contains(token.toLowerCase())) {
                continue;
            }
            // A number such as 1.5 cannot match because tokens start with a letter; skip enum-like words after a dot.
            if (seen.add(token.toLowerCase())) {
                result.add(token);
            }
        }
        return result;
    }

    /**
     * Adds read touches for every merge field in a formula.
     * Single names that are not fields are dropped (they are usually formula keywords); paths and custom names are kept as unknown.
     */
    public static void addReads(AL_ParseResult.Entry entry, String objectApiName, String formula, String source) {
        for (String path : mergeFields(formula)) {
            AL_Schema.Resolved r = AL_Schema.resolvePath(objectApiName, path);
            if (r == null) {
                continue;
            }
            if (r.unknown && !path.contains('.') && !path.toLowerCase().endsWith('__c')) {
                continue;
            }
            if (r.unknown) {
                entry.note('Unknown field ' + path + ' in ' + source);
            }
            entry.touch(r.objectName, r.fieldName, 'Read', 'Certain', source, null, r.unknown);
        }
    }
}
