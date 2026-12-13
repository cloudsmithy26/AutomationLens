import { LightningElement } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getState from '@salesforce/apex/AL_SetupController.getState';
import setNamedCredentialUrl from '@salesforce/apex/AL_SetupController.setNamedCredentialUrl';
import setTokenEndpoint from '@salesforce/apex/AL_SetupController.setTokenEndpoint';
import saveClientCredentials from '@salesforce/apex/AL_SetupController.saveClientCredentials';
import testConnection from '@salesforce/apex/AL_SetupController.testConnection';
import { reduceErrors } from 'c/alUtils';

/**
 * Setup tab. Each step is a separate Apex call because ConnectApi allows one credential
 * write per transaction and a callout cannot follow a write in the same transaction.
 */
export default class AlSetup extends LightningElement {
    state;
    clientId = '';
    clientSecret = '';
    results = [];
    connected;
    busy = false;

    connectedCallback() {
        this.load();
    }

    async load() {
        this.busy = true;
        try {
            this.state = await getState();
        } catch (e) {
            this.state = { message: reduceErrors(e) };
        } finally {
            this.busy = false;
        }
    }

    get checklist() {
        const s = this.state || {};
        const item = (label, done) => ({
            label,
            icon: done ? 'utility:success' : 'utility:routing_offline',
            variant: done ? 'success' : ''
        });
        return [
            item(`Named Credential ${s.namedCredential || ''} points to ${s.orgUrl || 'this org'}`, s.urlReady),
            item(`External Credential ${s.externalCredential || ''} uses this org's token endpoint`, s.tokenReady),
            item('Consumer key and secret saved', s.secretSaved),
            item('Tooling API connection tested', this.connected === true)
        ];
    }

    get keyPlaceholder() {
        return this.state && this.state.secretSaved ? 'Saved. Leave blank to keep.' : '';
    }

    get hasResults() {
        return this.results.length > 0;
    }

    handleKey(event) {
        this.clientId = event.target.value;
    }

    handleSecret(event) {
        this.clientSecret = event.target.value;
    }

    async handleConnect() {
        const hasNewSecret = this.clientId && this.clientSecret;
        if (!hasNewSecret && !(this.state && this.state.secretSaved)) {
            this.toast('Paste the consumer key and secret first', 'Both come from the External Client App.', 'warning');
            return;
        }
        this.busy = true;
        this.results = [];
        try {
            const steps = [
                ['Named Credential URL', () => setNamedCredentialUrl()],
                ['Token endpoint', () => setTokenEndpoint()]
            ];
            if (hasNewSecret) {
                steps.push(['Key and secret', () => saveClientCredentials({ clientId: this.clientId, clientSecret: this.clientSecret })]);
            }
            for (const [name, run] of steps) {
                // eslint-disable-next-line no-await-in-loop
                const result = await this.runStep(name, run);
                if (!result.ok) {
                    return;
                }
            }
            this.clientSecret = '';
            await this.runTest();
        } finally {
            this.busy = false;
            this.load();
        }
    }

    async handleTest() {
        this.busy = true;
        this.results = [];
        try {
            await this.runTest();
        } finally {
            this.busy = false;
        }
    }

    async runTest() {
        const result = await this.runStep('Connection', () => testConnection());
        this.connected = result.ok;
        if (result.ok) {
            this.toast('AutomationLens is connected', 'Open the AutomationLens tab and start a scan.', 'success');
        }
    }

    async runStep(step, run) {
        let result;
        try {
            result = await run();
        } catch (e) {
            result = { ok: false, detail: reduceErrors(e), advice: '' };
        }
        this.results = [
            ...this.results,
            {
                key: step,
                step,
                detail: result.detail,
                advice: result.advice,
                boxClass: 'slds-box slds-box_x-small slds-m-bottom_x-small ' + (result.ok ? 'slds-theme_success' : 'slds-theme_error')
            }
        ];
        return result;
    }

    async handleCopy(event) {
        const value = event.currentTarget.dataset.value;
        let copied = false;
        try {
            if (navigator.clipboard && navigator.clipboard.writeText) {
                await navigator.clipboard.writeText(value);
                copied = true;
            }
        } catch (e) {
            copied = false;
        }
        if (!copied) {
            copied = this.copyWithTextarea(value);
        }
        this.toast(copied ? 'Copied' : 'Copy failed', copied ? value : 'Select the value and copy it manually.', copied ? 'success' : 'error');
    }

    // The async Clipboard API is often blocked inside Lightning, so fall back to execCommand.
    copyWithTextarea(value) {
        const host = this.template.querySelector('.copy-host');
        if (!host) {
            return false;
        }
        const textarea = document.createElement('textarea');
        textarea.value = value;
        textarea.setAttribute('readonly', '');
        textarea.style.position = 'fixed';
        textarea.style.opacity = '0';
        host.appendChild(textarea);
        let ok = false;
        try {
            textarea.select();
            ok = document.execCommand('copy');
        } catch (e) {
            ok = false;
        } finally {
            host.removeChild(textarea);
        }
        return ok;
    }

    toast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}
