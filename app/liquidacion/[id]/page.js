'use client';
import { use, useEffect, useState } from 'react';
import Link from 'next/link';
import { usd, money, montos, fecha, fechaHora, NOMBRE_MONEDA } from '@/lib/format';
import { ESTADOS, urlCorregir } from '@/lib/liq';
import { puede } from '@/lib/perfil';

const ACCION = { EMITIR: 'Emitida por el ejecutivo', TOMAR: 'Facturación la tomó para revisión', OBSERVAR: 'Observada por facturación',
  DEVOLVER: 'Devuelta a pendientes', FACTURAR: 'Facturada', FACTURA_PARCIAL: 'Facturada en parte', PAGO: 'Factura cancelada (pagada)', REEMPLAZAR: 'Reemplazada por una nueva versión',
  ANULAR: 'Anulada' };
const perfilCookie = () => { try { return decodeURIComponent(document.cookie.match(/(?:^|; )perfil=([^;]*)/)?.[1] || 'EJECUTIVO'); } catch { return 'EJECUTIVO'; } };

export default function Liquidacion({ params }) {
  const { id } = use(params);
  const [d, setD] = useState(null);
  const [factura, setFactura] = useState('');
  const [moneda, setMoneda] = useState(null);
  const [motivo, setMotivo] = useState('');
  const [msg, setMsg] = useState(null);
  const [verJson, setVerJson] = useState(false);
  const cargar = () => fetch(`/api/liquidacion/${id}`).then((r) => r.json()).then(setD);
  useEffect(() => { cargar(); /* eslint-disable-next-line */ }, [id]);

  if (!d) return <div className="card">Cargando…</div>;
  if (d.error) return <div className="alert alto">{d.error}</div>;
  const l = d.liquidacion, j = l.json, s = j.servicio, codigo = `LQ-${String(l.id).padStart(6, '0')}`;
  const usuario = (() => { try { return localStorage.getItem('usuario') || null; } catch { return null; } })();
  const perfil = perfilCookie();
  const activa = ['EMITIDA', 'EN_REVISION', 'OBSERVADA'].includes(l.estado);
  const tpm = j.totales_por_moneda || { USD: j.totales };
  const monedas = Object.keys(tpm).sort().reverse();           // USD primero
  const pendientes = d.monedas_pendientes || [];
  const monedaFac = moneda && pendientes.includes(moneda) ? moneda : pendientes[0] || 'USD';

  async function accion(body) {
    setMsg(null);
    const r = await fetch(`/api/liquidacion/${id}`, { method: 'POST', headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ ...body, usuario }) }).then((x) => x.json());
    if (r.error) setMsg({ nivel: 'alto', mensaje: r.error }); else { setMsg({ nivel: 'ok', mensaje: 'Guardado.' }); cargar(); }
  }
  const bajar = () => {
    const a = document.createElement('a');
    a.href = URL.createObjectURL(new Blob([JSON.stringify(j, null, 2)], { type: 'application/json' }));
    a.download = `${codigo}-${j.tipo?.startsWith('CS') ? s.bl.replace(/\s+/g, '_') : s.contenedor}.json`; a.click();
  };

  return (
    <>
      <div className="blhead">
        <div><h1 className="mono">{codigo} <span className="muted" style={{ fontSize: 15 }}>v{l.version}</span>{' '}
            {!['REEMPLAZADA', 'ANULADA'].includes(l.estado) && <a className="btn no-print" style={{ fontSize: 13, verticalAlign: 'middle' }} href={`/api/liquidacion/pdf?ids=${l.id}`}>Descargar PDF</a>}</h1>
          <p className="sub">Factura a <b>{j.cliente.razon_social}</b> · RUC {j.cliente.ruc ?? 'pendiente'} · tarifario {j.tarifario.codigo}
            {j.acuerdo?.tipo === 'AGENCIA' && <> · acuerdo con la agencia <b>{j.acuerdo.nombre}</b></>}</p></div>
        <span className={`pill ${l.estado}`} style={{ fontSize: 13 }}>{ESTADOS[l.estado] || l.estado}</span>
      </div>
      {msg && <div className={`alert ${msg.nivel}`}>{msg.mensaje}</div>}
      {l.estado === 'OBSERVADA' && <div className="alert alto" style={{ display: 'flex', justifyContent: 'space-between', gap: 10, alignItems: 'center' }}>
        <span><b>Facturación la observó:</b> {l.observado_motivo}</span>
        {puede(perfil, 'emitir') && <Link className="btn sm" href={urlCorregir(l)}>Corregir y reemitir</Link>}</div>}
      <div className="card">
        {j.tipo === 'CS_MENSUAL' ? <div className="meta" style={{ fontSize: 13 }}>
          <span>Tipo <b>Almacenaje mensual de carga suelta</b></span><span>Periodo <b>{fecha(s.desde)} al {fecha(s.hasta)}</b></span>
          <span>BLs <b>{s.bls}</b></span></div>
        : j.tipo === 'FCL_BK' ? <div style={{ fontSize: 13 }}><div className="meta">
          <span>Liquidación del booking <b>{s.bl}</b></span><span>Puerto <b>{s.operador_portuario}</b></span>
          <span>{s.operacion === 'EXPO' ? 'Salida al puerto' : 'Retiro'} hasta <b>{fecha(s.fecha_retiro)}</b></span>
          {s.linea_naviera && <span>Línea <b>{s.linea_naviera}</b></span>}{s.agencia_aduana && <span>Agencia <b>{s.agencia_aduana}</b></span>}</div>
          <div className="tw" style={{ marginTop: 6 }}><table><thead><tr><th>Contenedor</th><th>Tipo</th><th>Ingreso</th><th>{s.operacion === 'EXPO' ? 'Salida' : 'Retiro'}</th><th className="n">Días</th></tr></thead>
            <tbody>{(s.contenedores || []).map((c) => <tr key={c.contenedor}><td className="mono">{c.contenedor}</td><td>{c.tamano}' {c.clase} {c.tipo_carga}</td>
              <td>{fecha(c.fecha_ingreso)}</td><td>{fecha(c.fecha_retiro)}</td><td className="n">{c.dias}</td></tr>)}</tbody></table></div></div>
        : j.tipo === 'USO_AREA' ? <div className="meta" style={{ fontSize: 13 }}>
          <span>Tipo <b>Uso de área del puerto (refacturación)</b></span><span>Periodo <b>{fecha(s.desde)} al {fecha(s.hasta)}</b></span>
          <span>Facturas del puerto <b>{s.facturas_puerto}</b></span><span>Contenedores <b>{s.contenedores}</b></span>
          <span><a href={`/api/uso-area/excel?liq=${l.id}`}>Exportar a Excel (para el cliente)</a></span></div>
        : j.tipo === 'CS_DEPOSITO' ? <div className="meta" style={{ fontSize: 13 }}>
          <span>Tipo <b>Carga suelta en depósito simple</b></span><span>BL <b>{s.bl}</b></span>
          {s.orden_servicio && <span>O/S <b>{s.orden_servicio}</b></span>}
          <span>Ingreso <b>{fecha(s.fecha_ingreso)}</b></span><span>Salida <b>{fecha(s.fecha_retiro)}</b></span><span>Días <b>{s.dias_en_deposito}</b></span>
          {s.bultos != null && <span>Carga <b>{Number(s.bultos)} {s.unidad_bulto || ''}</b></span>}</div>
        : <div className="meta" style={{ fontSize: 13 }}>
          <span>BL <b>{s.bl}</b></span><span>Contenedor <b className="mono">{s.contenedor}</b></span>
          <span>Tipo <b>{s.tamano}' {s.clase} · {s.tipo_carga}{s.clase_imo ? ' ' + s.clase_imo : ''}</b></span>
          <span>Puerto <b>{s.operador_portuario}</b></span><span>Ingreso <b>{fecha(s.fecha_ingreso)}</b></span>
          <span>{s.operacion === 'EXPO' ? 'Salida al puerto' : 'Retiro'} <b>{fecha(s.fecha_retiro)}</b></span><span>Días <b>{s.dias_en_deposito}</b></span>
          {s.operacion === 'EXPO' && <span>Operación <b>Exportación</b></span>}
          {s.linea_naviera && <span>Línea <b>{s.linea_naviera}</b></span>}
          {s.agencia_aduana && <span>Agencia <b>{s.agencia_aduana}</b></span>}
        </div>}
        <div className="tw"><table>
          <thead><tr><th>#</th><th>Rubro</th><th>Concepto</th><th>Unidad</th><th className="n">Tarifa</th><th className="n">Cant.</th><th className="n">Neto</th><th className="n">IGV</th><th className="n">Total</th></tr></thead>
          <tbody>{j.lineas.map((x) => (<tr key={x.item}><td>{x.item}</td><td className="mono">{x.rubro ?? '—'}</td><td>{x.concepto}</td>
            <td className="muted">{x.unidad_negocio}</td><td className="n">{money(x.tarifa, x.moneda)}</td><td className="n">{x.cantidad}</td>
            <td className="n">{money(x.neto, x.moneda)}</td><td className="n">{money(x.igv, x.moneda)}</td><td className="n">{money(x.total, x.moneda)}</td></tr>))}</tbody>
          <tfoot>{monedas.map((m) => <tr key={m}><td colSpan={6}>Total {m === 'PEN' ? 'S/ (sobrecostos del puerto en soles)' : 'USD'}</td>
            <td className="n">{money(tpm[m].neto, m)}</td><td className="n">{money(tpm[m].igv, m)}</td><td className="n">{money(tpm[m].total, m)}</td></tr>)}</tfoot>
        </table></div>
        {monedas.length > 1 && <div className="alert medio" style={{ marginTop: 8 }}>Tiene montos en dólares y en soles: se factura con <b>2 facturas</b>, una por moneda
          (una factura electrónica lleva una sola moneda).{pendientes.length > 0 && l.estado !== 'OBSERVADA' && <> Falta facturar en {pendientes.map((m) => NOMBRE_MONEDA[m]).join(' y ')}.</>}</div>}
        <p className="muted" style={{ fontSize: 12, marginBottom: 0 }}>
          Emitida {fechaHora(l.emitido_en)}{l.emitido_por ? ' por ' + l.emitido_por : ''} · huella <span className="mono">{l.hash.slice(0, 16)}…</span>
          {l.factura_numero && <> · factura <b>{l.factura_numero}</b> ({fechaHora(l.facturado_en)}{l.facturado_por ? ', ' + l.facturado_por : ''})</>}
          {l.anulado_motivo && <> · anulada: {l.anulado_motivo}</>}</p>
      </div>
      {j.tipo === 'CS_MENSUAL' && j.detalle?.length > 0 && <div className="card tw">
        <h2>Detalle por BL</h2>
        <table><thead><tr><th>BL</th><th>Nave</th><th className="n">Peso</th><th>Ingreso</th><th>Salida</th><th className="n">Días</th>
          <th className="n">P1</th><th className="n">P2</th><th className="n">P3</th><th className="n">P4</th><th className="n">Importe</th></tr></thead>
          <tbody>{j.detalle.map((x) => (<tr key={x.bl}><td className="mono">{x.bl}</td><td>{x.nave || '—'}</td>
            <td className="n">{Number(x.peso_kg).toLocaleString('es-PE')} kg</td><td>{fecha(x.fecha_ingreso)}</td><td>{fecha(x.fecha_salida)}</td>
            <td className="n">{x.dias}</td>
            {[1, 2, 3, 4].map((p) => { const pe = x.periodos.find((y) => y.periodo === p); return <td key={p} className="n">{pe ? `${pe.dias} × ${Number(pe.tarifa).toFixed(2)}${x.tarifa_por_tonelada ? ' × ' + pe.factor_tn + ' TN' : ''}` : '—'}</td>; })}
            <td className="n">{usd(x.importe)}</td></tr>))}</tbody></table>
      </div>}

      <div className="two">
        <div className="card">
          <h2>Seguimiento</h2>
          <ul className="linea-tiempo">{d.eventos.map((e) => (
            <li key={e.id}><b>{ACCION[e.accion] || e.accion}</b>{e.liquidacion_id !== l.id && <span className="muted"> (v{e.version})</span>}
              {e.comentario && <div>{e.comentario}</div>}
              <div className="cuando">{fechaHora(e.en)}{e.usuario ? ' · ' + e.usuario : ''}{e.perfil ? ' · ' + e.perfil.toLowerCase() : ''}</div></li>))}</ul>
          {(d.facturas || []).map((f) => <div key={f.id} className="alert ok" style={{ display: 'flex', justifyContent: 'space-between' }}>
            <span>Factura <b className="mono">{f.numero}</b> del {fecha(f.fecha_emision)} · {money(f.total, f.moneda)} ·{' '}
              {f.estado === 'EMITIDA' ? 'por cobrar' : f.estado === 'PAGADA' ? 'cancelada el ' + fecha(f.pagado_en) : 'anulada' + (f.nota_credito ? ' con NC ' + f.nota_credito : '')}</span>
            <Link href={`/facturacion/factura/${f.id}`}>Ver factura</Link></div>)}
          <div className="row" style={{ margin: '10px 0' }}>
            <button className="btn" onClick={() => navigator.clipboard.writeText(JSON.stringify(j, null, 2)).then(() => setMsg({ nivel: 'ok', mensaje: 'JSON copiado.' }))}>Copiar JSON</button>
            <button className="btn" onClick={bajar}>Descargar JSON</button>
            <button className="btn" onClick={() => setVerJson((v) => !v)}>{verJson ? 'Ocultar' : 'Ver'} JSON</button>
            {monedas.map((m) => <a key={m} className="btn" href={`/facturacion/prefactura?ids=${l.id}&moneda=${m}`} target="_blank" rel="noreferrer">
              Prefactura{monedas.length > 1 ? (m === 'PEN' ? ' S/' : ' USD') : ''}</a>)}
          </div>
          {puede(perfil, 'facturar') && ['EMITIDA', 'EN_REVISION'].includes(l.estado) && <div className="row">
            <label className="f">N° de factura<input value={factura} onChange={(e) => setFactura(e.target.value)} placeholder="F001-000123" /></label>
            {pendientes.length > 1 && <label className="f">Moneda<select value={monedaFac} onChange={(e) => setMoneda(e.target.value)}>
              {pendientes.map((m) => <option key={m} value={m}>{m === 'PEN' ? 'Soles (S/)' : 'Dólares (USD)'}</option>)}</select></label>}
            <button className="btn p" onClick={() => { accion({ accion: 'facturar', factura, moneda: monedaFac }); setFactura(''); }} disabled={!factura.trim()}>
              Registrar factura{monedas.length > 1 ? (monedaFac === 'PEN' ? ' en S/' : ' en USD') : ''}</button>
            <Link className="btn" href="/facturacion">Ir a la bandeja</Link></div>}
          {puede(perfil, 'anular_liquidacion') && activa && <div className="row" style={{ marginTop: 12 }}>
            <label className="f" style={{ flex: 1 }}>Motivo de anulación<input value={motivo} onChange={(e) => setMotivo(e.target.value)} placeholder="Ej. el cliente retiró otro día, se liquidó por error…" /></label>
            <button className="btn d" onClick={() => accion({ accion: 'anular', motivo })} disabled={!motivo.trim()}>Anular</button></div>}
          {l.estado === 'FACTURADA' && <p className="muted" style={{ fontSize: 12, marginBottom: 0 }}>Para corregir una liquidación facturada, facturación anula la factura con nota de crédito y luego se vuelve a liquidar.</p>}
        </div>
        <div className="card">
          <h2>Versiones</h2>
          <table><tbody>{d.versiones.map((v) => (<tr key={v.id}><td className="mono"><Link href={`/liquidacion/${v.id}`}>v{v.version}</Link></td>
            <td><span className={`pill ${v.estado}`}>{v.estado}</span></td><td className="n">{montos(v.total, v.total_pen)}</td><td className="muted">{fechaHora(v.emitido_en)}</td></tr>))}</tbody></table>
          {j.alertas?.length > 0 && <><h2 style={{ marginTop: 14 }}>Alertas al emitir</h2>{j.alertas.map((a, i) => <div key={i} className={`alert ${a.nivel}`}>{a.mensaje}</div>)}</>}
        </div>
      </div>
      {verJson && <pre className="json">{JSON.stringify(j, null, 2)}</pre>}
    </>
  );
}
