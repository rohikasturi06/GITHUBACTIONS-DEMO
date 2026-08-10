import { LightningElement, track } from 'lwc';
import chatGetReleaseDetails from '@salesforce/apex/DeploymentStepController.chatGetReleaseDetails';
import chatGetDeploymentSteps from '@salesforce/apex/DeploymentStepController.chatGetDeploymentSteps';
import chatGetStepsByUserStory from '@salesforce/apex/DeploymentStepController.chatGetStepsByUserStory';
import chatGetEnvironmentStatus from '@salesforce/apex/DeploymentStepController.chatGetEnvironmentStatus';

let msgCounter = 0;

export default class DevopsAgentLauncher extends LightningElement {
    @track messages = [
        { id: 0, text: 'Hi! Ask me about releases, deployment steps, user stories, or environment status.', cssClass: 'msg-row agent-row' }
    ];
    @track inputValue = '';
    @track isLoading = false;

    handleInput(event) {
        this.inputValue = event.target.value;
    }

    handleKeyDown(event) {
        if (event.key === 'Enter' && !this.isLoading) {
            this.sendMessage();
        }
    }

    handleChip(event) {
        this.inputValue = event.currentTarget.dataset.q;
        this.sendMessage();
    }

    sendMessage() {
        const q = this.inputValue.trim();
        if (!q) return;
        this.addMessage(q, 'user');
        this.inputValue = '';
        this.isLoading = true;
        this.routeQuery(q);
    }

    routeQuery(q) {
        const lower = q.toLowerCase();

        // Environment status
        const envMatch = lower.match(/\b(dev|qa|ci|sit|uat|prod|hotfix)\b/);
        if (envMatch && (lower.includes('status') || lower.includes('environment') || lower.includes('env'))) {
            const env = envMatch[1].toUpperCase();
            chatGetEnvironmentStatus({ environment: env })
                .then(res => this.showResult(res))
                .catch(e => this.showError(e));
            return;
        }

        // Steps by user story
        const storyMatch = lower.match(/(?:user story|us|story)\s*[:#]?\s*(\w+)/);
        if (storyMatch) {
            const stepType = lower.includes('pre') ? 'pre' : lower.includes('post') ? 'post' : '';
            chatGetStepsByUserStory({ userStoryNumber: storyMatch[1], stepType })
                .then(res => this.showResult(res))
                .catch(e => this.showError(e));
            return;
        }

        // Steps for a release with pre/post filter
        const hasStepKeyword = lower.includes('step') || lower.includes('deployment');
        const hasReleaseKeyword = lower.includes('release') || lower.includes('version');
        if (hasStepKeyword && hasReleaseKeyword) {
            const releaseMatch = q.match(/(?:for|of|from|in)?\s+([\w\s]+?)\s*(?:release|version)/i)
                || q.match(/release\s+([\w\s]+)/i);
            const releaseName = releaseMatch ? releaseMatch[1].trim() : q;
            const stepType = lower.includes('pre') ? 'pre' : lower.includes('post') ? 'post' : '';
            chatGetDeploymentSteps({ releaseName, stepType, environment: '' })
                .then(res => this.showResult(res))
                .catch(e => this.showError(e));
            return;
        }

        // Show all releases / release lookup
        if (lower.includes('release') || lower.includes('version')) {
            const searchTerm = q.replace(/show|get|find|list|all|releases?|me/gi, '').trim() || 'Release';
            chatGetReleaseDetails({ searchTerm })
                .then(res => this.showResult(res))
                .catch(e => this.showError(e));
            return;
        }

        // Fallback
        this.isLoading = false;
        this.addMessage('I can help with:\n• Release details (e.g. "show July release")\n• Deployment steps (e.g. "pre deployment steps for July release")\n• User story steps (e.g. "show steps for user story 123")\n• Environment status (e.g. "QA environment status")', 'agent');
    }

    showResult(res) {
        this.isLoading = false;
        this.addMessage(res || 'No data found.', 'agent');
    }

    showError(e) {
        this.isLoading = false;
        this.addMessage('Something went wrong: ' + (e.body ? e.body.message : e.message), 'agent');
    }

    addMessage(text, type) {
        msgCounter++;
        this.messages = [...this.messages, {
            id: msgCounter,
            text,
            cssClass: type === 'user' ? 'msg-row user-row' : 'msg-row agent-row'
        }];
        setTimeout(() => {
            const box = this.template.querySelector('.chat-messages');
            if (box) box.scrollTop = box.scrollHeight;
        }, 50);
    }
}
