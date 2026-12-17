'use client';
import { useState } from 'react';

const SECCIONES = [['INCLUYE', 'Incluye (debajo de los servicios a la descarga o al embarque)'], ['BENEFICIOS', 'Beneficios para el cliente'], ['CONDICIONES', 'Condiciones del servicio']];
const OPS = [['TODAS', 'Todas las operaciones'], ['IMPO_FCL', 'Solo importación'], ['EXPO_FCL', 'Solo exportación'], ['CARGA_SUELTA', 'Solo carga suelta']];

export default function Textos({ inicial, edita }) {
  const [t, setT] = useState(inicial);
  const [st, setSt] = useState(null);
  const set = (i, k, v) => { setT(t.map((x, j) => (j === i ? { ...x, [k]: v } : x))); setSt(null); };
  async function guardar() {
    setSt({ cargando: true });
    const r = await fetch('/api/comercial/textos', { method: 'PUT', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ textos: t }) }).then((x) => x.json());
    setSt(r.error ? { error: r.error } : { ok: `Guardado: ${r.guardados} textos.` });
  }
  return (
    <>
      {SECCIONES.map(([sec, titulo]) => (
        <div className="card" key={sec}>
          <h2>{titulo}</h2>
          {t.map((x, i) => x.seccion !== sec ? null : (
            <div className="row" key={i} style={{ marginBottom: 8, alignItems: 'start' }}>
              <select value={x.operacion} disabled={!edita} onChange={(e) => set(i, 'operacion', e.target.value)}>
                {OPS.map(([k, v]) => <option key={k} value={k}>{v}</option>)}</select>
              <textarea rows={2} style={{ flex: 1, minWidth: 280 }} value={x.texto} disabled={!edita} maxLength={600} onChange={(e) => set(i, 'texto', e.target.value)} />
              {edita && <button className="btn sm d" title="Quitar" onClick={() => setT(t.filter((_, j) => j !== i))}>×</button>}
            </div>))}
          {edita && <button className="btn sm" onClick={() => setT([...t, { operacion: 'TODAS', seccion: sec, texto: '' }])}>+ Agregar texto</button>}
        </div>))}
      {edita ? <div className="row"><button className="btn p" disabled={st?.cargando} onClick={guardar}>Guardar textos</button>
        {st?.ok && <span className="alert ok" style={{ margin: 0 }}>{st.ok}</span>}{st?.error && <span className="alert alto" style={{ margin: 0 }}>{st.error}</span>}</div>
        : <p className="muted">Solo Comercial o Supervisor editan estos textos.</p>}
    </>
  );
}
