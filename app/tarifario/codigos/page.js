import Link from 'next/link';
import { cookies } from 'next/headers';
import { q } from '@/lib/db';
import { perfilValido, puede } from '@/lib/perfil';
import Codigos from './Codigos';

export const dynamic = 'force-dynamic';

export default async function Page() {
  const filas = await q(`SELECT cf.*, (SELECT count(*) FROM tarifas.regla r WHERE r.codigo_rubro = cf.rubro AND r.activo)::int reglas
    FROM tarifas.codigo_facturacion cf ORDER BY cf.categoria, cf.rubro, cf.puerto`);
  const perfil = perfilValido((await cookies()).get('perfil')?.value);
  return (
    <>
      <p className="muted" style={{ margin: '0 0 6px' }}><Link href="/tarifario">← Tarifario</Link></p>
      <h1>Códigos de facturación</h1>
      <p className="sub">Cada rubro del tarifario se liga al código de material con que se factura. El ejecutivo no lo ve ni lo escribe:
        la prefactura, el XML para SUNAT y la integración con el sistema de operaciones lo toman de aquí. La categoría ordena los servicios por área (por ejemplo, transporte).</p>
      <Codigos filas={JSON.parse(JSON.stringify(filas))} editable={puede(perfil, 'facturar')} />
    </>
  );
}
