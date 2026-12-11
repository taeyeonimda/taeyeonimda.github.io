import { LightningElement } from 'lwc';

export default class ParentContainer extends LightningElement {
    removedItemIdMessage = '대기 중';

    handleItemRemove(event) {
        const itemId = event.detail.itemId;
        this.removedItemIdMessage = `Removed Item ID: ${itemId}`;
        console.log(`Removed Item ID: ${itemId}`);
    }
}
