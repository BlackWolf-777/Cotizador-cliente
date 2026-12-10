import Link from 'next/link';
import { q } from '@/lib/db';
import { usd, money, fecha } from '@/lib/format';
import { codigoLq } from '@/lib/liq';
import { filtros } from '@/lib/reportes';

export const dynamic = 'force-dynamic';

const COLORES = { EMITIDA: 'var(--accent)', EN_REVISION: 'var(--info)', OBSERVADA: 'var(--err)', FACTURADA: 'var(--brand)', ANULADA: '#b8c4bd' };
const NOMBRE = { EMITIDA: 'Por facturar', EN_REVISION: 'En revisión', OBSERVADA: 'Observadas', FACTURADA: 'Facturadas', ANULADA: 'Anuladas' };
const dias = (n) => (n == null ? '—' : `${Number(n).toLocaleString('es-PE', { maximumFractionDigits: 1 })} d`);

export default async function Reportes({ searchParams }) {
  const sp = await searchParams;
  const f = filtros(sp);
  const W = f.where, P = f.params;
  const [k] = await q(`SELECT
      count(*) FILTER (WHERE estado <> 'ANULADA') enviadas, coalesce(sum(total) FILTER (WHERE estado <> 'ANULADA'), 0) enviado,
      count(*) FILTER (WHERE estado = 'FACTURADA') facturadas, coalesce(sum(total) FILTER (WHERE estado = 'FACTURADA'), 0) liquidado_fact,
      coalesce(sum(total_facturado) FILTER (WHERE estado = 'FACTURADA'), 0) facturado,
      coalesce(sum(diferencia) FILTER (WHERE estado = 'FACTURADA'), 0) diferencia,
      count(*) FILTER (WHERE estado = 'FACTURADA' AND abs(diferencia) >= 0.01) con_dif,
      count(*) FILTER (WHERE estado IN ('EMITIDA','EN_REVISION','OBSERVADA')) pendientes,
      coalesce(sum(total) FILTER (WHERE estado IN ('EMITIDA','EN_REVISION','OBSERVADA')), 0) pendiente,
      max(dias_pendiente) mas_antigua,
      round(avg(dias_atencion), 1) atencion, percentile_cont(0.5) WITHIN GROUP (ORDER BY dias_atencion) atencion_med,
      round(100.0 * count(*) FILTER (WHERE dias_atencion <= 2) / nullif(count(dias_atencion), 0)) atencion_2d,
      round(avg(dias_retiro_a_emision) FILTER (WHERE tipo <> 'CS_MENSUAL'), 1) retiro_emision,
      count(*) FILTER (WHERE veces_observada > 0) observadas_alguna, count(*) FILTER (WHERE estado = 'ANULADA') anuladas,
      coalesce(sum(total_pen) FILTER (WHERE estado <> 'ANULADA'), 0) enviado_pen,
      coalesce(sum(total_facturado_pen) FILTER (WHERE estado <> 'ANULADA'), 0) facturado_pen,
      coalesce(sum(total_pen) FILTER (WHERE estado IN ('EMITIDA','EN_REVISION','OBSERVADA')), 0) pendiente_pen,
      count(*) FILTER (WHERE total_pen > 0 AND estado <> 'ANULADA') con_pen
    FROM liq.v_seguimiento WHERE ${W}`, P);
  const est = await q(`SELECT estado, count(*)::int n, sum(total) m FROM liq.v_seguimiento WHERE ${W} GROUP BY 1`, P);
  const porCliente = await q(`SELECT cliente, count(*) FILTER (WHERE estado <> 'ANULADA') n, sum(total) FILTER (WHERE estado <> 'ANULADA') liquidado,
      sum(total_facturado) FILTER (WHERE estado = 'FACTURADA') facturado, sum(diferencia) FILTER (WHERE estado = 'FACTURADA') diferencia,
      sum(total) FILTER (WHERE estado IN ('EMITIDA','EN_REVISION','OBSERVADA')) pendiente, round(avg(dias_atencion), 1) atencion,
      count(*) FILTER (WHERE veces_observada > 0) observadas
    FROM liq.v_seguimiento WHERE ${W} GROUP BY 1 ORDER BY 3 DESC NULLS LAST`, P);
  const porMes = await q(`SELECT to_char(emitido_en AT TIME ZONE 'America/Lima', 'YYYY-MM') mes, count(*) FILTER (WHERE estado <> 'ANULADA') n,
      sum(total) FILTER (WHERE estado <> 'ANULADA') liquidado, sum(total_facturado) FILTER (WHERE estado = 'FACTURADA') facturado,
      sum(total) FILTER (WHERE estado IN ('EMITIDA','EN_REVISION','OBSERVADA')) pendiente, round(avg(dias_atencion), 1) atencion
    FROM liq.v_seguimiento WHERE ${W} GROUP BY 1 ORDER BY 1`, P);
  const difs = await q(`SELECT * FROM liq.v_seguimiento WHERE ${W} AND estado = 'FACTURADA' AND abs(diferencia) >= 0.01 ORDER BY abs(diferencia) DESC LIMIT 30`, P);
  const viejas = await q(`SELECT * FROM liq.v_seguimiento WHERE ${W} AND estado IN ('EMITIDA','EN_REVISION','OBSERVADA') ORDER BY dias_pendiente DESC LIMIT 15`, P);
  const clientes = await q(`SELECT DISTINCT cliente FROM liq.v_seguimiento ORDER BY 1`);
  const totalEst = est.reduce((a, e) => a + e.n, 0) || 1;
  const qs = new URLSearchParams({ desde: f.desde, hasta: f.hasta, cliente: f.cliente, pruebas: f.pruebas ? '1' : '' }).toString();

  return (
    <>
      <div className="blhead"><h1>Reportes</h1><a className="btn p" href={`/api/reportes/excel?${qs}`}>Descargar historial (Excel)</a></div>
      <p className="sub">Lo que se mandó a facturar contra lo que se facturó, y cuánto demora cada paso. Todos los perfiles pueden verlo y descargarlo.</p>
      <form className="card row no-print">
        <label className="f">Emitidas desde<input type="date" name="desde" defaultValue={f.desde} /></label>
        <label className="f">Hasta<input type="date" name="hasta" defaultValue={f.hasta} /></label>
        <label className="f">Cliente<select name="cliente" defaultValue={f.cliente}><option value="">Todos</option>{clientes.map((c) => <option key={c.cliente}>{c.cliente}</option>)}</select></label>
        <label style={{ display: 'flex', gap: 6, alignItems: 'center', fontSize: 13 }}><input type="checkbox" name="pruebas" value="1" defaultChecked={f.pruebas} /> Incluir pruebas</label>
        <button className="btn">Aplicar</button>
      </form>

      <div className="grid kpis">
        <div className="card kpi"><div className="l">Enviado a facturar</div><div className="v">{usd(k.enviado)}</div><div className="s">{k.enviadas} liquidaciones · {k.anuladas} anuladas aparte</div></div>
        <div className="card kpi"><div className="l">Facturado</div><div className="v">{usd(k.facturado)}</div><div className="s">{k.facturadas} liquidaciones · liquidado {usd(k.liquidado_fact)}</div></div>
        <div className="card kpi"><div className="l">Facturado − liquidado</div><div className="v" style={{ color: Math.abs(k.diferencia) >= 0.01 ? 'var(--err)' : undefined }}>{usd(k.diferencia)}</div>
          <div className="s">{k.con_dif} con diferencia</div></div>
        <div className="card kpi"><div className="l">Pendiente de facturar</div><div className="v">{usd(k.pendiente)}</div><div className="s">{k.pendientes} liquidaciones · la más antigua {dias(k.mas_antigua)}</div></div>
        <div className="card kpi"><div className="l">Atención de facturación</div><div className="v">{dias(k.atencion)}</div>
          <div className="s">mediana {dias(k.atencion_med)} · {k.atencion_2d ?? '—'}% en 2 días o menos</div></div>
        {Number(k.con_pen) > 0 && <div className="card kpi"><div className="l">Sobrecostos del puerto en soles</div><div className="v">{money(k.enviado_pen, 'PEN')}</div>
          <div className="s">{k.con_pen} liquidaciones · facturado {money(k.facturado_pen, 'PEN')} · pendiente {money(k.pendiente_pen, 'PEN')} · van en su propia factura en S/ (no se suman a los USD)</div></div>}
        <div className="card kpi"><div className="l">Del retiro a la liquidación</div><div className="v">{dias(k.retiro_emision)}</div><div className="s">lo que tarda el ejecutivo · {k.observadas_alguna} observadas</div></div>
      </div>

      <div className="card">
        <h2>Estado de lo emitido</h2>
        <div className="barra">{est.map((e) => <div key={e.estado} title={`${NOMBRE[e.estado]}: ${e.n}`} style={{ width: `${(100 * e.n) / totalEst}%`, background: COLORES[e.estado] }} />)}</div>
        <div className="meta" style={{ marginTop: 8 }}>{est.map((e) => <span key={e.estado}><span style={{ display: 'inline-block', width: 10, height: 10, borderRadius: 3, background: COLORES[e.estado], marginRight: 4 }} />
          {NOMBRE[e.estado]} <b>{e.n}</b> · {usd(e.m)}</span>)}</div>
      </div>

      <div className="card tw"><h2>Por cliente</h2>
        <table><thead><tr><th>Cliente</th><th className="n">Liq.</th><th className="n">Liquidado</th><th className="n">Facturado</th><th className="n">Diferencia</th><th className="n">Pendiente</th><th className="n">Atención</th><th className="n">Observadas</th></tr></thead>
          <tbody>{porCliente.length === 0 && <tr><td colSpan={8} className="empty">Sin liquidaciones en el periodo.</td></tr>}
            {porCliente.map((c) => <tr key={c.cliente}><td>{c.cliente}</td><td className="n">{c.n}</td><td className="n">{usd(c.liquidado)}</td><td className="n">{usd(c.facturado)}</td>
              <td className="n" style={{ color: Math.abs(c.diferencia || 0) >= 0.01 ? 'var(--err)' : 'var(--muted)' }}>{Math.abs(c.diferencia || 0) >= 0.01 ? usd(c.diferencia) : '—'}</td>
              <td className="n">{usd(c.pendiente)}</td><td className="n">{dias(c.atencion)}</td><td className="n">{c.observadas}</td></tr>)}</tbody></table></div>

      <div className="card tw"><h2>Por mes de emisión</h2>
        <table><thead><tr><th>Mes</th><th className="n">Liq.</th><th className="n">Liquidado</th><th className="n">Facturado</th><th className="n">Pendiente</th><th className="n">Atención</th></tr></thead>
          <tbody>{porMes.map((m) => <tr key={m.mes}><td>{m.mes}</td><td className="n">{m.n}</td><td className="n">{usd(m.liquidado)}</td><td className="n">{usd(m.facturado)}</td><td className="n">{usd(m.pendiente)}</td><td className="n">{dias(m.atencion)}</td></tr>)}</tbody></table></div>

      <div className="two">
        <div className="card tw"><h2>Facturado distinto a lo liquidado</h2>
          {difs.length === 0 ? <div className="empty">Ninguna diferencia.</div> :
            <table><thead><tr><th>Liquidación</th><th>Factura</th><th className="n">Liquidado</th><th className="n">Facturado</th><th className="n">Dif.</th></tr></thead>
              <tbody>{difs.map((d) => <tr key={d.id}><td className="mono"><Link href={`/liquidacion/${d.id}`}>{codigoLq(d.id)}</Link><div className="muted" style={{ fontSize: 11 }}>{d.cliente}</div></td>
                <td className="mono">{d.factura}</td><td className="n">{usd(d.total)}</td><td className="n">{usd(d.total_facturado)}</td><td className="n" style={{ color: 'var(--err)' }}>{usd(d.diferencia)}</td></tr>)}</tbody></table>}</div>
        <div className="card tw"><h2>Pendientes más antiguas</h2>
          {viejas.length === 0 ? <div className="empty">Nada pendiente.</div> :
            <table><thead><tr><th>Liquidación</th><th>Estado</th><th>Emitida</th><th className="n">Días</th><th className="n">Total</th></tr></thead>
              <tbody>{viejas.map((d) => <tr key={d.id}><td className="mono"><Link href={`/liquidacion/${d.id}`}>{codigoLq(d.id)}</Link><div className="muted" style={{ fontSize: 11 }}>{d.cliente}</div></td>
                <td><span className={`pill ${d.estado}`}>{NOMBRE[d.estado]}</span></td><td>{fecha(d.emitido_en)}</td><td className="n">{d.dias_pendiente}</td><td className="n">{usd(d.total)}</td></tr>)}</tbody></table>}</div>
      </div>
      <p className="muted" style={{ fontSize: 12 }}><b>Cómo se calcula.</b> Se toma la última versión de cada liquidación emitida en el periodo. <i>Atención</i>: días entre la emisión de la liquidación y la fecha de la factura.
        <i> Del retiro a la liquidación</i>: días entre el retiro del contenedor (o la salida de la carga) y la emisión. Si una factura agrupa varias liquidaciones, el monto facturado se reparte en proporción a cada una.</p>
    </>
  );
}
