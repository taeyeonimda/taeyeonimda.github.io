import { LightningElement, api } from 'lwc';

export default class ChildComponent extends LightningElement {
    _recordDetail;
    localRecord = {};

    @api 
    get recordDetail() {
        return this._recordDetail;
    }
    set recordDetail(value) {
        this._recordDetail = value;
        this.localRecord = value ? { ...value } : {};
    }

    handleStatusChange(event) {
        this.localRecord.Status = event.target.value;
        
        this.dispatchEvent(new CustomEvent('statuschange', {
            detail: { updatedStatus: this.localRecord.Status }
        }));
    }

    @api
    resetForm() {
        const inputFields = this.template.querySelectorAll('lightning-input');
        if (inputFields) {
            inputFields.forEach(field => field.reset());
        }
    }
}
