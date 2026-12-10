import { cotizarIntegracion } from '@/lib/integracion';

export const dynamic = 'force-dynamic';
export const metadata = { title: 'Integración · Cotizador DT' };

const MAPEO = [
  ['Nueva operación → elegir registro DT', 'BL o contenedores', 'Se envían tal cual; las características salen de la data del DT / AS400 (no se vuelven a escribir)'],
  ['Variables de la operación (clase, tamaño, línea, puerto…)', 'caracteristicas', 'Las devuelve el motor; el sistema de operaciones solo las muestra'],
  ['Match cotización', 'POST /api/v1/cotizar', 'Reemplaza el match: el motor aplica las reglas del acuerdo (cliente o agencia) y la evidencia'],
  ['Conceptos de liquidación', 'servicios[] con categoria DT / ALMACENAJE', 'Con precio, cantidad, código de material y evidencia'],
  ['Servicios adicionales (transporte, cuadrilla, SINI…)', 'servicios[] con categoria TRANSPORTE / RECURSOS / PUERTO', 'Transporte recibe subtipo DRY / IMO / REEFER para su trazabilidad'],
  ['Agregar servicios (opcionales)', 'opcionales[]', 'Pernocte, zonas de transporte, stand by… los elige el ejecutivo'],
  ['Procede a facturar', 'Emitir en el cotizador o POST /api/v1/facturas', 'El número de factura vuelve y la liquidación queda facturada'],
];

export default async function Integracion({ searchParams }) {
  const sp = await searchParams;
  const bl = (sp.bl || '').toUpperCase().trim();
  const esCnt = /^[A-Z]{4}\d{7}$/.test(bl);
  const ejemplo = bl ? await cotizarIntegracion({ bl: esCnt ? null : bl, contenedores: esCnt ? [bl] : [], fecha_retiro: new Date().toLocaleDateString('en-CA', { timeZone: 'America/Lima' }) }) : null;
  return (
    <>
      <h1>Integración con el sistema de operaciones</h1>
      <p className="sub">El cotizador funciona como el <b>motor de precios</b> del ERP: El sistema de operaciones gestiona la operación, los proveedores y los costos; el cotizador
        calcula qué se cobra y cuánto, por reglas, y prepara la factura. El sistema de operaciones no necesita cotizaciones por cada combinación de variables.</p>

      <div className="two">
        <div className="card">
          <h2>1. Cotizar (reemplaza el “Match cotización”)</h2>
          <pre className="json">{`POST /api/v1/cotizar
x-api-key: <INTEGRACION_KEY>
Content-Type: application/json

{ "bl": "XIA1989243", "fecha_retiro": "2026-12-01" }
// o bien { "contenedores": ["BMOU4818065"] }`}</pre>
          <p className="muted" style={{ fontSize: 13 }}>Devuelve por contenedor: características, cliente a facturar, acuerdo aplicado, <b>servicios</b> calculados
            (concepto, cantidad, precio, código de material, categoría, evidencia), <b>opcionales</b>, totales y alertas.</p>
        </div>
        <div className="card">
          <h2>2. Devolver la factura emitida</h2>
          <pre className="json">{`POST /api/v1/facturas
x-api-key: <INTEGRACION_KEY>

{ "factura": "F154-00091221", "fecha": "2026-11-27",
  "total": 617.02, "liquidaciones": ["LQ-000123"] }`}</pre>
          <p className="muted" style={{ fontSize: 13 }}>Registra la factura y deja las liquidaciones como facturadas: el ejecutivo lo ve en su seguimiento y en los reportes.</p>
        </div>
      </div>

      <div className="card tw">
        <h2>Cómo encaja en las pantallas del sistema de operaciones</h2>
        <table><thead><tr><th>En el sistema de operaciones hoy</th><th>Cotizador</th><th>Qué cambia</th></tr></thead>
          <tbody>{MAPEO.map(([a, b, c]) => <tr key={a}><td>{a}</td><td className="mono">{b}</td><td className="muted">{c}</td></tr>)}</tbody></table>
      </div>

      <div className="card">
        <h2>Probar con un BL</h2>
        <form className="row"><label className="f">BL o contenedor<input name="bl" defaultValue={bl} placeholder="XIA1989243" /></label><button className="btn p">Ver respuesta</button></form>
        {ejemplo && !ejemplo.ok && <div className="alert alto">{ejemplo.error}</div>}
        {ejemplo?.ok && ejemplo.contenedores.filter((c) => !c.ok).map((c) => <div key={c.contenedor} className="alert alto">{c.contenedor}: {c.error}</div>)}
        {ejemplo && <>
          {ejemplo.ok && ejemplo.contenedores.filter((c) => c.ok).map((c) => <div key={c.contenedor} className="tw" style={{ marginTop: 12 }}>
            <b className="mono">{c.contenedor}</b> <span className="muted">· {c.cliente?.razon_social} · acuerdo {c.acuerdo?.nombre} · total {c.totales?.total}</span>
            <table style={{ marginTop: 6 }}><thead><tr><th>Concepto</th><th>Categoría</th><th>Cód. material</th><th className="n">Cant.</th><th className="n">Precio</th><th>Evidencia</th></tr></thead>
              <tbody>{c.servicios.map((x) => <tr key={x.item}><td>{x.concepto}</td><td>{x.categoria}{x.subtipo ? ' · ' + x.subtipo : ''}</td>
                <td className="mono">{x.codigo_material || <span className="muted">rubro {x.rubro ?? '—'}</span>}</td><td className="n">{x.cantidad}</td><td className="n">{x.precio_venta}</td>
                <td className="muted" style={{ fontSize: 12 }}>{x.evidencia}</td></tr>)}</tbody></table></div>)}
          <details style={{ marginTop: 10 }}><summary>Respuesta JSON completa</summary><pre className="json">{JSON.stringify(ejemplo, null, 2)}</pre></details>
        </>}
      </div>
      <p className="muted" style={{ fontSize: 12 }}>La llave de integración se configura como variable <span className="mono">INTEGRACION_KEY</span> en el servidor y se entrega solo al equipo de TI.
        Sin ella, la API responde 503.</p>
    </>
  );
}
