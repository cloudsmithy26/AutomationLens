import { LightningElement } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import checkSetup from '@salesforce/apex/AL_WorkbenchController.checkSetup';
import { reduceErrors } from 'c/alUtils';

/** Checks on first launch that the AL_Self Named Credential reaches the Tooling API. Shows nothing when it does. */
export default class AlSetupCheck extends NavigationMixin(LightningElement) {
    status;
    checking = false;

    connectedCallback() {
        this.check();
    }

    get showWarning() {
        return this.status && !this.status.ok;
    }

    openSetup() {
        this[NavigationMixin.Navigate]({
            type: 'standard__navItemPage',
            attributes: { apiName: 'AutomationLens_Setup' }
        });
    }

    async check() {
        this.checking = true;
        try {
            this.status = await checkSetup();
        } catch (e) {
            this.status = { ok: false, message: reduceErrors(e), namedCredential: 'AL_Self', orgUrl: '' };
        } finally {
            this.checking = false;
        }
    }
}
