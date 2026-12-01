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
  },
  "hft.p2_bump_source_revision_v1": {
    "args": "",
    "sha256": "5984933a37f35a31cab33d12596c39a2a55cbda0312bad7125bf0f4b02c12830",
    "definer": false,
    "volatility": "v"
  },
  "hft.p2_bump_unposted_receipt_revision_v1": {
    "args": "",
    "sha256": "37facee338313b761b77274a48330294121a70e1a7dfcaaad0573af50091ad0f",
    "definer": false,
    "volatility": "v"
  },
  "hft.hf107_issue_receipt_source_v1": {
    "args": "text, text, text, text, bigint, bigint, text, text, jsonb",
    "sha256": "78b33eb8d5fed9f518dd38da384a10b98b01244c037f7b5a4b2d4a2321771f49",
    "definer": true,
    "volatility": "v"
  },
  "hft_grn_workflow.receiving_v3": {
    "args": "text, text, text, text, bigint, bigint, text, text, jsonb",
    "sha256": "f2338d898f1719cff7d77858b733399bfd833644205073d90ec2c7928975c8bd",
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
  }
};
