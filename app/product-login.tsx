import {ProductBrand} from './product-brand';
import {Icon} from './masters/live/workspace-components';
import s from './product-shell.module.css';
export function ProductLogin({checking=false,error=false,onRetry}:{checking?:boolean;error?:boolean;onRetry?:()=>void}){
 return <main className={s.loginPage}>
  <header className={s.loginHeader}><ProductBrand/><span>Employee workspace</span></header>
  <div className={s.loginLayout}>
   <section className={s.loginIntro}><p className={s.eyebrow}>HFT-OS</p><h1>One workspace.<br/>Connected operations.</h1><p>Manage your people, materials and facility operations in one place.</p><div className={s.loginFeatures}><span><Icon name="box"/>Materials and stores</span><span><Icon name="people"/>People and access</span><span><Icon name="lock"/>Secure workspace</span></div></section>
   <section className={s.loginCard}><div className={s.loginIcon}><Icon name="lock"/></div><h1>Sign in</h1><p>Use your registered Google account to access HFT-OS.</p>
    {checking?<p role="status" className={s.feedback}>Checking your session…</p>:<><a className={s.googleButton} href="/api/hft/live-masters/auth/start?return=employee"><span aria-hidden="true" className={s.googleMark}>G</span>Continue with Google<Icon name="chevron"/></a>{error&&<div role="alert" className={s.feedback}>Unable to verify your session. Sign in again or contact your administrator.{onRetry&&<button type="button" onClick={onRetry}>Try again</button>}</div>}</>}
    <div className={s.loginNote}>Access is limited to your assigned role and facility. Contact your administrator if your account is not registered.</div>
   </section>
  </div><footer className={s.loginFooter}>HFT-OS · <a href="/about">About HFT-OS</a> · <a href="/privacy">Privacy policy</a> · <a href="/terms">Terms of use</a></footer>
 </main>;
}
