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
    "sha256": "2cadbddb00353ec26f7b175cc546ad28005e083d73ce4fabe1319fab775b6a52",
    "definer": true,
    "volatility": "v"
  },
  "hft.p2_bump_source_revision_v1": {
    "args": "",
    "sha256": "3266bd6b0259d8d18582b0618e1e0afb15cbfd4f31b1729697ff56e146380a07",
    "definer": false,
    "volatility": "v"
  },
  "hft.p2_bump_unposted_receipt_revision_v1": {
    "args": "",
    "sha256": "36edaf4cacdf405c6e6484613aaa8920a966d1a78b06f7eb49b3b1d6a0901f01",
    "definer": false,
    "volatility": "v"
  },
  "hft.hf107_issue_receipt_source_v1": {
    "args": "text, text, text, text, bigint, bigint, text, text, jsonb",
    "sha256": "8ce8ebb6d72157ec1e1dd5c2c8965ff872d4a5342b3cba877bfe4279ae943103",
    "definer": true,
    "volatility": "v"
  },
  "hft_grn_workflow.receiving_v3": {
    "args": "text, text, text, text, bigint, bigint, text, text, jsonb",
    "sha256": "4573f4ccde4b8af83730ea21bafbd15169019c4402069df6874af5dfc618475a",
    "definer": true,
    "volatility": "v"
  },
  "hft.p0_resolve_count_leaf_v1": {
    "args": "text, text, text",
    "sha256": "101c24a4ecaa3bf395455c6781a787093eacd7bc6ffbd396e4774199199d752f",
    "definer": false,
    "volatility": "v"
  },
  "hft.ops_a2_resolve_signed_grn_line_v3": {
    "args": "jsonb, jsonb",
    "sha256": "8bc960673fd71b625e6b34cd3a561755d03d03a25d99ecaa55f63c33fa42e060",
    "definer": false,
    "volatility": "s"
  },
  "hft.p2_bump_line_revision_v1": {
    "args": "",
    "sha256": "c275f54606cc96c3ca014ccc5e281c3f149463e9718bcf12bf7ba684a5720978",
    "definer": true,
    "volatility": "v"
  },
  "hft.hf108_current_receipt_revision_v1": {
    "args": "uuid",
    "sha256": "b6065ba27856bb7873d83cb40cc7e797612ae69c1c51361b5027accb9e5c7e45",
    "definer": false,
    "volatility": "s"
  },
  "hft.hf108_correct_receipt_v1": {
    "args": "text, text, text, text, bigint, bigint, text, text, jsonb",
    "sha256": "4c6082aaa935b6b8351fe1f0b98bc7a383c21d592d68a19576472408c55f6434",
    "definer": true,
    "volatility": "v"
  }
};
