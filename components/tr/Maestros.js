'use client';
import { useMemo, useState } from 'react';
import { useRouter } from 'next/navigation';
import { api, hhmm } from './comun';

const norm = (s) => String(s ?? '').normalize('NFD').replace(/[̀-ͯ]/g, '').toUpperCase();

// Maestros del transporte: direcciones por cliente, depósitos, zonas, turnos y accesos de clientes al portal.
export default function Maestros({ clientes, direcciones, depositos, zonas, turnos, accesos, editar, supervisor }) {
  const router = useRouter();
  const [err, setErr] = useState(null);
  const [buscar, setBuscar] = useState('');
  const [nd, setNd] = useState({ cliente_id: '', direccion: '', zona: '', nombre: '' });
  const [nuevo, setNuevo] = useState({ deposito: '', zona: '' });
  const [acc, setAcc] = useState({ cliente_id: '', nombre: '' });
  const [clave, setClave] = useState(null);

  const hacer = async (body, url = '/api/transporte') => {
    setErr(null);
    try { const r = await api(url, body); router.refresh(); return r; } catch (e) { setErr(e.message); return null; }
  };
  const dirs = useMemo(() => {
    const t = norm(buscar).trim();
    return direcciones.filter((d) => !t || norm(d.razon_social).includes(t) || norm(d.direccion).includes(t) || String(d.ruc || '').includes(t));
  }, [direcciones, buscar]);
  const SelCliente = ({ v, on }) => (
    <select value={v} onChange={(e) => on(e.target.value)} style={{ maxWidth: 360 }}>
      <option value="">— cliente —</option>{clientes.map((c) => <option key={c.id} value={c.id}>{c.razon_social}{c.ruc ? ` · ${c.ruc}` : ''}</option>)}
    </select>);

  return (
    <>
      {err && <div className="alert alto">{err}</div>}
      <div className="card">
        <div className="blhead"><h2 style={{ margin: 0 }}>Direcciones por cliente</h2><span className="muted">{direcciones.length} activas</span></div>
        <p className="muted" style={{ marginTop: 0 }}>Las nuevas también se crean desde la solicitud. El cliente se identifica por el RUC de la data del DT.</p>
        {editar && <div className="row" style={{ marginBottom: 10 }}>
          <label className="f">Cliente<SelCliente v={nd.cliente_id} on={(v) => setNd({ ...nd, cliente_id: v })} /></label>
          <label className="f" style={{ flex: 1, minWidth: 220 }}>Dirección<input value={nd.direccion} onChange={(e) => setNd({ ...nd, direccion: e.target.value })} /></label>
          <label className="f">Zona<select value={nd.zona} onChange={(e) => setNd({ ...nd, zona: e.target.value })}><option value="">—</option>{zonas.map((z) => <option key={z}>{z}</option>)}</select></label>
          <label className="f">Nombre<input value={nd.nombre} onChange={(e) => setNd({ ...nd, nombre: e.target.value })} placeholder="opcional" /></label>
          <button className="btn p" onClick={async () => { if (await hacer({ accion: 'direccion', ...nd })) setNd({ cliente_id: nd.cliente_id, direccion: '', zona: '', nombre: '' }); }}>Agregar</button>
        </div>}
        <label className="f" style={{ maxWidth: 360 }}>Buscar<input value={buscar} onChange={(e) => setBuscar(e.target.value)} placeholder="Cliente, RUC o dirección" /></label>
        <div className="tw" style={{ marginTop: 8 }}><table>
          <thead><tr><th>Cliente</th><th>Dirección</th><th>Zona</th><th>Servicios</th><th></th></tr></thead>
          <tbody>{dirs.map((d) => (
            <tr key={d.id}><td>{d.razon_social}<div className="muted" style={{ fontSize: 11 }}>{d.ruc || 'sin RUC'}</div></td>
              <td>{d.nombre ? <b>{d.nombre}: </b> : null}{d.direccion}</td><td>{d.zona}</td><td>{d.servicios}</td>
              <td>{editar && <button className="btn sm d" onClick={() => confirm('¿Desactivar esta dirección?') && hacer({ accion: 'direccion_baja', id: d.id })}>Quitar</button>}</td></tr>))}</tbody>
        </table></div>
      </div>

      <div className="two">
        <div className="card">
          <h2 style={{ marginTop: 0 }}>Depósitos ({depositos.length})</h2>
          <p className="muted" style={{ marginTop: 0 }}>De retiro y de devolución del vacío (vienen en el memo).</p>
          <div className="row" style={{ gap: 6 }}>{depositos.map((x) => <span key={x} className="pill tag">{x}</span>)}</div>
          {editar && <div className="row" style={{ marginTop: 10 }}><input value={nuevo.deposito} onChange={(e) => setNuevo({ ...nuevo, deposito: e.target.value })} placeholder="Nuevo depósito" />
            <button className="btn" onClick={async () => { if (await hacer({ accion: 'deposito', codigo: nuevo.deposito })) setNuevo({ ...nuevo, deposito: '' }); }}>Agregar</button></div>}
        </div>
        <div className="card">
          <h2 style={{ marginTop: 0 }}>Zonas ({zonas.length})</h2>
          <p className="muted" style={{ marginTop: 0 }}>La tarifa de transporte se define por zona.</p>
          <div className="row" style={{ gap: 6 }}>{zonas.map((x) => <span key={x} className="pill tag">{x}</span>)}</div>
          {editar && <div className="row" style={{ marginTop: 10 }}><input value={nuevo.zona} onChange={(e) => setNuevo({ ...nuevo, zona: e.target.value })} placeholder="Nueva zona" />
            <button className="btn" onClick={async () => { if (await hacer({ accion: 'zona', codigo: nuevo.zona })) setNuevo({ ...nuevo, zona: '' }); }}>Agregar</button></div>}
        </div>
      </div>

      <div className="card">
        <h2 style={{ marginTop: 0 }}>Turnos y cupo base</h2>
        <p className="muted" style={{ marginTop: 0 }}>Servicios que transporte atiende en promedio por turno. El cupo de cada día se ajusta en Programación.</p>
        <div className="two">{['IMPO', 'EXPO'].map((op) => (
          <div key={op}><b>{op === 'IMPO' ? 'Importación' : 'Exportación'}</b>
            <table><tbody>{turnos.filter((t) => t.operacion === op).map((t) => <tr key={t.turno}><td>{t.turno === 'TARDE' ? 'Tarde' : t.turno}</td><td>{t.cupo_base}</td></tr>)}
              <tr><td><b>Total</b></td><td><b>{turnos.filter((t) => t.operacion === op).reduce((a, t) => a + t.cupo_base, 0)}</b></td></tr></tbody></table></div>))}
        </div>
      </div>

      {supervisor && <div className="card">
        <h2 style={{ marginTop: 0 }}>Accesos de clientes (portal de transporte)</h2>
        <p className="muted" style={{ marginTop: 0 }}>El cliente entra con su clave en la misma dirección de la app y solo ve y registra lo suyo (BL a su nombre en la data del DT).</p>
        <div className="row">
          <label className="f">Cliente<SelCliente v={acc.cliente_id} on={(v) => setAcc({ ...acc, cliente_id: v })} /></label>
          <label className="f">Persona<input value={acc.nombre} onChange={(e) => setAcc({ ...acc, nombre: e.target.value })} placeholder="Ej. Solicitante Sodimac" /></label>
          <button className="btn p" onClick={async () => { setClave(null); const r = await hacer({ cliente_id: Number(acc.cliente_id), nombre: acc.nombre }, '/api/transporte/accesos'); if (r) { setClave({ ...r, nombre: acc.nombre }); setAcc({ cliente_id: '', nombre: '' }); } }}>Crear acceso</button>
        </div>
        {clave && <div className="alert ok">Clave para <b>{clave.nombre}</b>: <span className="mono" style={{ fontSize: 15 }}>{clave.clave}</span> — cópiala ahora y envíasela por un canal seguro; no se vuelve a mostrar.</div>}
        <div className="tw" style={{ marginTop: 8 }}><table>
          <thead><tr><th>Cliente</th><th>Persona</th><th>Creado</th><th>Estado</th><th></th></tr></thead>
          <tbody>{accesos.map((a) => (
            <tr key={a.id} style={a.activo ? null : { opacity: .5 }}><td>{a.razon_social}</td><td>{a.nombre}</td><td>{hhmm(a.creado_en)} · {a.creado_por || '—'}</td>
              <td>{a.activo ? 'Activo' : 'Desactivado'}</td>
              <td><button className="btn sm" onClick={() => hacer({ accion: a.activo ? 'desactivar' : 'activar', id: a.id }, '/api/transporte/accesos')}>{a.activo ? 'Desactivar' : 'Activar'}</button></td></tr>))}
            {!accesos.length && <tr><td colSpan={5} className="muted">Aún no hay accesos de clientes.</td></tr>}</tbody>
        </table></div>
      </div>}
    </>
  );
}
