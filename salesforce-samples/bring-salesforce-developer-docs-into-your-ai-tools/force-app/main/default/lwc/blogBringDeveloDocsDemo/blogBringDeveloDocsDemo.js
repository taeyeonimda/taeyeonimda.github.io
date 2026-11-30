import { LightningElement, wire } from 'lwc';
import getLlmsIndexLinks from '@salesforce/apex/BlogBringDeveloDocsCtrl.getLlmsIndexLinks';
import convertToMarkdownUrl from '@salesforce/apex/BlogBringDeveloDocsCtrl.convertToMarkdownUrl';
import generateAiPromptContext from '@salesforce/apex/BlogBringDeveloDocsCtrl.generateAiPromptContext';
import createSampleData from '@salesforce/apex/BlogBringDeveloDocsCtrl.createSampleData';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';

const COLUMNS = [
    { label: 'Title', fieldName: 'title', type: 'text' },
    { label: 'Category', fieldName: 'category', type: 'text' },
    { label: 'HTML Doc URL', fieldName: 'url', type: 'url' },
    { label: 'AI Markdown (.md) Link', fieldName: 'mdUrl', type: 'url' }
];

export default class BlogBringDeveloDocsDemo extends LightningElement {
    inputUrl = 'https://developer.salesforce.com/docs/platform/lwc/guide/wire-using.html';
    markdownUrl = 'https://developer.salesforce.com/docs/platform/lwc/guide/wire-using.md';
    contextTopic = 'LWC Wire Service Best Practices';
    generatedPrompt = '';
    isLoading = false;
    
    columns = COLUMNS;
    docIndexList = [];

    @wire(getLlmsIndexLinks)
    wiredIndexLinks({ error, data }) {
        if (data) {
            this.docIndexList = data;
        } else if (error) {
            this.showToast('Error', 'Failed to load llms.txt links', 'error');
        }
    }

    get hasIndexLinks() {
        return this.docIndexList && this.docIndexList.length > 0;
    }

    handleUrlChange(event) {
        this.inputUrl = event.target.value;
        if (this.inputUrl) {
            convertToMarkdownUrl({ inputUrl: this.inputUrl })
                .then(result => {
                    this.markdownUrl = result;
                })
                .catch(err => {
                    console.error(err);
                });
        } else {
            this.markdownUrl = '';
        }
    }

    handleTopicChange(event) {
        this.contextTopic = event.target.value;
    }

    handleGeneratePrompt() {
        this.isLoading = true;
        generateAiPromptContext({
            docUrl: this.inputUrl,
            contextTopic: this.contextTopic
        })
        .then(result => {
            this.generatedPrompt = result;
            this.isLoading = false;
            this.showToast('Success', 'AI Prompt generated successfully!', 'success');
        })
        .catch(error => {
            this.isLoading = false;
            this.showToast('Error', error.body ? error.body.message : 'Prompt generation failed', 'error');
        });
    }

    handleCreateSampleData() {
        this.isLoading = true;
        createSampleData()
            .then(message => {
                this.isLoading = false;
                this.showToast('Data Created', message, 'success');
                this.handleGeneratePrompt();
            })
            .catch(error => {
                this.isLoading = false;
                this.showToast('Error', error.body ? error.body.message : 'Data creation failed', 'error');
            });
    }

    handleCopyPrompt() {
        if (this.generatedPrompt) {
            navigator.clipboard.writeText(this.generatedPrompt);
            this.showToast('Copied', 'Prompt copied to clipboard!', 'info');
        }
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}
