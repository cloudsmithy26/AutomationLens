/**
 * @description Best-effort scan of Apex source with the regexes in AL_Apex_Pattern__mdt.
 * Comments and string contents are blanked first (keeping offsets so line numbers stay right),
 * then field assignments on variables typed as the scanned object and DML on typed variables are found.
 * Handler classes are followed up to AL_Setting__mdt.Apex_Follow_Depth levels, one query per level.
 * Each class gets a trigger context (before, after or both) from its name or from the classes that call it.
 * Source bodies are never stored: only field names, class names and line numbers.
 */
public with sharing class AL_ApexScanner {
  public static final String CONTEXT_BEFORE = 'before';
  public static final String CONTEXT_AFTER = 'after';
  public static final String CONTEXT_BOTH = 'both';

  /**
   * Apex stops a Matcher that reads its input more than about a million times ("Regex too complicated").
   * Patterns therefore run on segments of about this many characters, each with a new Matcher.
   */
  private static final Integer SEGMENT_CHARS = 8000;
  private static final Integer MAX_LINES_LISTED = 10;

  /**
   * @description One field assignment found in Apex.
   */
  public class Write {
    public String field;
    public String source;
    public String unit;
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
    public String unit;
  }

  /**
   * @description One note about something the scanner could not resolve, with the unit it came from.
   */
  public class Note {
    public String unit;
    public String text;
  }

  /**
   * @description Everything found in a trigger and the classes it calls.
   */
  public class Result {
    public List<Write> listWrites = new List<Write>();
    public List<Dml> listDmls = new List<Dml>();
    public List<String> listHandlers = new List<String>();
    public List<Note> listNotes = new List<Note>();
    public Boolean isDynamic = false;
    public Set<String> setScannedUnits = new Set<String>();
    public Map<String, String> mapContextsByUnit = new Map<String, String>();
    private Set<String> setWriteKeys = new Set<String>();
    private Set<String> setDmlKeys = new Set<String>();

    /**
     * @description Trigger context of a scanned unit.
     * @param unitName trigger or class name
     * @return CONTEXT_BEFORE, CONTEXT_AFTER or CONTEXT_BOTH (the default for unknown units)
     */
    public String contextOf(String unitName) {
      String context = unitName == null
        ? null
        : mapContextsByUnit.get(unitName.toLowerCase());
      return context == null ? CONTEXT_BOTH : context;
    }

    /**
     * @description All note texts, in order.
     * @return the note texts
     */
    public List<String> noteTexts() {
      List<String> listTexts = new List<String>();
      for (Note scanNote : listNotes) {
        listTexts.add(scanNote.text);
      }
      return listTexts;
    }

    private void addNote(String unitName, String text) {
      Note scanNote = new Note();
      scanNote.unit = unitName;
      scanNote.text = text;
      listNotes.add(scanNote);
    }
  }

  /** One regex match, with offsets into the whole body. */
  private class Hit {
    Integer startOffset;
    Integer endOffset;
    List<String> listGroups = new List<String>();

    String groupAt(Integer groupIndex) {
      return groupIndex < listGroups.size() ? listGroups[groupIndex] : null;
    }
  }

  /** Class bodies tests add to the ones read from ApexClass, keyed by class name. */
  @TestVisible
  private static Map<String, String> mapTestBodiesByClassName = new Map<String, String>();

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
    for (
      AL_Apex_Pattern__mdt patternRecord : AL_Apex_Pattern__mdt.getAll()
        .values()
    ) {
      if (
        patternRecord.Enabled__c &&
        String.isNotBlank(patternRecord.Regex__c) &&
        String.isNotBlank(patternRecord.Pattern_Type__c)
      ) {
        String patternType = patternRecord.Pattern_Type__c.trim().toUpperCase();
        if (!mapPatternsByType.containsKey(patternType)) {
          mapPatternsByType.put(patternType, new List<Pattern>());
        }
        mapPatternsByType.get(patternType)
          .add(Pattern.compile(patternRecord.Regex__c));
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
    scanResult.mapContextsByUnit.put(triggerName.toLowerCase(), CONTEXT_BOTH);
    Set<String> setFirstLevelCalls = scanUnit(triggerName, body, scanResult);
    followClasses(
      contextsOfCalls(
        setFirstLevelCalls,
        CONTEXT_BOTH,
        new Map<String, String>()
      ),
      1,
      scanResult,
      true
    );
    return scanResult;
  }

  /**
   * @description Trigger context a class name points to.
   * @param className the class name
   * @return CONTEXT_BEFORE or CONTEXT_AFTER when the name says only one of them, otherwise null
   */
  public static String contextFromName(String className) {
    String lowerName = className == null ? '' : className.toLowerCase();
    Boolean saysBefore = lowerName.contains('before');
    Boolean saysAfter = lowerName.contains('after');
    if (saysBefore && !saysAfter) {
      return CONTEXT_BEFORE;
    }
    if (saysAfter && !saysBefore) {
      return CONTEXT_AFTER;
    }
    return null;
  }

  /** Scans one unit and returns the names it calls that might be classes. */
  private Set<String> scanUnit(
    String unitName,
    String body,
    Result scanResult
  ) {
    Set<String> setCalls = new Set<String>();
    if (body == null) {
      return setCalls;
    }
    if (body.length() > maxChars) {
      scanResult.addNote(
        unitName,
        unitName +
          ' is longer than ' +
          maxChars +
          ' characters and was skipped.'
      );
      return setCalls;
    }
    String cleanBody = strip(body);
    List<Integer> listLineStarts = lineStarts(cleanBody);
    List<Integer> listSegmentStarts = segmentStarts(cleanBody);
    List<String> listSegments = segmentTexts(cleanBody, listSegmentStarts);
    Map<String, String> mapTypesByVariable = new Map<String, String>();
    Set<String> setGenericVariables = new Set<String>();
    Set<String> setMapVariables = new Set<String>();

    for (Hit varHit : hitsOf('VAR_TYPE', listSegmentStarts, listSegments)) {
      String typeName = varHit.groupAt(1);
      String variableName = varHit.groupAt(2);
      if (typeName == null || variableName == null) {
        continue;
      }
      if (typeName.equalsIgnoreCase('SObject')) {
        setGenericVariables.add(variableName.toLowerCase());
      } else if (AL_Schema.isSObjectType(typeName)) {
        mapTypesByVariable.put(
          variableName.toLowerCase(),
          AL_Schema.canonicalObject(typeName)
        );
      }
    }
    for (Hit mapHit : hitsOf('MAP_VAR', listSegmentStarts, listSegments)) {
      if (mapHit.groupAt(1) != null) {
        setMapVariables.add(mapHit.groupAt(1).toLowerCase());
      }
    }

    for (
      Hit assignHit : hitsOf('FIELD_ASSIGN', listSegmentStarts, listSegments)
    ) {
      if (assignHit.groupAt(1) == null || assignHit.groupAt(2) == null) {
        continue;
      }
      String variableType = mapTypesByVariable.get(
        assignHit.groupAt(1).toLowerCase()
      );
      if (
        variableType == null || !variableType.equalsIgnoreCase(scannedObject)
      ) {
        continue;
      }
      String field = assignHit.groupAt(2);
      String canonical = AL_Schema.canonicalField(scannedObject, field);
      String source =
        unitName +
        ':' +
        lineOf(listLineStarts, assignHit.startOffset);
      if (!scanResult.setWriteKeys.add((field + '|' + source).toLowerCase())) {
        continue;
      }
      Write fieldWrite = new Write();
      fieldWrite.field = canonical == null ? field : canonical;
      fieldWrite.unknown = canonical == null;
      fieldWrite.source = source;
      fieldWrite.unit = unitName;
      fieldWrite.value = valueAfter(body, assignHit.endOffset);
      scanResult.listWrites.add(fieldWrite);
    }

    List<String> listGenericDmlLines = new List<String>();
    List<String> listUnresolvedDml = new List<String>();
    for (Hit dmlHit : hitsOf('DML_VAR', listSegmentStarts, listSegments)) {
      String variableName = dmlHit.groupAt(2);
      if (dmlHit.groupAt(1) == null || variableName == null) {
        continue;
      }
      Integer lineNumber = lineOf(listLineStarts, dmlHit.startOffset);
      String target = mapTypesByVariable.get(variableName.toLowerCase());
      if (target != null) {
        addDml(scanResult, target, dmlHit.groupAt(1), unitName, lineNumber);
      } else if (setGenericVariables.contains(variableName.toLowerCase())) {
        listGenericDmlLines.add(String.valueOf(lineNumber));
      } else {
        listUnresolvedDml.add(variableName + ' (line ' + lineNumber + ')');
      }
    }
    for (Hit dmlHit : hitsOf('DML_NEW', listSegmentStarts, listSegments)) {
      if (
        dmlHit.groupAt(1) != null &&
        dmlHit.groupAt(2) != null &&
        AL_Schema.isSObjectType(dmlHit.groupAt(2))
      ) {
        addDml(
          scanResult,
          AL_Schema.canonicalObject(dmlHit.groupAt(2)),
          dmlHit.groupAt(1),
          unitName,
          lineOf(listLineStarts, dmlHit.startOffset)
        );
      }
    }
    if (!listGenericDmlLines.isEmpty()) {
      scanResult.addNote(
        unitName,
        'DML on generic SObject variables in ' +
          unitName +
          ' (' +
          listedLines(listGenericDmlLines) +
          '): the target object depends on the caller.'
      );
    }
    if (!listUnresolvedDml.isEmpty()) {
      scanResult.addNote(
        unitName,
        'DML with unresolved variable type in ' +
          unitName +
          ': ' +
          listedItems(listUnresolvedDml) +
          '.'
      );
    }

    for (Hit dynamicHit : hitsOf('DYNAMIC', listSegmentStarts, listSegments)) {
      if (
        isDynamicWrite(
          dynamicHit.groupAt(1),
          mapTypesByVariable,
          setMapVariables
        )
      ) {
        scanResult.isDynamic = true;
        scanResult.addNote(
          unitName,
          'Dynamic field write (put) in ' +
            unitName +
            ':' +
            lineOf(listLineStarts, dynamicHit.startOffset) +
            ' could not be resolved.'
        );
        break;
      }
    }
    for (
      Hit handlerHit : hitsOf('HANDLER_CALL', listSegmentStarts, listSegments)
    ) {
      if (
        handlerHit.groupAt(1) != null &&
        !AL_Schema.isSObjectType(handlerHit.groupAt(1))
      ) {
        setCalls.add(handlerHit.groupAt(1));
      }
    }
    return setCalls;
  }

  /**
   * A put() may write a field of the scanned object unless its receiver is a Map
   * or a record of another object. Patterns without a receiver group always count.
   */
  private Boolean isDynamicWrite(
    String receiver,
    Map<String, String> mapTypesByVariable,
    Set<String> setMapVariables
  ) {
    if (receiver == null) {
      return true;
    }
    String lowerReceiver = receiver.toLowerCase();
    if (setMapVariables.contains(lowerReceiver)) {
      return false;
    }
    String receiverType = mapTypesByVariable.get(lowerReceiver);
    return receiverType == null || receiverType.equalsIgnoreCase(scannedObject);
  }

  private void addDml(
    Result scanResult,
    String target,
    String operation,
    String unitName,
    Integer lineNumber
  ) {
    String source = unitName + ':' + lineNumber;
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
    if (
      scanResult.setDmlKeys.add(
        (target + '|' + action + '|' + source).toLowerCase()
      )
    ) {
      Dml dmlStatement = new Dml();
      dmlStatement.targetObject = target;
      dmlStatement.action = action;
      dmlStatement.source = source;
      dmlStatement.unit = unitName;
      scanResult.listDmls.add(dmlStatement);
    }
  }

  /**
   * Adds the calls of one unit to the next level's class contexts. A class whose name says before or after
   * keeps that context; any other class takes its caller's, and becomes both when callers differ.
   */
  private static Map<String, String> contextsOfCalls(
    Set<String> setCalls,
    String callerContext,
    Map<String, String> mapContextsByClass
  ) {
    for (String className : setCalls) {
      String nameContext = contextFromName(className);
      String context = nameContext != null ? nameContext : callerContext;
      String lowerName = className.toLowerCase();
      String existing = mapContextsByClass.get(lowerName);
      mapContextsByClass.put(
        lowerName,
        existing == null || existing == context ? context : CONTEXT_BOTH
      );
    }
    return mapContextsByClass;
  }

  /** One query per level, up to maxDepth levels. Keys of mapContextsByClass are lower-case class names. */
  private void followClasses(
    Map<String, String> mapContextsByClass,
    Integer level,
    Result scanResult,
    Boolean isFirstLevel
  ) {
    if (level > maxDepth || mapContextsByClass.isEmpty()) {
      return;
    }
    Set<String> setWanted = new Set<String>();
    for (String className : mapContextsByClass.keySet()) {
      if (!scanResult.setScannedUnits.contains(className)) {
        setWanted.add(className);
      } else if (
        scanResult.mapContextsByUnit.get(className) !=
        mapContextsByClass.get(className)
      ) {
        // Reached again from another context: its own writes belong to both.
        scanResult.mapContextsByUnit.put(className, CONTEXT_BOTH);
      }
    }
    if (setWanted.isEmpty()) {
      return;
    }
    Map<String, String> mapBodiesByClassName = new Map<String, String>();
    for (ApexClass apexClass : [
      SELECT Name, Body
      FROM ApexClass
      WHERE Name IN :setWanted AND NamespacePrefix = NULL
      ORDER BY Name
      LIMIT 50
    ]) {
      mapBodiesByClassName.put(apexClass.Name, apexClass.Body);
    }
    for (String className : mapTestBodiesByClassName.keySet()) {
      if (setWanted.contains(className.toLowerCase())) {
        mapBodiesByClassName.put(
          className,
          mapTestBodiesByClassName.get(className)
        );
      }
    }
    List<String> listClassNames = new List<String>(
      mapBodiesByClassName.keySet()
    );
    listClassNames.sort();
    Map<String, String> mapNextLevel = new Map<String, String>();
    for (String className : listClassNames) {
      String lowerName = className.toLowerCase();
      String context = mapContextsByClass.get(lowerName);
      String classBody = mapBodiesByClassName.get(className);
      scanResult.setScannedUnits.add(lowerName);
      scanResult.mapContextsByUnit.put(lowerName, context);
      if (isFirstLevel) {
        scanResult.listHandlers.add(className);
      }
      if (classBody == null || classBody == '(hidden)') {
        continue;
      }
      contextsOfCalls(
        scanUnit(className, classBody, scanResult),
        context,
        mapNextLevel
      );
    }
    followClasses(mapNextLevel, level + 1, scanResult, false);
  }

  /** All matches of one pattern type, run segment by segment so no Matcher hits the regex limit. */
  private List<Hit> hitsOf(
    String patternType,
    List<Integer> listSegmentStarts,
    List<String> listSegments
  ) {
    List<Hit> listHits = new List<Hit>();
    if (!mapPatternsByType.containsKey(patternType)) {
      return listHits;
    }
    for (Pattern bodyPattern : mapPatternsByType.get(patternType)) {
      for (
        Integer segmentIndex = 0;
        segmentIndex < listSegments.size();
        segmentIndex++
      ) {
        Integer segmentOffset = listSegmentStarts[segmentIndex];
        Matcher segmentMatcher = bodyPattern.matcher(
          listSegments[segmentIndex]
        );
        while (segmentMatcher.find()) {
          Hit patternHit = new Hit();
          patternHit.startOffset = segmentOffset + segmentMatcher.start();
          patternHit.endOffset = segmentOffset + segmentMatcher.end();
          for (
            Integer groupIndex = 0;
            groupIndex <= segmentMatcher.groupCount();
            groupIndex++
          ) {
            patternHit.listGroups.add(segmentMatcher.group(groupIndex));
          }
          listHits.add(patternHit);
        }
      }
    }
    return listHits;
  }

  /**
   * @description Splits a body into segments of about SEGMENT_CHARS characters. Each segment ends at a newline
   * after a statement or block end (; { }), so a statement is rarely split. Offsets are kept.
   * @param text the comment-stripped body
   * @return the start offset of each segment, the first being 0
   */
  public static List<Integer> segmentStarts(String text) {
    List<Integer> listStarts = new List<Integer>{ 0 };
    Integer textLength = text.length();
    Integer segmentStart = 0;
    while (textLength - segmentStart > SEGMENT_CHARS) {
      Integer hardLimit = segmentStart + 2 * SEGMENT_CHARS;
      Integer cutAt = -1;
      Integer firstNewline = -1;
      Integer newlineIndex = text.indexOf('\n', segmentStart + SEGMENT_CHARS);
      while (newlineIndex >= 0 && newlineIndex < hardLimit) {
        if (firstNewline < 0) {
          firstNewline = newlineIndex;
        }
        if (endsStatement(text, newlineIndex)) {
          cutAt = newlineIndex + 1;
          break;
        }
        newlineIndex = text.indexOf('\n', newlineIndex + 1);
      }
      if (cutAt < 0) {
        cutAt = firstNewline >= 0
          ? firstNewline + 1
          : Math.min(hardLimit, textLength);
      }
      if (cutAt >= textLength) {
        break;
      }
      listStarts.add(cutAt);
      segmentStart = cutAt;
    }
    return listStarts;
  }

  private static List<String> segmentTexts(
    String text,
    List<Integer> listSegmentStarts
  ) {
    List<String> listSegments = new List<String>();
    for (
      Integer segmentIndex = 0;
      segmentIndex < listSegmentStarts.size();
      segmentIndex++
    ) {
      Integer segmentEnd = segmentIndex + 1 < listSegmentStarts.size()
        ? listSegmentStarts[segmentIndex + 1]
        : text.length();
      listSegments.add(
        text.substring(listSegmentStarts[segmentIndex], segmentEnd)
      );
    }
    return listSegments;
  }

  /** True when the last non-blank character before a newline is ; { or }. */
  private static Boolean endsStatement(String text, Integer newlineIndex) {
    Integer position = newlineIndex - 1;
    while (
      position >= 0 && text.substring(position, position + 1).isWhitespace()
    ) {
      position--;
    }
    if (position < 0) {
      return true;
    }
    String lastChar = text.substring(position, position + 1);
    return lastChar == ';' || lastChar == '{' || lastChar == '}';
  }

  private static String listedLines(List<String> listLines) {
    return (listLines.size() == 1 ? 'line ' : 'lines ') +
      listedItems(listLines);
  }

  private static String listedItems(List<String> listItems) {
    if (listItems.size() <= MAX_LINES_LISTED) {
      return String.join(listItems, ', ');
    }
    List<String> listShown = new List<String>();
    for (Integer itemIndex = 0; itemIndex < MAX_LINES_LISTED; itemIndex++) {
      listShown.add(listItems[itemIndex]);
    }
    return String.join(listShown, ', ') +
      ' and ' +
      (listItems.size() - MAX_LINES_LISTED) +
      ' more';
  }

  /** Text after an assignment up to the semicolon, from the original source. */
  private static String valueAfter(String body, Integer offset) {
    Integer semicolonIndex = body.indexOf(';', offset);
    if (semicolonIndex < 0) {
      return null;
    }
    return AL_Util.trunc(
      body.substring(offset, semicolonIndex).normalizeSpace(),
      255
    );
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
      Integer nextStart = minPositive(
        new List<Integer>{ blockCommentStart, lineCommentStart, stringStart }
      );
      if (nextStart < 0) {
        listOutput.add(body.substring(position));
        break;
      }
      listOutput.add(body.substring(position, nextStart));
      Integer endPosition;
      if (nextStart == stringStart) {
        endPosition = endOfString(body, nextStart + 1);
        Boolean isClosed =
          endPosition - 1 > nextStart &&
          body.substring(endPosition - 1, endPosition) == '\'';
        Integer contentEnd = isClosed ? endPosition - 1 : endPosition;
        listOutput.add(
          '\'' +
            blank(body.substring(nextStart + 1, contentEnd)) +
            (isClosed ? '\'' : '')
        );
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
      while (
        lookBack >= startAt &&
        body.substring(lookBack, lookBack + 1) == '\\'
      ) {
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
