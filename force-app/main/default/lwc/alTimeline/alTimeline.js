import { LightningElement, api, wire } from "lwc";
import getTimeline from "@salesforce/apex/AL_WorkbenchController.getTimeline";
import LOCALE from "@salesforce/i18n/locale";
import { reduceErrors, EVENTS, AUTOMATION_TYPES } from "c/alUtils";

const DATE_FORMAT = new Intl.DateTimeFormat(LOCALE, {
  year: "numeric",
  month: "short",
  day: "2-digit"
});

export default class AlTimeline extends LightningElement {
  @api scanId;
  selectedEvent;
  typeFilter = "All";
  showEmpty = false;
  expanded = new Set();
  data;
  error;
  loading = true;
  _scanEvents;
  _highlight;
  _highlightId;
  triedEvents;
  scrollPending = false;

  @api
  get scanEvents() {
    return this._scanEvents;
  }
  set scanEvents(value) {
    this._scanEvents = value;
    const events = this.availableEvents;
    if (!this.selectedEvent || !events.includes(this.selectedEvent)) {
      this.selectedEvent = events.includes("Insert") ? "Insert" : events[0];
    }
  }

  /**
   * The automation to jump to: { id, events, token }. The parent sends a new object on every click, so
   * jumping to the same automation twice still scrolls to it.
   */
  @api
  get highlight() {
    return this._highlight;
  }
  set highlight(value) {
    this._highlight = value;
    this._highlightId = value?.id;
    this.triedEvents = undefined;
    if (!this._highlightId) {
      return;
    }
    this.expanded = new Set([...this.expanded, this._highlightId]);
    this.typeFilter = "All";
    this.scrollPending = true;
    const runsOn = (value.events || "").split(";").filter((e) => e);
    if (runsOn.length && !runsOn.includes(this.selectedEvent)) {
      const target = this.availableEvents.find((e) => runsOn.includes(e));
      if (target) {
        this.selectedEvent = target;
      }
    }
  }

  @wire(getTimeline, { scanId: "$scanId", eventName: "$selectedEvent" })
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
      const el = this.template.querySelector(
        `li[data-id="${this._highlightId}"]`
      );
      if (el) {
        el.scrollIntoView({ behavior: "smooth", block: "center" });
        this.scrollPending = false;
      }
    }
  }

  containsHighlight(data) {
    return data.phases.some((p) =>
      p.automations.some((a) => a.id === this._highlightId)
    );
  }

  /** The jumped-to automation may not run on the current event: try each other event once. */
  switchToEventContaining() {
    this.triedEvents = this.triedEvents || new Set();
    this.triedEvents.add(this.selectedEvent);
    const next = this.availableEvents.find((e) => !this.triedEvents.has(e));
    if (next) {
      this.selectedEvent = next;
    }
  }

  get availableEvents() {
    const fromScan = (this._scanEvents || "").split(";").filter((e) => e);
    return fromScan.length
      ? EVENTS.filter((e) => fromScan.includes(e))
      : EVENTS;
  }

  get eventOptions() {
    return this.availableEvents.map((e) => ({ label: e, value: e }));
  }

  get typeOptions() {
    return [
      { label: "All types", value: "All" },
      ...AUTOMATION_TYPES.map((t) => ({ label: t, value: t }))
    ];
  }

  get expandLabel() {
    return this.expanded.size ? "Collapse all" : "Expand all";
  }

  get phases() {
    if (!this.data) {
      return [];
    }
    let step = 0;
    const result = [];
    for (const phase of this.data.phases) {
      const automations = [];
      for (const a of phase.automations) {
        if (this.typeFilter === "All" || a.type === this.typeFilter) {
          step += 1;
          automations.push(this.decorate(a, step));
        }
      }
      if (!automations.length && !this.showEmpty) {
        continue;
      }
      result.push({
        code: phase.code,
        label: phase.label,
        notes: phase.notes,
        automations,
        isEmpty: automations.length === 0,
        countLabel:
          automations.length === 1
            ? "1 automation"
            : `${automations.length} automations`
      });
    }
    return result;
  }

  get isEmpty() {
    return !!this.data && !this.loading && this.phases.every((p) => p.isEmpty);
  }

  get removed() {
    return (this.data?.removed || []).map((r, i) => ({
      ...r,
      key: `${r.developerName}-${i}`
    }));
  }

  get hasRemoved() {
    return this.removed.length > 0;
  }

  decorate(a, step) {
    const badges = [];
    if (!a.isActive) {
      badges.push({ label: "Inactive", cls: "slds-badge slds-m-left_x-small" });
    }
    if (a.isManaged) {
      badges.push({
        label: `Managed: ${a.namespace}`,
        cls: "slds-badge slds-badge_inverse slds-m-left_x-small"
      });
    }
    if (a.confidence === "Not parsed") {
      badges.push({
        label: "Not parsed",
        cls: "slds-badge slds-theme_warning slds-m-left_x-small"
      });
    } else if (a.confidence === "Likely") {
      badges.push({
        label: "Likely",
        cls: "slds-badge slds-badge_lightest slds-m-left_x-small"
      });
    }
    if (a.orderInPhase !== null && a.orderInPhase !== undefined) {
      badges.push({
        label: `Order ${a.orderInPhase}`,
        cls: "slds-badge slds-badge_lightest slds-m-left_x-small"
      });
    }
    if (a.change) {
      badges.push({
        label: a.change,
        cls: `slds-badge slds-m-left_x-small ${a.change === "Added" ? "slds-theme_success" : "slds-theme_info"}`
      });
    }
    const writes = (a.writes || []).map((w) => ({
      ...w,
      display:
        (w.objectApiName && w.objectApiName !== this.data.objectApiName
          ? `${w.objectApiName}.`
          : "") +
        w.field +
        (w.unknown ? " (unknown field)" : "")
    }));
    const reads = a.reads || [];
    const actions = a.actions || [];
    const parts = [];
    if (writes.length) {
      parts.push(
        `writes ${writes.length} field${writes.length === 1 ? "" : "s"}`
      );
    }
    if (reads.length) {
      parts.push(`reads ${new Set(reads.map((r) => r.field)).size}`);
    }
    if (actions.length) {
      parts.push(
        `${actions.length} action${actions.length === 1 ? "" : "s"} on other objects`
      );
    }
    const isExpanded = this.expanded.has(a.id);
    const modifiedParts = [];
    if (a.lastModifiedBy) {
      modifiedParts.push(`by ${a.lastModifiedBy}`);
    }
    if (a.lastModified) {
      modifiedParts.push(`on ${DATE_FORMAT.format(new Date(a.lastModified))}`);
    }
    const footerParts = [
      a.developerName,
      `events ${(a.events || "").split(";").join(", ")}`
    ];
    if (modifiedParts.length) {
      footerParts.push(`last modified ${modifiedParts.join(" ")}`);
    }
    return {
      ...a,
      step,
      badges,
      writes,
      hasWrites: writes.length > 0,
      hasReads: reads.length > 0,
      readList: [
        ...new Set(
          reads.map(
            (r) =>
              (r.objectApiName && r.objectApiName !== this.data.objectApiName
                ? `${r.objectApiName}.`
                : "") + r.field
          )
        )
      ].join(", "),
      hasActions: actions.length > 0,
      actionList: actions.map((x, i) => ({
        key: `${a.id}-${i}`,
        text: `${x.action} ${x.targetObject} (${x.source}${x.confidence === "Likely" ? ", likely" : ""})`
      })),
      summary: parts.length ? parts.join(" · ") : "no field changes detected",
      footer: footerParts.join(" · "),
      isExpanded,
      expandIcon: isExpanded ? "utility:chevrondown" : "utility:chevronright",
      rowClass: `automation slds-p-vertical_x-small${a.id === this._highlightId ? " highlight" : ""}${a.isActive ? "" : " inactive"}`
    };
  }

  handleEventChange(event) {
    this.selectedEvent = event.detail.value;
    this.triedEvents = undefined;
    this._highlightId = undefined;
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
