'use client';
import {createContext,useContext,useEffect,useId,useLayoutEffect,useRef,useState,type ReactNode} from 'react';
import admin from './administration.module.css';
import s from './action-dialog.module.css';

export const ActionStatus=createContext({busy:false,message:''});
export function ActionDialog({title,id,children,close,busy,message}:{title:string;id?:string;children:ReactNode;close:()=>void;busy?:boolean;message?:string}){
 const context=useContext(ActionStatus);
 const locked=busy??context.busy,notice=message??context.message;
 const initial=useRef(notice);
 const dialog=useRef<HTMLDialogElement>(null),body=useRef<HTMLDivElement>(null),label=useId();
 useLayoutEffect(()=>{
  const el=dialog.current!;
  const opener=document.activeElement,main=el.closest('#workspace-main');
  const top=main?.scrollTop,left=main?.scrollLeft;
  el.showModal();
  body.current?.focus({preventScroll:true});
  return()=>{
   el.close();
   if(opener instanceof HTMLElement&&opener.isConnected)opener.focus({preventScroll:true});
   if(main&&top!==undefined&&left!==undefined){main.scrollTop=top;main.scrollLeft=left;}
  };
 },[]);
 return <dialog ref={dialog} className={s.popup} aria-labelledby={label} onCancel={e=>{e.preventDefault();if(!locked)close();}}>
  <div className={s.top}><h2 id={label}>{title}</h2><button type="button" aria-label="Close dialog" disabled={locked} onClick={close}>×</button></div>
  <div className={s.feedback} role="status" aria-live="polite">{locked?'Saving…':notice!==initial.current?notice:''}</div>
  <div id={id} tabIndex={-1} className={s.body+' '+admin.editPanel} ref={body} inert={locked}>{children}</div>
 </dialog>;
}

export function Confirmation({children}:{children:ReactNode}){
 const [visible,setVisible]=useState(true);
 useEffect(()=>{const timer=setTimeout(()=>setVisible(false),7000);return()=>clearTimeout(timer);},[]);
 return visible?<div className={s.toast} role="status">{children}<button type="button" aria-label="Dismiss confirmation" onClick={()=>setVisible(false)}>×</button></div>:null;
}

// Restore the same page after a verified write replaces the table during its refresh.
export function useListPosition(state:string){
 const position=useRef<{top:number;left:number;loading:boolean}|null>(null);
 useLayoutEffect(()=>{
  const saved=position.current;
  if(!saved)return;
  if(state==='loading'){saved.loading=true;return;}
  if(!saved.loading)return;
  position.current=null;
  const main=document.getElementById('workspace-main');
  if(main&&state==='ready'){main.scrollTop=saved.top;main.scrollLeft=saved.left;}
 },[state]);
 return ()=>{
  const main=document.getElementById('workspace-main');
  if(main)position.current={top:main.scrollTop,left:main.scrollLeft,loading:false};
 };
}
