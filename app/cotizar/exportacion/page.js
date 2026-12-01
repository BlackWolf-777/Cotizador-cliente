import Link from 'next/link';
import { q } from '@/lib/db';
import { fecha } from '@/lib/format';

export const dynamic = 'force-dynamic';

export default async function Exportacion() {
  const tars = await q(`SELECT t.codigo, t.nombre, t.vigente_desde, c.razon_social FROM tarifas.tarifario t JOIN core.cliente c ON c.id = t.cliente_id
    WHERE t.operacion = 'EXPO_FCL' ORDER BY c.razon_social`);
  return (
    <>
      <h1>Cotizar exportación</h1>
      <p className="sub">Exportación tiene su propia lógica: el contenedor entra vacío o lleno para embarque, con fechas de corte de la nave. Esta pestaña está en preparación.</p>
      <div className="two">
        <div className="card">
          <h2>Lo que necesitamos definir</h2>
          <ul style={{ margin: 0, paddingLeft: 18, lineHeight: 1.7 }}>
            <li>Fuente de datos: booking, nave, viaje y fecha de corte (cut-off).</li>
            <li>Servicios típicos: recepción del lleno, llenado o consolidado, pesaje (VGM), precinto, traslado a puerto (gate in).</li>
            <li>Almacenaje: días libres hasta el embarque y qué pasa si la nave se retrasa (roll-over).</li>
            <li>Reefer: conexión y monitoreo hasta el embarque.</li>
            <li>A quién se factura: exportador o agencia, igual que en importación.</li>
          </ul>
        </div>
        <div className="card">
          <h2>Tarifarios de exportación cargados</h2>
          {tars.length === 0 ? <p className="muted" style={{ marginTop: 0 }}>Aún no hay ninguno. Se cargan con la misma <Link href="/tarifario/ficha">ficha de acuerdo comercial</Link>, eligiendo la operación “Exportación FCL”.</p>
            : <table><tbody>{tars.map((t) => <tr key={t.codigo}><td>{t.razon_social}</td><td className="mono">{t.codigo}</td><td>desde {fecha(t.vigente_desde)}</td></tr>)}</tbody></table>}
          <p className="muted" style={{ fontSize: 12 }}>Cuando tengamos un caso real (un booking con su tarifario), armamos aquí el cotizador de exportación.</p>
        </div>
      </div>
    </>
  );
}
