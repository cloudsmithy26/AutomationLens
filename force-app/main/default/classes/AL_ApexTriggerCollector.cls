/**
 * @description Apex triggers. Events come from the Usage* flags (Certain); field writes and DML come from
 * AL_ApexScanner on the trigger and its handler classes (Likely). Handler classes whose name says Before or After
 * (and the classes they call) are shown on that row only. No callouts: ApexTrigger and ApexClass are read with SOQL.
 */
public with sharing class AL_ApexTriggerCollector implements AL_Collector {
  public static final String TYPE_TRIGGER = 'Apex Trigger';

  /** Trigger bodies for the object being parsed, loaded once per transaction. */
  @TestVisible
  private static Map<Id, String> mapBodiesByTriggerId;

  /**
   * @description Lists the object's triggers with their before and after events.
   * @param objectApiName API name of the scanned object
   * @return one source item per trigger
   */
  public List<AL_SourceItem> collect(String objectApiName) {
    Set<String> setTableIds = AL_Schema.tableEnumOrIds(objectApiName);
    List<AL_SourceItem> listItems = new List<AL_SourceItem>();
    // Setup metadata is read in system mode: scanning is gated by the AutomationLens permission sets.
    for (ApexTrigger apexTrigger : [
      SELECT
        Id,
        Name,
        NamespacePrefix,
        Status,
        UsageBeforeInsert,
        UsageAfterInsert,
        UsageBeforeUpdate,
        UsageAfterUpdate,
        UsageBeforeDelete,
        UsageAfterDelete,
        UsageAfterUndelete,
        LastModifiedDate,
        LastModifiedBy.Name
      FROM ApexTrigger
      WHERE TableEnumOrId IN :setTableIds
      ORDER BY Name
    ]) {
      AL_SourceItem sourceItem = new AL_SourceItem(
        TYPE_TRIGGER,
        apexTrigger.Id,
        apexTrigger.Name,
        apexTrigger.Name
      );
      sourceItem.namespace = apexTrigger.NamespacePrefix;
      sourceItem.isActive = apexTrigger.Status == 'Active';
      sourceItem.lastModified = apexTrigger.LastModifiedDate;
      sourceItem.lastModifiedBy = apexTrigger.LastModifiedBy?.Name;
      Set<String> setBeforeEvents = new Set<String>();
      Set<String> setAfterEvents = new Set<String>();
      if (apexTrigger.UsageBeforeInsert) {
        setBeforeEvents.add('Insert');
      }
      if (apexTrigger.UsageBeforeUpdate) {
        setBeforeEvents.add('Update');
      }
      if (apexTrigger.UsageBeforeDelete) {
        setBeforeEvents.add('Delete');
      }
      if (apexTrigger.UsageAfterInsert) {
        setAfterEvents.add('Insert');
      }
      if (apexTrigger.UsageAfterUpdate) {
        setAfterEvents.add('Update');
      }
      if (apexTrigger.UsageAfterDelete) {
        setAfterEvents.add('Delete');
      }
      if (apexTrigger.UsageAfterUndelete) {
        setAfterEvents.add('Undelete');
      }
      sourceItem.put('beforeEvents', AL_Util.eventsString(setBeforeEvents))
        .put('afterEvents', AL_Util.eventsString(setAfterEvents));
      listItems.add(sourceItem);
    }
    return listItems;
  }

  /**
   * @description Scans one trigger and its handler classes. Returns a before row and an after row when the
   * trigger has both.
   * @param sourceItem the trigger found by collect()
   * @return the automation rows with their Likely writes and DML
   */
  public AL_ParseResult parse(AL_SourceItem sourceItem) {
    AL_ParseResult result = new AL_ParseResult();
    String body = triggerBody(sourceItem);
    sourceItem.isManaged =
      String.isNotBlank(sourceItem.namespace) &&
      (body == null ||
      body == '(hidden)');

    AL_ParseResult.Entry beforeEntry;
    AL_ParseResult.Entry afterEntry;
    if (String.isNotBlank(sourceItem.attr('beforeEvents'))) {
      beforeEntry = result.add(
        row(
          sourceItem,
          AL_Phases.BEFORE_TRIGGER,
          sourceItem.attr('beforeEvents'),
          'before'
        )
      );
    }
    if (String.isNotBlank(sourceItem.attr('afterEvents'))) {
      afterEntry = result.add(
        row(
          sourceItem,
          AL_Phases.AFTER_TRIGGER,
          sourceItem.attr('afterEvents'),
          'after'
        )
      );
    }
    if (sourceItem.isManaged) {
      for (AL_ParseResult.Entry entry : result.listEntries) {
        entry.automation.Parse_Confidence__c = 'Not parsed';
        entry.note(
          'Managed package (' + sourceItem.namespace + '): source is hidden.'
        );
      }
      return result;
    }

    AL_ApexScanner.Result scanResult = new AL_ApexScanner(
        sourceItem.objectApiName
      )
      .scanTrigger(sourceItem.developerName, body);
    if (beforeEntry == null && afterEntry == null) {
      return result;
    }
    // Each unit has a context (from its class name or its callers). Writes in shared code go to the before
    // row, because writes to Trigger.new only stick there; DML in shared code goes to the after row.
    Boolean hasSharedWriteOnBefore = false;
    for (AL_ApexScanner.Write fieldWrite : scanResult.listWrites) {
      String context = scanResult.contextOf(fieldWrite.unit);
      AL_ParseResult.Entry writeTarget = entryFor(
        context,
        beforeEntry,
        afterEntry,
        true
      );
      hasSharedWriteOnBefore |=
        context == AL_ApexScanner.CONTEXT_BOTH &&
        writeTarget === beforeEntry;
      writeTarget.touch(
        sourceItem.objectApiName,
        fieldWrite.field,
        'Write',
        'Likely',
        fieldWrite.source,
        fieldWrite.value,
        fieldWrite.unknown
      );
      if (fieldWrite.unknown) {
        writeTarget.note(
          'Unknown field ' + fieldWrite.field + ' at ' + fieldWrite.source
        );
      }
    }
    for (AL_ApexScanner.Dml dmlStatement : scanResult.listDmls) {
      entryFor(
          scanResult.contextOf(dmlStatement.unit),
          beforeEntry,
          afterEntry,
          false
        )
        .action(
          dmlStatement.targetObject,
          dmlStatement.action,
          'Likely',
          dmlStatement.source
        );
    }
    for (AL_ApexScanner.Note scanNote : scanResult.listNotes) {
      for (
        AL_ParseResult.Entry entry : entriesFor(
          scanResult.contextOf(scanNote.unit),
          beforeEntry,
          afterEntry
        )
      ) {
        entry.note(scanNote.text);
      }
    }
    List<String> listBeforeHandlers = new List<String>();
    List<String> listAfterHandlers = new List<String>();
    for (String handlerName : scanResult.listHandlers) {
      for (
        AL_ParseResult.Entry entry : entriesFor(
          scanResult.contextOf(handlerName),
          beforeEntry,
          afterEntry
        )
      ) {
        (entry === beforeEntry ? listBeforeHandlers : listAfterHandlers)
          .add(handlerName);
      }
    }
    List<String> listBeforeReferences = new List<String>();
    List<String> listAfterReferences = new List<String>();
    for (AL_ApexScanner.Reference classReference : scanResult.listReferences) {
      for (
        AL_ParseResult.Entry entry : entriesFor(
          scanResult.contextOf(classReference.className),
          beforeEntry,
          afterEntry
        )
      ) {
        (entry === beforeEntry ? listBeforeReferences : listAfterReferences)
          .add(classReference.describe());
      }
    }
    if (beforeEntry != null) {
      beforeEntry.automation.Handler_Class__c = AL_Util.trunc(
        String.join(listBeforeHandlers, ', '),
        255
      );
      beforeEntry.automation.Referenced_Classes__c = AL_Util.trunc(
        String.join(listBeforeReferences, '\n'),
        32768
      );
    }
    if (afterEntry != null) {
      afterEntry.automation.Handler_Class__c = AL_Util.trunc(
        String.join(listAfterHandlers, ', '),
        255
      );
      afterEntry.automation.Referenced_Classes__c = AL_Util.trunc(
        String.join(listAfterReferences, '\n'),
        32768
      );
    }
    Boolean isNotParsed =
      scanResult.listWrites.isEmpty() &&
      scanResult.listDmls.isEmpty() &&
      (scanResult.isDynamic ||
      body == null ||
      body.length() > AL_Settings.maxApexChars());
    for (AL_ParseResult.Entry entry : result.listEntries) {
      entry.automation.Parse_Confidence__c = isNotParsed
        ? 'Not parsed'
        : 'Likely';
    }
    if (hasSharedWriteOnBefore && afterEntry != null) {
      afterEntry.note(
        'Field writes in code shared by the before and after contexts are shown on the before row.'
      );
    }
    return result;
  }

  /** The row for one context. Shared code goes to the preferred row; a missing row falls back to the other. */
  private static AL_ParseResult.Entry entryFor(
    String context,
    AL_ParseResult.Entry beforeEntry,
    AL_ParseResult.Entry afterEntry,
    Boolean preferBefore
  ) {
    Boolean wantsBefore = context == AL_ApexScanner.CONTEXT_BOTH
      ? preferBefore
      : context == AL_ApexScanner.CONTEXT_BEFORE;
    if (wantsBefore) {
      return beforeEntry != null ? beforeEntry : afterEntry;
    }
    return afterEntry != null ? afterEntry : beforeEntry;
  }

  /** The rows a note or handler applies to: both rows for shared code, otherwise the row of its context. */
  private static List<AL_ParseResult.Entry> entriesFor(
    String context,
    AL_ParseResult.Entry beforeEntry,
    AL_ParseResult.Entry afterEntry
  ) {
    List<AL_ParseResult.Entry> listEntries = new List<AL_ParseResult.Entry>();
    if (context == AL_ApexScanner.CONTEXT_BOTH) {
      if (beforeEntry != null) {
        listEntries.add(beforeEntry);
      }
      if (afterEntry != null) {
        listEntries.add(afterEntry);
      }
    } else {
      listEntries.add(entryFor(context, beforeEntry, afterEntry, true));
    }
    return listEntries;
  }

  /** Body of one trigger. The first call loads every trigger of the object, so parsing a batch is one query. */
  private static String triggerBody(AL_SourceItem sourceItem) {
    if (
      mapBodiesByTriggerId == null ||
      !mapBodiesByTriggerId.containsKey(sourceItem.sourceId)
    ) {
      mapBodiesByTriggerId = new Map<Id, String>();
      Set<String> setTableIds = AL_Schema.tableEnumOrIds(
        sourceItem.objectApiName
      );
      for (ApexTrigger apexTrigger : [
        SELECT Id, Body
        FROM ApexTrigger
        WHERE TableEnumOrId IN :setTableIds OR Id = :sourceItem.sourceId
      ]) {
        mapBodiesByTriggerId.put(apexTrigger.Id, apexTrigger.Body);
      }
    }
    return mapBodiesByTriggerId.get(sourceItem.sourceId);
  }

  private AL_Automation__c row(
    AL_SourceItem sourceItem,
    String phase,
    String events,
    String contextName
  ) {
    AL_Automation__c automation = sourceItem.newAutomation();
    automation.Name = AL_Util.trunc(
      sourceItem.label + ' (' + contextName + ')',
      80
    );
    automation.Label__c = AL_Util.trunc(
      sourceItem.label + ' (' + contextName + ')',
      255
    );
    automation.Events__c = events;
    AL_Phases.apply(automation, phase);
    automation.Entry_Condition__c =
      'Trigger context: ' +
      contextName +
      ' ' +
      events.replace(';', ', ').toLowerCase();
    automation.Setup_URL__c =
      AL_Util.baseUrl() +
      '/lightning/setup/ApexTriggers/page?address=%2F' +
      sourceItem.sourceId;
    return automation;
  }
}
