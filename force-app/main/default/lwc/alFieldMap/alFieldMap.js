import { LightningElement, api, wire } from 'lwc';
import getFieldMap from '@salesforce/apex/AL_WorkbenchController.getFieldMap';
import getTouchedFields from '@salesforce/apex/AL_WorkbenchController.getTouchedFields';
import { reduceErrors } from 'c/alUtils';

const DEBOUNCE_MS = 300;

export default class AlFieldMap extends LightningElement {
    @api scanId;
    searchTerm = '';
    queryTerm = '';
    writesOnly = false;
    rows = [];
    fields = [];
    error;
    loaded = false;
    timer;

    @wire(getTouchedFields, { scanId: '$scanId' })
    wiredFields({ data, error }) {
        if (data) {
            this.fields = data;
        } else if (error) {
            this.error = reduceErrors(error);
        }
    }

    @wire(getFieldMap, { scanId: '$scanId', fieldName: '$queryTerm' })
    wiredMap({ data, error }) {
        if (data) {
            this.rows = data;
            this.error = undefined;
            this.loaded = true;
        } else if (error) {
            this.error = reduceErrors(error);
        }
    }

    get writtenFields() {
        const current = (this.queryTerm || '').toLowerCase();
        return this.fields.map((name) => ({
            name,
            cls: `slds-m-right_xx-small slds-m-bottom_xx-small chip${name.toLowerCase() === current ? ' slds-badge_inverse' : ''}`
        }));
    }

    get writtenFieldCount() {
        return this.fields.length;
    }

    get hasWrittenFields() {
        return this.fields.length > 0;
    }

    get showPrompt() {
        return !this.queryTerm;
    }

    get noResults() {
        return !!this.queryTerm && this.loaded && this.groups.length === 0;
    }

    /** Rows grouped by object.field, in execution order, numbered within each field. */
    get groups() {
        const byKey = new Map();
        for (const r of this.rows) {
            if (this.writesOnly && r.access !== 'Write') {
                continue;
            }
            const key = `${r.objectApiName}.${r.field}`;
            if (!byKey.has(key)) {
                byKey.set(key, []);
            }
            byKey.get(key).push(r);
        }
        const groups = [];
        for (const [key, list] of byKey.entries()) {
            const writerIds = new Set(list.filter((r) => r.access === 'Write').map((r) => r.automationId));
            const readerIds = new Set(list.filter((r) => r.access === 'Read').map((r) => r.automationId));
            groups.push({
                key,
                summary: `${writerIds.size} writer${writerIds.size === 1 ? '' : 's'}, ${readerIds.size} reader${readerIds.size === 1 ? '' : 's'}${writerIds.size > 1 ? ' · written more than once' : ''}`,
                rows: list.map((r, i) => ({
                    ...r,
                    step: i + 1,
                    eventsText: (r.events || '').split(';').join(', '),
                    accessClass: r.access === 'Write' ? 'slds-badge slds-theme_warning' : 'slds-badge slds-badge_lightest',
                    rowClass: r.isActive ? '' : 'inactive'
                }))
            });
        }
        return groups;
    }

    handleSearch(event) {
        this.searchTerm = event.target.value;
        clearTimeout(this.timer);
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        this.timer = setTimeout(() => {
            this.loaded = false;
            this.queryTerm = (this.searchTerm || '').trim();
        }, DEBOUNCE_MS);
    }

    pickField(event) {
        const name = event.currentTarget.dataset.field;
        this.searchTerm = name;
        this.loaded = false;
        this.queryTerm = name;
    }

    handleWritesOnly(event) {
        this.writesOnly = event.target.checked;
    }

    jump(event) {
        event.preventDefault();
        this.dispatchEvent(
            new CustomEvent('jumptoautomation', {
                detail: { automationId: event.currentTarget.dataset.id, events: event.currentTarget.dataset.events }
            })
        );
    }
}
