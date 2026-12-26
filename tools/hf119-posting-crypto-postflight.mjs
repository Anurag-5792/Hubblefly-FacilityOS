/** Compile only the guarded grant delta; no connection or STOP removal. */
import {providerCryptoCtes,POSTING_CATALOG_PROFILE} from '../lib/hft/live/provider-crypto-admission.ts';
export function compilePostingCryptoDelta(src,nativeSha){
 if(!/^[0-9a-f]{64}$/.test(nativeSha)||nativeSha==='0'.repeat(64))throw Error('HF119_NATIVE_PIN_REQUIRED');
 const old="DO $hf119_preflight$ BEGIN RAISE EXCEPTION 'HF119_EXACT_PREDECESSOR_CATALOG_PIN_REQUIRED'; END $hf119_preflight$;";
 const next="DO $hf119_postflight$ BEGIN RAISE EXCEPTION 'HF119_EXACT_SUCCESSOR_CATALOG_PIN_REQUIRED'; END $hf119_postflight$;";
 const stop="DO $STOP_HF119_POSTING_CRYPTO$ BEGIN RAISE EXCEPTION 'HF119_POSTING_CRYPTO_INSTALLATION_NOT_ADMITTED'; END $STOP_HF119_POSTING_CRYPTO$;";
 if([old,next,stop].some(a=>src.split(a).length!==2))throw Error('HF119_SOURCE_ANCHOR_DENIED');
 const check=(tag,posting)=>'DO $'+tag+'$ BEGIN IF NOT EXISTS(WITH '+providerCryptoCtes({HFT_PROVIDER_CRYPTO_NATIVE_SHA256:nativeSha,...(posting?{HFT_PROVIDER_POSTING_CATALOG_PROFILE:POSTING_CATALOG_PROFILE}:{})})+" SELECT 1 FROM hf_capsule WHERE crypto_safe AND crypto_present) THEN RAISE EXCEPTION 'HF119_CAPSULE_CATALOG_DENIED'; END IF; END $"+tag+'$;';
 return src.replace(old,()=>check('hf119_preflight',false)).replace(next,()=>check('hf119_postflight',true));
}
