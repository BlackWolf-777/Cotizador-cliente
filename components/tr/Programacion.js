'use client';
import { Fragment, useEffect, useMemo, useState } from 'react';
import { api, hoy, ddmm, hhmm, ahoraLocal, aISO, Estado, SIGUIENTE } from './comun';

// Programación del día: cupo por turno (editable por transporte), servicios por turno y su avance.
export default function Programacion({ operar = false, gestionar = false }) {
  const [fecha, setFecha] = useState(hoy());
  const [op, setOp] = useState('IMPO');
  const [d, setD] = useState(null);
  const [abierto, setAbierto] = useState(null); // { id, tipo }
  const [form, setForm] = useState({});
  const [err, setErr] = useState(null);
  const [filtro, setFiltro] = useState('');
  const [atr, setAtr] = useState([]);

  async function cargar() {
    try { setD(await api(`/api/transporte?vista=dia&op=${op}&fecha=${fecha}`)); setErr(null); } catch (e) { setErr(e.message); }
    api('/api/transporte?vista=atrasados').then((r) => setAtr(r.servicios)).catch(() => {});
  }
  useEffect(() => { setD(null); cargar(); /* eslint-disable-next-line */ }, [fecha, op]);

  async function cambiar(id, cambio) {
    setErr(null);
    try { await api('/api/transporte', { accion: 'actualizar', id, cambio }); setAbierto(null); await cargar(); } catch (e) { setErr(`RQ ${id}: ${e.message}`); }
  }
  async function cupo(turno, valor) {
    try { await api('/api/transporte', { accion: 'cupo', fecha, operacion: op, turno, cupo: Number(valor) }); await cargar(); } catch (e) { setErr(e.message); }
  }
  const abrir = (id, tipo, extra = {}) => { setAbierto({ id, tipo }); setForm({ momento: ahoraLocal(), ...extra }); };

  const servicios = useMemo(() => {
    const t = filtro.trim().toUpperCase();
    return (d?.servicios || []).filter((s) => !t || [s.cliente, s.bk, s.contenedor, s.placa, s.zona].some((x) => String(x || '').toUpperCase().includes(t)));
  }, [d, filtro]);
  const porTurno = useMemo(() => (d?.cupos || []).map((c) => ({ ...c, lista: servicios.filter((s) => s.turno === c.turno) })), [d, servicios]);
  const tot = (d?.cupos || []).reduce((a, c) => ({ cupo: a.cupo + c.cupo, ocup: a.ocup + c.ocupados, pc: a.pc + c.por_confirmar }), { cupo: 0, ocup: 0, pc: 0 });
  const nAvance = (d?.servicios || []).reduce((a, s) => ({ ...a, [s.estado]: (a[s.estado] || 0) + 1 }), {});

  return (
    <>
      {atr.length > 0 && <div className="alert alto">
        <b>{atr.length} servicio(s) atrasado(s):</b> la cita ya pasó y no tienen avance. Reprograma, registra el avance o cancela.
        <ul style={{ margin: '6px 0 0', paddingLeft: 18 }}>{atr.slice(0, 8).map((s) => (
          <li key={s.id}><a href="#" onClick={(e) => { e.preventDefault(); setOp(s.operacion); setFecha(s.fecha_cita); }}>RQ {s.id}</a> · {s.cliente} · {s.contenedor || s.bk} · cita {ddmm(s.fecha_cita)} {s.turno} · {s.motivo} ({s.dias_atraso} día(s))
            {gestionar && <> {['POR_CONFIRMAR', 'REGISTRADO', 'ASIGNADO'].includes(s.estado) && <button className="btn sm" onClick={() => { setOp(s.operacion); setFecha(s.fecha_cita); abrir(s.id, 'REPROGRAMAR', { fecha_cita: s.fecha_cita, turno: s.turno }); }}>Reprogramar</button>}
              {' '}<button className="btn sm d" onClick={() => { setOp(s.operacion); setFecha(s.fecha_cita); abrir(s.id, 'CANCELADO', { nota: '' }); }}>Cancelar</button></>}</li>))}
          {atr.length > 8 && <li>… y {atr.length - 8} más</li>}</ul>
      </div>}
      <div className="card">
        <div className="row">
          <label className="f">Fecha de la cita<input type="date" value={fecha} onChange={(e) => setFecha(e.target.value)} /></label>
          <label className="f">Operación<select value={op} onChange={(e) => setOp(e.target.value)}><option value="IMPO">Importación</option><option value="EXPO">Exportación</option></select></label>
          <label className="f" style={{ flex: 1, minWidth: 200 }}>Buscar<input value={filtro} onChange={(e) => setFiltro(e.target.value)} placeholder="Cliente, BL, contenedor, placa, zona" /></label>
          <button className="btn" onClick={cargar}>Actualizar</button>
          <a className="btn" href={`/api/transporte/excel?op=${op}&desde=${fecha}&hasta=${fecha}`}>Excel del día</a>
        </div>
        {d && <div className="meta" style={{ marginTop: 10, marginBottom: 0 }}>
          <span><b>{tot.ocup}</b> de {tot.cupo} cupos</span>{tot.pc > 0 && <span style={{ color: 'var(--warn)' }}><b>{tot.pc}</b> por confirmar</span>}
          {['REGISTRADO', 'ASIGNADO', 'RETIRADO', 'EN_PLANTA', 'SALIO_PLANTA', 'ENTREGADO', 'CANCELADO'].filter((e) => nAvance[e]).map((e) => <span key={e}><Estado e={e} /> {nAvance[e]}</span>)}
        </div>}
      </div>
      {err && <div className="alert alto">{err}</div>}
      {!d ? <div className="card">Cargando…</div> : (
        <>
          <div className="tr-cupos">
            {d.cupos.map((c) => {
              const pct = c.cupo ? Math.min(100, Math.round((c.ocupados / c.cupo) * 100)) : 100;
              return (
                <div key={c.turno} className={`tr-cupo ${c.ocupados >= c.cupo ? 'lleno' : ''}`}>
                  <b>{c.turno === 'TARDE' ? 'Tarde' : c.turno}</b>
                  <span className="n">{c.ocupados}<small>/{operar
                    ? <input type="number" min="0" defaultValue={c.cupo} key={`${fecha}${op}${c.turno}${c.cupo}`} title={`Cupo base ${c.cupo_base}`}
                        onBlur={(e) => Number(e.target.value) !== c.cupo && cupo(c.turno, e.target.value)} />
                    : c.cupo}</small></span>
                  <div className="barra"><div style={{ width: `${pct}%`, background: pct >= 100 ? 'var(--err)' : 'var(--brand)' }} /></div>
                  {c.por_confirmar > 0 && <small style={{ color: 'var(--warn)' }}>{c.por_confirmar} por confirmar</small>}
                  {c.ajustado && <small className="muted">ajustado (base {c.cupo_base})</small>}
                </div>);
            })}
          </div>

          <div className="card"><div className="tw"><table className="tr-tabla">
            <thead><tr><th>RQ</th><th>Cliente</th><th>BL / contenedor</th><th>Carga</th><th>Destino</th><th>{op === 'IMPO' ? 'Devolución' : 'Retiro vacío'}</th>
              <th>Estado</th><th>Unidad</th><th></th></tr></thead>
            <tbody>
              {porTurno.filter((t) => t.lista.length).map((t) => (
                <Fragment key={t.turno}>
                  <tr className="tr-turno"><td colSpan={9}>Turno {t.turno === 'TARDE' ? 'tarde' : t.turno} · {t.lista.filter((s) => s.estado !== 'CANCELADO').length} servicio(s)</td></tr>
                  {t.lista.map((s) => (
                    <Fragment key={s.id}>
                      <tr style={s.estado === 'CANCELADO' ? { opacity: .5 } : null}>
                        <td className="mono"><a href="#" onClick={(e) => { e.preventDefault(); abrir(s.id, 'ver'); }}>{s.id}</a></td>
                        <td>{s.cliente}<div className="muted" style={{ fontSize: 11 }}>{s.facturar_a !== 'DT' ? `Facturar a ${s.facturar_a} · ` : ''}{s.origen === 'CLIENTE' ? 'Pedido por el cliente' : s.registrado_por || ''}</div></td>
                        <td className="mono">{s.bk}<div>{s.contenedor || <i className="muted">sin contenedor</i>}</div></td>
                        <td>{s.tamano}<div>{s.tipo_carga !== 'GENERAL' ? <b style={{ color: 'var(--err)' }}>{s.tipo_carga}</b> : s.tipo_carga}{s.resguardo ? ' · resguardo' : ''}</div></td>
                        <td>{s.zona}<div className="muted" style={{ fontSize: 11 }}>{s.direccion}</div></td>
                        <td>{op === 'IMPO' ? s.deposito_entrega : s.deposito_retiro}{s.fecha_sobreestadia && <div className="muted" style={{ fontSize: 11 }}>sobreestadía {ddmm(s.fecha_sobreestadia)}</div>}</td>
                        <td><Estado e={s.estado} />{s.sobre_cupo && s.estado !== 'POR_CONFIRMAR' && <div className="muted" style={{ fontSize: 11 }}>aceptado sobre cupo</div>}</td>
                        <td>{s.placa ? <>{s.placa}<div className="muted" style={{ fontSize: 11 }}>{s.conductor}</div></> : '—'}</td>
                        <td style={{ whiteSpace: 'nowrap' }}>{(operar || gestionar) && <Acciones s={s} abrir={abrir} operar={operar} />}</td>
                      </tr>
                      {abierto?.id === s.id && <tr className="tr-panel"><td colSpan={9}>
                        <Panel s={s} tipo={abierto.tipo} form={form} setForm={setForm} cambiar={cambiar} cerrar={() => setAbierto(null)} turnos={d.cupos} />
                      </td></tr>}
                    </Fragment>))}
                </Fragment>))}
              {!servicios.length && <tr><td colSpan={9} className="muted">No hay servicios para esta fecha.</td></tr>}
            </tbody></table></div></div>
        </>)}
    </>
  );
}

function Acciones({ s, abrir, operar }) {
  const sig = operar && SIGUIENTE[s.operacion][s.estado];
  return (
    <div className="row" style={{ gap: 4, flexWrap: 'nowrap' }}>
      {operar && s.estado === 'POR_CONFIRMAR' && <button className="btn sm p" onClick={() => abrir(s.id, 'CONFIRMAR')}>Confirmar</button>}
      {operar && s.estado === 'REGISTRADO' && <button className="btn sm p" onClick={() => abrir(s.id, 'ASIGNADO', { placa: '', conductor: '' })}>Asignar</button>}
      {sig && <button className="btn sm p" onClick={() => abrir(s.id, sig[0])}>{sig[1]}</button>}
      {['POR_CONFIRMAR', 'REGISTRADO', 'ASIGNADO'].includes(s.estado) && <button className="btn sm" onClick={() => abrir(s.id, 'REPROGRAMAR', { fecha_cita: s.fecha_cita, turno: s.turno })}>Reprogramar</button>}
      {!['CANCELADO', 'ENTREGADO'].includes(s.estado) && <button className="btn sm d" onClick={() => abrir(s.id, 'CANCELADO', { nota: '' })}>Cancelar</button>}
    </div>
  );
}

const TITULO = { CONFIRMAR: 'Confirmar sobre el cupo', ASIGNADO: 'Asignar unidad', REPROGRAMAR: 'Reprogramar la cita', CANCELADO: 'Cancelar el servicio' };

function Panel({ s, tipo, form, setForm, cambiar, cerrar, turnos }) {
  const [ev, setEv] = useState(null);
  useEffect(() => { if (tipo === 'ver') api(`/api/transporte?vista=servicio&id=${s.id}`).then((r) => setEv(r.eventos)).catch(() => setEv([])); }, [s.id, tipo]);
  const set = (k) => (e) => setForm({ ...form, [k]: e.target.value });
  if (tipo === 'ver') return (
    <div className="two" style={{ gap: 16 }}>
      <div><b>RQ {s.id}</b> · {s.operacion} · {s.direccion}<br /><span className="muted">Registrado por {s.registrado_por || '—'} · {hhmm(s.creado_en)}{s.referencia ? ` · Ref. ${s.referencia}` : ''}{s.comentarios ? ` · ${s.comentarios}` : ''}</span>
        {s.horas_en_planta != null && <div>Tiempo en planta: <b>{Number(s.horas_en_planta).toFixed(1)} h</b>{Number(s.horas_en_planta) > 5 && <span className="pill EMITIDA" style={{ marginLeft: 6 }}>stand by</span>}</div>}</div>
      <ul className="linea-tiempo">{(ev || []).map((e, i) => <li key={i}><b>{e.estado.replace('_', ' ').toLowerCase()}</b> <span className="cuando">{hhmm(e.momento)} · {e.usuario || '—'}</span>{e.nota && <div className="muted">{e.nota}</div>}</li>)}</ul>
      <div><button className="btn sm" onClick={cerrar}>Cerrar</button></div>
    </div>);
  const ok = () => cambiar(s.id, tipo === 'REPROGRAMAR' ? { estado: 'REPROGRAMAR', fecha_cita: form.fecha_cita, turno: form.turno, nota: form.nota }
    : { estado: tipo, momento: aISO(form.momento), placa: form.placa, conductor: form.conductor, nota: form.nota });
  return (
    <div className="row">
      <b style={{ alignSelf: 'center' }}>{TITULO[tipo] || `Registrar: ${tipo.replace('_', ' ').toLowerCase()}`} · RQ {s.id}</b>
      {tipo === 'ASIGNADO' && <><label className="f">Placa<input value={form.placa} onChange={set('placa')} autoFocus /></label>
        <label className="f">Conductor<input value={form.conductor} onChange={set('conductor')} /></label></>}
      {tipo === 'REPROGRAMAR' ? <>
        <label className="f">Nueva fecha<input type="date" value={form.fecha_cita} onChange={set('fecha_cita')} /></label>
        <label className="f">Turno<select value={form.turno} onChange={set('turno')}>{turnos.map((t) => <option key={t.turno}>{t.turno}</option>)}</select></label>
      </> : tipo !== 'CANCELADO' && <label className="f">Hora real<input type="datetime-local" value={form.momento} onChange={set('momento')} /></label>}
      <label className="f" style={{ flex: 1, minWidth: 180 }}>{tipo === 'CANCELADO' ? 'Motivo *' : 'Nota'}<input value={form.nota || ''} onChange={set('nota')} /></label>
      <button className="btn p" onClick={ok}>Guardar</button><button className="btn" onClick={cerrar}>Cerrar</button>
    </div>);
}
