'use client';
import Link from 'next/link';
import { usePathname } from 'next/navigation';

// Cotizar se divide por tipo de operación: cada una tiene su propia lógica y requisitos
const TABS = [
  ['/cotizar', 'Importación', 'Contenedores FCL'],
  ['/cotizar/exportacion', 'Exportación', 'Por BL, fechas de la data del DT'],
  ['/cotizar/uso-area', 'Uso de área', 'Facturas del puerto, por cliente'],
  ['/carga-suelta', 'Carga suelta', 'Stock, mensual y depósito simple'],
];
export default function TabsCotizar() {
  const p = usePathname();
  if (!p.startsWith('/cotizar') && !p.startsWith('/carga-suelta')) return null;
  const activo = p.startsWith('/carga-suelta') ? '/carga-suelta' : p.startsWith('/cotizar/exportacion') ? '/cotizar/exportacion' : p.startsWith('/cotizar/uso-area') ? '/cotizar/uso-area' : '/cotizar';
  return (
    <div className="tabs-op no-print">
      {TABS.map(([href, t, s]) => (
        <Link key={href} href={href} className={activo === href ? 'on' : ''}><b>{t}</b><small>{s}</small></Link>))}
    </div>
  );
}
