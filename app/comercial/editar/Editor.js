'use client';
import { useEffect, useMemo, useState } from 'react';
import Link from 'next/link';
import { usd, fecha } from '@/lib/format';
import { CAT, etiquetaOperacion } from '@/lib/ficha';

const manana = () => { const d = new Date(Date.now() - 5 * 3600e3 + 86400e3); return d.toISOString().slice(0, 10); }; // Lima (UTC-5)
const r2 = (n) => Math.round((Number(n) + Number.EPSILON) * 100) / 100;
const usuario = () => { try { return localStorage.getItem('usuario') || ''; } catch { return ''; } };
const NUEVO_CONCEPTO = { rubro: null, concepto: '', disparador: 'MANUAL', monto: 0, monto_anterior: null, unidad: 'CONTENEDOR', puerto: 'TODOS',
  tipo_carga: 'TODOS', tamano: 'TODOS', clase_cnt: 'TODOS', grupo_imo: null, unidad_negocio: 'DT', removible: true, linea: 'TODAS', rango_tipo: null, rango_desde: null, rango_hasta: null, escenario: null, pendiente: null };
const opciones = (lista) => CAT[lista].map((x) => (typeof x === 'string' ? { codigo: x, etiqueta: x } : x));

export default function Editor({ id, nuevo, bases }) {
  const [f, setF] = useState(null);           // ficha en edición
  const [orig, setOrig] = useState(null);     // tarifario de origen (solo al actualizar)
  const [base, setBase] = useState('');
  const [rev, setRev] = useState(null);       // resultado de Revisar / Guardar
  const [st, setSt] = useState(null);
  const [pct, setPct] = useState('');

  async function cargar(tid, comoNuevo) {
    setSt({ cargando: true });
    const r = await fetch(`/api/comercial/${tid}`).then((x) => x.json());
    if (r.error) return setSt({ error: r.error });
    const a = { ...r.acuerdo, vigente_desde: manana(), negociado_por: r.acuerdo.negociado_por || r.tarifario.comercial || usuario() || null, version_de: comoNuevo ? null : r.tarifario.id };
    if (comoNuevo) Object.assign(a, { tipo_parte: 'CLIENTE', razon_social: nuevo.razon, ruc: nuevo.ruc || null, nombre_corto: nuevo.razon, alias: nuevo.razon,
      contacto: null, notas: null, condiciones: r.tarifario.condiciones_generales || null, mercaderia: null, nombre: null });
    setF({ acuerdo: a, conceptos: r.conceptos.map((c) => (comoNuevo ? { ...c, monto_anterior: null } : c)), periodos: r.periodos });
    setOrig(comoNuevo ? null : { ...r.tarifario, ruc: r.acuerdo.ruc }); setRev(null); setSt(null);
  }
  useEffect(() => { if (id) cargar(id, false); }, [id]);

  const cambiar = (patch) => { setF((x) => ({ ...x, ...patch })); setRev(null); };
  const setA = (k, v) => cambiar({ acuerdo: { ...f.acuerdo, [k]: v === '' ? null : v } });
  const setC = (i, k, v) => cambiar({ conceptos: f.conceptos.map((c, j) => (j === i ? { ...c, [k]: v } : c)) });
  const setP = (i, k, v) => cambiar({ periodos: f.periodos.map((p, j) => (j === i ? { ...p, [k]: v } : p)) });
  function ajustar() {
    const p = Number(pct); if (!p) return;
    cambiar({ conceptos: f.conceptos.map((c) => (['PORCENTAJE', 'PCT_REFACT'].includes(c.unidad) ? c : { ...c, monto: r2(Number(c.monto) * (1 + p / 100)) })),
      periodos: f.periodos.map((x) => ({ ...x, tarifa_menor: r2(x.tarifa_menor * (1 + p / 100)), tarifa_mayor: r2(x.tarifa_mayor * (1 + p / 100)) })) });
    setPct('');
  }
  async function enviar(accion) {
    setSt({ cargando: accion });
    const r = await fetch('/api/comercial', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ ficha: f, accion }) }).then((x) => x.json());
    if (r.error) return setSt({ error: r.error });
    setRev(r); setSt(null);
  }

  const resumen = useMemo(() => {
    if (!f) return null;
    const conAnt = f.conceptos.filter((c) => c.monto_anterior != null);
    const subidas = conAnt.filter((c) => Number(c.monto) > c.monto_anterior).length, bajadas = conAnt.filter((c) => Number(c.monto) < c.monto_anterior).length;
    return { subidas, bajadas, nuevos: f.conceptos.length - conAnt.length };
  }, [f]);
  const porFila = (lista) => { const m = new Map(); (lista || []).forEach((e) => { const x = e.donde.match(/Conceptos · fila (\d+)/); if (x) m.set(+x[1] - 2, [...(m.get(+x[1] - 2) || []), e.msg]); }); return m; };
  const errF = porFila(rev?.errores), avF = porFila(rev?.avisos);
  const generales = (lista) => (lista || []).filter((e) => !/Conceptos · fila/.test(e.donde));

  // Acuerdo nuevo: primero se elige un acuerdo base
  if (!f && nuevo) return (
    <>
      <h1>Nuevo acuerdo comercial</h1>
      <div className="card">
        <p style={{ marginTop: 0 }}>Para <b>{nuevo.razon || 'un cliente nuevo'}</b>{nuevo.ruc && <> · RUC {nuevo.ruc}</>}. Elige un acuerdo parecido como base:
          se copian sus conceptos y luego ajustas los montos, la razón social y los datos del cliente.</p>
        <div className="row"><label className="f">Acuerdo base<br />
          <select value={base} onChange={(e) => setBase(e.target.value)} style={{ minWidth: 380 }}>
            <option value="">Elige…</option>
            {bases.map((b) => <option key={b.id} value={b.id}>{b.razon_social} · {etiquetaOperacion(b.operacion)}{b.terminal === 'CHANCAY' ? ' · Chancay' : ''}</option>)}
          </select></label>
          <button className="btn p" disabled={!base || st?.cargando} onClick={() => cargar(Number(base), true)}>Usar como base</button></div>
        {st?.error && <div className="alert alto">{st.error}</div>}
      </div>
    </>
  );
  if (!f) return st?.error ? <div className="alert alto">{st.error}</div> : <p className="muted">Cargando el acuerdo…</p>;

  const a = f.acuerdo, cs = a.operacion === 'CARGA_SUELTA';
  const guardado = rev?.guardado ? rev.resultado : null;
  if (guardado) return (
    <>
      <h1>Acuerdo guardado</h1>
      <div className="card">
        <div className="alert ok">Se registró la versión <b>{guardado.codigo}</b> de {guardado.cliente}, vigente desde el {fecha(a.vigente_desde)}.
          {guardado.cerro && <> Se cerró la anterior: {guardado.cerro}.</>}</div>
        <div className="row" style={{ marginTop: 10 }}>
          <a className="btn p" href={`/api/comercial/${guardado.tarifario_id}/pdf`} target="_blank" rel="noreferrer">Descargar propuesta en PDF</a>
          <Link className="btn" href="/comercial">Volver a Comercial</Link><Link className="btn" href="/tarifario">Ver en Tarifario</Link></div>
      </div>
    </>
  );

  return (
    <>
      <div className="blhead"><h1>{orig ? 'Actualizar tarifas' : 'Nuevo acuerdo comercial'}</h1>
        {orig && <a className="btn" href={`/api/comercial/${orig.id}/pdf`} target="_blank" rel="noreferrer">PDF de la versión actual</a>}</div>
      <p className="sub">{orig ? <>Versión actual <b>{orig.codigo}</b>, vigente desde el {fecha(orig.vigente_desde)}{orig.documento ? ' · ' + orig.documento : ''}.
        {orig.comercial && <> Comercial a cargo: <b>{orig.comercial}</b>.</>} Lo que guardes será una versión nueva desde la fecha que indiques; la actual se cierra el día anterior.</> : 'Revisa los datos del cliente y los montos copiados del acuerdo base.'}</p>

      <div className="card">
        <h2>Datos del acuerdo</h2>
        <div className="grid-com">
          <label>Razón social<input value={a.razon_social || ''} disabled={!!orig} onChange={(e) => setA('razon_social', e.target.value)} /></label>
          <label>RUC<input value={a.ruc || ''} disabled={!!orig?.ruc} onChange={(e) => setA('ruc', e.target.value.replace(/\D/g, '').slice(0, 11))} /></label>
          {!orig && <label>Acuerdo con<select value={a.tipo_parte} onChange={(e) => setA('tipo_parte', e.target.value)}>
            {CAT.tipo_parte.map((x) => <option key={x.codigo} value={x.codigo}>{x.etiqueta}</option>)}</select></label>}
          {!orig && <label>Operación<select value={a.operacion} onChange={(e) => setA('operacion', e.target.value)}>
            {CAT.operacion.map((x) => <option key={x.codigo} value={x.codigo}>{x.etiqueta}</option>)}</select></label>}
          {!orig && <label>Terminal<select value={a.terminal || 'CALLAO'} onChange={(e) => setA('terminal', e.target.value)}>
            {CAT.terminal.map((x) => <option key={x.codigo} value={x.codigo}>{x.etiqueta}</option>)}</select></label>}
          {orig && <label>Operación<input value={etiquetaOperacion(a.operacion) + (a.terminal === 'CHANCAY' ? ' · Chancay' : '')} disabled /></label>}
          <label>Vigente desde *<input type="date" value={a.vigente_desde || ''} onChange={(e) => setA('vigente_desde', e.target.value)} /></label>
          <label>Vigente hasta<input type="date" value={a.vigente_hasta || ''} onChange={(e) => setA('vigente_hasta', e.target.value)} /></label>
          <label>Días libres *<input type="number" min="0" value={a.dias_libres ?? ''} onChange={(e) => setA('dias_libres', e.target.value === '' ? null : Number(e.target.value))} /></label>
          {cs && <label>Umbral de peso (kg)<input type="number" min="0" value={a.umbral_kg ?? ''} onChange={(e) => setA('umbral_kg', e.target.value === '' ? null : Number(e.target.value))} /></label>}
          <label>N.º de cotización<input value={a.documento || ''} placeholder="Ej. COT RCDT 11.12.2026" onChange={(e) => setA('documento', e.target.value)} /></label>
          <label>Atención (contacto del cliente)<input value={a.contacto || ''} onChange={(e) => setA('contacto', e.target.value)} /></label>
          <label>Negociado por<input value={a.negociado_por || ''} onChange={(e) => setA('negociado_por', e.target.value)} /></label>
        </div>
        <label style={{ display: 'block', marginTop: 10 }}>Condiciones del servicio (salen al final de la propuesta, una por línea)
          <div className="muted" style={{ fontSize: 12, fontWeight: 'normal' }}>Escribe todas las observaciones y condiciones negociadas con el cliente. Empieza con las condiciones generales: edítalas, quita o agrega las que correspondan.</div>
          <textarea rows={9} style={{ width: '100%' }} value={a.condiciones || ''} placeholder="Ej. Domingos y feriados: el doble de la tarifa."
            onChange={(e) => setA('condiciones', e.target.value)} /></label>
        <label style={{ display: 'block', marginTop: 10 }}>Notas internas (no salen en el PDF)
          <textarea rows={2} style={{ width: '100%' }} value={a.notas || ''} onChange={(e) => setA('notas', e.target.value)} /></label>
      </div>

      <div className="card">
        <div className="blhead"><h2 style={{ margin: 0 }}>Conceptos y montos (USD sin IGV)</h2>
          <div className="row"><label>Ajustar todos<input type="number" step="0.5" value={pct} placeholder="%" style={{ width: 80 }} onChange={(e) => setPct(e.target.value)} /></label>
            <button className="btn sm" disabled={!Number(pct)} onClick={ajustar}>Aplicar %</button>
            <button className="btn sm" onClick={() => cambiar({ conceptos: [...f.conceptos, { ...NUEVO_CONCEPTO }] })}>+ Agregar concepto</button></div></div>
        {resumen && orig && <p className="muted" style={{ marginTop: 4 }}>{resumen.subidas} montos suben · {resumen.bajadas} bajan · {resumen.nuevos} conceptos nuevos</p>}
        <div className="tw"><table className="com-tabla">
          <thead><tr><th>Rubro</th><th>Concepto</th><th>¿Cuándo se cobra?</th><th>Puerto</th><th>Carga</th><th>Tam.</th><th>Clase</th><th>IMO</th><th>Unidad</th>
            {orig && <th className="n">Actual</th>}<th className="n">Monto</th><th></th></tr></thead>
          <tbody>{f.conceptos.map((c, i) => {
            const cambio = c.monto_anterior != null && Number(c.monto) !== c.monto_anterior;
            return (
              <tr key={i} className={errF.has(i) ? 'com-err' : c.monto_anterior == null && orig ? 'com-nuevo' : cambio ? 'com-cambio' : ''}>
                <td><input className="com-rubro" value={c.rubro ?? ''} onChange={(e) => setC(i, 'rubro', e.target.value === '' ? null : Number(e.target.value.replace(/\D/g, '')))} /></td>
                <td><input className="com-concepto" value={c.concepto || ''} onChange={(e) => setC(i, 'concepto', e.target.value)} />
                  {c.rango_tipo && <div className="muted" style={{ fontSize: 11 }}>{c.rango_tipo === 'DIAS' ? 'Días' : 'Bulto kg'} {c.rango_desde}{c.rango_hasta != null ? '–' + c.rango_hasta : ' en adelante'}</div>}
                  {c.linea && c.linea !== 'TODAS' && <div className="muted" style={{ fontSize: 11 }}>Naviera {c.linea}</div>}
                  {!['MANUAL', 'RECUPERO_ADMIN', 'PORCENTAJE'].includes(c.disparador) && <input className="com-esc" value={c.escenario || ''} placeholder="Escenario (solo si el precio depende de uno)"
                    title="Ej. Retiro vía el depósito / Retiro otros terminales. El ejecutivo elige el escenario al cotizar. Vacío = se cobra siempre."
                    style={{ fontSize: 11, marginTop: 2, width: '100%' }} onChange={(e) => setC(i, 'escenario', e.target.value || null)} />}
                  {(errF.get(i) || []).map((m, k) => <div key={k} style={{ fontSize: 11, color: 'var(--err)' }}>{m}</div>)}
                  {(avF.get(i) || []).map((m, k) => <div key={'a' + k} style={{ fontSize: 11, color: 'var(--warn)' }}>{m}</div>)}</td>
                <td><select className="com-disp" value={c.disparador || ''} onChange={(e) => setC(i, 'disparador', e.target.value)}>
                  {CAT.disparador.filter((d) => d.ops.includes(a.operacion)).map((d) => <option key={d.codigo} value={d.codigo}>{d.etiqueta}</option>)}</select></td>
                {['puerto', 'tipo_carga', 'tamano', 'clase_cnt'].map((k) => <td key={k}><select className="com-mini" value={c[k] || 'TODOS'} onChange={(e) => setC(i, k, e.target.value)}>
                  {opciones(k).map((x) => <option key={x.codigo} value={x.codigo}>{x.etiqueta}</option>)}</select></td>)}
                <td><select className="com-mini" value={c.grupo_imo || ''} onChange={(e) => setC(i, 'grupo_imo', e.target.value || null)}>
                  <option value="">—</option>{CAT.grupo_imo.map((g) => <option key={g}>{g}</option>)}</select></td>
                <td><select className="com-unidad" value={c.unidad || 'CONTENEDOR'} onChange={(e) => setC(i, 'unidad', e.target.value)}>
                  {CAT.unidad.map((x) => <option key={x.codigo} value={x.codigo}>{x.etiqueta}</option>)}</select></td>
                {orig && <td className="n muted">{c.monto_anterior == null ? 'nuevo' : usd(c.monto_anterior)}</td>}
                <td className="n"><input className="com-monto" type="number" step="0.01" min="0" value={c.monto ?? ''} onChange={(e) => setC(i, 'monto', e.target.value === '' ? null : Number(e.target.value))} /></td>
                <td><button className="btn sm d" title="Quitar concepto" onClick={() => cambiar({ conceptos: f.conceptos.filter((_, j) => j !== i) })}>×</button></td>
              </tr>);
          })}</tbody></table></div>
      </div>

      {cs && <div className="card">
        <h2>Almacenaje mensual por periodos</h2>
        <div className="tw"><table>
          <thead><tr><th>Periodo</th><th>Del día</th><th>Al día</th><th className="n">Bajo el umbral (por día)</th><th className="n">Desde el umbral (por día y TN)</th></tr></thead>
          <tbody>{f.periodos.map((p, i) => (
            <tr key={i}><td>{p.periodo}</td><td>{p.dia_desde}</td><td>{p.dia_hasta ?? 'fin de mes'}</td>
              {['tarifa_menor', 'tarifa_mayor'].map((k) => <td key={k} className="n">
                <input className="com-monto" type="number" step="0.01" min="0" value={p[k] ?? ''} onChange={(e) => setP(i, k, e.target.value === '' ? null : Number(e.target.value))} />
                {p[k + '_anterior'] != null && Number(p[k]) !== p[k + '_anterior'] && <div className="muted" style={{ fontSize: 11 }}>antes {usd(p[k + '_anterior'])}</div>}</td>)}
            </tr>))}</tbody></table></div>
      </div>}

      <div className="card">
        {generales(rev?.errores).map((e, k) => <div key={k} className="alert alto"><b>{e.donde}:</b> {e.msg}</div>)}
        {rev && rev.errores.length > 0 && errF.size > 0 && <div className="alert alto">Hay {errF.size} concepto(s) con error: están marcados en rojo en la tabla.</div>}
        {generales(rev?.avisos).map((e, k) => <div key={k} className="alert medio"><b>{e.donde}:</b> {e.msg}</div>)}
        {rev && !rev.errores.length && rev.resultado && <div className="alert ok">Todo en orden: se creará la versión <b>{rev.resultado.codigo}</b> con {rev.resultado.conceptos} conceptos
          {rev.resultado.cerro ? <> y se cerrará {rev.resultado.cerro}</> : ''}{rev.resultado.cliente_nuevo ? ' (cliente nuevo en el maestro)' : ''}.</div>}
        {st?.error && <div className="alert alto">{st.error}</div>}
        <div className="row" style={{ marginTop: 8 }}>
          <button className="btn" disabled={!!st?.cargando} onClick={() => enviar('validar')}>{st?.cargando === 'validar' ? 'Revisando…' : '1. Revisar'}</button>
          <button className="btn p" disabled={!!st?.cargando || !rev || rev.errores.length > 0} onClick={() => enviar('guardar')}
            title={!rev ? 'Primero revisa los cambios' : ''}>{st?.cargando === 'guardar' ? 'Guardando…' : '2. Guardar nueva versión'}</button>
          <span className="muted" style={{ fontSize: 12 }}>Revisar prueba la carga contra la base sin guardar nada. Si cambias algo, vuelve a revisar.</span>
        </div>
      </div>
    </>
  );
}
