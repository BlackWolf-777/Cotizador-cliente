'use client';
import { useEffect, useState } from 'react';

const fmt = (n) => Number(n || 0).toLocaleString('es-PE');
const pct = (a, b) => (b ? `${((100 * a) / b).toFixed(1)} %` : '—');
const diasDesde = (f) => (f ? Math.floor((Date.now() - new Date(f).getTime()) / 86400000) : null);
const fecha = (f) => (f ? new Date(f).toLocaleString('es-PE', { timeZone: 'America/Lima', day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit' }) : '—');
const TIPOS = { DT: 'Data del DT', MOVILIZACIONES: 'Control de Movilizaciones', SERV_ADICIONALES: 'Servicios adicionales' };

// Tablero de salud: qué tan al día está la data, cuánto sale con tarifa y qué está pendiente.
export default function Salud() {
  const [d, setD] = useState(null);
  const [err, setErr] = useState(null);
  const [firma, setFirma] = useState(null);
  const cargar = () => fetch('/api/salud').then(async (r) => { const j = await r.json(); if (!r.ok) throw new Error(j.error); setD(j); }).catch((e) => setErr(e.message));
  useEffect(() => { cargar(); }, []);
  async function firmar() {
    const r = await fetch('/api/salud', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ accion: 'firmar' }) });
    const j = await r.json();
    if (!r.ok) return setErr(j.error);
    setFirma(j); cargar();
  }
  if (!d) return <div className="card">{err || 'Calculando…'}</div>;

  const cob = d.cobertura || {};
  const liq = d.liquidaciones || {};
  const semaforo = (dias, lim = 2) => (dias == null ? 'alto' : dias > lim ? 'alto' : dias > 1 ? 'medio' : 'ok');
  return (
    <>
      <div className="blhead"><h1 style={{ margin: 0 }}>Salud del sistema</h1><span className="muted">Calculado {fecha(d.calculado)}</span></div>
      {err && <div className="alert alto">{err}</div>}

      <div className="card">
        <h2 style={{ marginTop: 0 }}>Data al día</h2>
        <p className="muted" style={{ marginTop: 0 }}>Mientras TI no conecte la carga automática, las datas se suben a mano en Cargar datos. Lo que no está cargado no se cobra.</p>
        <div className="tw"><table>
          <thead><tr><th>Data</th><th>Última carga</th><th>Archivo</th><th>Hace</th></tr></thead>
          <tbody>{(d.cargas || []).map((c) => { const n = diasDesde(c.ultima); return (
            <tr key={c.tipo}><td>{TIPOS[c.tipo] || c.tipo}</td><td>{fecha(c.ultima)}</td><td className="mono">{c.archivo}</td>
              <td><span className={`alert ${semaforo(n)}`} style={{ padding: '2px 8px', margin: 0, display: 'inline-block' }}>{n} día(s)</span></td></tr>); })}</tbody>
        </table></div>
        <p className="muted">Ingresos de la data del DT hasta el {d.dato_dt_hasta || '—'} · movilizaciones hasta el {d.dato_mov_hasta || '—'}.</p>
      </div>

      <div className="grid kpis">
        {['IMPO', 'EXPO'].map((op) => <div key={op} className="card kpi"><div className="l">Con tarifa · {op === 'IMPO' ? 'importación' : 'exportación'} (30 días)</div>
          <div className="v">{pct(cob[op]?.con_tarifa, cob[op]?.total)}</div><div className="s">{fmt(cob[op]?.con_tarifa)} de {fmt(cob[op]?.total)} contenedores · {d.tarifarios_vigentes} tarifarios vigentes</div></div>)}
        <div className="card kpi"><div className="l">Stand by / faltan datos</div><div className="v">{fmt(d.standby)}</div><div className="s">{fmt(d.pendientes_datos)} con datos incompletos de la data del DT</div></div>
        <div className="card kpi"><div className="l">Liquidaciones por facturar</div><div className="v">{fmt(liq.EMITIDA)}</div><div className="s">{fmt(liq.OBSERVADA)} observadas · {fmt(liq.FACTURADA)} facturadas</div></div>
        <div className="card kpi"><div className="l">Transporte atrasado</div><div className="v" style={{ color: d.transporte_atrasados ? 'var(--err)' : null }}>{fmt(d.transporte_atrasados)}</div><div className="s"><a href="/transporte">Ver en Programación</a> · {fmt(d.vacios_vencidos)} vacíos con sobreestadía vencida</div></div>
        <div className="card kpi"><div className="l">Base de datos</div><div className="v">{d.tamano_base}</div><div className="s">{fmt(d.contenedores)} contenedores · {fmt(d.filas_crudas)} filas crudas por depurar</div></div>
      </div>

      <div className="card">
        <h2 style={{ marginTop: 0 }}>Huella</h2>
        <p className="muted" style={{ marginTop: 0 }}>Todo lo que se registra guarda el nombre de quien lo hizo (campo "Tu nombre"). Los registros anteriores a esta regla quedaron sin nombre.</p>
        {d.sin_huella > 0
          ? <div className="row"><span><b>{fmt(d.sin_huella)}</b> registros sin huella.</span><button className="btn p" onClick={firmar}>Firmarlos con mi nombre</button><span className="muted">Quedan como "tu nombre (firma posterior)".</span></div>
          : <div className="alert ok" style={{ margin: 0 }}>Todos los registros tienen huella.</div>}
        {firma && <div className="alert ok">Firmados: {Object.entries(firma).filter(([, n]) => n).map(([k, n]) => `${k.replace(/_/g, ' ')} ${n}`).join(' · ') || 'ninguno'}</div>}
      </div>
    </>
  );
}
