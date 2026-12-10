import { Suspense } from 'react';
import { q } from '@/lib/db';
import UsoArea from './UsoArea';

export const dynamic = 'force-dynamic';

export default async function Page() {
  // Clientes con uso de área (pendiente o liquidado) y lo pendiente por moneda
  // Una sola lectura de liq.uso_area(): por cliente con acuerdo y lo pendiente sin cliente reconocido
  const filas = await q(`SELECT parte_id, parte, (SELECT tipo FROM core.cliente WHERE id = parte_id) tipo_acuerdo,
      count(*) FILTER (WHERE estado = 'PENDIENTE') pendientes,
      coalesce(sum(monto) FILTER (WHERE estado = 'PENDIENTE' AND moneda = 'USD'), 0) usd,
      coalesce(sum(monto) FILTER (WHERE estado = 'PENDIENTE' AND moneda = 'PEN'), 0) pen,
      (min(fecha) FILTER (WHERE estado = 'PENDIENTE'))::text desde
    FROM liq.uso_area() GROUP BY 1, 2 ORDER BY 2`);
  const clientes = filas.filter((f) => f.parte_id != null);
  const s0 = filas.find((f) => f.parte_id == null);
  const sin = { n: s0?.pendientes || 0, usd: s0?.usd || 0, pen: s0?.pen || 0 };
  return (
    <>
      <h1>Uso de área del puerto</h1>
      <p className="sub">El uso de área que factura el puerto (DPW en soles, APM en dólares) no se suma a la liquidación del contenedor:
        se liquida aparte, por cliente y rango de fechas, para que el cliente pueda revisar las facturas del puerto antes de dar su visto bueno
        sin detener la liquidación del servicio. Cada factura del puerto ya liquidada queda apagada y no se vuelve a emitir.</p>
      <Suspense fallback={<div className="card">Cargando…</div>}><UsoArea clientes={clientes} sinAcuerdo={sin} /></Suspense>
    </>
  );
}
