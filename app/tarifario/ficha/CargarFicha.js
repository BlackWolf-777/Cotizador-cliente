'use client';
import { useState } from 'react';
import Link from 'next/link';
import { usd, fecha } from '@/lib/format';
import { etiquetaDisparador, etiquetaOperacion } from '@/lib/ficha';

const leerBase64 = (f) => new Promise((res, rej) => {
  const r = new FileReader();
  r.onload = () => res(String(r.result).split(',')[1]);
  r.onerror = rej;
  r.readAsDataURL(f);
});

export default function CargarFicha() {
  const [archivo, setArchivo] = useState(null);
  const [d, setD] = useState(null);
  const [st, setSt] = useState(null);

  async function enviar(accion, f = archivo) {
    setSt({ cargando: accion });
    const usuario = (() => { try { return localStorage.getItem('usuario') || null; } catch { return null; } })();
    const r = await fetch('/api/fichas', { method: 'POST', headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ archivo: f.name, base64: f.b64, accion, usuario }) }).then((x) => x.json());
    setD(r); setSt(r.error ? { error: r.error } : r.cargado ? { ok: true } : null);
  }
  async function elegir(e) {
    const file = e.target.files?.[0];
    if (!file) return;
    const f = { name: file.name, b64: await leerBase64(file) };
    setArchivo(f); setD(null);
    enviar('validar', f);
  }

  const a = d?.ficha?.acuerdo;
  const errFila = new Map();
  (d?.errores || []).forEach((e) => { const m = e.donde.match(/Conceptos · fila (\d+)/); if (m) errFila.set(+m[1], [...(errFila.get(+m[1]) || []), e.msg]); });
  const avFila = new Map();
  (d?.avisos || []).forEach((e) => { const m = e.donde.match(/Conceptos · fila (\d+)/); if (m) avFila.set(+m[1], [...(avFila.get(+m[1]) || []), e.msg]); });

  return (
    <>
      <div className="card">
        <h2>2. Sube la ficha llena</h2>
        <div className="row"><input type="file" accept=".xlsx,.xls" onChange={elegir} />
          {st?.cargando === 'validar' && <span className="muted">Revisando…</span>}</div>
        {d?.error && <div className="alert alto">{d.error}</div>}
      </div>

      {d && !d.error && <>
        <div className="card">
          <div className="blhead"><h2 style={{ margin: 0 }}>Resultado de la revisión</h2>
            {d.errores.length ? <span className="pill ANULADA" style={{ color: 'var(--err)' }}>{d.errores.length} error(es)</span>
              : <span className="pill FACTURADA">Lista para cargar</span>}</div>
          {d.errores.filter((e) => !/fila \d+/.test(e.donde)).map((e, i) => <div key={i} className="alert alto"><b>{e.donde}:</b> {e.msg}</div>)}
          {d.avisos.filter((e) => !/fila \d+/.test(e.donde)).map((e, i) => <div key={i} className="alert medio"><b>{e.donde}:</b> {e.msg}</div>)}
          {d.resultado && <div className="alert info">
            {st?.ok ? 'Cargado: ' : 'Al cargar se creará '}el tarifario <b className="mono">{d.resultado.codigo}</b> para <b>{d.resultado.cliente}</b>
            {d.resultado.cliente_nuevo ? ' (cliente nuevo)' : ''} con {d.resultado.conceptos} conceptos{d.resultado.periodos ? ` y ${d.resultado.periodos} periodos` : ''}.
            {d.resultado.cerro && <> Se cierra la vigencia anterior: {d.resultado.cerro}.</>}</div>}
          {!st?.ok ? <div className="row" style={{ justifyContent: 'flex-end' }}>
            {st?.error && <span className="alert alto" style={{ margin: 0 }}>{st.error}</span>}
            <button className="btn p" disabled={!!d.errores.length || !d.resultado || !!st?.cargando} onClick={() => enviar('cargar')}>
              {st?.cargando === 'cargar' ? 'Cargando…' : 'Cargar tarifario'}</button></div>
            : <div className="alert ok">Tarifario cargado. Ya se usa al cotizar. <Link href="/tarifario">Ver tarifario</Link></div>}
        </div>

        {a && <div className="card">
          <h2>Acuerdo</h2>
          <div className="meta" style={{ fontSize: 13 }}>
            <span>Con <b>{a.tipo_parte === 'AGENCIA' ? 'la agencia' : 'el cliente'} {a.razon_social || '—'}</b></span>
            <span>RUC <b>{a.ruc || 'pendiente'}</b></span><span>Operación <b>{etiquetaOperacion(a.operacion)}</b></span>
            <span>Vigencia <b>{fecha(a.vigente_desde)} {a.vigente_hasta ? 'al ' + fecha(a.vigente_hasta) : 'en adelante'}</b></span>
            <span>Días libres <b>{a.dias_libres ?? '—'}</b></span>
            {a.operacion === 'CARGA_SUELTA' && <span>Umbral <b>{a.umbral_kg} kg</b></span>}
            {a.alias?.length > 0 && <span>Se reconoce como <b>{a.alias.join(' · ')}</b></span>}
            {a.documento && <span>Respaldo <b>{a.documento}</b></span>}
          </div>
          {a.notas && <p className="muted" style={{ fontSize: 12, margin: 0 }}>{a.notas}</p>}
        </div>}

        {d.ficha?.conceptos?.length > 0 && <div className="card tw">
          <h2>Conceptos ({d.ficha.conceptos.length})</h2>
          <table><thead><tr><th>Fila</th><th>Rubro</th><th>Concepto</th><th>Se cobra</th><th>Puerto</th><th>Carga</th><th>Tam.</th><th>IMO</th><th>Unidad</th><th className="n">Monto</th><th>Revisión</th></tr></thead>
            <tbody>{d.ficha.conceptos.map((x) => (
              <tr key={x.fila} style={errFila.has(x.fila) ? { background: 'var(--err-bg)' } : avFila.has(x.fila) ? { background: 'var(--warn-bg)' } : undefined}>
                <td className="muted">{x.fila}</td><td className="mono">{x.rubro ?? '—'}</td><td>{x.concepto}{x.removible && <span className="pill tag" style={{ marginLeft: 6 }}>quitable</span>}</td>
                <td className="muted">{etiquetaDisparador(x.disparador)}</td><td>{x.puerto}</td><td>{x.tipo_carga}</td><td>{x.tamano}</td><td>{x.grupo_imo || ''}</td>
                <td className="muted">{x.unidad?.toLowerCase()}</td><td className="n">{Number.isFinite(x.monto) ? usd(x.monto) : '—'}</td>
                <td style={{ fontSize: 12 }}>{(errFila.get(x.fila) || []).map((m, i) => <div key={i} style={{ color: 'var(--err)' }}>{m}</div>)}
                  {(avFila.get(x.fila) || []).map((m, i) => <div key={i} style={{ color: 'var(--warn)' }}>{m}</div>)}
                  {!errFila.has(x.fila) && !avFila.has(x.fila) && <span style={{ color: 'var(--ok)' }}>OK</span>}</td></tr>))}</tbody></table>
        </div>}

        {d.ficha?.periodos?.length > 0 && <div className="card tw">
          <h2>Periodos de almacenaje mensual</h2>
          <table><thead><tr><th>Periodo</th><th>Días del mes</th><th>Rubro</th><th className="n">Bajo el umbral</th><th className="n">Desde el umbral</th></tr></thead>
            <tbody>{d.ficha.periodos.map((p) => <tr key={p.fila}><td>{p.periodo}</td><td>{p.dia_desde} a {p.dia_hasta ?? 'fin de mes'}</td><td className="mono">{p.rubro}</td>
              <td className="n">{usd(p.tarifa_menor)}</td><td className="n">{usd(p.tarifa_mayor)}</td></tr>)}</tbody></table>
        </div>}
      </>}
    </>
  );
}
