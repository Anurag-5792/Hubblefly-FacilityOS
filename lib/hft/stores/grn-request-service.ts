import {validateReceiptSource,assertReceiptSourceBatch,correctionActions,validateReceiptCorrection,assertCorrectionRead,assertCorrectionResult} from './receipt-source-contract.ts';
import {receivingActions,receivingWrites,validateReceiving,assertReceivingReadback} from './receiving-contract.ts';
import {validateGrnWorkflow,assertCommittedGrnReadback} from './grn-workflow-contract.ts';

export function prepareGrnRequest(body:unknown){
 if(!body||typeof body!=='object'||Array.isArray(body))throw Error('HF105_INPUT_DENIED');
 const p=body as Record<string,unknown>;
 return correctionActions.some(a=>a===p.action)?validateReceiptCorrection(p):['ISSUE_RECEIPT_SOURCE','READ_RECEIPT_SOURCE'].includes(String(p.action))?validateReceiptSource(p):receivingActions.some(a=>a===p.action)?validateReceiving(p):validateGrnWorkflow(p);
}
