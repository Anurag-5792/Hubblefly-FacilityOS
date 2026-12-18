/** Keep long presentation expiries below the browser timer's signed 32-bit limit. */
export function scheduleSessionExpiry(expiresAt:number,onExpire:()=>void):()=>void{
 let stopped=false,timer:ReturnType<typeof setTimeout>|undefined;
 const arm=()=>{if(stopped)return;const remaining=expiresAt*1000-Date.now();
  if(!Number.isFinite(remaining)||remaining<=0){onExpire();return;}
  timer=setTimeout(arm,Math.min(remaining,12*60*60*1000));};
 timer=setTimeout(arm,Math.min(Math.max(0,expiresAt*1000-Date.now()),12*60*60*1000));
 return()=>{stopped=true;if(timer!==undefined)clearTimeout(timer);};
}
