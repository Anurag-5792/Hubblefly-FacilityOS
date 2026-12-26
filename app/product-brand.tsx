import Image from 'next/image';
import logo from './assets/hubblefly-official-logo.png';
import s from './product-shell.module.css';
export function ProductBrand(){
 return <div className={s.brand}><span className={s.symbol}><Image src={logo} alt="" className={s.mark}/></span><strong>HFT-OS</strong></div>;
}
