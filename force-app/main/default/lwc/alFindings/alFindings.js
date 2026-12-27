import { LightningElement, api, wire } from "lwc";
import { refreshApex } from "@salesforce/apex";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import getFindings from "@salesforce/apex/AL_WorkbenchController.getFindings";
import setFindingStatus from "@salesforce/apex/AL_WorkbenchController.setFindingStatus";
import rerunAnalysis from "@salesforce/apex/AL_WorkbenchController.rerunAnalysis";
import { reduceErrors, SEVERITY_ICONS, SEVERITY_VARIANTS } from "c/alUtils";

const SEVERITIES = ["Critical", "Warning", "Info"];
const FIX_PREFIX = /^fix:\s*/i;

// A heading such as "Events:" or "Apex triggers:" at the start of a line: a few plain words, then a colon.
const HEADING = /^([A-Z][A-Za-z -]{0,40}):\s+(.*)$/;
// Automation names are marked **name** in the detail.
const BOLD = /\*\*(.+?)\*\*/;

/** Splits text on **name** markers into plain and bold pieces. */
function segments(text, keyPrefix) {
  return text.split(BOLD).map((piece, index) => ({
    key: `${keyPrefix}-${index}`,
    text: piece,
    cls: index % 2 === 1 ? "name" : ""
  }));
}

/**
 * Splits a finding's detail into explanation lines and the "Fix:" lines, which are shown apart.
 * Explanation lines that start with a heading get it as a separate label, shown in bold;
 * automation names marked **name** are shown in bold too.
 */
function splitDetail(detail) {
  const explanationLines = [];
  const fixes = [];
  (detail || "").split("\n").forEach((line, index) => {
    if (FIX_PREFIX.test(line)) {
      fixes.push(line.replace(FIX_PREFIX, ""));
      return;
    }
    const match = HEADING.exec(line);
    explanationLines.push({
      key: `line-${index}`,
      label: match ? `${match[1]}:` : null,
      segments: segments(match ? match[2] : line, `line-${index}`)
    });
  });
  return {
    explanationLines,
    fixSegments: segments(fixes.join("\n"), "fix"),
    hasFix: fixes.length > 0
  };
}

export default class AlFindings extends LightningElement {
  @api scanId;
  statusFilter = "New";
  findings = [];
  error;
  busy = false;
  wiredResult;

  @wire(getFindings, { scanId: "$scanId" })
  wiredFindings(result) {
    this.wiredResult = result;
    if (result.data) {
      this.findings = result.data;
      this.error = undefined;
    } else if (result.error) {
      this.error = reduceErrors(result.error);
    }
  }

  get statusOptions() {
    const count = (s) =>
      this.findings.filter((f) => s === "All" || f.status === s).length;
    return [
      { label: `Open (${count("New")})`, value: "New" },
      {
        label: `Acknowledged (${count("Acknowledged")})`,
        value: "Acknowledged"
      },
      { label: `Ignored (${count("Ignored")})`, value: "Ignored" },
      { label: `All (${count("All")})`, value: "All" }
    ];
  }

  get groups() {
    const visible = this.findings.filter(
      (f) => this.statusFilter === "All" || f.status === this.statusFilter
    );
    return SEVERITIES.map((severity) => {
      const items = visible
        .filter((f) => f.severity === severity)
        .map((f) => ({
          ...f,
          isNew: f.status === "New",
          eventText: (f.event || "").split(";").join(", "),
          ...splitDetail(f.detail),
          statusClass: `slds-badge slds-m-left_x-small${f.status === "New" ? " slds-theme_warning" : ""}`
        }));
      return {
        severity,
        items,
        count: items.length,
        icon: SEVERITY_ICONS[severity],
        variant: SEVERITY_VARIANTS[severity]
      };
    }).filter((g) => g.count > 0);
  }

  get isEmpty() {
    return this.groups.length === 0;
  }

  handleStatusFilter(event) {
    this.statusFilter = event.detail.value;
  }

  async setStatus(event) {
    const { id, status } = event.currentTarget.dataset;
    this.busy = true;
    try {
      await setFindingStatus({ findingId: id, status });
      await refreshApex(this.wiredResult);
      this.dispatchEvent(new CustomEvent("findingschanged"));
    } catch (e) {
      this.toast("Could not update the finding", reduceErrors(e), "error");
    } finally {
      this.busy = false;
    }
  }

  async handleRerun() {
    this.busy = true;
    try {
      const count = await rerunAnalysis({ scanId: this.scanId });
      await refreshApex(this.wiredResult);
      this.dispatchEvent(new CustomEvent("findingschanged"));
      this.toast("Analysis finished", `${count} findings.`, "success");
    } catch (e) {
      this.toast("Could not re-run the analysis", reduceErrors(e), "error");
    } finally {
      this.busy = false;
    }
  }

  jump(event) {
    event.preventDefault();
    const { id, events } = event.currentTarget.dataset;
    this.dispatchEvent(
      new CustomEvent("jumptoautomation", {
        detail: { automationId: id, events }
      })
    );
  }

  toast(title, message, variant) {
    this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
  }
}
