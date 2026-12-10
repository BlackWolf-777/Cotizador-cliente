'use client';
import { useEffect, useMemo, useState } from 'react';
import { api, hoy, ddmm, hhmm, Estado, ESTADOS } from './comun';

const haceDias = (n) => { const d = new Date(hoy() + 'T12:00:00'); d.setDate(d.getDate() - n); return d.toLocaleDateString('en-CA'); };
const prom = (xs) => (xs.length ? xs.reduce((a, b) => a + b, 0) / xs.length : null);
const contar = (xs, k) => Object.entries(xs.reduce((a, s) => ({ ...a, [s[k]]: (a[s[k]] || 0) + 1 }), {})).sort((a, b) => b[1] - a[1]);

// Historial sin límite de periodo, con métricas básicas y Excel.
export default function Historial({ portal = false }) {
  const [f, setF] = useState({ desde: haceDias(portal ? 30 : 7), hasta: hoy(), op: '', estado: '', buscar: '' });
  const [d, setD] = useState(null);
  const [err, setErr] = useState(null);
  async function cargar() {
    try { setErr(null); setD((await api(`/api/transporte?vista=historial&${new URLSearchParams(f)}`)).servicios); } catch (e) { setErr(e.message); }
  }
  useEffect(() => { cargar(); /* eslint-disable-next-line */ }, []);
  const set = (k) => (e) => setF({ ...f, [k]: e.target.value });

  const met = useMemo(() => {
    if (!d) return null;
    const vivos = d.filter((s) => s.estado !== 'CANCELADO');
    const planta = vivos.map((s) => Number(s.horas_en_planta)).filter((x) => !Number.isNaN(x) && x > 0);
    const dias = new Set(vivos.map((s) => s.fecha_cita)).size || 1;
    return { total: vivos.length, cancelados: d.length - vivos.length, entregados: vivos.filter((s) => s.estado === 'ENTREGADO').length,
      porDia: vivos.length / dias, planta: prom(planta), standby: planta.filter((x) => x > 5).length,
      sobreCupo: vivos.filter((s) => s.sobre_cupo).length, zonas: contar(vivos, 'zona').slice(0, 6), clientes: contar(vivos, 'cliente').slice(0, 6),
      vencidos: vivos.filter((s) => s.operacion === 'IMPO' && s.dias_a_sobreestadia != null && s.dias_a_sobreestadia < 0).length };
  }, [d]);

  return (
    <>
      <div className="card"><div className="row">
        <label className="f">Desde<input type="date" value={f.desde} onChange={set('desde')} /></label>
        <label className="f">Hasta<input type="date" value={f.hasta} onChange={set('hasta')} /></label>
        <label className="f">Operación<select value={f.op} onChange={set('op')}><option value="">Todas</option><option value="IMPO">Importación</option><option value="EXPO">Exportación</option></select></label>
        <label className="f">Estado<select value={f.estado} onChange={set('estado')}><option value="">Todos</option>{Object.entries(ESTADOS).map(([k, v]) => <option key={k} value={k}>{v}</option>)}</select></label>
        <label className="f" style={{ flex: 1, minWidth: 180 }}>Buscar<input value={f.buscar} onChange={set('buscar')} placeholder={portal ? 'BL o contenedor' : 'Cliente, BL o contenedor'} /></label>
        <button className="btn p" onClick={cargar}>Ver</button>
        <a className="btn" href={`/api/transporte/excel?${new URLSearchParams({ desde: f.desde, hasta: f.hasta, op: f.op })}`}>Excel</a>
      </div></div>
      {err && <div className="alert alto">{err}</div>}
      {met && <div className="grid kpis">
        <div className="card kpi"><div className="l">Servicios</div><div className="v">{met.total}</div><div className="s">{met.porDia.toFixed(1)} por día · {met.cancelados} cancelados</div></div>
        <div className="card kpi"><div className="l">Entregados / devueltos</div><div className="v">{met.entregados}</div><div className="s">{met.total ? Math.round((met.entregados / met.total) * 100) : 0}% del total</div></div>
        <div className="card kpi"><div className="l">Tiempo en planta</div><div className="v">{met.planta == null ? '—' : `${met.planta.toFixed(1)} h`}</div><div className="s">{met.standby} con más de 5 h (stand by)</div></div>
        {!portal && <div className="card kpi"><div className="l">Aceptados sobre cupo</div><div className="v">{met.sobreCupo}</div><div className="s">{met.vencidos} vacíos con sobreestadía vencida</div></div>}
      </div>}
      {met && !portal && met.total > 0 && <div className="two" style={{ marginBottom: 16 }}>
        <div className="card"><h3 style={{ marginTop: 0 }}>Por zona</h3>{met.zonas.map(([z, n]) => <div key={z} className="row" style={{ justifyContent: 'space-between' }}><span>{z}</span><b>{n}</b></div>)}</div>
        <div className="card"><h3 style={{ marginTop: 0 }}>Por cliente</h3>{met.clientes.map(([z, n]) => <div key={z} className="row" style={{ justifyContent: 'space-between' }}><span>{z}</span><b>{n}</b></div>)}</div>
      </div>}
      {d && <div className="card"><div className="tw"><table>
        <thead><tr><th>RQ</th><th>Cita</th>{!portal && <th>Cliente</th>}<th>BL / contenedor</th><th>Tamaño</th><th>Zona</th><th>Estado</th><th>Unidad</th><th>Retiro</th><th>En planta</th><th>Fin</th></tr></thead>
        <tbody>{d.map((s) => (
          <tr key={s.id} style={s.estado === 'CANCELADO' ? { opacity: .5 } : null}>
            <td className="mono">{s.id}</td><td>{ddmm(s.fecha_cita)} {s.turno}<div className="muted" style={{ fontSize: 11 }}>{s.operacion}</div></td>
            {!portal && <td>{s.cliente}</td>}<td className="mono">{s.bk}<div>{s.contenedor || '—'}</div></td><td>{s.tamano}</td><td>{s.zona}</td>
            <td><Estado e={s.estado} /></td><td>{s.placa || '—'}</td><td>{hhmm(s.retirado)}</td>
            <td>{s.horas_en_planta != null ? `${Number(s.horas_en_planta).toFixed(1)} h` : hhmm(s.en_planta)}</td><td>{hhmm(s.entregado)}</td>
          </tr>))}
          {!d.length && <tr><td colSpan={11} className="muted">Sin servicios en el rango.</td></tr>}</tbody>
      </table></div>{d.length >= 3000 && <div className="alert medio">Se muestran los primeros 3,000: acota el rango o descarga el Excel.</div>}</div>}
    </>
  );
}
