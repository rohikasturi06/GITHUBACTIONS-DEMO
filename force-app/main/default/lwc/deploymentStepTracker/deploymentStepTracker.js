import { LightningElement, api, wire, track } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { refreshApex } from '@salesforce/apex';
import getStepsForRelease from '@salesforce/apex/DeploymentStepController.getStepsForRelease';
import updatePreStatus    from '@salesforce/apex/DeploymentStepController.updatePreStatus';
import updatePostStatus   from '@salesforce/apex/DeploymentStepController.updatePostStatus';
import saveNotes          from '@salesforce/apex/DeploymentStepController.saveNotes';

const STATUS_OPTIONS = [
    { label: 'Pending',     value: 'Pending' },
    { label: 'In Progress', value: 'In Progress' },
    { label: 'Completed',   value: 'Completed' },
    { label: 'Skipped',     value: 'Skipped' },
    { label: 'Failed',      value: 'Failed' },
];

const ENV_OPTIONS = [
    { label: 'All',    value: '' },
    { label: 'Dev',    value: 'Dev' },
    { label: 'QA',     value: 'QA' },
    { label: 'CI',     value: 'CI' },
    { label: 'SIT',    value: 'SIT' },
    { label: 'UAT',    value: 'UAT' },
    { label: 'PROD',   value: 'PROD' },
    { label: 'Hotfix', value: 'Hotfix' },
];

export default class DeploymentStepTracker extends LightningElement {
    @api recordId;
    @track envFilter = '';
    @track expandedSteps = {};

    _wiredSteps;
    steps = [];
    error;

    statusOptions = STATUS_OPTIONS;
    envOptions    = ENV_OPTIONS;

    @wire(getStepsForRelease, { releaseId: '$recordId' })
    wiredSteps(result) {
        this._wiredSteps = result;
        const { data, error } = result;
        if (data) {
            this.steps = data.map(s => ({
                ...s,
                preStatusClass  : this._statusClass(s.Pre_Deployment_Status__c),
                postStatusClass : this._statusClass(s.Post_Deployment_Status__c),
                hasDependency   : !!s.Dependent_Step__c,
                hasPreStep      : !!s.Pre_Deployment_Step__c,
                hasPostStep     : !!s.Post_Deployment_Step__c,
                hasPreScreenshots : !!s.Pre_Deployment_Screenshots__c,
                hasPostScreenshots: !!s.Post_Deployment_Screenshots__c,
                isExpanded      : this.expandedSteps[s.Id] || false,
                expandIconName  : (this.expandedSteps[s.Id]) ? 'utility:chevronup' : 'utility:chevrondown',
            }));
            this.error = null;
        } else if (error) {
            this.error = error.body?.message || 'Failed to load steps.';
        }
    }

    get filteredSteps() {
        if (!this.envFilter) return this.steps;
        return this.steps.filter(s => s.Target_Environment__c === this.envFilter);
    }

    get totalSteps()     { return this.filteredSteps.length; }
    get preSteps()       { return this.filteredSteps.filter(s => s.hasPreStep); }
    get postSteps()      { return this.filteredSteps.filter(s => s.hasPostStep); }
    get hasPreSteps()    { return this.preSteps.length > 0; }
    get hasPostSteps()   { return this.postSteps.length > 0; }
    get hasSteps()       { return this.filteredSteps.length > 0; }

    get completedPreCount()  { return this.preSteps.filter(s  => s.Pre_Deployment_Status__c  === 'Completed').length; }
    get completedPostCount() { return this.postSteps.filter(s => s.Post_Deployment_Status__c === 'Completed').length; }
    get failedPreCount()     { return this.preSteps.filter(s  => s.Pre_Deployment_Status__c  === 'Failed').length; }
    get failedPostCount()    { return this.postSteps.filter(s => s.Post_Deployment_Status__c === 'Failed').length; }

    get preProgressPct() {
        if (this.preSteps.length === 0) return 0;
        return Math.round((this.completedPreCount / this.preSteps.length) * 100);
    }
    get postProgressPct() {
        if (this.postSteps.length === 0) return 0;
        return Math.round((this.completedPostCount / this.postSteps.length) * 100);
    }
    get preProgressStyle()  { return `width:${this.preProgressPct}%`; }
    get postProgressStyle() { return `width:${this.postProgressPct}%`; }

    handleEnvFilter(e) { this.envFilter = e.detail.value; }

    handleToggleExpand(e) {
        const id = e.currentTarget.dataset.id;
        this.expandedSteps = { ...this.expandedSteps, [id]: !this.expandedSteps[id] };
        this.steps = this.steps.map(s => s.Id === id ? { ...s, isExpanded: !s.isExpanded, expandIconName: !s.isExpanded ? 'utility:chevronup' : 'utility:chevrondown' } : s);
    }

    handlePreStatusChange(e) {
        const stepId = e.currentTarget.dataset.id;
        const status = e.detail.value;
        updatePreStatus({ stepId, status })
            .then(() => {
                this._toast('Pre-deployment status updated', 'success');
                return refreshApex(this._wiredSteps);
            })
            .catch(err => this._toast(err.body?.message || 'Update failed', 'error'));
    }

    handlePostStatusChange(e) {
        const stepId = e.currentTarget.dataset.id;
        const status = e.detail.value;
        updatePostStatus({ stepId, status })
            .then(() => {
                this._toast('Post-deployment status updated', 'success');
                return refreshApex(this._wiredSteps);
            })
            .catch(err => this._toast(err.body?.message || 'Update failed', 'error'));
    }

    handleSaveNotes(e) {
        const stepId   = e.currentTarget.dataset.id;
        const card     = this.template.querySelector(`[data-card="${stepId}"]`);
        const preNotes  = card ? card.querySelector('[data-prenotes]')?.value  || '' : '';
        const postNotes = card ? card.querySelector('[data-postnotes]')?.value || '' : '';
        saveNotes({ stepId, preNotes, postNotes })
            .then(() => {
                this._toast('Notes saved', 'success');
                return refreshApex(this._wiredSteps);
            })
            .catch(err => this._toast(err.body?.message || 'Save failed', 'error'));
    }

    _statusClass(status) {
        const map = {
            'Pending'     : 'status-badge status-pending',
            'In Progress' : 'status-badge status-inprogress',
            'Completed'   : 'status-badge status-completed',
            'Skipped'     : 'status-badge status-skipped',
            'Failed'      : 'status-badge status-failed',
        };
        return map[status] || 'status-badge status-pending';
    }

    _toast(msg, variant) {
        this.dispatchEvent(new ShowToastEvent({ title: msg, variant }));
    }
}
