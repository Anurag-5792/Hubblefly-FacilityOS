import Image from 'next/image';
import logo from './assets/hubblefly-official-logo.png';
import s from './product-shell.module.css';
export function ProductBrand(){
 return <div className={s.brand}><Image src={logo} width={40} height={33} alt="" className={s.mark}/><div><strong>FacilityOS</strong><span>Hubblefly Technologies</span></div></div>;
}
