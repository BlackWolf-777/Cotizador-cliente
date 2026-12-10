'use client';
import { useState } from 'react';
import { useRouter } from 'next/navigation';

const TIPOS = {
  DT: { t: 'Data del DT', d: 'Exportación del sistema del DT tal cual (orden_servicio, BL/BOOKING, contenedor…) o Excel con las columnas de dt.contenedor' },
  MOVILIZACIONES: { t: 'Control Movilizaciones', d: 'Costos adicionales del DT: aforo, SENASA, cuadrilla, montacargas' },
  SERV_ADICIONALES: { t: 'Servicios adicionales (puerto)', d: 'Facturación del puerto (APM/DPW): uso de área, SINI, citas…' },
};
const BLOQUE = 1500;

async function leerArchivo(file) {
  const nombre = file.name.toLowerCase();
  if (nombre.endsWith('.csv') || nombre.endsWith('.txt')) {
    const Papa = (await import('papaparse')).default;
    const buf = await file.arrayBuffer();
    let txt;
    try { txt = new TextDecoder('utf-8', { fatal: true }).decode(buf); } catch { txt = new TextDecoder('windows-1252').decode(buf); }
    const r = Papa.parse(txt, { header: true, skipEmptyLines: 'greedy', transformHeader: (h) => h.trim() });
    return r.data;
  }
  const XLSX = await import('xlsx');
  const wb = XLSX.read(await file.arrayBuffer(), { type: 'array', cellDates: true });
  const ws = wb.Sheets[wb.SheetNames[0]];
  return XLSX.utils.sheet_to_json(ws, { defval: '', raw: true });
}

// Fechas y horas de Excel llegan como Date en la hora local del navegador.
// Una hora sola (sin fecha) viene con el año 1899: se guarda como HH:MM:SS.
const dos = (n) => String(n).padStart(2, '0');
function fechaTexto(d) {
  if (d.getFullYear() < 1901) return `${dos(d.getHours())}:${dos(d.getMinutes())}:${dos(d.getSeconds())}`;
  return `${d.getFullYear()}-${dos(d.getMonth() + 1)}-${dos(d.getDate())}`;
}

// Reconoce el archivo por sus columnas
function detectarTipo(rows) {
  const cols = new Set(Object.keys(rows[0] || {}).map((k) => String(k).trim().toUpperCase()));
  if (cols.has('BL/BOOKING') || (cols.has('CONTENEDOR') && cols.has('FECHA_INGRESO_BALANZA'))) return 'DT';
  if (cols.has('CONCEPTO') && (cols.has('MONEDA') || cols.has('IT MONTO'))) return 'SERV_ADICIONALES';
  if (cols.has('CTN') && (cols.has('CUADRILLA') || cols.has('ORDEN DE TRABAJO'))) return 'MOVILIZACIONES';
  return null;
}

function limpiar(rows) {
  const out = [];
  rows.forEach((r, i) => {
    const datos = {};
    for (const [k, v] of Object.entries(r)) {
      const key = String(k).trim();
      if (!key || key.startsWith('__EMPTY')) continue;
      let val = v instanceof Date ? fechaTexto(v) : String(v ?? '').trim();
      if (val) datos[key] = val;
    }
    if (Object.keys(datos).length) out.push({ fila: i + 2, datos });
  });
  return out;
}

export default function Cargador() {
  const router = useRouter();
  const [tipoElegido, setTipo] = useState('MOVILIZACIONES');
  const tipo = tipoElegido;
  const [file, setFile] = useState(null);
  const [entrada, setEntrada] = useState(0); // al cambiar el tipo se limpia el archivo elegido y el resultado anterior
  const [prog, setProg] = useState(0);
  const [estado, setEstado] = useState(null);
  const [res, setRes] = useState(null);

  const post = (b) => fetch('/api/importar', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(b) })
    .then(async (r) => { const j = await r.json(); if (j.error) throw new Error(j.error); return j; });

  async function subir() {
    let tipo = tipoElegido;
    setRes(null); setProg(0);
    try {
      setEstado('Leyendo archivo…');
      const crudas = await leerArchivo(file);
      const filas = limpiar(crudas);
      if (!filas.length) throw new Error('El archivo no tiene filas con datos');
      const detectado = detectarTipo(crudas);
      if (detectado && detectado !== tipo) {
        if (!window.confirm(`Por sus columnas, este archivo parece "${TIPOS[detectado].t}" y elegiste "${TIPOS[tipo].t}". ¿Cargarlo como "${TIPOS[detectado].t}"?`)) throw new Error('Carga cancelada: elige el tipo de archivo correcto');
        tipo = detectado; setTipo(detectado);
      }
      let usuario = null; try { usuario = localStorage.getItem('usuario'); } catch {}
      const { id } = await post({ paso: 'iniciar', tipo, archivo: file.name, filas: filas.length, usuario });
      for (let i = 0; i < filas.length; i += BLOQUE) {
        setEstado(`Subiendo filas ${i + 1}–${Math.min(i + BLOQUE, filas.length)} de ${filas.length}…`);
        await post({ paso: 'filas', id, filas: filas.slice(i, i + BLOQUE) });
        setProg(Math.round(((i + BLOQUE) / filas.length) * 90));
      }
      let r;
      if (tipo === 'DT') {
        // La data de la data del DT es grande: se procesa por bloques para no pasar el límite de tiempo de cada llamada
        const PROC = 5000;
        for (let i = 0; i < filas.length; i += PROC) {
          const bloque = filas.slice(i, i + PROC);
          setEstado(`Procesando contenedores ${i + 1}–${i + bloque.length} de ${filas.length}…`);
          await post({ paso: 'procesar', id, desde: bloque[0].fila, hasta: bloque[bloque.length - 1].fila, cerrar: false });
          setProg(90 + Math.round(((i + PROC) / filas.length) * 9));
        }
        setEstado('Cerrando la carga…');
        r = await post({ paso: 'procesar', id, cerrar: true });
      } else {
        setEstado('Validando y procesando…');
        r = await post({ paso: 'procesar', id });
      }
      setProg(100); setEstado(null); setRes(r); router.refresh();
    } catch (e) { setEstado(null); setRes({ error: e.message }); }
  }

  return (
    <div className="card">
      <div className="grid" style={{ gridTemplateColumns: 'repeat(auto-fit,minmax(220px,1fr))', marginBottom: 12 }}>
        {Object.entries(TIPOS).map(([k, v]) => (
          <label key={k} className="card" style={{ margin: 0, cursor: 'pointer', borderColor: tipo === k ? 'var(--brand)' : undefined, background: tipo === k ? 'var(--brand-soft)' : undefined }}>
            <input type="radio" name="tipo" checked={tipo === k} onChange={() => { setTipo(k); setFile(null); setRes(null); setProg(0); setEntrada((n) => n + 1); }} style={{ marginRight: 6 }} />
            <b>{v.t}</b><div className="muted" style={{ fontSize: 12 }}>{v.d}</div></label>))}
      </div>
      <div className="row">
        <label className="f">Archivo (.xlsx o .csv)<input key={entrada} type="file" accept=".xlsx,.xls,.csv,.txt" onChange={(e) => setFile(e.target.files[0] || null)} /></label>
        <button className="btn p" onClick={subir} disabled={!file || !!estado}>Cargar</button>
      </div>
      {(estado || prog > 0) && <div style={{ marginTop: 12 }}><div className="prog"><div style={{ width: prog + '%' }} /></div>
        {estado && <p className="muted">{estado}</p>}</div>}
      {res?.error && <div className="alert alto">{res.error}</div>}
      {res && !res.error && <>
        <div className="alert ok">Carga #{res.id}: {res.aceptadas} filas válidas, {res.rechazadas} {res.tipo === 'DT' ? 'en stand by o pendientes (se guardan, aún no se cotizan)' : 'rechazadas'}, de {res.filas}.</div>
        {res.detalle?.length > 0 && <details><summary className="muted">Filas no cargadas: se corrigen en el archivo de origen. Ver detalle ({res.detalle.length}{res.detalle.length >= 500 ? '+' : ''})</summary>
          <div className="tw" style={{ maxHeight: 300, overflow: 'auto' }}><table><thead><tr><th>Fila del Excel</th><th>Motivo</th></tr></thead>
            <tbody>{res.detalle.map((d, i) => <tr key={i}><td>{d.fila}</td><td>{d.motivo}</td></tr>)}</tbody></table></div></details>}
      </>}
    </div>
  );
}
