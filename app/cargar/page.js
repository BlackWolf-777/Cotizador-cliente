import { q } from '@/lib/db';
import Cargador from './Cargador';
import { fecha, fechaHora } from '@/lib/format';

export const dynamic = 'force-dynamic';

export default async function Cargar() {
  const [m] = await q(`SELECT valor FROM core.parametro WHERE clave = 'CARGA_MANUAL'`);
  const manual = !m || Number(m.valor) !== 0; // 0 = TI ya conecta la data directo y esta pantalla queda solo como consulta
  const hist = await q(`SELECT id, tipo, archivo, filas, aceptadas, rechazadas, creado_por, creado_en FROM ops.importacion
    WHERE tipo <> 'PROGRAMACION' ORDER BY id DESC LIMIT 15`);
  // Contenedores cargados que todavía no se cotizan (Paita, Chancay, embarque directo…) y conceptos del puerto en stand by
  const standby = await q(`SELECT CASE WHEN motivo LIKE 'No es un número%' THEN 'Sin número de contenedor válido' ELSE motivo END motivo,
      count(*)::int n, min(fecha_ingreso_balanza) desde, max(fecha_ingreso_balanza) hasta
    FROM dt.contenedor_standby GROUP BY 1 ORDER BY 2 DESC`);
  const pendientes = await q(`SELECT array_to_string(faltan, ', ') faltan, count(*)::int n FROM dt.contenedor_pendiente GROUP BY 1 ORDER BY 2 DESC`);
  const conceptos = await q(`SELECT concepto, nota FROM tarifas.recupero_concepto WHERE tratamiento = 'STAND_BY' ORDER BY concepto`);
  return (
    <>
      <h1>Cargar datos</h1>
      {manual ? <>
        <p className="sub">Sube el Excel (.xlsx) o CSV tal como lo descargas. Cada carga reemplaza a la anterior de esa fuente y queda registrada.
          Cuando TI conecte la data directo, esta opción se apaga y aquí solo verás el historial.</p>
        <Cargador />
      </> : <div className="alert info">La data llega directo desde los sistemas de la empresa (conexión de TI). Aquí ves el resultado de cada envío.</div>}
      {(standby.length > 0 || pendientes.length > 0) && <div className="two">
        {standby.length > 0 && <div className="card tw">
          <h2>En stand by (cargados, aún no se cotizan)</h2>
          <table><thead><tr><th>Motivo</th><th className="n">Contenedores</th><th>Ingresos</th></tr></thead>
            <tbody>{standby.map((s) => <tr key={s.motivo}><td>{s.motivo}</td><td className="n">{s.n.toLocaleString('es-PE')}</td>
              <td className="muted">{s.desde ? `${fecha(s.desde)} al ${fecha(s.hasta)}` : '—'}</td></tr>)}</tbody></table>
          {conceptos.length > 0 && <p className="muted" style={{ fontSize: 12, marginBottom: 0 }}>Conceptos del puerto en stand by (no se cobran al cliente por ahora):{' '}
            {conceptos.map((c) => c.concepto.toLowerCase()).join(', ')}.</p>}
        </div>}
        {pendientes.length > 0 && <div className="card tw">
          <h2>Pendientes (les falta un dato para cotizar)</h2>
          <table><thead><tr><th>Falta</th><th className="n">Contenedores</th></tr></thead>
            <tbody>{pendientes.map((p) => <tr key={p.faltan}><td>{p.faltan}</td><td className="n">{p.n.toLocaleString('es-PE')}</td></tr>)}</tbody></table>
        </div>}
      </div>}
      <div className="card tw">
        <h2>Cargas anteriores</h2>
        <table><thead><tr><th>#</th><th>Fuente</th><th>Archivo</th><th className="n">Filas</th><th className="n">Válidas</th><th className="n">No cotizables</th><th>Fecha</th></tr></thead>
          <tbody>{hist.map((h) => <tr key={h.id}><td>{h.id}</td><td>{h.tipo.replace('_', ' ')}</td><td>{h.archivo}</td><td className="n">{h.filas}</td>
            <td className="n">{h.aceptadas}</td><td className="n">{h.rechazadas}</td><td className="muted">{fechaHora(h.creado_en)}{h.creado_por ? ' · ' + h.creado_por : ''}</td></tr>)}</tbody></table>
      </div>
    </>
  );
}
