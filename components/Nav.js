'use client';
import Link from 'next/link';
import { usePathname } from 'next/navigation';

const TODOS = ['EJECUTIVO', 'FACTURACION', 'SUPERVISOR', 'CONSULTA', 'COMERCIAL'];
const ITEMS = [
  ['/', 'Inicio', TODOS], ['/cotizar', 'Cotizar', ['EJECUTIVO', 'SUPERVISOR', 'CONSULTA']],
  ['/facturacion', 'Facturación', TODOS], ['/historial', 'Historial', TODOS], ['/reportes', 'Reportes', TODOS],
  ['/comercial', 'Comercial', ['COMERCIAL', 'SUPERVISOR', 'CONSULTA']],
  ['/tarifario', 'Tarifario', TODOS], ['/cargar', 'Cargar datos', ['EJECUTIVO', 'SUPERVISOR']],
  ['/integracion', 'Integración', ['SUPERVISOR', 'CONSULTA', 'EJECUTIVO']],
  ['/transporte', 'Transporte', ['EJECUTIVO', 'SUPERVISOR', 'CONSULTA', 'TRANSPORTE']],
  ['/salud', 'Salud del sistema', TODOS],
];
export default function Nav({ perfil = 'EJECUTIVO', pendientes = 0 }) {
  const p = usePathname();
  return (
    <nav className="nav">
      {ITEMS.filter(([, , roles]) => roles.includes(perfil)).map(([href, label]) => (
        <Link key={href} href={href} className={(href === '/' ? p === '/' : p.startsWith(href) || (href === '/cotizar' && p.startsWith('/carga-suelta'))) ? 'on' : ''}>
          {label}{href === '/facturacion' && pendientes > 0 && <span className="badge">{pendientes}</span>}</Link>
      ))}
    </nav>
  );
}
