import { LightningElement } from 'lwc';

export default class ChildLineItem extends LightningElement {
    handleRemove() {
        const removeEvent = new CustomEvent('itemremove', {
            detail: { itemId: '00k5g000001234AAA' },
            bubbles: false,
            composed: false
        });
        this.dispatchEvent(removeEvent);
    }
}
