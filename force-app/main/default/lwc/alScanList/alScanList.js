import { LightningElement, api, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import LightningConfirm from 'lightning/confirm';
import getScans from '@salesforce/apex/AL_WorkbenchController.getScans';
import getObjectOptions from '@salesforce/apex/AL_WorkbenchController.getObjectOptions';
import startScan from '@salesforce/apex/AL_WorkbenchController.startScan';
import rescan from '@salesforce/apex/AL_WorkbenchController.rescan';
import deleteScans from '@salesforce/apex/AL_WorkbenchController.deleteScans';
import { reduceErrors, EVENTS } from 'c/alUtils';

const ROW_ACTIONS = [
    { label: 'Open', name: 'open' },
    { label: 'Rescan', name: 'rescan' },
    { label: 'Delete', name: 'delete' }
];

const COLUMNS = [
    {
        label: 'Object',
        fieldName: 'objectApiName',
        type: 'button',
        typeAttributes: { label: { fieldName: 'objectApiName' }, name: 'open', variant: 'base' }
    },
    { label: 'Scan', fieldName: 'name', initialWidth: 120 },
    {
        label: 'Status',
        fieldName: 'status',
        initialWidth: 120,
        cellAttributes: { iconName: { fieldName: 'statusIcon' }, iconPosition: 'left' }
    },
    { label: 'Events', fieldName: 'eventsText' },
    {
        label: 'Started',
        fieldName: 'startedAt',
        type: 'date',
        typeAttributes: { year: 'numeric', month: 'short', day: '2-digit', hour: '2-digit', minute: '2-digit' }
    },
    { label: 'Duration', fieldName: 'duration', initialWidth: 100 },
    { label: 'Automations', fieldName: 'automationCount', type: 'number', initialWidth: 120 },
    { label: 'Open findings', fieldName: 'openFindingCount', type: 'number', initialWidth: 130 },
    { type: 'action', typeAttributes: { rowActions: ROW_ACTIONS } }
];

const STATUS_ICONS = {
    Complete: 'utility:success',
    Failed: 'utility:error',
    Queued: 'utility:clock',
    Collecting: 'utility:spinner',
    Parsing: 'utility:spinner',
    Analyzing: 'utility:spinner'
};

export default class AlScanList extends LightningElement {
    columns = COLUMNS;
    allRows = [];
    error;
    latestOnly = true;
    selectedIds = [];
    wiredScansResult;

    showNew = false;
    objectOptions = [];
    objectSearch = '';
    selectedObject;
    selectedEvents = [...EVENTS];
    starting = false;

    @wire(getScans)
    wiredScans(result) {
        this.wiredScansResult = result;
        if (result.data) {
            this.allRows = result.data.map((s) => ({
                ...s,
                eventsText: (s.events || '').split(';').join(', '),
                statusIcon: STATUS_ICONS[s.status],
                duration: this.duration(s.startedAt, s.completedAt)
            }));
            this.error = undefined;
        } else if (result.error) {
            this.error = reduceErrors(result.error);
        }
    }

    @wire(getObjectOptions)
    wiredObjects({ data, error }) {
        if (data) {
            this.objectOptions = data;
        } else if (error) {
            this.error = reduceErrors(error);
        }
    }

    @api
    refresh() {
        return refreshApex(this.wiredScansResult);
    }

    get rows() {
        return this.latestOnly ? this.allRows.filter((r) => r.isLatest) : this.allRows;
    }

    get hasRows() {
        return this.rows.length > 0;
    }

    get noSelection() {
        return this.selectedIds.length === 0;
    }

    get eventOptions() {
        return EVENTS.map((e) => ({ label: e, value: e }));
    }

    get filteredObjectOptions() {
        const term = (this.objectSearch || '').toLowerCase();
        const filtered = term ? this.objectOptions.filter((o) => o.label.toLowerCase().includes(term)) : this.objectOptions;
        const result = filtered.slice(0, 200);
        if (this.selectedObject && !result.some((o) => o.value === this.selectedObject)) {
            const selected = this.objectOptions.find((o) => o.value === this.selectedObject);
            if (selected) {
                result.unshift(selected);
            }
        }
        return result;
    }

    get objectPlaceholder() {
        return this.objectOptions.length ? 'Select an object' : 'Loading objects...';
    }

    get startDisabled() {
        return this.starting || !this.selectedObject || this.selectedEvents.length === 0;
    }

    duration(start, end) {
        if (!start || !end) {
            return '';
        }
        const seconds = Math.max(0, Math.round((new Date(end) - new Date(start)) / 1000));
        return seconds < 60 ? `${seconds}s` : `${Math.floor(seconds / 60)}m ${seconds % 60}s`;
    }

    toggleNew() {
        this.showNew = !this.showNew;
    }

    handleObjectSearch(event) {
        this.objectSearch = event.target.value;
    }

    handleObjectChange(event) {
        this.selectedObject = event.detail.value;
    }

    handleEventsChange(event) {
        this.selectedEvents = event.detail.value;
    }

    handleLatestToggle(event) {
        this.latestOnly = event.target.checked;
    }

    handleSelection(event) {
        this.selectedIds = event.detail.selectedRows.map((r) => r.id);
    }

    async handleStart() {
        this.starting = true;
        try {
            const scanId = await startScan({ objectApiName: this.selectedObject, listEvents: this.selectedEvents });
            this.showNew = false;
            this.dispatchEvent(new CustomEvent('scanstarted', { detail: { scanId, objectApiName: this.selectedObject } }));
            await this.refresh();
        } catch (e) {
            this.toast('Could not start scan', reduceErrors(e), 'error');
        } finally {
            this.starting = false;
        }
    }

    async handleRowAction(event) {
        const row = event.detail.row;
        const action = event.detail.action.name;
        if (action === 'open') {
            this.dispatchEvent(new CustomEvent('selectscan', { detail: { scanId: row.id } }));
        } else if (action === 'rescan') {
            try {
                await rescan({ scanId: row.id });
                this.dispatchEvent(new CustomEvent('scanstarted', { detail: { objectApiName: row.objectApiName } }));
                await this.refresh();
            } catch (e) {
                this.toast('Could not start scan', reduceErrors(e), 'error');
            }
        } else if (action === 'delete') {
            await this.deleteIds([row.id]);
        }
    }

    async handleDeleteSelected() {
        await this.deleteIds(this.selectedIds);
    }

    async deleteIds(ids) {
        const ok = await LightningConfirm.open({
            message: `Delete ${ids.length} scan(s) with their automations and findings?`,
            label: 'Delete scans',
            theme: 'warning'
        });
        if (!ok) {
            return;
        }
        try {
            await deleteScans({ listScanIds: ids });
            this.selectedIds = [];
            this.toast('Deleted', `${ids.length} scan(s) deleted.`, 'success');
            await this.refresh();
        } catch (e) {
            this.toast('Could not delete', reduceErrors(e) + ' (deleting scans needs the AutomationLens Admin permission set)', 'error');
        }
    }

    toast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}
