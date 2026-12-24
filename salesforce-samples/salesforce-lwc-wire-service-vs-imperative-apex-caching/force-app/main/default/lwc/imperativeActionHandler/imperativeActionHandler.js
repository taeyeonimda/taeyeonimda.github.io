import { LightningElement, api } from 'lwc';
import updateStageStatus from '@salesforce/apex/OpportunityService.updateStageStatus';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';

export default class ImperativeActionHandler extends LightningElement {
    @api recordId;
    isLoading = false;

    // async/await를 활용한 선형적이고 깔끔한 비동기 제어
    async handleStagePromotion(event) {
        const targetStage = event.target.dataset.stage;
        this.isLoading = true;

        try {
            // Imperative 호출은 cacheable=true가 없는 Apex 메서드도 자유롭게 호출 가능
            const result = await updateStageStatus({
                opportunityId: this.recordId,
                newStage: targetStage
            });

            this.showToast('성공', `${result.Name} 레코드가 변경되었습니다.`, 'success');
            
            // 후속 이벤트 디스패치 (예: 부모 컴포넌트에 통보)
            this.dispatchEvent(new CustomEvent('recordsaved', { detail: { recordId: this.recordId } }));

        } catch (error) {
            // 실무형 에러 파싱: Apex Custom Exception 또는 Platform Validation 분기
            const errorMessage = this.reduceErrors(error);
            this.showToast('오류 발생', errorMessage, 'error');
        } finally {
            this.isLoading = false;
        }
    }

    // Apex 에러 객체(FetchResponse 또는 배열 형태)에서 메시지를 안전하게 추출하는 유틸
    reduceErrors(error) {
        if (!error) return '알 수 없는 오류가 발생했습니다.';
        if (typeof error === 'string') return error;
        if (error.body && typeof error.body.message === 'string') return error.body.message;
        if (error.body && Array.isArray(error.body)) return error.body.map(e => e.message).join(', ');
        return error.message || JSON.stringify(error);
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}
