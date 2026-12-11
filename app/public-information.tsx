import Link from 'next/link';
import type {ReactNode} from 'react';
import {ProductBrand} from './product-brand';
import s from './public-information.module.css';
export function PublicInformation({title,children}:{title:string;children:ReactNode}){
 return <main className={s.page}><header className={s.header}><Link href="/about" aria-label="About HFT-OS"><ProductBrand/></Link><Link href="/login">Employee sign in</Link></header><article className={s.content}><h1>{title}</h1>{children}</article><footer className={s.footer}><Link href="/about">About HFT-OS</Link><Link href="/privacy">Privacy policy</Link><Link href="/terms">Terms of use</Link></footer></main>;
}
