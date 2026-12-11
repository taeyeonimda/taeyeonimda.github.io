import { LightningElement, wire, track } from 'lwc';
import { subscribe, unsubscribe, APPLICATION_SCOPE, MessageContext } from 'lightning/messageService';
import QUOTE_CHANNEL from '@salesforce/messageChannel/QuoteMessageChannel__c';

export default class QuoteSummaryHeader extends LightningElement {
    subscription = null;
    @track lastMessage = null;

    @wire(MessageContext)
    messageContext;

    connectedCallback() {
        this.subscribeToMessageChannel();
    }

    disconnectedCallback() {
        this.unsubscribeFromMessageChannel();
    }

    subscribeToMessageChannel() {
        if (!this.subscription) {
            this.subscription = subscribe(
                this.messageContext,
                QUOTE_CHANNEL,
                (message) => this.handleMessage(message),
                { scope: APPLICATION_SCOPE }
            );
        }
    }

    unsubscribeFromMessageChannel() {
        if (this.subscription) {
            unsubscribe(this.subscription);
            this.subscription = null;
        }
    }

    handleMessage(message) {
        this.lastMessage = message;
        if (message.actionType === 'REFRESH') {
            console.log(`Header refreshed for Quote: ${message.quoteId}`);
        }
    }
}
