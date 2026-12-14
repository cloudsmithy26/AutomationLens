import { LightningElement, api, wire } from 'lwc';
import getTimeline from '@salesforce/apex/AL_WorkbenchController.getTimeline';
import { reduceErrors, EVENTS, AUTOMATION_TYPES } from 'c/alUtils';

export default class AlTimeline extends LightningElement {
    @api scanId;
    selectedEvent;
    typeFilter = 'All';
    showEmpty = false;
    expanded = new Set();
    data;
    error;
    loading = true;
    _scanEvents;
    _highlightId;
    scrollPending = false;

    @api
    get scanEvents() {
        return this._scanEvents;
    }
    set scanEvents(value) {
        this._scanEvents = value;
        const events = this.availableEvents;
        if (!this.selectedEvent || !events.includes(this.selectedEvent)) {
            this.selectedEvent = events.includes('Update') ? 'Update' : events[0];
        }
    }

    @api
    get highlightId() {
        return this._highlightId;
    }
    set highlightId(value) {
        this._highlightId = value;
        if (value) {
            this.expanded = new Set([...this.expanded, value]);
            this.scrollPending = true;
        }
    }

    @wire(getTimeline, { scanId: '$scanId', eventName: '$selectedEvent' })
    wiredTimeline({ data, error }) {
        this.loading = false;
        if (data) {
            this.data = data;
            this.error = undefined;
            if (this._highlightId && !this.containsHighlight(data)) {
                this.switchToEventContaining();
            }
        } else if (error) {
            this.error = reduceErrors(error);
        }
    }

    renderedCallback() {
        if (this.scrollPending && this._highlightId) {
            const el = this.template.querySelector(`li[data-id="${this._highlightId}"]`);
            if (el) {
                el.scrollIntoView({ behavior: 'smooth', block: 'center' });
                this.scrollPending = false;
            }
        }
    }

    containsHighlight(data) {
        return data.phases.some((p) => p.automations.some((a) => a.id === this._highlightId));
    }

    /** The jumped-to automation may not run on the current event: try the others in order. */
    switchToEventContaining() {
        const events = this.availableEvents;
        const idx = events.indexOf(this.selectedEvent);
        if (idx >= 0 && idx < events.length - 1 && !this.triedEvents?.has(events[idx + 1])) {
            this.triedEvents = this.triedEvents || new Set([this.selectedEvent]);
            this.triedEvents.add(events[idx + 1]);
            this.selectedEvent = events[idx + 1];
        }
    }

    get availableEvents() {
        const fromScan = (this._scanEvents || '').split(';').filter((e) => e);
        return fromScan.length ? EVENTS.filter((e) => fromScan.includes(e)) : EVENTS;
    }

    get eventOptions() {
        return this.availableEvents.map((e) => ({ label: e, value: e }));
    }

    get typeOptions() {
        return [{ label: 'All types', value: 'All' }, ...AUTOMATION_TYPES.map((t) => ({ label: t, value: t }))];
    }

    get expandLabel() {
        return this.expanded.size ? 'Collapse all' : 'Expand all';
    }

    get phases() {
        if (!this.data) {
            return [];
        }
        let step = 0;
        const result = [];
        for (const phase of this.data.phases) {
            const automations = phase.automations
                .filter((a) => this.typeFilter === 'All' || a.type === this.typeFilter)
                .map((a) => {
                    step += 1;
                    return this.decorate(a, step);
                });
            if (!automations.length && !this.showEmpty) {
                continue;
            }
            result.push({
                code: phase.code,
                label: phase.label,
                notes: phase.notes,
                automations,
                isEmpty: automations.length === 0,
                countLabel: automations.length === 1 ? '1 automation' : `${automations.length} automations`
            });
        }
        return result;
    }

    get isEmpty() {
        return !!this.data && !this.loading && this.phases.every((p) => p.isEmpty);
    }

    get removed() {
        return (this.data?.removed || []).map((r, i) => ({ ...r, key: `${r.developerName}-${i}` }));
    }

    get hasRemoved() {
        return this.removed.length > 0;
    }

    decorate(a, step) {
        const badges = [];
        if (!a.isActive) {
            badges.push({ label: 'Inactive', cls: 'slds-badge slds-m-left_x-small' });
        }
        if (a.isManaged) {
            badges.push({ label: `Managed: ${a.namespace}`, cls: 'slds-badge slds-badge_inverse slds-m-left_x-small' });
        }
        if (a.confidence === 'Not parsed') {
            badges.push({ label: 'Not parsed', cls: 'slds-badge slds-theme_warning slds-m-left_x-small' });
        } else if (a.confidence === 'Likely') {
            badges.push({ label: 'Likely', cls: 'slds-badge slds-badge_lightest slds-m-left_x-small' });
        }
        if (a.orderInPhase !== null && a.orderInPhase !== undefined) {
            badges.push({ label: `Order ${a.orderInPhase}`, cls: 'slds-badge slds-badge_lightest slds-m-left_x-small' });
        }
        if (a.change) {
            badges.push({
                label: a.change,
                cls: `slds-badge slds-m-left_x-small ${a.change === 'Added' ? 'slds-theme_success' : 'slds-theme_info'}`
            });
        }
        const writes = (a.writes || []).map((w) => ({
            ...w,
            display: (w.objectApiName && w.objectApiName !== this.data.objectApiName ? `${w.objectApiName}.` : '') + w.field + (w.unknown ? ' (unknown field)' : '')
        }));
        const reads = a.reads || [];
        const actions = a.actions || [];
        const parts = [];
        if (writes.length) {
            parts.push(`writes ${writes.length} field${writes.length === 1 ? '' : 's'}`);
        }
        if (reads.length) {
            parts.push(`reads ${new Set(reads.map((r) => r.field)).size}`);
        }
        if (actions.length) {
            parts.push(`${actions.length} action${actions.length === 1 ? '' : 's'} on other objects`);
        }
        const isExpanded = this.expanded.has(a.id);
        return {
            ...a,
            step,
            badges,
            writes,
            hasWrites: writes.length > 0,
            hasReads: reads.length > 0,
            readList: [...new Set(reads.map((r) => (r.objectApiName && r.objectApiName !== this.data.objectApiName ? `${r.objectApiName}.` : '') + r.field))].join(', '),
            hasActions: actions.length > 0,
            actionList: actions.map((x, i) => ({
                key: `${a.id}-${i}`,
                text: `${x.action} ${x.targetObject} (${x.source}${x.confidence === 'Likely' ? ', likely' : ''})`
            })),
            summary: parts.length ? parts.join(' · ') : 'no field changes detected',
            eventsText: (a.events || '').split(';').join(', '),
            isExpanded,
            expandIcon: isExpanded ? 'utility:chevrondown' : 'utility:chevronright',
            rowClass: `automation slds-p-vertical_x-small${a.id === this._highlightId ? ' highlight' : ''}${a.isActive ? '' : ' inactive'}`
        };
    }

    handleEventChange(event) {
        this.selectedEvent = event.detail.value;
        this.triedEvents = undefined;
    }

    handleTypeChange(event) {
        this.typeFilter = event.detail.value;
    }

    handleShowEmpty(event) {
        this.showEmpty = event.target.checked;
    }

    toggle(event) {
        const id = event.currentTarget.dataset.id;
        const next = new Set(this.expanded);
        if (next.has(id)) {
            next.delete(id);
        } else {
            next.add(id);
        }
        this.expanded = next;
    }

    toggleAll() {
        if (this.expanded.size) {
            this.expanded = new Set();
        } else {
            const ids = [];
            this.phases.forEach((p) => p.automations.forEach((a) => ids.push(a.id)));
            this.expanded = new Set(ids);
        }
    }
}
