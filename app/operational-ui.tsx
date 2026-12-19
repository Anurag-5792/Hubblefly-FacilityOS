import type {ReactNode} from 'react';
import s from './administration.module.css';
export type ListState='loading'|'ready'|'error';
export function EmptyRows({columns,state,title,description}:{columns:number;state:ListState;title:string;description?:string}){
 return <tr><td colSpan={columns} className={s.emptyCell} aria-busy={state==='loading'}><strong>{state==='loading'?'Loading records…':state==='error'?'Records unavailable':title}</strong><span>{state==='loading'?'Checking the current authorized workspace.':state==='error'?'Check the status message above and refresh.':description}</span></td></tr>;
}
export function StatePill({active,children}:{active?:boolean;children:ReactNode}){return <span className={s.statusPill} data-active={active===true}>{children}</span>;}
export function focusEditor(id:string){const el=document.getElementById(id);if(!el)return;el.scrollIntoView({block:'start'});el.focus({preventScroll:true});}
