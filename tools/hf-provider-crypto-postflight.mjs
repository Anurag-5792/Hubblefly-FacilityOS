/** Compile the exact Chat13 capsule's postflight only. No DB connection,
 * STOP removal, deployment, credentials or retained execution authority.
 */
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
import {providerCryptoCtes} from '../lib/hft/live/provider-crypto-admission.ts';
export const originalCapsuleSha256='361d9a0954ea4dad09c51ffa5ee73e5f6b4a2d5c44e3bc397cd4644c6552dd4a';
export function compileProviderCryptoAdapter(source,nativeSha){
 if(createHash('sha256').update(source).digest('hex')!==originalCapsuleSha256)throw Error('HF111_ADAPTER_SOURCE_PIN_DENIED');
 if(!/^[0-9a-f]{64}$/.test(nativeSha)||nativeSha==='0'.repeat(64))throw Error('HF111_PROVIDER_NATIVE_PIN_REQUIRED');
 const start=source.indexOf('DO $postflight$'),end=source.indexOf('END $postflight$;',start);
 if(start<0||end<start)throw Error('HF111_ADAPTER_POSTFLIGHT_ANCHOR_DENIED');
 const postflight='DO $hf_exact_crypto_postflight$ BEGIN IF NOT EXISTS(WITH '+providerCryptoCtes({HFT_PROVIDER_CRYPTO_NATIVE_SHA256:nativeSha})+' SELECT 1 FROM hf_capsule WHERE crypto_safe AND crypto_present) THEN RAISE EXCEPTION \'HF111_ADAPTER_CATALOG_DENIED\'; END IF; END $hf_exact_crypto_postflight$;';
 return source.slice(0,start)+postflight+source.slice(end+'END $postflight$;'.length);
}
if(process.argv[1]&&import.meta.url===new URL('file://'+process.argv[1]).href){
 const src=readFileSync(new URL('../review-candidates/hf111-provider-prerequisites/10-crypto-adapter.NONEXECUTABLE.sql',import.meta.url),'utf8');
 process.stdout.write(compileProviderCryptoAdapter(src,process.argv[2]??''));
}
