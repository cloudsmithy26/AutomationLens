import { LightningElement, wire } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { refreshApex } from '@salesforce/apex';
import { subscribe, unsubscribe, onError } from 'lightning/empApi';
import getScan from '@salesforce/apex/AL_WorkbenchController.getScan';
import rescan from '@salesforce/apex/AL_WorkbenchController.rescan';
import getMarkdown from '@salesforce/apex/AL_DossierController.getMarkdown';
import { reduceErrors, isRunning, downloadText } from 'c/alUtils';

const CHANNEL = '/event/AL_Scan_Progress__e';

export default class AlWorkbench extends NavigationMixin(LightningElement) {
    scanId;
    scan = {};
    activeTab = 'timeline';
    highlightId;
    progress;
    subscription;
    wiredScanResult;
    pollTimer;

    @wire(getScan, { scanId: '$scanId' })
    wiredScan(result) {
        this.wiredScanResult = result;
        if (result.data) {
            this.scan = result.data;
        } else if (result.error) {
            this.toast('Could not load scan', reduceErrors(result.error), 'error');
        }
        this.updatePolling();
    }

    /** Fallback when streaming is unavailable: poll the open scan while it runs. */
    updatePolling() {
        const running = this.scanId && isRunning(this.scan?.status);
        if (running && !this.pollTimer) {
            // eslint-disable-next-line @lwc/lwc/no-async-operation
            this.pollTimer = setInterval(() => refreshApex(this.wiredScanResult), 5000);
        } else if (!running && this.pollTimer) {
            clearInterval(this.pollTimer);
            this.pollTimer = undefined;
        }
    }

    connectedCallback() {
        onError((error) => {
            // Streaming errors are not fatal: the user can still refresh manually.
            console.warn('AutomationLens empApi error', JSON.stringify(error));
        });
        subscribe(CHANNEL, -1, (message) => this.handleProgress(message))
            .then((sub) => {
                this.subscription = sub;
            })
            .catch(() => {
                this.subscription = null;
            });
    }

    disconnectedCallback() {
        if (this.subscription) {
            unsubscribe(this.subscription);
        }
        if (this.pollTimer) {
            clearInterval(this.pollTimer);
            this.pollTimer = undefined;
        }
    }

    // ---------------------------------------------------------------- getters

    get scanRunning() {
        return isRunning(this.scan?.status);
    }

    get scanEvents() {
        return (this.scan?.events || '').split(';').join(', ');
    }

    get automationCount() {
        return this.scan?.automationCount || 0;
    }

    get openFindingCount() {
        return this.scan?.openFindingCount || 0;
    }

    get findingsLabel() {
        return `Findings (${this.openFindingCount})`;
    }

    // ---------------------------------------------------------------- progress

    handleProgress(message) {
        const p = message?.data?.payload;
        if (!p) {
            return;
        }
        const total = p.Total__c || 0;
        const processed = p.Processed__c || 0;
        const stage = p.Stage__c;
        this.progress = {
            scanId: p.Scan_Id__c,
            stage,
            message: p.Message__c,
            processed,
            total,
            objectLabel: 'Scan',
            percent: total ? Math.round((processed / total) * 100) : stage === 'Complete' ? 100 : 5
        };
        const list = this.template.querySelector('c-al-scan-list');
        if (list) {
            list.refresh();
        }
        if (this.scanId && this.scanId.substring(0, 15) === String(p.Scan_Id__c).substring(0, 15)) {
            refreshApex(this.wiredScanResult);
        }
        if (stage === 'Complete' || stage === 'Failed') {
            // Leave the final state visible briefly, then hide the bar.
            // eslint-disable-next-line @lwc/lwc/no-async-operation
            setTimeout(() => {
                this.progress = undefined;
            }, 4000);
        }
    }

    // ---------------------------------------------------------------- navigation

    handleSelectScan(event) {
        this.scanId = event.detail.scanId;
        this.activeTab = 'timeline';
        this.highlightId = undefined;
    }

    handleScanStarted(event) {
        this.toast('Scan started', `Scanning ${event.detail.objectApiName}. Progress shows above.`, 'success');
    }

    handleBack(event) {
        event.preventDefault();
        this.scanId = undefined;
        this.scan = {};
        this.updatePolling();
        // The list may be stale after work in a scan.
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        setTimeout(() => {
            const list = this.template.querySelector('c-al-scan-list');
            if (list) {
                list.refresh();
            }
        }, 0);
    }

    handleTabActive(event) {
        this.activeTab = event.target.value;
    }

    handleJump(event) {
        this.highlightId = event.detail.automationId;
        this.activeTab = 'timeline';
    }

    handleFindingsChanged() {
        refreshApex(this.wiredScanResult);
    }

    // ---------------------------------------------------------------- actions

    async handleRescan() {
        try {
            const newId = await rescan({ scanId: this.scanId });
            this.toast('Rescan started', 'A new scan of ' + this.scan.objectApiName + ' is running.', 'success');
            this.scanId = newId;
        } catch (e) {
            this.toast('Could not start scan', reduceErrors(e), 'error');
        }
    }

    async handleMarkdown() {
        try {
            const md = await getMarkdown({ scanId: this.scanId });
            downloadText(`AutomationLens_${this.scan.objectApiName}_${this.scan.name}.md`, md);
        } catch (e) {
            this.toast('Could not build the dossier', reduceErrors(e), 'error');
        }
    }

    handlePdf() {
        this[NavigationMixin.Navigate]({
            type: 'standard__webPage',
            attributes: { url: '/apex/AL_DossierPdf?scanId=' + this.scanId }
        });
    }

    toast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}
