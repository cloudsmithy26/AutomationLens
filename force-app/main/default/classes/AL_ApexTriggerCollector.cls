/**
 * Apex triggers. Events come from the Usage* flags (Certain); field writes and DML come from
 * AL_ApexScanner on the trigger and its handler classes (Likely). No callouts: ApexTrigger and ApexClass are read with SOQL.
 */
public with sharing class AL_ApexTriggerCollector implements AL_Collector {
    public static final String TYPE_TRIGGER = 'Apex Trigger';

    public List<AL_SourceItem> collect(String objectApiName) {
        Set<String> tableIds = AL_Schema.tableEnumOrIds(objectApiName);
        List<AL_SourceItem> items = new List<AL_SourceItem>();
        for (ApexTrigger t : [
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
            WHERE TableEnumOrId IN :tableIds
            ORDER BY Name
        ]) {
            AL_SourceItem item = new AL_SourceItem(TYPE_TRIGGER, t.Id, t.Name, t.Name);
            item.namespace = t.NamespacePrefix;
            item.isActive = t.Status == 'Active';
            item.lastModified = t.LastModifiedDate;
            item.lastModifiedBy = t.LastModifiedBy?.Name;
            Set<String> before = new Set<String>();
            Set<String> after = new Set<String>();
            if (t.UsageBeforeInsert) {
                before.add('Insert');
            }
            if (t.UsageBeforeUpdate) {
                before.add('Update');
            }
            if (t.UsageBeforeDelete) {
                before.add('Delete');
            }
            if (t.UsageAfterInsert) {
                after.add('Insert');
            }
            if (t.UsageAfterUpdate) {
                after.add('Update');
            }
            if (t.UsageAfterDelete) {
                after.add('Delete');
            }
            if (t.UsageAfterUndelete) {
                after.add('Undelete');
            }
            item.put('beforeEvents', AL_Util.eventsString(before)).put('afterEvents', AL_Util.eventsString(after));
            items.add(item);
        }
        return items;
    }

    public AL_ParseResult parse(AL_SourceItem item) {
        AL_ParseResult result = new AL_ParseResult();
        List<ApexTrigger> rows = [SELECT Id, Body FROM ApexTrigger WHERE Id = :item.sourceId LIMIT 1];
        String body = rows.isEmpty() ? null : rows[0].Body;
        item.isManaged = String.isNotBlank(item.namespace) && (body == null || body == '(hidden)');

        AL_ParseResult.Entry beforeEntry;
        AL_ParseResult.Entry afterEntry;
        if (String.isNotBlank(item.attr('beforeEvents'))) {
            beforeEntry = result.add(row(item, AL_Phases.BEFORE_TRIGGER, item.attr('beforeEvents'), 'before'));
        }
        if (String.isNotBlank(item.attr('afterEvents'))) {
            afterEntry = result.add(row(item, AL_Phases.AFTER_TRIGGER, item.attr('afterEvents'), 'after'));
        }
        if (item.isManaged) {
            for (AL_ParseResult.Entry e : result.entries) {
                e.automation.Parse_Confidence__c = 'Not parsed';
                e.note('Managed package (' + item.namespace + '): source is hidden.');
            }
            return result;
        }

        AL_ApexScanner.Result scan = new AL_ApexScanner(item.objectApiName).scanTrigger(item.developerName, body);
        // Writes to Trigger.new only stick in before triggers; DML usually lives in after triggers.
        AL_ParseResult.Entry writeTarget = beforeEntry != null ? beforeEntry : afterEntry;
        AL_ParseResult.Entry dmlTarget = afterEntry != null ? afterEntry : beforeEntry;
        if (writeTarget == null) {
            return result;
        }
        for (AL_ApexScanner.Write w : scan.writes) {
            writeTarget.touch(item.objectApiName, w.field, 'Write', 'Likely', w.source, w.value, w.unknown);
            if (w.unknown) {
                writeTarget.note('Unknown field ' + w.field + ' at ' + w.source);
            }
        }
        for (AL_ApexScanner.Dml d : scan.dmls) {
            dmlTarget.action(d.targetObject, d.action, 'Likely', d.source);
        }
        String handlers = String.join(scan.handlers, ', ');
        Boolean notParsed = scan.writes.isEmpty() && scan.dmls.isEmpty() && (scan.dynamic || body == null || body.length() > AL_Settings.maxApexChars());
        for (AL_ParseResult.Entry e : result.entries) {
            e.automation.Handler_Class__c = AL_Util.trunc(handlers, 255);
            e.automation.Parse_Confidence__c = notParsed ? 'Not parsed' : 'Likely';
            for (String n : scan.notes) {
                e.note(n);
            }
        }
        if (beforeEntry != null && afterEntry != null) {
            afterEntry.note('Field writes found in this trigger and its handlers are shown on the before row.');
        }
        return result;
    }

    private AL_Automation__c row(AL_SourceItem item, String phase, String events, String suffix) {
        AL_Automation__c a = item.newAutomation();
        a.Name = AL_Util.trunc(item.label + ' (' + suffix + ')', 80);
        a.Label__c = AL_Util.trunc(item.label + ' (' + suffix + ')', 255);
        a.Events__c = events;
        AL_Phases.apply(a, phase);
        a.Entry_Condition__c = 'Trigger context: ' + suffix + ' ' + events.replace(';', ', ').toLowerCase();
        a.Setup_URL__c = AL_Util.baseUrl() + '/lightning/setup/ApexTriggers/page?address=%2F' + item.sourceId;
        return a;
    }
}
