/**
 * @description Best-effort scan of Apex source with the regexes in AL_Apex_Pattern__mdt.
 * Comments and string contents are blanked first (keeping offsets so line numbers stay right),
 * then field assignments on variables typed as the scanned object and DML on typed variables are found.
 * Handler classes are followed up to AL_Setting__mdt.Apex_Follow_Depth levels, one query per level.
 * Each class gets a trigger context (before, after or both) from its name or from the classes that call it.
 * put() calls are resolved when the field name is a string literal, a String constant or an Object.Field token.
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
  private static final Integer MAX_PUT_VALUE_CHARS = 2000;
  private static final Set<String> TRIGGER_RECORD_NAMES = new Set<String>{
    'new',
    'newmap',
    'old',
    'oldmap'
  };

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
   * @description One class reached below the handler classes, with the units that call it.
   */
  public class Reference {
    public String className;
    public List<String> listCallers = new List<String>();

    /**
     * @description The class name with its callers, for display.
     * @return for example "OppHelper (used by OppAfterHandler)"
     */
    public String describe() {
      return listCallers.isEmpty()
        ? className
        : className + ' (used by ' + String.join(listCallers, ', ') + ')';
    }
  }

  /**
   * @description Everything found in a trigger and the classes it calls.
   */
  public class Result {
    public List<Write> listWrites = new List<Write>();
    public List<Dml> listDmls = new List<Dml>();
    public List<String> listHandlers = new List<String>();
    public List<Reference> listReferences = new List<Reference>();
    public List<Note> listNotes = new List<Note>();
    public Boolean isDynamic = false;
    public Set<String> setScannedUnits = new Set<String>();
    public Map<String, String> mapContextsByUnit = new Map<String, String>();
    private Set<String> setWriteKeys = new Set<String>();
    private Set<String> setDmlKeys = new Set<String>();
    private Map<String, List<String>> mapCallersByClass = new Map<String, List<String>>();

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

    private void addCallers(String callerName, Set<String> setCalls) {
      for (String calledName : setCalls) {
        String lowerName = calledName.toLowerCase();
        if (lowerName == callerName.toLowerCase()) {
          continue;
        }
        if (!mapCallersByClass.containsKey(lowerName)) {
          mapCallersByClass.put(lowerName, new List<String>());
        }
        List<String> listCallers = mapCallersByClass.get(lowerName);
        if (!listCallers.contains(callerName)) {
          listCallers.add(callerName);
        }
      }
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
    List<Integer> listGroupStarts = new List<Integer>();
    List<Integer> listGroupEnds = new List<Integer>();

    String groupAt(Integer groupIndex) {
      return groupIndex < listGroups.size() ? listGroups[groupIndex] : null;
    }

    Integer groupStart(Integer groupIndex) {
      return groupIndex < listGroupStarts.size()
        ? listGroupStarts[groupIndex]
        : -1;
    }

    Integer groupEnd(Integer groupIndex) {
      return groupIndex < listGroupEnds.size() ? listGroupEnds[groupIndex] : -1;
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
    scanResult.addCallers(triggerName, setFirstLevelCalls);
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
    Map<String, String> mapValueTypesByMapVariable = new Map<String, String>();
    for (Hit mapHit : hitsOf('MAP_VAR', listSegmentStarts, listSegments)) {
      if (mapHit.groupAt(1) != null) {
        String mapVariable = mapHit.groupAt(1).toLowerCase();
        setMapVariables.add(mapVariable);
        mapValueTypesByMapVariable.put(
          mapVariable,
          mapValueType(mapHit.groupAt(0))
        );
      }
    }
    Map<String, Set<String>> mapValuesByConstant = new Map<String, Set<String>>();
    for (
      Hit constantHit : hitsOf('STRING_CONST', listSegmentStarts, listSegments)
    ) {
      String constantName = constantHit.groupAt(1);
      String literal = literalAt(body, constantHit.endOffset - 1);
      if (constantName == null || literal == null) {
        continue;
      }
      String lowerName = constantName.toLowerCase();
      if (!mapValuesByConstant.containsKey(lowerName)) {
        mapValuesByConstant.put(lowerName, new Set<String>());
      }
      mapValuesByConstant.get(lowerName).add(literal);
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
      addWrite(
        scanResult,
        unitName,
        assignHit.groupAt(2),
        lineOf(listLineStarts, assignHit.startOffset),
        valueAfter(body, assignHit.endOffset)
      );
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

    TypeLookup typeLookup = new TypeLookup();
    typeLookup.mapTypesByVariable = mapTypesByVariable;
    typeLookup.setGenericVariables = setGenericVariables;
    typeLookup.setMapVariables = setMapVariables;
    typeLookup.mapValueTypesByMapVariable = mapValueTypesByMapVariable;
    List<String> listUnresolvedPuts = new List<String>();
    for (Hit dynamicHit : hitsOf('DYNAMIC', listSegmentStarts, listSegments)) {
      String receiverType = putReceiverType(dynamicHit, typeLookup);
      if (receiverType == NOT_A_RECORD) {
        continue;
      }
      Integer lineNumber = lineOf(listLineStarts, dynamicHit.startOffset);
      Integer argumentEnd = dynamicHit.groupEnd(3);
      Integer commaIndex = argumentEnd < 0
        ? -1
        : nextNonBlank(cleanBody, argumentEnd);
      Boolean isSimpleArgument =
        commaIndex >= 0 &&
        cleanBody.substring(commaIndex, commaIndex + 1) == ',';
      String field = isSimpleArgument
        ? resolvePutField(
            body,
            dynamicHit.groupAt(3),
            dynamicHit.groupStart(3),
            mapValuesByConstant
          )
        : null;
      if (field != null) {
        Boolean isScannedRecord = receiverType != null;
        if (
          isScannedRecord ||
          AL_Schema.canonicalField(scannedObject, field) != null
        ) {
          addWrite(
            scanResult,
            unitName,
            field,
            lineNumber,
            putValue(body, cleanBody, commaIndex)
          );
        }
        continue;
      }
      String argumentText = dynamicHit.groupAt(3) == null
        ? ''
        : dynamicHit.groupAt(3).trim();
      listUnresolvedPuts.add(
        'line ' +
          lineNumber +
          (String.isBlank(argumentText) || !isSimpleArgument
            ? ''
            : ' (' + argumentText + ')')
      );
    }
    if (!listUnresolvedPuts.isEmpty()) {
      scanResult.isDynamic = true;
      scanResult.addNote(
        unitName,
        'Dynamic field write (put) in ' +
          unitName +
          ': ' +
          listedItems(listUnresolvedPuts) +
          '. The field name is computed at run time, so the field written could not be resolved.'
      );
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

  /** Marks a put() receiver that is a Map or a record of another object. */
  private static final String NOT_A_RECORD = '#not-a-record';

  /** The variable types of one unit, used to decide what a put() is called on. */
  private class TypeLookup {
    Map<String, String> mapTypesByVariable;
    Set<String> setGenericVariables;
    Set<String> setMapVariables;
    Map<String, String> mapValueTypesByMapVariable;
  }

  /**
   * What a put() is called on. Group 1 of the DYNAMIC pattern is the receiver and group 2 an optional
   * accessor (.get(...) or [...]). Returns the scanned object for its records, null when the type is unknown
   * or generic (it may still be a record of the scanned object), and NOT_A_RECORD for a Map or a record of
   * another object.
   */
  private String putReceiverType(Hit dynamicHit, TypeLookup typeLookup) {
    String receiver = dynamicHit.groupAt(1);
    if (receiver == null) {
      return null;
    }
    String lowerReceiver = receiver.toLowerCase();
    String elementType;
    if (dynamicHit.groupAt(2) == null) {
      if (typeLookup.setMapVariables.contains(lowerReceiver)) {
        return NOT_A_RECORD;
      }
      elementType = typeLookup.mapTypesByVariable.get(lowerReceiver);
    } else if (
      typeLookup.mapValueTypesByMapVariable.containsKey(lowerReceiver)
    ) {
      String valueType = typeLookup.mapValueTypesByMapVariable.get(
        lowerReceiver
      );
      if (valueType == null || valueType.equalsIgnoreCase('SObject')) {
        return null;
      }
      if (!AL_Schema.isSObjectType(valueType)) {
        return NOT_A_RECORD;
      }
      elementType = AL_Schema.canonicalObject(valueType);
    } else if (TRIGGER_RECORD_NAMES.contains(lowerReceiver)) {
      elementType = scannedObject;
    } else {
      elementType = typeLookup.mapTypesByVariable.get(lowerReceiver);
    }
    if (elementType == null) {
      return null;
    }
    return elementType.equalsIgnoreCase(scannedObject)
      ? scannedObject
      : NOT_A_RECORD;
  }

  /**
   * The field a put() writes: a string literal, a String constant with a single value in this unit,
   * or an Object.Field token of the scanned object. Null when it is computed at run time.
   */
  private String resolvePutField(
    String body,
    String argument,
    Integer argumentStart,
    Map<String, Set<String>> mapValuesByConstant
  ) {
    if (argument == null || argumentStart < 0) {
      return null;
    }
    String trimmed = argument.trim();
    if (trimmed.startsWith('\'')) {
      String literal = literalAt(body, body.indexOf('\'', argumentStart));
      return isIdentifier(literal) ? literal : null;
    }
    if (isIdentifier(trimmed)) {
      Set<String> setValues = mapValuesByConstant.get(trimmed.toLowerCase());
      if (setValues != null && setValues.size() == 1) {
        String constantValue = new List<String>(setValues)[0];
        return isIdentifier(constantValue) ? constantValue : null;
      }
      return null;
    }
    List<String> listParts = trimmed.replaceAll('\\s', '').split('\\.');
    if (
      listParts.size() == 3 &&
      listParts[0].equalsIgnoreCase('Schema') &&
      listParts[1].equalsIgnoreCase(scannedObject)
    ) {
      return listParts[2];
    }
    if (
      listParts.size() == 2 &&
      listParts[0].equalsIgnoreCase(scannedObject) &&
      isIdentifier(listParts[1])
    ) {
      return listParts[1];
    }
    return null;
  }

  private void addWrite(
    Result scanResult,
    String unitName,
    String field,
    Integer lineNumber,
    String value
  ) {
    String source = unitName + ':' + lineNumber;
    if (!scanResult.setWriteKeys.add((field + '|' + source).toLowerCase())) {
      return;
    }
    String canonical = AL_Schema.canonicalField(scannedObject, field);
    Write fieldWrite = new Write();
    fieldWrite.field = canonical == null ? field : canonical;
    fieldWrite.unknown = canonical == null;
    fieldWrite.source = source;
    fieldWrite.unit = unitName;
    fieldWrite.value = value;
    scanResult.listWrites.add(fieldWrite);
  }

  /** Value type of a Map declaration such as "Map<Id, Opportunity> mapX": the text after the top-level comma. */
  private static String mapValueType(String declaration) {
    if (declaration == null) {
      return null;
    }
    Integer openIndex = declaration.indexOf('<');
    Integer closeIndex = declaration.lastIndexOf('>');
    if (openIndex < 0 || closeIndex <= openIndex) {
      return null;
    }
    String generics = declaration.substring(openIndex + 1, closeIndex);
    Integer depth = 0;
    for (Integer charIndex = 0; charIndex < generics.length(); charIndex++) {
      String character = generics.substring(charIndex, charIndex + 1);
      if (character == '<') {
        depth++;
      } else if (character == '>') {
        depth--;
      } else if (character == ',' && depth == 0) {
        return generics.substring(charIndex + 1).trim();
      }
    }
    return null;
  }

  /** The contents of the string literal whose opening quote is at quoteIndex, from the original source. */
  private static String literalAt(String body, Integer quoteIndex) {
    if (
      quoteIndex < 0 ||
      quoteIndex >= body.length() ||
      body.substring(quoteIndex, quoteIndex + 1) != '\''
    ) {
      return null;
    }
    Integer endPosition = endOfString(body, quoteIndex + 1);
    if (
      endPosition - 1 <= quoteIndex ||
      body.substring(endPosition - 1, endPosition) != '\''
    ) {
      return null;
    }
    return body.substring(quoteIndex + 1, endPosition - 1).trim();
  }

  /** The value argument of a put(): from the comma after the field name to the closing parenthesis. */
  private static String putValue(
    String body,
    String cleanBody,
    Integer commaIndex
  ) {
    Integer depth = 0;
    Integer limitIndex = Math.min(
      cleanBody.length(),
      commaIndex + MAX_PUT_VALUE_CHARS
    );
    for (
      Integer charIndex = commaIndex + 1; charIndex < limitIndex; charIndex++
    ) {
      String character = cleanBody.substring(charIndex, charIndex + 1);
      if (character == '(' || character == '{' || character == '[') {
        depth++;
      } else if (character == ')' || character == '}' || character == ']') {
        if (depth == 0) {
          return AL_Util.trunc(
            body.substring(commaIndex + 1, charIndex).normalizeSpace(),
            255
          );
        }
        depth--;
      } else if (character == ';') {
        break;
      }
    }
    return null;
  }

  private static Integer nextNonBlank(String text, Integer fromIndex) {
    Integer position = fromIndex;
    while (
      position < text.length() &&
      text.substring(position, position + 1).isWhitespace()
    ) {
      position++;
    }
    return position < text.length() ? position : -1;
  }

  private static Boolean isIdentifier(String text) {
    return text != null && Pattern.matches('[A-Za-z_][A-Za-z0-9_]*', text);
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
      } else {
        Reference classReference = new Reference();
        classReference.className = className;
        List<String> listCallers = scanResult.mapCallersByClass.get(lowerName);
        if (listCallers != null) {
          classReference.listCallers.addAll(listCallers);
        }
        scanResult.listReferences.add(classReference);
      }
      if (classBody == null || classBody == '(hidden)') {
        continue;
      }
      Set<String> setCalls = scanUnit(className, classBody, scanResult);
      scanResult.addCallers(className, setCalls);
      contextsOfCalls(setCalls, context, mapNextLevel);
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
            String groupText = segmentMatcher.group(groupIndex);
            patternHit.listGroups.add(groupText);
            patternHit.listGroupStarts.add(
              groupText == null
                ? -1
                : segmentOffset + segmentMatcher.start(groupIndex)
            );
            patternHit.listGroupEnds.add(
              groupText == null
                ? -1
                : segmentOffset + segmentMatcher.end(groupIndex)
            );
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
