import { Suspense } from 'react';
import { q } from '@/lib/db';
import { DEMO } from '@/lib/demo';
import Cotizador from './Cotizador';

export const dynamic = 'force-dynamic';

export default async function Page() {
  const tarifarios = await q(`SELECT t.codigo, c.id AS cliente_id, c.nombre_corto AS cliente FROM tarifas.tarifario t JOIN core.cliente c ON c.id = t.cliente_id
    WHERE t.operacion = 'IMPO_FCL' ORDER BY c.nombre_corto, t.vigente_desde DESC`);
  // Demo pública: ejemplos al azar de 2 o 3 contenedores que cotizan con su acuerdo
  const sugerencias = DEMO ? await q(`SELECT bl, contenedores, cliente, agencia, fecha::text FROM demo.sugerencia
    WHERE operacion = 'IMPO' ORDER BY random() LIMIT 12`).catch(() => []) : [];
  return (
    <>
      <h1>Cotizar</h1>
      <p className="sub">Pega contenedores o BL. El sistema toma las características del contenedor de la data del DT, aplica el tarifario del acuerdo comercial (con el cliente o con su agencia de aduana),
        suma los costos del DT (Control Movilizaciones) y los del puerto (Servicios adicionales). Si algo no está en la data del DT, no se cotiza.</p>
      <Suspense fallback={<div className="card">Cargando…</div>}><Cotizador modo="IMPO" tarifarios={tarifarios} sugerencias={sugerencias} /></Suspense>
    </>
  );
}
