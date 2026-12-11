import { LightningElement, wire } from 'lwc';
import { publish, MessageContext } from 'lightning/messageService';
import QUOTE_CHANNEL from '@salesforce/messageChannel/QuoteMessageChannel__c';

export default class QuoteEditor extends LightningElement {
    @wire(MessageContext)
    messageContext;

    handleSaveSuccess() {
        const payload = {
            quoteId: '0Q05g000000XXXXAAA',
            actionType: 'REFRESH'
        };
        publish(this.messageContext, QUOTE_CHANNEL, payload);
    }
}
