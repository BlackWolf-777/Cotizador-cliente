import './globals.css';
import './fase2.css';
import { cookies } from 'next/headers';
import Nav from '@/components/Nav';
import Perfil from '@/components/Perfil';
import TabsCotizar from '@/components/TabsCotizar';
import { perfilValido } from '@/lib/perfil';
import { q } from '@/lib/db';
import { leerTokenCliente } from '@/lib/portal';
import { DEMO } from '@/lib/demo';

export const metadata = { title: process.env.DEMO_MODE === '1' ? 'Cotizador DT · Demo' : 'Cotizador DT', description: 'Liquidaciones del Depósito Temporal Callao' };

export default async function RootLayout({ children }) {
  const ck = await cookies();
  // Cliente del portal de transporte: vista mínima, sin menú interno
  if (await leerTokenCliente(ck.get('cli')?.value)) {
    return (
      <html lang="es"><body>
        <div className="portal-top"><img src="/logo.png" alt="Depósito Temporal" /><b>Portal de transporte</b></div>
        <main className="main">{children}</main>
      </body></html>
    );
  }
  const perfil = perfilValido(ck.get('perfil')?.value);
  let pendientes = 0;
  try {
    const [r] = await q(`SELECT count(*)::int n FROM liq.liquidacion WHERE estado = ANY ($1)`,
      [perfil === 'FACTURACION' || perfil === 'SUPERVISOR' ? ['EMITIDA', 'EN_REVISION'] : ['OBSERVADA']]);
    pendientes = r.n;
  } catch {}
  return (
    <html lang="es">
      <body>
        <div className="shell">
          <aside className="side">
            <div className="logo"><span>Cotizador</span> DT<small>Depósito Temporal Callao</small></div>
            <Nav perfil={perfil} pendientes={pendientes} />
            <Perfil perfil={perfil} demo={DEMO} />
          </aside>
          <main className="main">
            {DEMO && <div className="alert info no-print demo-banner"><b>Demo pública con datos ficticios.</b> Recorre todas las pantallas y simula cotizaciones
              (hasta 3 contenedores por consulta). Es de solo lectura: lo que emitas o registres no se guarda. Los clientes, agencias, contenedores y montos son ficticios.</div>}
            {!DEMO && !decodeURIComponent(ck.get('usuario')?.value || '').trim() && <div className="alert alto no-print">Escribe tu nombre en <b>Tu nombre</b> (menú de la izquierda). Todo lo que registras (liquidaciones, cargas, transporte, tarifas) lleva tu huella; sin nombre no se guarda nada.</div>}
            <TabsCotizar />{children}</main>
        </div>
      </body>
    </html>
  );
}
