import { Suspense } from 'react';
import { q } from '@/lib/db';
import { DEMO } from '@/lib/demo';
import Cotizador from '../Cotizador';

export const dynamic = 'force-dynamic';

export default async function Exportacion() {
  const tarifarios = await q(`SELECT t.codigo, c.id AS cliente_id, c.nombre_corto AS cliente FROM tarifas.tarifario t JOIN core.cliente c ON c.id = t.cliente_id
    WHERE t.operacion = 'EXPO_FCL' ORDER BY c.nombre_corto, t.vigente_desde DESC`);
  // Demo pública: ejemplos al azar de 2 o 3 contenedores que cotizan con su acuerdo
  const sugerencias = DEMO ? await q(`SELECT bl, contenedores, cliente, agencia, fecha::text FROM demo.sugerencia
    WHERE operacion = 'EXPO' ORDER BY random() LIMIT 12`).catch(() => []) : [];
  return (
    <>
      <h1>Cotizar exportación</h1>
      <p className="sub">Pega BL (booking) o contenedores. No se elige fecha: la salida al puerto depende de la nave y la ventana de embarque,
        así que se usan las fechas de la data del DT (ingreso al DT y salida al puerto). Si pasa los días libres, se cobra el almacenaje.
        Si el contenedor sigue en el DT, el cálculo es una proyección al día de hoy y se emite cuando registre la salida.</p>
      <Suspense fallback={<div className="card">Cargando…</div>}><Cotizador modo="EXPO" tarifarios={tarifarios} sugerencias={sugerencias} /></Suspense>
    </>
  );
}
