'use client';
import { Fragment, useEffect, useState } from 'react';
import { api, ddmm, hhmm, ahoraLocal, aISO, Estado } from './comun';

const SEM = { VENCIDO: ['alto', 'Vencido'], POR_VENCER: ['medio', 'Vence hoy / mañana'], EN_PLAZO: ['ok', 'En plazo'] };

// Vacíos pendientes de devolución: impo que salió del DT y aún no devuelve el vacío al depósito de la naviera.
export default function Vacios({ operar = false }) {
  const [d, setD] = useState(null);
  const [err, setErr] = useState(null);
  const [abierto, setAbierto] = useState(null);
  const [mom, setMom] = useState('');
  const cargar = () => api('/api/transporte?vista=vacios').then((r) => setD(r.servicios)).catch((e) => setErr(e.message));
  useEffect(() => { cargar(); }, []);
  async function devuelto(s) {
    try { await api('/api/transporte', { accion: 'actualizar', id: s.id, cambio: { estado: 'ENTREGADO', momento: aISO(mom) } }); setAbierto(null); cargar(); }
    catch (e) { setErr(`RQ ${s.id}: ${e.message}`); }
  }
  if (!d) return <div className="card">{err || 'Cargando…'}</div>;
  const n = d.reduce((a, s) => ({ ...a, [s.semaforo]: (a[s.semaforo] || 0) + 1 }), {});
  return (
    <>
      <div className="grid kpis">
        <div className="card kpi"><div className="l">Vacíos por devolver</div><div className="v">{d.length}</div></div>
        <div className="card kpi"><div className="l">Sobreestadía vencida</div><div className="v" style={{ color: 'var(--err)' }}>{n.VENCIDO || 0}</div><div className="s">Costo de la naviera en curso</div></div>
        <div className="card kpi"><div className="l">Vencen hoy o mañana</div><div className="v" style={{ color: 'var(--warn)' }}>{n.POR_VENCER || 0}</div></div>
        <div className="card kpi"><div className="l">En plazo</div><div className="v">{n.EN_PLAZO || 0}</div></div>
      </div>
      {err && <div className="alert alto">{err}</div>}
      <div className="card">
        <div className="blhead"><h2 style={{ margin: 0 }}>Pendientes de devolución</h2><a className="btn sm" href="/api/transporte/excel?vista=vacios">Excel</a></div>
        <div className="tw"><table>
          <thead><tr><th>Sobreestadía</th><th>RQ</th><th>Cliente</th><th>BL / contenedor</th><th>Devolver en</th><th>Cita</th><th>Estado</th><th>Unidad</th><th></th></tr></thead>
          <tbody>{d.map((s) => (<Fragment key={s.id}>
            <tr>
              <td><span className={`alert ${SEM[s.semaforo][0]}`} style={{ padding: '2px 8px', display: 'inline-block', margin: 0 }}>{ddmm(s.fecha_sobreestadia) || 'sin fecha'}</span>
                <div className="muted" style={{ fontSize: 11 }}>{s.dias_a_sobreestadia == null ? '' : s.dias_a_sobreestadia < 0 ? `${-s.dias_a_sobreestadia} día(s) vencido` : s.dias_a_sobreestadia === 0 ? 'vence hoy' : `faltan ${s.dias_a_sobreestadia} día(s)`}</div></td>
              <td className="mono">{s.id}</td><td>{s.cliente}</td><td className="mono">{s.bk}<div>{s.contenedor}</div></td>
              <td><b>{s.deposito_entrega}</b></td><td>{ddmm(s.fecha_cita)} {s.turno}</td>
              <td><Estado e={s.estado} /><div className="muted" style={{ fontSize: 11 }}>{hhmm(s.salio_planta || s.en_planta || s.retirado)}</div></td>
              <td>{s.placa || '—'}</td>
              <td>{operar && <button className="btn sm p" onClick={() => { setAbierto(s.id); setMom(ahoraLocal()); }}>Vacío devuelto</button>}</td>
            </tr>
            {abierto === s.id && <tr className="tr-panel"><td colSpan={9}><div className="row">
              <label className="f">Hora de devolución en {s.deposito_entrega}<input type="datetime-local" value={mom} onChange={(e) => setMom(e.target.value)} /></label>
              <button className="btn p" onClick={() => devuelto(s)}>Guardar</button><button className="btn" onClick={() => setAbierto(null)}>Cerrar</button></div></td></tr>}
          </Fragment>))}
            {!d.length && <tr><td colSpan={9} className="muted">No hay vacíos pendientes de devolución.</td></tr>}</tbody>
        </table></div>
      </div>
    </>
  );
}
