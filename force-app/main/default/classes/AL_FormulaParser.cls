/**
 * @description Extracts merge-field references from Salesforce formulas (validation rules, workflow criteria, flow formulas).
 */
public with sharing class AL_FormulaParser {
    private static final Pattern LITERALS = Pattern.compile('"(?:[^"\\\\]|\\\\.)*"|\'(?:[^\'\\\\]|\\\\.)*\'|/\\*[\\s\\S]*?\\*/');
    private static final Pattern TOKEN = Pattern.compile('(\\$?[A-Za-z_][A-Za-z0-9_]*(?:\\.[A-Za-z_][A-Za-z0-9_]*)*)(\\s*\\()?');
    private static final Set<String> KEYWORDS = new Set<String>{ 'true', 'false', 'null', 'and', 'or', 'not' };

    /**
     * @description Field paths such as StageName or Account.Name. Functions, literals and $globals are skipped.
     * @param formula the formula text
     * @return distinct field paths in order of appearance
     */
    public static List<String> mergeFields(String formula) {
        List<String> listFieldPaths = new List<String>();
        if (String.isBlank(formula)) {
            return listFieldPaths;
        }
        String cleaned = LITERALS.matcher(formula).replaceAll(' ');
        Set<String> setSeenPaths = new Set<String>();
        Matcher tokenMatcher = TOKEN.matcher(cleaned);
        while (tokenMatcher.find()) {
            String token = tokenMatcher.group(1);
            Boolean isFunction = tokenMatcher.group(2) != null;
            if (isFunction || token.startsWith('$') || KEYWORDS.contains(token.toLowerCase())) {
                continue;
            }
            // A number such as 1.5 cannot match because tokens start with a letter.
            if (setSeenPaths.add(token.toLowerCase())) {
                listFieldPaths.add(token);
            }
        }
        return listFieldPaths;
    }

    /**
     * @description Adds read touches for every merge field in a formula. Single names that are not fields
     * are dropped (they are usually formula keywords); paths and custom names are kept as unknown.
     * @param entry the automation entry to add touches to
     * @param objectApiName the object the formula runs on
     * @param formula the formula text
     * @param source where the formula came from, shown as the touch's source element
     */
    public static void addReads(AL_ParseResult.Entry entry, String objectApiName, String formula, String source) {
        for (String path : mergeFields(formula)) {
            AL_Schema.Resolved resolved = AL_Schema.resolvePath(objectApiName, path);
            if (resolved == null) {
                continue;
            }
            if (resolved.unknown && !path.contains('.') && !path.toLowerCase().endsWith('__c')) {
                continue;
            }
            if (resolved.unknown) {
                entry.note('Unknown field ' + path + ' in ' + source);
            }
            entry.touch(resolved.objectName, resolved.fieldName, 'Read', 'Certain', source, null, resolved.unknown);
        }
    }
}
