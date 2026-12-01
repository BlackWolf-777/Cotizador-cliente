import './globals.css';
import './fase2.css';
import { cookies } from 'next/headers';
import Nav from '@/components/Nav';
import Perfil from '@/components/Perfil';
import TabsCotizar from '@/components/TabsCotizar';
import { perfilValido } from '@/lib/perfil';
import { q } from '@/lib/db';

export const metadata = { title: 'Cotizador DT', description: 'Cotizador y liquidaciones de un depósito temporal (demo con datos ficticios)' };

export default async function RootLayout({ children }) {
  const perfil = perfilValido((await cookies()).get('perfil')?.value);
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
            <div className="logo"><span>Cotizador</span> DT<small>Depósito temporal · demo</small></div>
            <div className="demo">Datos ficticios para demostración. La demo se reinicia cada día.</div>
            <Nav perfil={perfil} pendientes={pendientes} />
            <Perfil perfil={perfil} />
          </aside>
          <main className="main"><TabsCotizar />{children}</main>
        </div>
      </body>
    </html>
  );
}
