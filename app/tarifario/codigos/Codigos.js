'use client';
import { useState } from 'react';
import { useRouter } from 'next/navigation';
import * as XLSX from 'xlsx';

const CATS = ['DT', 'TRANSPORTE', 'ALMACENAJE', 'RECURSOS', 'PUERTO', 'ADMINISTRATIVO'];

export default function Codigos({ filas, editable }) {
  const router = useRouter();
  const [f, setF] = useState(filas);
  const [cambios, setCambios] = useState(new Set());
  const [msg, setMsg] = useState(null);
  const poner = (i, k, v) => { setF((x) => x.map((r, j) => (j === i ? { ...r, [k]: v } : r))); setCambios((c) => new Set(c).add(i)); };
  async function guardar(lista) {
    const r = await fetch('/api/codigos', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ filas: lista }) }).then((x) => x.json());
    if (r.error) setMsg({ nivel: 'alto', t: r.error }); else { setMsg({ nivel: 'ok', t: `${r.guardadas} código(s) guardados.` }); setCambios(new Set()); router.refresh(); }
  }
  const exportar = () => {
    const ws = XLSX.utils.json_to_sheet(f.map((r) => ({ RUBRO: r.rubro, PUERTO: r.puerto, CODIGO_MATERIAL: r.codigo_material || '', DESCRIPCION: r.descripcion || '', CATEGORIA: r.categoria })));
    const wb = XLSX.utils.book_new(); XLSX.utils.book_append_sheet(wb, ws, 'Codigos'); XLSX.writeFile(wb, 'CODIGOS_FACTURACION.xlsx');
  };
  async function importar(e) {
    const file = e.target.files?.[0]; if (!file) return;
    const wb = XLSX.read(await file.arrayBuffer());
    const rows = XLSX.utils.sheet_to_json(wb.Sheets[wb.SheetNames[0]], { defval: '' });
    await guardar(rows.map((r) => ({ rubro: r.RUBRO, puerto: String(r.PUERTO || 'TODOS').toUpperCase(), codigo_material: String(r.CODIGO_MATERIAL || ''),
      descripcion: r.DESCRIPCION, categoria: CATS.includes(String(r.CATEGORIA).toUpperCase()) ? String(r.CATEGORIA).toUpperCase() : 'DT' })));
    e.target.value = '';
  }
  const sinCodigo = f.filter((r) => !r.codigo_material).length;
  return (
    <>
      <div className="card row" style={{ justifyContent: 'space-between', alignItems: 'center' }}>
        <span>{f.length} rubros · <b style={{ color: sinCodigo ? 'var(--warn)' : 'var(--ok)' }}>{sinCodigo} sin código de material</b></span>
        <div className="row">
          <button className="btn" onClick={exportar}>Exportar Excel</button>
          {editable && <label className="btn">Importar Excel<input type="file" accept=".xlsx,.xls,.csv" onChange={importar} style={{ display: 'none' }} /></label>}
          {editable && <button className="btn p" disabled={!cambios.size} onClick={() => guardar([...cambios].map((i) => f[i]))}>Guardar {cambios.size || ''} cambio(s)</button>}
        </div>
      </div>
      {msg && <div className={`alert ${msg.nivel}`}>{msg.t}</div>}
      {!editable && <div className="nota-rol" style={{ marginBottom: 12 }}>Los códigos los mantiene Facturación (o Supervisor).</div>}
      <div className="card tw"><table>
        <thead><tr><th>Rubro</th><th>Puerto</th><th>Código de material</th><th>Descripción en la factura</th><th>Categoría</th><th className="n">Reglas que lo usan</th></tr></thead>
        <tbody>{f.map((r, i) => <tr key={r.rubro + r.puerto} style={!r.codigo_material ? { background: 'var(--warn-bg)' } : undefined}>
          <td className="mono">{r.rubro}</td><td>{r.puerto}</td>
          <td>{editable ? <input value={r.codigo_material || ''} onChange={(e) => poner(i, 'codigo_material', e.target.value)} placeholder="ej. 900130" style={{ width: 110 }} /> : <span className="mono">{r.codigo_material || '—'}</span>}</td>
          <td>{editable ? <input value={r.descripcion || ''} onChange={(e) => poner(i, 'descripcion', e.target.value)} style={{ width: '100%', minWidth: 260 }} /> : r.descripcion}</td>
          <td>{editable ? <select value={r.categoria} onChange={(e) => poner(i, 'categoria', e.target.value)}>{CATS.map((c) => <option key={c}>{c}</option>)}</select> : r.categoria}</td>
          <td className="n">{r.reglas}</td></tr>)}</tbody></table></div>
      <p className="muted" style={{ fontSize: 12 }}>Si un rubro se factura con códigos distintos según el puerto (ej. alto cubicaje APM y DPW), agrega una fila por puerto en el Excel e impórtalo.</p>
    </>
  );
}
