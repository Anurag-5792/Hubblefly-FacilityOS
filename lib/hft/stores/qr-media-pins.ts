/** Exact PostgreSQL function body pins from guarded HF102 source. */
export const QR_MEDIA_FUNCTION_PINS:Readonly<Record<string,{args:string;sha256:string;definer:boolean;volatility:string}>>={
  "hft_qr_media.deny_change_v1": {
    "args": "",
    "sha256": "667e23e264bd96250074b114c22e6763ee003e219f14cea4f87378ad8735ee39",
    "definer": false,
    "volatility": "v"
  },
  "hft_qr_media.canonical_identity_v1": {
    "args": "text, text, text, text, jsonb",
    "sha256": "a224f74cc9066458ec567ecb2a39b490138b32e4e608145faeea879c97dffd17",
    "definer": false,
    "volatility": "s"
  },
  "hft_qr_media.dispatch_v1": {
    "args": "text, text, text, text, bigint, bigint, text, text, jsonb",
    "sha256": "1ba3561c66aa4afbc047d81057c7aada4b1a88f12f34ddaac29f488ffcf7341b",
    "definer": true,
    "volatility": "v"
  },
  "hft.hf102_primary_link_v1": {
    "args": "",
    "sha256": "d267d2c7abe6aed102ff542daae560c89ea9e972fc25e0275a8803efcb0b503b",
    "definer": true,
    "volatility": "v"
  },
  "hft.hf102_primary_revoke_v1": {
    "args": "",
    "sha256": "0c392c1faf6deea9f07fff58ea5aa8b5ce8f78d17c8bdc693bcdbeaa51e03b17",
    "definer": true,
    "volatility": "v"
  }
};
