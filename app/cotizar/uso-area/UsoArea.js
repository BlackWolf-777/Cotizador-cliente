'use client';
import { useEffect, useMemo, useState } from 'react';
import Link from 'next/link';
import { money, montos, fecha as fmtFecha, r2 } from '@/lib/format';

const IGV = 0.18;
const hoy = () => new Date().toLocaleDateString('en-CA', { timeZone: 'America/Lima' });
const mesAnterior = () => {
  const d = new Date(hoy()); const ini = new Date(d.getFullYear(), d.getMonth() - 1, 1); const fin = new Date(d.getFullYear(), d.getMonth(), 0);
  const f = (x) => x.toLocaleDateString('en-CA'); return [f(ini), f(fin)];
};
const codigo = (id) => `LQ-${String(id).padStart(6, '0')}`;

export default function UsoArea({ clientes, sinAcuerdo }) {
  const [parte, setParte] = useState(clientes.find((c) => Number(c.pendientes) > 0)?.parte_id || clientes[0]?.parte_id || '');
  const [[desde, hasta], setRango] = useState(mesAnterior());
  const [d, setD] = useState(null);
  const [quitar, setQuitar] = useState(new Set());
  const [usuario, setUsuario] = useState('');
  const [st, setSt] = useState(null);

  useEffect(() => { try { setUsuario(localStorage.getItem('usuario') || ''); } catch {} }, []);
  async function buscar() {
    if (!parte) return;
    setD(null); setSt(null); setQuitar(new Set());
    const r = await fetch('/api/uso-area', { method: 'POST', headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ parte_id: Number(parte), desde, hasta }) }).then((x) => x.json());
    setD(r);
  }
  useEffect(() => { buscar(); /* eslint-disable-next-line */ }, [parte, desde, hasta]);

  const pend = useMemo(() => (d?.filas || []).filter((f) => f.estado === 'PENDIENTE'), [d]);
  const liq = useMemo(() => (d?.filas || []).filter((f) => f.estado !== 'PENDIENTE'), [d]);
  const tot = useMemo(() => {
    const t = {};
    for (const f of pend.filter((x) => !quitar.has(Number(x.servicio_id)))) {
      const m = f.moneda || 'USD', n = Number(f.monto), a = t[m] || { neto: 0, igv: 0, total: 0 };
      t[m] = { neto: r2(a.neto + n), igv: r2(a.igv + r2(n * IGV)), total: r2(a.total + n + r2(n * IGV)) };
    }
    return t;
  }, [pend, quitar]);
  const cli = clientes.find((c) => String(c.parte_id) === String(parte));
  const nSel = pend.length - quitar.size;

  async function emitir() {
    setSt({ cargando: true });
    const r = await fetch('/api/uso-area', { method: 'POST', headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ accion: 'emitir', parte_id: Number(parte), desde, hasta, excluir: [...quitar], usuario: usuario || null }) }).then((x) => x.json());
    if (r.error) return setSt({ ok: false, msg: r.error });
    setSt({ ok: true, id: r.liquidacion_id });
    const r2_ = await fetch('/api/uso-area', { method: 'POST', headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ parte_id: Number(parte), desde, hasta }) }).then((x) => x.json());
    setD(r2_); setQuitar(new Set());
  }
  const alternar = (id) => setQuitar((s) => { const n = new Set(s); n.has(id) ? n.delete(id) : n.add(id); return n; });

  return (
    <>
      <div className="card">
        <div className="row" style={{ alignItems: 'flex-end' }}>
          <label className="f">Cliente
            <select value={parte} onChange={(e) => setParte(e.target.value)}>
              {clientes.map((c) => <option key={c.parte_id} value={c.parte_id}>
                {c.parte}{c.tipo_acuerdo === 'AGENCIA' ? ' (agencia)' : ''} — {Number(c.pendientes) ? `${c.pendientes} pendientes en total` : 'sin pendientes'}</option>)}
            </select></label>
          <label className="f">Desde<input type="date" value={desde} onChange={(e) => setRango([e.target.value, hasta])} /></label>
          <label className="f">Hasta<input type="date" value={hasta} onChange={(e) => setRango([desde, e.target.value])} /></label>
          <label className="f" style={{ marginLeft: 'auto' }}>Tu nombre (queda en la liquidación)
            <input value={usuario} onChange={(e) => { setUsuario(e.target.value); try { localStorage.setItem('usuario', e.target.value); } catch {} }} placeholder="Ej. Ana Torres" /></label>
        </div>
        {cli && Number(cli.pendientes) > 0 && <div className="muted" style={{ fontSize: 13, marginTop: 6 }}>
          {cli.parte} tiene {cli.pendientes} factura(s) del puerto pendientes en total, desde el {fmtFecha(cli.desde)} ({montos(Number(cli.usd), Number(cli.pen))} sin IGV).
          {d?.filas && Number(cli.pendientes) > pend.length && <> En este rango hay {pend.length}; las otras {Number(cli.pendientes) - pend.length} están fuera de las fechas elegidas.{' '}
            <button className="btn" style={{ padding: '2px 8px' }} onClick={() => setRango([String(cli.desde).slice(0, 10), hoy()])}>Ver todo lo pendiente</button></>}</div>}
        {Number(sinAcuerdo?.n) > 0 && <div className="alert info" style={{ marginTop: 8 }}>
          Hay {sinAcuerdo.n} usos de área de clientes sin acuerdo comercial cargado ({montos(Number(sinAcuerdo.usd), Number(sinAcuerdo.pen))} sin IGV): aparecerán aquí cuando se cargue su tarifario.</div>}
      </div>

      {!d ? <div className="card">Buscando…</div> : d.error ? <div className="alert alto">{d.error}</div> : <>
        <div className="card bl">
          <div className="blhead">
            <div><h2 style={{ margin: 0 }}>Pendiente del {fmtFecha(desde)} al {fmtFecha(hasta)}</h2>
              <span className="muted">{pend.length} factura(s) del puerto · {new Set(pend.map((f) => f.contenedor)).size} contenedor(es)</span></div>
            <div className="tot">{montos(tot.USD?.total || 0, tot.PEN?.total || 0)}</div>
          </div>
          {tot.USD && tot.PEN && <div className="alert medio">Tiene uso de área en soles (DPW) y en dólares (APM): genera 2 prefacturas.</div>}
          {pend.length === 0 ? <div className="muted">No hay uso de área pendiente de este cliente en esas fechas.</div> : <div className="tw"><table>
            <thead><tr><th></th><th>Fecha</th><th>Contenedor</th><th>BL</th><th>Consignatario</th><th>Puerto</th><th>Factura del puerto</th><th className="n">Monto</th></tr></thead>
            <tbody>{pend.map((f) => { const id = Number(f.servicio_id), fuera = quitar.has(id); return (
              <tr key={id} style={fuera ? { opacity: 0.45 } : null}>
                <td><input type="checkbox" checked={!fuera} onChange={() => alternar(id)} title="Incluir en esta liquidación" /></td>
                <td>{fmtFecha(f.fecha)}{f.fecha_hasta && f.fecha_hasta !== f.fecha ? ' – ' + fmtFecha(f.fecha_hasta) : ''}</td>
                <td className="mono">{f.contenedor}</td><td>{f.bl}</td><td>{f.cliente_dt}</td><td>{f.proveedor}</td>
                <td className="mono">{f.factura_puerto}<div className="muted" style={{ fontSize: 11 }}>{f.descripcion}</div></td>
                <td className="n">{money(f.monto, f.moneda)}</td></tr>); })}</tbody>
            <tfoot>{Object.keys(tot).sort().reverse().map((m) => <tr key={m}><td colSpan={5}>{m === 'PEN' ? 'Total S/ · prefactura en soles' : 'Total USD · prefactura en dólares'}</td>
              <td colSpan={2} className="n">neto {money(tot[m].neto, m)} · IGV {money(tot[m].igv, m)}</td><td className="n">{money(tot[m].total, m)}</td></tr>)}</tfoot>
          </table></div>}
          <div className="row" style={{ justifyContent: 'flex-end', marginTop: 8 }}>
            {nSel > 0 && <a className="btn" href={`/api/uso-area/excel?parte_id=${parte}&desde=${desde}&hasta=${hasta}&excluir=${[...quitar].join(',')}`}>
              Exportar a Excel (para el cliente)</a>}
            {st?.ok && <span className="alert ok" style={{ margin: 0 }}>Emitida <Link href={`/liquidacion/${st.id}`}>{codigo(st.id)}</Link>: esas facturas del puerto quedan apagadas</span>}
            {st?.ok === false && <span className="alert alto" style={{ margin: 0 }}>{st.msg}</span>}
            <button className="btn p" onClick={emitir} disabled={!nSel || st?.cargando}>
              {st?.cargando ? 'Emitiendo…' : `Emitir uso de área (${nSel}) a facturación`}</button>
          </div>
        </div>

        {liq.length > 0 && <div className="card">
          <h2>Ya liquidado en estas fechas ({liq.length})</h2>
          <div className="tw"><table><thead><tr><th>Fecha</th><th>Contenedor</th><th>Factura del puerto</th><th className="n">Monto</th><th>Liquidación</th></tr></thead>
            <tbody>{liq.map((f) => <tr key={f.servicio_id}><td>{fmtFecha(f.fecha)}</td><td className="mono">{f.contenedor}</td><td className="mono">{f.factura_puerto}</td>
              <td className="n">{money(f.monto, f.moneda)}</td>
              <td><Link href={`/liquidacion/${f.liquidacion_id}`}>{codigo(f.liquidacion_id)}</Link> <span className={`pill ${f.liq_estado}`}>{f.liq_estado}</span></td></tr>)}</tbody></table></div>
        </div>}

        {d.emitidas?.length > 0 && <div className="card">
          <h2>Liquidaciones de uso de área de {cli?.parte}</h2>
          <div className="tw"><table><thead><tr><th>Liquidación</th><th>Periodo</th><th>Estado</th><th className="n">Total</th><th>Emitida</th><th></th></tr></thead>
            <tbody>{d.emitidas.map((l) => <tr key={l.id}><td><Link href={`/liquidacion/${l.id}`}>{codigo(l.id)}</Link></td>
              <td>{fmtFecha(l.desde)} – {fmtFecha(l.hasta)}</td><td><span className={`pill ${l.estado}`}>{l.estado}</span>{l.factura_numero ? ' ' + l.factura_numero : ''}</td>
              <td className="n">{montos(Number(l.total), Number(l.total_pen))}</td><td>{fmtFecha(l.emitido_en)}{l.emitido_por ? ' · ' + l.emitido_por : ''}</td>
              <td><a href={`/api/uso-area/excel?liq=${l.id}`}>Excel</a></td></tr>)}</tbody></table></div>
        </div>}
      </>}
    </>
  );
}
