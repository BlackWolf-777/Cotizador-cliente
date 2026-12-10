'use client';
import { Fragment, useMemo, useState } from 'react';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { usd, money, montos, fecha, fechaHora } from '@/lib/format';
import { codigoLq, urlCorregir, tipoCorto } from '@/lib/liq';

const hoy = () => new Date().toLocaleDateString('en-CA', { timeZone: 'America/Lima' });

export default function Bandeja({ filas, vista, puedeFacturar }) {
  const router = useRouter();
  const [sel, setSel] = useState(new Set());
  const [msg, setMsg] = useState(null);
  const [obs, setObs] = useState(null); // { id, motivo }
  const [fac, setFac] = useState(null); // { numero, fecha, total }
  const [ocupado, setOcupado] = useState(false);

  const grupos = useMemo(() => {
    const m = new Map();
    for (const f of filas) { const k = f.cliente; if (!m.has(k)) m.set(k, []); m.get(k).push(f); }
    return [...m.entries()];
  }, [filas]);
  const elegidas = filas.filter((f) => sel.has(f.id));
  const clientes = new Set(elegidas.map((f) => String(f.ruc ?? f.cliente)));
  const suma = Math.round(elegidas.reduce((a, f) => a + Number(f.total), 0) * 100) / 100;
  const sumaPen = Math.round(elegidas.reduce((a, f) => a + Number(f.total_pen || 0), 0) * 100) / 100;
  // Lo que falta facturar de lo elegido, por moneda (con sobrecostos en soles se registran 2 facturas)
  const porMoneda = (m) => Math.round(elegidas.filter((f) => (f.pendientes || []).includes(m))
    .reduce((a, f) => a + Number(m === 'PEN' ? f.total_pen : f.total), 0) * 100) / 100;
  const monedasSel = ['USD', 'PEN'].filter((m) => elegidas.some((f) => (f.pendientes || []).includes(m)));
  const idsDe = (m) => elegidas.filter((f) => (f.pendientes || []).includes(m)).map((f) => f.id);
  const ids = elegidas.map((f) => f.id);

  async function llamar(body, ok) {
    setOcupado(true); setMsg(null);
    const r = await fetch('/api/facturacion', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(body) }).then((x) => x.json());
    setOcupado(false);
    if (r.error) { setMsg({ nivel: 'alto', t: r.error }); return; }
    setMsg({ nivel: 'ok', t: ok(r) }); setSel(new Set()); setObs(null); setFac(null); router.refresh();
  }
  const toggle = (id) => setSel((s) => { const n = new Set(s); n.has(id) ? n.delete(id) : n.add(id); return n; });
  const toggleGrupo = (fs) => setSel((s) => { const n = new Set(s); const todas = fs.every((f) => n.has(f.id)); fs.forEach((f) => (todas ? n.delete(f.id) : n.add(f.id))); return n; });

  if (!filas.length) return <div className="card empty">{vista === 'observadas' ? 'No hay liquidaciones observadas.' : 'No hay liquidaciones pendientes de facturar.'}</div>;

  return (
    <>
      {msg && <div className={`alert ${msg.nivel}`}>{msg.t}</div>}
      {vista === 'pendientes' && <div className="card row no-print" style={{ justifyContent: 'space-between', alignItems: 'center', position: 'sticky', top: 0, zIndex: 2 }}>
        <div>{elegidas.length ? <><b>{elegidas.length}</b> seleccionadas · <b>{montos(suma, sumaPen)}</b>
          {sumaPen > 0 && <span className="muted"> · 2 facturas: una en USD y otra en S/</span>}
          {clientes.size > 1 && <span style={{ color: 'var(--err)' }}> · son de clientes distintos: una factura es de un solo cliente</span>}</>
          : <span className="muted">Selecciona las liquidaciones de un cliente para revisar, ver la prefactura o registrar su factura.</span>}</div>
        <div className="row">
          <a className={`btn ${elegidas.length ? '' : 'disabled'}`} aria-disabled={!elegidas.length} target="_blank" rel="noreferrer"
            href={elegidas.length ? `/facturacion/prefactura?ids=${ids.join(',')}` : undefined}>Ver prefactura</a>
          <a className="btn" aria-disabled={!elegidas.length} href={elegidas.length ? `/api/facturacion/paquete?ids=${ids.join(',')}` : undefined}
            download={`paquete-facturacion-${hoy()}.json`}>Paquete para TI (JSON)</a>
          {puedeFacturar && <>
            <button className="btn" disabled={ocupado || !elegidas.some((f) => f.estado === 'EMITIDA')}
              onClick={() => llamar({ accion: 'tomar', ids }, (r) => `${r.tomadas} liquidación(es) en revisión.`)}>Tomar para revisión</button>
            <button className="btn p" disabled={ocupado || !elegidas.length || clientes.size > 1}
              onClick={() => { const m = monedasSel[0] || 'USD'; setFac({ numero: '', fecha: hoy(), moneda: m, total: porMoneda(m).toFixed(2) }); }}>Registrar factura</button></>}
        </div>
      </div>}

      {fac && <div className="card bl">
        <h2>Registrar la factura emitida</h2>
        <p className="muted" style={{ marginTop: 0, fontSize: 13 }}>{idsDe(fac.moneda).length} liquidación(es) de <b>{elegidas[0]?.cliente}</b> por <b>{money(porMoneda(fac.moneda), fac.moneda)}</b>.
          Si facturaste otro monto, cámbialo: la diferencia queda registrada para el reporte.</p>
        <div className="row">
          {monedasSel.length > 1 && <label className="f">Moneda de la factura<select value={fac.moneda}
            onChange={(e) => setFac({ ...fac, moneda: e.target.value, total: porMoneda(e.target.value).toFixed(2) })}>
            <option value="USD">Dólares (USD)</option><option value="PEN">Soles (S/) · sobrecostos del puerto</option></select></label>}
          <label className="f">Serie y número<input value={fac.numero} onChange={(e) => setFac({ ...fac, numero: e.target.value })} placeholder="F001-000123" autoFocus /></label>
          <label className="f">Fecha de emisión<input type="date" value={fac.fecha} onChange={(e) => setFac({ ...fac, fecha: e.target.value })} /></label>
          <label className="f">Total facturado ({fac.moneda === 'PEN' ? 'S/' : 'USD'}, con IGV)<input value={fac.total} onChange={(e) => setFac({ ...fac, total: e.target.value })} inputMode="decimal" /></label>
          <button className="btn p" disabled={ocupado || !fac.numero.trim() || !idsDe(fac.moneda).length} onClick={() => llamar({ accion: 'registrar', ids: idsDe(fac.moneda), ...fac },
            () => `Factura ${fac.numero.toUpperCase()} registrada.` + (monedasSel.length > 1 ? ` Falta registrar la factura en ${fac.moneda === 'PEN' ? 'USD' : 'S/'}.` : ' El ejecutivo ya ve sus liquidaciones como facturadas.'))}>Guardar</button>
          <button className="btn" onClick={() => setFac(null)}>Cancelar</button>
        </div>
        {Math.abs(Number(fac.total) - porMoneda(fac.moneda)) >= 0.01 && <div className="alert medio">Diferencia de {money(Number(fac.total) - porMoneda(fac.moneda), fac.moneda)} contra lo liquidado.</div>}
      </div>}

      {grupos.map(([cliente, fs]) => (
        <div className="card tw" key={cliente}>
          <div className="blhead">
            <h2 style={{ margin: 0 }}>{vista === 'pendientes' && <input type="checkbox" checked={fs.every((f) => sel.has(f.id))} onChange={() => toggleGrupo(fs)} style={{ marginRight: 8 }} />}
              {cliente}</h2>
            <span className="muted">RUC {fs[0].ruc ?? <b style={{ color: 'var(--err)' }}>pendiente</b>} · {fs.length} liq. · {montos(fs.reduce((a, f) => a + Number(f.total), 0), fs.reduce((a, f) => a + Number(f.total_pen || 0), 0))}</span>
          </div>
          <table><thead><tr>{vista === 'pendientes' && <th></th>}<th>Liquidación</th><th>Estado</th><th>BL</th><th>Contenedor / tipo</th><th>Servicio</th><th className="n">Total</th><th>Emitida</th><th className="n">Días</th><th></th></tr></thead>
            <tbody>{fs.map((f, i) => { const delBl = fs.filter((x) => x.bl === f.bl); const nuevoBl = i === 0 || fs[i - 1].bl !== f.bl; return (<Fragment key={f.id}>
              {vista === 'pendientes' && nuevoBl && delBl.length > 1 && <tr className="no-print"><td colSpan={10} style={{ background: 'var(--brand-soft)', fontSize: 13 }}>
                <label style={{ cursor: 'pointer' }}><input type="checkbox" checked={delBl.every((x) => sel.has(x.id))} onChange={() => toggleGrupo(delBl)} style={{ marginRight: 8 }} />
                  <b>BL {f.bl}</b> · {delBl.length} contenedores · {montos(delBl.reduce((a, x) => a + Number(x.total), 0), delBl.reduce((a, x) => a + Number(x.total_pen || 0), 0))}
                  <span className="muted"> — márcalo para facturar todo el BL en una sola factura (una sola autorización de retiro)</span></label></td></tr>}
              <tr>
                {vista === 'pendientes' && <td><input type="checkbox" checked={sel.has(f.id)} onChange={() => toggle(f.id)} /></td>}
                <td className="mono"><Link href={`/liquidacion/${f.id}`}>{codigoLq(f.id)}</Link>{f.version > 1 && <span className="muted"> v{f.version}</span>}
                  {f.origen === 'PRUEBA' && <> <span className="pill tag">prueba</span></>}{f.acuerdo && <div className="muted" style={{ fontSize: 11 }}>acuerdo {f.acuerdo}</div>}</td>
                <td><span className={`pill ${f.estado}`}>{f.estado.replace('_', ' ')}</span>{f.revision_por && f.estado === 'EN_REVISION' && <div className="muted" style={{ fontSize: 11 }}>{f.revision_por}</div>}
                  {f.facturas && <div style={{ fontSize: 11, color: 'var(--warn, #b45309)' }}>Facturada en parte: {f.facturas}; falta {(f.pendientes || []).map((m) => (m === 'PEN' ? 'S/' : 'USD')).join(' y ')}</div>}</td>
                <td>{f.bl}</td><td>{tipoCorto(f.tipo) ? <span className="pill tag">{tipoCorto(f.tipo)}</span> : <span className="mono">{f.contenedor}</span>}</td>
                <td>{fecha(f.fecha_retiro)}</td><td className="n">{usd(f.total)}{Number(f.total_pen) > 0 && <div>{money(f.total_pen, 'PEN')}</div>}</td>
                <td className="muted" style={{ fontSize: 12 }}>{fechaHora(f.emitido_en)}{f.emitido_por ? ' · ' + f.emitido_por : ''}</td>
                <td className="n"><span className={`pill ${f.dias > 3 ? 'OBSERVADA' : f.dias > 1 ? 'EMITIDA' : 'tag'}`}>{f.dias}</span></td>
                <td style={{ whiteSpace: 'nowrap' }}>
                  {vista === 'observadas' ? <Link className="btn sm" href={urlCorregir(f)}>Corregir y reemitir</Link>
                    : puedeFacturar && <>
                      <button className="btn sm" onClick={() => setObs({ id: f.id, motivo: '' })}>Observar</button>
                      {f.estado === 'EN_REVISION' && <button className="btn sm" style={{ marginLeft: 4 }} disabled={ocupado}
                        onClick={() => llamar({ accion: 'soltar', id: f.id }, () => 'Devuelta a pendientes.')}>Soltar</button>}</>}
                </td></tr>
              {vista === 'observadas' && f.observado_motivo && <tr><td colSpan={10} style={{ borderTop: 0, paddingTop: 0 }}>
                <div className="alert alto" style={{ margin: 0 }}><b>Observación de facturación:</b> {f.observado_motivo}</div></td></tr>}
              {obs?.id === f.id && <tr><td colSpan={10}><div className="row">
                <label className="f" style={{ flex: 1 }}>¿Qué debe corregir el ejecutivo?<input value={obs.motivo} autoFocus onChange={(e) => setObs({ ...obs, motivo: e.target.value })}
                  placeholder="Ej. falta el RUC del cliente; la fecha de retiro es el 28; no corresponde la cuadrilla" /></label>
                <button className="btn p" disabled={ocupado || !obs.motivo.trim()} onClick={() => llamar({ accion: 'observar', id: f.id, motivo: obs.motivo }, () => `${codigoLq(f.id)} devuelta al ejecutivo.`)}>Devolver al ejecutivo</button>
                <button className="btn" onClick={() => setObs(null)}>Cancelar</button></div></td></tr>}
            </Fragment>); })}</tbody></table>
        </div>))}
    </>
  );
}
