export const GRN_FUNCTION_PINS:Readonly<Record<string,{args:string;sha256:string;definer:boolean;volatility:string}>>={
  "hft_grn_workflow.deny_change_v1": {
    "args": "",
    "sha256": "3889bdfdbe1f124589609d218627d104195a870faa200effd2a6ff73cca88b5e",
    "definer": false,
    "volatility": "v"
  },
  "hft_grn_workflow.quantity_micro_v1": {
    "args": "text",
    "sha256": "58cc44cd451bda1aa3b0c5038228a9d2e9074e8f87b53a85160497005f963d2c",
    "definer": false,
    "volatility": "i"
  },
  "hft_grn_workflow.dispatch_v1": {
    "args": "text, text, text, text, bigint, bigint, text, text, jsonb",
    "sha256": "f0712f3d6521721b90b771a049c19a5344a596343eaca43e5ba3978f1254d793",
    "definer": true,
    "volatility": "v"
  },
  "hft_grn_workflow.legacy_qc_fence_v1": {
    "args": "",
    "sha256": "de910c8d0bd03dfcf82ae21169bf355fceebc7b8767fb833032edbb646fbc235",
    "definer": false,
    "volatility": "v"
  },
  "hft_grn_workflow.receiving_v2": {
    "args": "text, text, text, text, bigint, bigint, text, text, jsonb",
    "sha256": "d5fcfd7f5a93ffc551e926e3fb272ec36d05c749e9a0e13fb934f6feb33edb91",
    "definer": true,
    "volatility": "v"
  }
};
