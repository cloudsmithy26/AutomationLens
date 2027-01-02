/**
 * @description Saved scan data and helpers shared by the finding rules.
 */
public with sharing class AL_AnalysisContext {
  public AL_Scan__c scan;
  public String objectApiName;
  public Set<String> setEvents;
  public List<AL_Automation__c> listAutomations = new List<AL_Automation__c>();
  public Map<Id, List<AL_Field_Touch__c>> mapTouchesByAutomationId = new Map<Id, List<AL_Field_Touch__c>>();
  public Map<Id, List<AL_Object_Action__c>> mapActionsByAutomationId = new Map<Id, List<AL_Object_Action__c>>();
  public Map<String, String> mapSeveritiesByRuleCode = new Map<String, String>();
  private String currentRule;

  private static final Pattern EQ_QUOTED = Pattern.compile(
    '([A-Za-z_][A-Za-z0-9_.]*)\\s*(?:=|==|equals)\\s*[\'"]([^\'"]*)[\'"]'
  );
  private static final Pattern EQ_BOOL = Pattern.compile(
    '(?i)([A-Za-z_][A-Za-z0-9_.]*)\\s*(?:=|==|equals)\\s*(true|false)\\b'
  );
  private static final Pattern ISPICKVAL = Pattern.compile(
    '(?i)ISPICKVAL\\s*\\(\\s*([A-Za-z_][A-Za-z0-9_.]*)\\s*,\\s*[\'"]([^\'"]*)[\'"]\\s*\\)'
  );

  /**
   * @description Loads the scan, its automations with their touches and actions, and the rule severities.
   * @param scanId the scan to analyse
   */
  public AL_AnalysisContext(Id scanId) {
    scan = AL_ScanSelector.scanById(scanId);
    if (scan == null) {
      throw new AL_ScanService.ScanException('Scan not found: ' + scanId);
    }
    objectApiName = scan.Object_API_Name__c;
    setEvents = AL_Util.eventSet(scan.Events__c);
    listAutomations = AL_ScanSelector.automationsWithDetails(
      new Set<Id>{ scanId }
    );
    for (AL_Automation__c automation : listAutomations) {
      mapTouchesByAutomationId.put(automation.Id, automation.Field_Touches__r);
      mapActionsByAutomationId.put(automation.Id, automation.Object_Actions__r);
    }
    for (
      AL_Finding_Rule__mdt ruleRecord : AL_Finding_Rule__mdt.getAll().values()
    ) {
      mapSeveritiesByRuleCode.put(
        ruleRecord.Rule_Code__c,
        ruleRecord.Default_Severity__c
      );
    }
  }

  /**
   * @description Sets the rule that newFinding stamps on findings.
   * @param ruleCode the rule code, such as FIELD_OVERWRITE
   */
  public void setRule(String ruleCode) {
    currentRule = ruleCode;
  }

  /**
   * @description Active automations that fire on the event, in execution order.
   * @param event Insert, Update, Delete or Undelete
   * @param includeManaged true to include managed-package automations
   * @return the automations
   */
  public List<AL_Automation__c> automationsFor(
    String event,
    Boolean includeManaged
  ) {
    List<AL_Automation__c> listMatching = new List<AL_Automation__c>();
    for (AL_Automation__c automation : listAutomations) {
      if (
        automation.Is_Active__c &&
        AL_Util.hasEvent(automation.Events__c, event) &&
        (includeManaged || !automation.Is_Managed__c)
      ) {
        listMatching.add(automation);
      }
    }
    return listMatching;
  }

  /**
   * @description Field touches of one automation on the scanned object.
   * @param automation the automation
   * @param access Read or Write
   * @return the matching touches
   */
  public List<AL_Field_Touch__c> touches(
    AL_Automation__c automation,
    String access
  ) {
    List<AL_Field_Touch__c> listMatching = new List<AL_Field_Touch__c>();
    List<AL_Field_Touch__c> listAllTouches = mapTouchesByAutomationId.get(
      automation.Id
    );
    if (listAllTouches == null) {
      return listMatching;
    }
    for (AL_Field_Touch__c fieldTouch : listAllTouches) {
      if (
        fieldTouch.Access__c == access &&
        fieldTouch.Object_API_Name__c != null &&
        fieldTouch.Object_API_Name__c.equalsIgnoreCase(objectApiName)
      ) {
        listMatching.add(fieldTouch);
      }
    }
    return listMatching;
  }

  /**
   * @description DML that one automation does on other objects.
   * @param automation the automation
   * @return the actions; empty when none
   */
  public List<AL_Object_Action__c> actions(AL_Automation__c automation) {
    List<AL_Object_Action__c> listActions = mapActionsByAutomationId.get(
      automation.Id
    );
    return listActions == null ? new List<AL_Object_Action__c>() : listActions;
  }

  /**
   * @description Display label of the automation's phase.
   * @param automation the automation
   * @return the phase label
   */
  public String phaseLabel(AL_Automation__c automation) {
    return AL_Phases.label(automation.Phase__c);
  }

  /**
   * @description An automation name for a finding's one-line message, in double quotes.
   * @param name the automation label
   * @return the name in double quotes
   */
  public static String quoted(String name) {
    return '"' + name + '"';
  }

  /**
   * @description An automation name for a finding's detail, marked bold (**name**). The findings tab and the
   * dossier show it in bold.
   * @param name the automation label
   * @return the name between ** markers
   */
  public static String bold(String name) {
    return '**' + name + '**';
  }

  /**
   * @description Stable identity of an automation across scans (Ids change on every scan).
   * @param automation the automation; null gives an empty key
   * @return type, developer name and phase joined by |
   */
  public static String automationKey(AL_Automation__c automation) {
    return automation == null
      ? ''
      : automation.Type__c +
        '|' +
        automation.Developer_Name__c +
        '|' +
        automation.Phase__c;
  }

  /**
   * @description Builds a finding for the current rule, with severity capping and a stable fingerprint.
   * @param primary the main automation
   * @param secondary the other automation involved, or null
   * @param field the field involved, or null
   * @param event the event, or null
   * @param message the one-line summary
   * @param detail the explanation and fix
   * @param isLikely true when based on best-effort Apex parsing; Critical is lowered to Warning
   * @return the unsaved finding
   */
  public AL_Finding__c newFinding(
    AL_Automation__c primary,
    AL_Automation__c secondary,
    String field,
    String event,
    String message,
    String detail,
    Boolean isLikely
  ) {
    String severity = mapSeveritiesByRuleCode.containsKey(currentRule)
      ? mapSeveritiesByRuleCode.get(currentRule)
      : 'Warning';
    if (isLikely && severity == 'Critical') {
      severity = 'Warning';
    }
    String fingerprint = AL_Util.hash(
      currentRule +
        '|' +
        automationKey(primary) +
        '|' +
        automationKey(secondary) +
        '|' +
        (field == null ? '' : field.toLowerCase()) +
        '|' +
        (event == null ? '' : event)
    );
    return new AL_Finding__c(
      Scan__c = scan.Id,
      Rule_Code__c = currentRule,
      Severity__c = severity,
      Field_API_Name__c = AL_Util.trunc(field, 255),
      Event__c = AL_Util.trunc(event, 40),
      Primary_Automation__c = primary?.Id,
      Secondary_Automation__c = secondary?.Id,
      Message__c = AL_Util.trunc(message, 255),
      Detail__c = AL_Util.trunc(detail, 32000),
      Status__c = 'New',
      Fingerprint__c = fingerprint.left(80)
    );
  }

  /**
   * @description True when both entry conditions are plain AND conditions that test the same picklist or
   * checkbox for different values. Anything more complex is treated as "may overlap".
   * @param firstAutomation one automation
   * @param secondAutomation the other automation
   * @return true when they cannot both run on the same save
   */
  public Boolean mutuallyExclusive(
    AL_Automation__c firstAutomation,
    AL_Automation__c secondAutomation
  ) {
    Map<String, String> mapFirstValuesByField = equalities(
      firstAutomation.Entry_Condition__c
    );
    Map<String, String> mapSecondValuesByField = equalities(
      secondAutomation.Entry_Condition__c
    );
    for (String field : mapFirstValuesByField.keySet()) {
      if (
        !mapSecondValuesByField.containsKey(field) ||
        mapFirstValuesByField.get(field) == mapSecondValuesByField.get(field)
      ) {
        continue;
      }
      Schema.DisplayType fieldType = AL_Schema.fieldType(objectApiName, field);
      if (
        fieldType == Schema.DisplayType.PICKLIST ||
        fieldType == Schema.DisplayType.BOOLEAN
      ) {
        if (
          !mapFirstValuesByField.get(field)
            .equals(mapSecondValuesByField.get(field))
        ) {
          return true;
        }
      }
    }
    return false;
  }

  @TestVisible
  private static Map<String, String> equalities(String condition) {
    Map<String, String> mapValuesByField = new Map<String, String>();
    if (String.isBlank(condition)) {
      return mapValuesByField;
    }
    String upperCondition = condition.toUpperCase();
    if (
      upperCondition.contains(' OR ') ||
      upperCondition.contains('OR(') ||
      upperCondition.contains('||') ||
      upperCondition.contains('CUSTOM LOGIC') ||
      upperCondition.contains('\n')
    ) {
      return mapValuesByField;
    }
    for (
      Pattern conditionPattern : new List<Pattern>{
        EQ_QUOTED,
        EQ_BOOL,
        ISPICKVAL
      }
    ) {
      Matcher conditionMatcher = conditionPattern.matcher(condition);
      while (conditionMatcher.find()) {
        String field = conditionMatcher.group(1);
        if (field.toLowerCase().startsWith('$record.')) {
          field = field.substring(8);
        }
        mapValuesByField.put(
          field.toLowerCase(),
          conditionMatcher.group(2).toLowerCase()
        );
      }
    }
    return mapValuesByField;
  }
}
