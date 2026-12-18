import type {ReactNode} from 'react';
import Link from 'next/link';
import s from './summary-cards.module.css';
export type SummaryCard={label:string;value:ReactNode;note?:string;href?:string;onClick?:()=>void;critical?:boolean};
export default function SummaryCards({cards,label='Workspace summary'}:{cards:readonly SummaryCard[];label?:string}){
 if(!cards.length)return null;
 return <section className={s.grid} aria-label={label}>{cards.map(card=>{
  const body=<><span>{card.label}</span><strong>{card.value??'—'}</strong>{card.note&&<small>{card.note}</small>}{(card.href||card.onClick)&&<span className={s.open} aria-hidden="true">↗</span>}</>;
  return card.href?<Link className={s.card} key={card.label} href={card.href} data-critical={!!card.critical}>{body}</Link>:card.onClick?<button className={s.card} type="button" key={card.label} onClick={card.onClick} data-critical={!!card.critical}>{body}</button>:<div className={s.card} key={card.label} data-critical={!!card.critical}>{body}</div>;
 })}</section>;
}
