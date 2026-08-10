import { LightningElement, api, wire, track } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { refreshApex } from '@salesforce/apex';
import getStepsForRelease from '@salesforce/apex/DeploymentStepController.getStepsForRelease';
import updateStepStatus from '@salesforce/apex/DeploymentStepController.updateStepStatus';

const STATUS_OPTIONS = [
    { label: 'Pending', value: 'Pending' },
    { label: 'In Progress', value: 'In Progress' },
    { label: 'Completed', value: 'Completed' },
    { label: 'Skipped', value: 'Skipped' },
    { label: 'Failed', value: 'Failed' }
];

export default class ReleaseStepTracker extends LightningElement {
    @api recordId;
    @track activeEnvFilter = '';
    @track activeTypeFilter = '';
    @track expandedDescriptions = {};
    @track expandedScreenshots = {};
    @track expandedNotes = {};

    _wiredStepsResult;

    @wire(getStepsForRelease, { releaseId: '$recordId' })
    wiredSteps(result) {
        this._wiredStepsResult = result;
    }

    get steps() {
        if (this._wiredStepsResult && this._wiredStepsResult.data) {
            return this._wiredStepsResult.data.map(step => this._enrichStep(step));
        }
        return [];
    }

    get error() {
        return this._wiredStepsResult && this._wiredStepsResult.error;
    }

    _enrichStep(step) {
        const statusClass = this._getStatusClass(step.Status__c);
        return {
            ...step,
            statusBadgeClass: 'status-badge ' + statusClass,
            isCompleted: step.Status__c === 'Completed',
            statusOptions: STATUS_OPTIONS,
            hasUserStory: !!step.User_Story__c,
            hasDependentStep: !!(step.Dependent_Step__r && step.Dependent_Step__r.Name),
            dependentStepName: step.Dependent_Step__r ? step.Dependent_Step__r.Name : '',
            hasScreenshots: !!step.Screenshots__c,
            hasDescription: !!step.Description__c,
            hasExecutionNotes: !!step.Execution_Notes__c,
            stepOrderDisplay: step.Step_Order__c != null ? step.Step_Order__c : '—'
        };
    }

    _getStatusClass(status) {
        if (!status) return 'status-pending';
        switch (status) {
            case 'Completed': return 'status-completed';
            case 'Failed': return 'status-failed';
            case 'In Progress': return 'status-in_progress';
            case 'Skipped': return 'status-skipped';
            case 'Pending':
            default: return 'status-pending';
        }
    }

    get filteredSteps() {
        let filtered = this.steps;
        if (this.activeEnvFilter) {
            filtered = filtered.filter(s => s.Environment__c === this.activeEnvFilter);
        }
        return filtered;
    }

    get preSteps() {
        return this.filteredSteps.filter(s => s.Step_Type__c === 'Pre-Deployment');
    }

    get postSteps() {
        return this.filteredSteps.filter(s => s.Step_Type__c === 'Post-Deployment');
    }

    get hasPreSteps() {
        return this.preSteps.length > 0;
    }

    get hasPostSteps() {
        return this.postSteps.length > 0;
    }

    get showPreSection() {
        return this.activeTypeFilter === '' || this.activeTypeFilter === 'Pre-Deployment';
    }

    get showPostSection() {
        return this.activeTypeFilter === '' || this.activeTypeFilter === 'Post-Deployment';
    }

    get totalSteps() {
        return this.steps.length;
    }

    get completedSteps() {
        return this.steps.filter(s => s.Status__c === 'Completed').length;
    }

    get pendingSteps() {
        return this.steps.filter(s => s.Status__c === 'Pending').length;
    }

    get progressPct() {
        if (this.totalSteps === 0) return 0;
        return Math.round((this.completedSteps / this.totalSteps) * 100);
    }

    get progressBarStyle() {
        return `width: ${this.progressPct}%`;
    }

    get envOptions() {
        const seen = new Set();
        const opts = [{ label: 'All Environments', value: '' }];
        this.steps.forEach(s => {
            if (s.Environment__c && !seen.has(s.Environment__c)) {
                seen.add(s.Environment__c);
                opts.push({ label: s.Environment__c, value: s.Environment__c });
            }
        });
        return opts;
    }

    get typeFilterAllClass() {
        return 'type-filter-btn' + (this.activeTypeFilter === '' ? ' active' : '');
    }

    get typeFilterPreClass() {
        return 'type-filter-btn pre' + (this.activeTypeFilter === 'Pre-Deployment' ? ' active' : '');
    }

    get typeFilterPostClass() {
        return 'type-filter-btn post' + (this.activeTypeFilter === 'Post-Deployment' ? ' active' : '');
    }

    get preStepCount() {
        return this.preSteps.length;
    }

    get postStepCount() {
        return this.postSteps.length;
    }

    get noSteps() {
        return this.totalSteps === 0;
    }

    handleEnvFilter(e) {
        this.activeEnvFilter = e.detail.value;
    }

    handleTypeFilter(e) {
        const filter = e.currentTarget.dataset.filter;
        this.activeTypeFilter = filter;
    }

    handleStatusChange(e) {
        const stepId = e.target.dataset.stepId;
        const newStatus = e.detail.value;
        updateStepStatus({ stepId, status: newStatus })
            .then(() => {
                this.dispatchEvent(new ShowToastEvent({
                    title: 'Status Updated',
                    message: 'Step status changed to ' + newStatus,
                    variant: 'success'
                }));
                return refreshApex(this._wiredStepsResult);
            })
            .catch(error => {
                const msg = error && error.body && error.body.message
                    ? error.body.message
                    : 'Unknown error';
                this.dispatchEvent(new ShowToastEvent({
                    title: 'Error Updating Status',
                    message: msg,
                    variant: 'error'
                }));
            });
    }

    handleToggleDescription(e) {
        const stepId = e.currentTarget.dataset.stepId;
        this.expandedDescriptions = {
            ...this.expandedDescriptions,
            [stepId]: !this.expandedDescriptions[stepId]
        };
    }

    handleToggleScreenshots(e) {
        const stepId = e.currentTarget.dataset.stepId;
        this.expandedScreenshots = {
            ...this.expandedScreenshots,
            [stepId]: !this.expandedScreenshots[stepId]
        };
    }

    handleToggleNotes(e) {
        const stepId = e.currentTarget.dataset.stepId;
        this.expandedNotes = {
            ...this.expandedNotes,
            [stepId]: !this.expandedNotes[stepId]
        };
    }

    get preStepsWithExpanded() {
        return this.preSteps.map(step => ({
            ...step,
            descExpanded: !!this.expandedDescriptions[step.Id],
            screenshotsExpanded: !!this.expandedScreenshots[step.Id],
            notesExpanded: !!this.expandedNotes[step.Id],
            descToggleLabel: this.expandedDescriptions[step.Id] ? 'Hide Description' : 'Show Description',
            screenshotsToggleLabel: this.expandedScreenshots[step.Id] ? 'Hide Screenshots' : 'View Screenshots',
            notesToggleLabel: this.expandedNotes[step.Id] ? 'Hide Notes' : 'Execution Notes'
        }));
    }

    get postStepsWithExpanded() {
        return this.postSteps.map(step => ({
            ...step,
            descExpanded: !!this.expandedDescriptions[step.Id],
            screenshotsExpanded: !!this.expandedScreenshots[step.Id],
            notesExpanded: !!this.expandedNotes[step.Id],
            descToggleLabel: this.expandedDescriptions[step.Id] ? 'Hide Description' : 'Show Description',
            screenshotsToggleLabel: this.expandedScreenshots[step.Id] ? 'Hide Screenshots' : 'View Screenshots',
            notesToggleLabel: this.expandedNotes[step.Id] ? 'Hide Notes' : 'Execution Notes'
        }));
    }
}
