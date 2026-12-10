import Link from 'next/link';
import { cookies } from 'next/headers';
import { q } from '@/lib/db';
import { usd, money, fecha, fechaHora } from '@/lib/format';
import { perfilValido, puede } from '@/lib/perfil';
import Bandeja from './Bandeja';
import Importar from './Importar';
import BuscarCliente from '@/components/BuscarCliente';

export const dynamic = 'force-dynamic';

const VISTAS = [['pendientes', 'Por facturar'], ['observadas', 'Observadas'], ['facturas', 'Facturas'], ['importar', 'Importar facturas de TI']];

export default async function Facturacion({ searchParams }) {
  const sp = await searchParams;
  const vista = VISTAS.some(([k]) => k === sp.vista) ? sp.vista : 'pendientes';
  const perfil = perfilValido((await cookies()).get('perfil')?.value);
  const factura = puede(perfil, 'facturar');
  const cli = (sp.cliente || '').trim();
  // Todos los clientes facturables: los del maestro y los que llegan por acuerdo de agencia (se factura al cliente)
  const clientes = await q(`SELECT nombre, max(ruc) ruc, sum(n)::int n FROM (
      SELECT razon_social nombre, ruc, 0 n FROM core.cliente WHERE tipo = 'CLIENTE' AND activo
      UNION ALL
      SELECT coalesce(l.facturar_razon, c.razon_social), coalesce(l.facturar_ruc, c.ruc), (l.estado IN ('EMITIDA','EN_REVISION','OBSERVADA'))::int
      FROM liq.liquidacion l JOIN core.cliente c ON c.id = l.cliente_id WHERE l.estado <> 'REEMPLAZADA') x
    GROUP BY nombre ORDER BY sum(n) DESC, nombre`);

  const [k] = await q(`SELECT
      count(*) FILTER (WHERE estado = 'EMITIDA') pend, coalesce(sum(total) FILTER (WHERE estado = 'EMITIDA'), 0) pend_m,
      coalesce(sum(total_pen) FILTER (WHERE estado = 'EMITIDA'), 0) pend_pen,
      count(*) FILTER (WHERE estado = 'EN_REVISION') rev, coalesce(sum(total) FILTER (WHERE estado = 'EN_REVISION'), 0) rev_m,
      coalesce(sum(total_pen) FILTER (WHERE estado = 'EN_REVISION'), 0) rev_pen,
      count(*) FILTER (WHERE estado = 'OBSERVADA') obs,
      count(*) FILTER (WHERE estado = 'FACTURADA' AND factura_fecha >= date_trunc('month', current_date)) fac_mes,
      round(avg(dias_atencion) FILTER (WHERE factura_fecha >= current_date - 30), 1) atencion,
      max(dias_pendiente) FILTER (WHERE estado IN ('EMITIDA','EN_REVISION')) mas_antigua
    FROM liq.v_seguimiento`);

  let filas = [], facturas = [];
  if (vista === 'pendientes' || vista === 'observadas') {
    filas = await q(`SELECT l.id, l.bl, l.contenedor, l.tipo, l.fecha_retiro, l.version, l.estado, l.total, l.total_pen,
        liq.monedas_pendientes(l.id) pendientes,
        (SELECT string_agg(f.numero || ' (' || f.moneda || ')', ', ') FROM liq.factura_liquidacion fl JOIN liq.factura f ON f.id = fl.factura_id
         WHERE fl.liquidacion_id = l.id AND f.tipo = 'FACTURA' AND f.estado <> 'ANULADA') facturas, l.emitido_en, l.emitido_por, l.origen,
        l.revision_por, l.observado_motivo, coalesce(l.facturar_ruc, c.ruc) ruc, coalesce(l.facturar_razon, c.razon_social) cliente,
        CASE WHEN c.tipo = 'AGENCIA' THEN c.nombre_corto END acuerdo, jsonb_array_length(l.json->'lineas') nlin,
        current_date - (l.emitido_en AT TIME ZONE 'America/Lima')::date dias
      FROM liq.liquidacion l JOIN core.cliente c ON c.id = l.cliente_id
      WHERE l.estado = ANY ($1) AND ($2 = '' OR coalesce(l.facturar_razon, c.razon_social) ILIKE '%' || $2 || '%' OR coalesce(l.facturar_ruc, c.ruc)::text = $2)
      ORDER BY 18, l.bl, l.emitido_en`, [vista === 'pendientes' ? ['EMITIDA', 'EN_REVISION'] : ['OBSERVADA'], cli]);
  } else if (vista === 'facturas') {
    facturas = await q(`SELECT f.*, (SELECT count(*) FROM liq.factura_liquidacion fl WHERE fl.factura_id = f.id) nliq,
        (SELECT sum(liq.monto_en(l, f.moneda)) FROM liq.factura_liquidacion fl JOIN liq.liquidacion l ON l.id = fl.liquidacion_id WHERE fl.factura_id = f.id) liquidado,
        (SELECT numero FROM liq.factura n WHERE n.referencia_id = f.id LIMIT 1) nota_credito
      FROM liq.factura f WHERE f.tipo = 'FACTURA' AND ($1 = '' OR f.cliente_razon ILIKE '%' || $1 || '%' OR f.cliente_ruc::text = $1)
      ORDER BY f.fecha_emision DESC, f.id DESC LIMIT 300`, [cli]);
  }

  return (
    <>
      <h1>Facturación</h1>
      <p className="sub">Aquí se conectan el cotizador y la facturación: el ejecutivo emite la liquidación, facturación la revisa, emite la factura en su sistema y registra el número.</p>
      <div className="grid kpis">
        <div className="card kpi"><div className="l">Por facturar</div><div className="v">{k.pend}</div><div className="s">{usd(k.pend_m)}{Number(k.pend_pen) > 0 && <> + {money(k.pend_pen, 'PEN')}</>} con IGV</div></div>
        <div className="card kpi"><div className="l">En revisión</div><div className="v">{k.rev}</div><div className="s">{usd(k.rev_m)}{Number(k.rev_pen) > 0 && <> + {money(k.rev_pen, 'PEN')}</>} con IGV</div></div>
        <div className="card kpi"><div className="l">Observadas</div><div className="v">{k.obs}</div><div className="s">devueltas al ejecutivo</div></div>
        <div className="card kpi"><div className="l">Atención promedio</div><div className="v">{k.atencion ?? '—'}<span style={{ fontSize: 14 }}> días</span></div>
          <div className="s">de la emisión a la factura (30 días) · {k.fac_mes} facturadas este mes</div></div>
      </div>
      {!factura && <div className="nota-rol" style={{ marginBottom: 12 }}>Con el perfil <b>{perfil === 'CONSULTA' ? 'Consulta' : 'Ejecutivo'}</b> ves el estado de cada liquidación y su factura.
        Las acciones (revisar, observar, registrar la factura) son de Facturación. Cambia el perfil en la barra lateral para probarlo.</div>}
      <div className="tabs no-print">{VISTAS.filter(([v]) => v !== 'importar' || factura).map(([v, t]) => (
        <Link key={v} href={`/facturacion?vista=${v}${cli ? '&cliente=' + encodeURIComponent(cli) : ''}`} className={vista === v ? 'on' : ''}>{t}
          {v === 'pendientes' && Number(k.pend) + Number(k.rev) > 0 && <span className="badge">{Number(k.pend) + Number(k.rev)}</span>}
          {v === 'observadas' && Number(k.obs) > 0 && <span className="badge">{k.obs}</span>}</Link>))}</div>

      {vista !== 'importar' && <div className="card row no-print" style={{ alignItems: 'end' }}>
        <BuscarCliente clientes={clientes.map((c) => ({ nombre: c.nombre, ruc: c.ruc ? String(c.ruc) : null, n: c.n }))} />
        {cli && <span className="muted" style={{ alignSelf: 'center' }}>Mostrando solo <b>{cli}</b></span>}
      </div>}

      {(vista === 'pendientes' || vista === 'observadas') && <Bandeja filas={JSON.parse(JSON.stringify(filas))} vista={vista} puedeFacturar={factura} />}

      {vista === 'facturas' && <div className="card tw">
        {facturas.length === 0 ? <div className="empty">Aún no hay facturas registradas.</div> :
          <table><thead><tr><th>Factura</th><th>Fecha</th><th>Cliente</th><th className="n">Liq.</th><th className="n">Liquidado</th><th className="n">Facturado</th><th className="n">Diferencia</th><th>Estado</th><th>Registro</th></tr></thead>
            <tbody>{facturas.map((f) => { const dif = Number(f.total) - Number(f.liquidado || 0); return (
              <tr key={f.id}><td className="mono"><Link href={`/facturacion/factura/${f.id}`}>{f.numero}</Link></td><td>{fecha(f.fecha_emision)}</td>
                <td>{f.cliente_razon}<div className="muted" style={{ fontSize: 11 }}>RUC {f.cliente_ruc ?? 'pendiente'}</div></td>
                <td className="n">{f.nliq}</td><td className="n">{money(f.liquidado, f.moneda)}</td><td className="n">{money(f.total, f.moneda)}</td>
                <td className="n" style={{ color: Math.abs(dif) >= 0.01 ? 'var(--err)' : 'var(--muted)' }}>{Math.abs(dif) >= 0.01 ? money(dif, f.moneda) : '—'}</td>
                <td><span className={`pill ${f.estado === 'EMITIDA' ? 'POR_COBRAR' : f.estado}`}>{f.estado === 'EMITIDA' ? 'POR COBRAR' : f.estado === 'PAGADA' ? 'CANCELADA' : 'ANULADA'}</span>
                  {f.nota_credito && <div className="muted" style={{ fontSize: 11 }}>NC {f.nota_credito}</div>}</td>
                <td className="muted" style={{ fontSize: 12 }}>{fechaHora(f.registrado_en)}{f.registrado_por ? ' · ' + f.registrado_por : ''}{f.origen === 'IMPORTADO' && <> · <span className="pill tag">importada</span></>}</td></tr>); })}</tbody></table>}
      </div>}

      {vista === 'importar' && factura && <Importar />}
    </>
  );
}
