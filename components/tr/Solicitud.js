'use client';
import { useEffect, useMemo, useState } from 'react';
import { api, manana, TAMANOS, TIPOS_CARGA, Estado } from './comun';

// Solicitud de transporte: se ingresa el BL / booking y salen sus contenedores con los datos de la data del DT.
// Solo se decide lo que la data no dice: contenedores que van, dirección, cita, depósitos y sobreestadía (del memo).
export default function Solicitud({ portal = false }) {
  const [m, setM] = useState(null);           // maestros: depósitos, zonas, turnos
  const [op, setOp] = useState('IMPO');
  const [bl, setBl] = useState('');
  const [d, setD] = useState(null);           // respuesta de ?vista=bl
  const [sel, setSel] = useState(new Set());
  const [manual, setManual] = useState(null); // { cliente, ruc, contenedores, tamano, tipo_carga }
  const [f, setF] = useState({});
  const [nueva, setNueva] = useState({ direccion: '', zona: '', nombre: '' });
  const [cupos, setCupos] = useState([]);
  const [st, setSt] = useState(null);

  useEffect(() => { api('/api/transporte?vista=maestros').then(setM).catch((e) => setSt({ error: e.message })); }, []);
  useEffect(() => {
    if (!f.fecha_cita) return;
    api(`/api/transporte?vista=cupos&op=${op}&fecha=${f.fecha_cita}`).then((r) => setCupos(r.cupos)).catch(() => setCupos([]));
  }, [op, f.fecha_cita]);

  const base = (op_) => ({ fecha_cita: manana(), turno: '', deposito_retiro: op_ === 'IMPO' ? 'DEPOSITO SAN AGUSTIN' : '',
    deposito_entrega: op_ === 'EXPO' ? 'DEPOSITO SAN AGUSTIN' : '', fecha_sobreestadia: '', resguardo: false, facturar_a: 'DT', referencia: '', comentarios: '', direccion_id: '' });

  async function buscar(e) {
    e?.preventDefault();
    if (!bl.trim()) return;
    setSt(null); setD(null); setManual(null);
    try {
      const r = await api(`/api/transporte?vista=bl&op=${op}&bl=${encodeURIComponent(bl.trim())}`);
      setD(r);
      setSel(new Set((r.contenedores || []).filter((c) => !c.servicio_id).map((c) => c.contenedor)));
      const u = r.ultimo || {};
      const b0 = base(op);
      setF({ ...b0, direccion_id: u.direccion_id && r.direcciones?.some((x) => x.id === u.direccion_id) ? String(u.direccion_id) : (r.direcciones?.length === 1 ? String(r.direcciones[0].id) : ''),
        resguardo: !!u.resguardo, facturar_a: u.facturar_a || 'DT',
        deposito_retiro: op === 'EXPO' ? (u.deposito_retiro || '') : b0.deposito_retiro, deposito_entrega: op === 'IMPO' ? '' : (u.deposito_entrega || b0.deposito_entrega) });
      setNueva({ direccion: '', zona: '', nombre: '' });
    } catch (e2) { setSt({ error: e2.message }); }
  }
  function abrirManual() {
    setManual({ cliente: '', ruc: '', contenedores: '', tamano: 'HIGH CUBE 40', tipo_carga: 'GENERAL' });
    setF(base(op)); setNueva({ direccion: '', zona: '', nombre: '' });
  }

  const cnts = d?.contenedores || [];
  const imo = cnts.some((c) => sel.has(c.contenedor) && ['IMO', 'IQBF'].includes(c.tipo_carga));
  const cupoTurno = cupos.find((c) => c.turno === f.turno);
  const listaManual = useMemo(() => [...new Set(String(manual?.contenedores || '').toUpperCase().split(/[\s,;]+/).filter(Boolean))], [manual]);
  const cantidad = manual ? Math.max(listaManual.length, 1) : sel.size;
  const libre = cupoTurno ? cupoTurno.cupo - cupoTurno.ocupados : null;

  async function registrar() {
    setSt({ cargando: true });
    const contenedores = manual
      ? (listaManual.length ? listaManual : ['']).map((c) => ({ contenedor: c || null, tamano: manual.tamano, tipo_carga: manual.tipo_carga, fuente: 'MANUAL' }))
      : cnts.filter((c) => sel.has(c.contenedor)).map((c) => ({ contenedor: c.contenedor, tamano: c.tamano, tipo_carga: c.tipo_carga, naviera: c.naviera }));
    const sol = {
      operacion: op, bk: manual ? bl.trim().toUpperCase() : (cnts[0]?.bk || bl.trim().toUpperCase()), contenedores, fuente: manual ? 'MANUAL' : 'DATA_DT',
      ...(manual ? { cliente: manual.cliente, ruc: manual.ruc } : { cliente_id: d.cliente?.id || null, cliente: d.cliente?.razon_social, ruc: d.cliente?.ruc }),
      ...f, ...(f.direccion_id ? {} : { direccion: nueva.direccion, zona: nueva.zona, direccion_nombre: nueva.nombre }),
    };
    try {
      const r = await api('/api/transporte', { accion: 'registrar', solicitud: sol });
      setSt({ ok: r.servicios });
      setD(null); setManual(null); setBl('');
    } catch (e) { setSt({ error: e.message }); }
  }

  if (!m) return <div className="card">{st?.error ? <div className="alert alto">{st.error}</div> : 'Cargando…'}</div>;
  const turnos = m.turnos.filter((t) => t.operacion === op);
  const hayForm = (d && cnts.length) || manual;
  const set = (k) => (e) => setF({ ...f, [k]: e.target.type === 'checkbox' ? e.target.checked : e.target.value });

  return (
    <>
      <form className="card" onSubmit={buscar}>
        <div className="row">
          <label className="f">Operación
            <select value={op} onChange={(e) => { setOp(e.target.value); setD(null); setManual(null); }}>
              <option value="IMPO">Importación (DT → planta → devolución del vacío)</option>
              <option value="EXPO">Exportación (vacío → planta → DT / puerto)</option>
            </select></label>
          <label className="f" style={{ flex: 1, minWidth: 220 }}>BL / booking
            <input value={bl} onChange={(e) => setBl(e.target.value)} placeholder="Ej. MAEU276620868 (master o hijo)" autoFocus /></label>
          <button className="btn p">Buscar contenedores</button>
        </div>
        {d?.mensaje && <div className="alert medio">{d.mensaje}
          {!portal && <> <button type="button" className="btn sm" onClick={abrirManual} style={{ marginLeft: 8 }}>Registrar manual</button></>}</div>}
        {!d && !manual && !portal && <p className="muted" style={{ marginBottom: 0 }}>Si el BL no está en la data del DT (retiro directo del puerto), usa <a href="#" onClick={(e) => { e.preventDefault(); abrirManual(); }}>registro manual</a>.</p>}
      </form>

      {st?.ok && <div className="card"><div className="alert ok">Solicitud registrada: {st.ok.length} servicio(s).</div>
        <div className="row">{st.ok.map((s) => <span key={s.id} className="pill tag" style={{ fontSize: 12 }}>RQ {s.id} · {s.contenedor || 'sin contenedor'} · <Estado e={s.estado} /></span>)}</div>
        {st.ok.some((s) => s.estado === 'POR_CONFIRMAR') && <div className="alert medio">El turno no tenía cupo: transporte debe confirmar esos servicios o se reprograman.</div>}</div>}

      {hayForm && (
        <div className="card">
          {!manual ? (<>
            <div className="blhead"><h2 style={{ margin: 0 }}>{d.cliente?.razon_social}</h2><span className="muted">RUC {d.cliente?.ruc || '—'} · BL {cnts[0]?.bk}</span></div>
            <div className="tw"><table>
              <thead><tr><th><input type="checkbox" checked={sel.size === cnts.filter((c) => !c.servicio_id).length && sel.size > 0}
                onChange={(e) => setSel(new Set(e.target.checked ? cnts.filter((c) => !c.servicio_id).map((c) => c.contenedor) : []))} /></th>
                <th>Contenedor</th><th>Tamaño</th><th>Tipo de carga</th><th>Naviera</th><th>Terminal</th><th>Ingreso DT</th><th>Salida DT</th><th>Transporte</th></tr></thead>
              <tbody>{cnts.map((c) => (
                <tr key={c.contenedor} style={c.servicio_id ? { opacity: .55 } : null}>
                  <td><input type="checkbox" disabled={!!c.servicio_id} checked={sel.has(c.contenedor)}
                    onChange={() => setSel((s) => { const n = new Set(s); n.has(c.contenedor) ? n.delete(c.contenedor) : n.add(c.contenedor); return n; })} /></td>
                  <td className="mono">{c.contenedor}</td><td>{c.tamano}</td>
                  <td>{c.tipo_carga !== 'GENERAL' ? <b>{c.tipo_carga}</b> : c.tipo_carga}</td><td>{c.naviera || '—'}</td><td>{c.operador_portuario || '—'}</td>
                  <td>{c.fecha_ingreso ? String(c.fecha_ingreso).slice(0, 10) : '—'}</td><td>{c.fecha_salida ? String(c.fecha_salida).slice(0, 10) : 'en DT'}</td>
                  <td>{c.servicio_id ? <span>RQ {c.servicio_id} · <Estado e={c.servicio_estado} /></span> : '—'}</td>
                </tr>))}</tbody></table></div>
            {imo && <div className="alert medio">Hay carga IMO / IQBF: transporte debe asignar una unidad habilitada.</div>}
          </>) : (<>
            <h2 style={{ marginTop: 0 }}>Registro manual (BL {bl || '—'})</h2>
            <div className="row">
              <label className="f" style={{ flex: 2 }}>Cliente (razón social)<input value={manual.cliente} onChange={(e) => setManual({ ...manual, cliente: e.target.value })} /></label>
              <label className="f">RUC<input value={manual.ruc} onChange={(e) => setManual({ ...manual, ruc: e.target.value.replace(/\D/g, '') })} maxLength={11} /></label>
              <label className="f">BL / booking<input value={bl} onChange={(e) => setBl(e.target.value)} /></label>
            </div>
            <div className="row">
              <label className="f" style={{ flex: 2 }}>Contenedores (uno por línea; vacío si aún no se conoce)
                <textarea rows={3} value={manual.contenedores} onChange={(e) => setManual({ ...manual, contenedores: e.target.value })} /></label>
              <label className="f">Tamaño<select value={manual.tamano} onChange={(e) => setManual({ ...manual, tamano: e.target.value })}>{TAMANOS.map((t) => <option key={t}>{t}</option>)}</select></label>
              <label className="f">Tipo de carga<select value={manual.tipo_carga} onChange={(e) => setManual({ ...manual, tipo_carga: e.target.value })}>{TIPOS_CARGA.map((t) => <option key={t}>{t}</option>)}</select></label>
            </div>
          </>)}

          <h3>Entrega</h3>
          <div className="row">
            <label className="f" style={{ flex: 2, minWidth: 280 }}>Dirección {op === 'IMPO' ? 'de entrega' : 'de carga'}
              <select value={f.direccion_id} onChange={set('direccion_id')}>
                {(d?.direcciones || []).map((x) => <option key={x.id} value={x.id}>{x.nombre ? x.nombre + ': ' : ''}{x.direccion} ({x.zona})</option>)}
                <option value="">+ Nueva dirección…</option>
              </select></label>
          </div>
          {!f.direccion_id && <div className="row">
            <label className="f" style={{ flex: 2 }}>Nueva dirección<input value={nueva.direccion} onChange={(e) => setNueva({ ...nueva, direccion: e.target.value })} placeholder="Av. / calle, número, distrito" /></label>
            <label className="f">Zona<select value={nueva.zona} onChange={(e) => setNueva({ ...nueva, zona: e.target.value })}><option value="">—</option>{m.zonas.map((z) => <option key={z}>{z}</option>)}</select></label>
            <label className="f">Nombre (opcional)<input value={nueva.nombre} onChange={(e) => setNueva({ ...nueva, nombre: e.target.value })} placeholder="Ej. Almacén India" /></label>
          </div>}

          <h3>Cita</h3>
          <div className="row">
            <label className="f">Fecha<input type="date" value={f.fecha_cita} onChange={set('fecha_cita')} /></label>
            <label className="f" style={{ minWidth: 240 }}>Turno
              <select value={f.turno} onChange={set('turno')}>
                <option value="">— elige —</option>
                {turnos.map((t) => { const c = cupos.find((x) => x.turno === t.turno); const l = c ? c.cupo - c.ocupados : null;
                  return <option key={t.turno} value={t.turno}>{t.turno === 'TARDE' ? 'Tarde' : t.turno}{l == null ? '' : l > 0 ? ` · ${l} libres` : ' · sin cupo (por confirmar)'}</option>; })}
              </select></label>
          </div>
          {cupoTurno && libre < cantidad && <div className="alert medio">El turno {f.turno} tiene {Math.max(libre, 0)} cupo(s) libre(s) y pides {cantidad}: {libre > 0 ? `${cantidad - libre} quedarán` : 'quedarán'} por confirmar hasta que transporte los acepte.</div>}

          <h3>Contenedor vacío (según el memo)</h3>
          <div className="row">
            <label className="f">Depósito de retiro {op === 'EXPO' && '(vacío) *'}
              <select value={f.deposito_retiro} onChange={set('deposito_retiro')}><option value="">—</option>{m.depositos.map((x) => <option key={x}>{x}</option>)}</select></label>
            <label className="f">{op === 'IMPO' ? 'Depósito de devolución del vacío *' : 'Depósito de entrega'}
              <select value={f.deposito_entrega} onChange={set('deposito_entrega')}><option value="">—</option>{m.depositos.map((x) => <option key={x}>{x}</option>)}</select></label>
            <label className="f">Fecha de sobreestadía {op === 'IMPO' && '*'}<input type="date" value={f.fecha_sobreestadia} onChange={set('fecha_sobreestadia')} /></label>
          </div>

          <h3>Otros</h3>
          <div className="row">
            <label className="f" style={{ flexDirection: 'row', alignItems: 'center', gap: 6 }}><input type="checkbox" checked={f.resguardo} onChange={set('resguardo')} /> Resguardo</label>
            {!portal && <label className="f">Facturar a<select value={f.facturar_a} onChange={set('facturar_a')}>
              <option value="DT">DT (centro de costo)</option><option value="CLIENTE">Cliente directo</option><option value="SILE">SILE</option></select></label>}
            <label className="f">Referencia (para facturación)<input value={f.referencia} onChange={set('referencia')} /></label>
            <label className="f" style={{ flex: 1, minWidth: 220 }}>Comentarios<input value={f.comentarios} onChange={set('comentarios')} /></label>
          </div>
          {st?.error && <div className="alert alto">{st.error}</div>}
          <div className="row" style={{ marginTop: 10 }}>
            <button className="btn p" disabled={st?.cargando || (!manual && !sel.size) || !f.turno} onClick={registrar}>
              {st?.cargando ? 'Registrando…' : `Registrar ${cantidad} servicio${cantidad === 1 ? '' : 's'}`}</button>
            <span className="muted">Un RQ por contenedor. * obligatorio.</span>
          </div>
        </div>
      )}
      {!hayForm && st?.error && <div className="alert alto">{st.error}</div>}
    </>
  );
}
