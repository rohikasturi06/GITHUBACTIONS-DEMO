import { LightningElement } from 'lwc';

export default class DevopsAgentLink extends LightningElement {
    openAgent() {
        window.open(
            'https://trailsignup-f6eaf44c016d45.lightning.force.com/AiCopilot/copilotStudio.app#/copilot/builder?copilotId=0XxJ2000000wl7rKAA&versionId=0X9J2000000wmTvKAI',
            '_blank'
        );
    }
}
