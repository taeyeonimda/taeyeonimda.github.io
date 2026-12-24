import { LightningElement, wire, api } from 'lwc';
import getOppList from '@salesforce/apex/OpportunityController.getOppList';
import { refreshApex } from '@salesforce/apex';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';

export default class GoodRefreshExample extends LightningElement {
    @api recordId;
    opps = [];
    isLoading = false;

    // 1. refreshApex에 넘겨줄 원본 WiredResult 객체 보관용 변수 선언
    wiredOppResult;

    @wire(getOppList, { accountId: '$recordId' })
    wiredOpportunities(result) {
        // 원본 Result(내부적으로 캐시 키 식별자를 포함)를 보관
        this.wiredOppResult = result;
        const { data, error } = result;

        if (data) {
            this.opps = data;
        } else if (error) {
            this.showToast('Error', '데이터 조회 실패', 'error');
            this.opps = [];
        }
    }

    async handleDataChangeComplete() {
        this.isLoading = true;
        try {
            // 2. 반드시 원본 WiredResult를 인자로 전달해야 LDS 캐시가 무효화됨
            await refreshApex(this.wiredOppResult);
            this.showToast('Success', '데이터가 최신으로 갱신되었습니다.', 'success');
        } catch (error) {
            this.showToast('Error', '캐시 갱신 중 오류가 발생했습니다.', 'error');
        } finally {
            this.isLoading = false;
        }
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}
