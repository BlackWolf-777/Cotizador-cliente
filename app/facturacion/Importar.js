'use client';
import { useState } from 'react';
import { useRouter } from 'next/navigation';
import * as XLSX from 'xlsx';
import { money } from '@/lib/format';

const norm = (s) => String(s ?? '').normalize('NFD').replace(/[̀-ͯ]/g, '').toUpperCase().replace(/[^A-Z]/g, '');
const COLS = { liquidacion: ['LIQUIDACION', 'LQ', 'IDLIQUIDACION'], factura: ['FACTURA', 'SERIENUMERO', 'COMPROBANTE', 'NUMERO'],
  fecha: ['FECHA', 'FECHAEMISION', 'EMISION'], total: ['TOTAL', 'IMPORTE', 'MONTO', 'TOTALFACTURADO'], moneda: ['MONEDA', 'DIVISA'] };
const monedaDe = (v) => (/^(PEN|S|SOL)/i.test(String(v ?? '').trim()) ? 'PEN' : 'USD');
const fechaISO = (v) => {
  if (!v) return null;
  if (v instanceof Date) return new Date(v.getTime() - v.getTimezoneOffset() * 60000).toISOString().slice(0, 10);
  const m = String(v).match(/^(\d{1,2})[/.-](\d{1,2})[/.-](\d{4})/);
  return m ? `${m[3]}-${m[2].padStart(2, '0')}-${m[1].padStart(2, '0')}` : String(v).slice(0, 10);
};

// Retorno desde la app de facturación de TI: un archivo con LIQUIDACION, FACTURA, FECHA y TOTAL
export default function Importar() {
  const router = useRouter();
  const [filas, setFilas] = useState(null);
  const [res, setRes] = useState(null);
  const [err, setErr] = useState(null);

  async function leer(e) {
    const f = e.target.files?.[0]; if (!f) return;
    setRes(null); setErr(null);
    const wb = XLSX.read(await f.arrayBuffer(), { cellDates: true });
    const raw = XLSX.utils.sheet_to_json(wb.Sheets[wb.SheetNames[0]], { defval: null });
    if (!raw.length) { setErr('El archivo está vacío.'); return; }
    const mapa = {};
    for (const k of Object.keys(raw[0])) for (const [c, nombres] of Object.entries(COLS)) if (!mapa[c] && nombres.includes(norm(k))) mapa[c] = k;
    if (!mapa.liquidacion || !mapa.factura) { setErr('Faltan las columnas LIQUIDACION y FACTURA.'); return; }
    setFilas(raw.map((r) => ({ liquidacion: r[mapa.liquidacion], factura: r[mapa.factura], fecha: fechaISO(r[mapa.fecha]), total: mapa.total ? r[mapa.total] : null,
      moneda: mapa.moneda ? monedaDe(r[mapa.moneda]) : 'USD' }))
      .filter((r) => r.liquidacion && r.factura));
  }
  async function importar() {
    const r = await fetch('/api/facturacion', { method: 'POST', headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ accion: 'importar', filas }) }).then((x) => x.json());
    if (r.error) setErr(r.error); else { setRes(r.resultado); router.refresh(); }
  }
  const plantilla = () => {
    const ws = XLSX.utils.aoa_to_sheet([['LIQUIDACION', 'FACTURA', 'FECHA', 'TOTAL', 'MONEDA'], ['LQ-000123', 'F001-000456', '30/11/2026', 1303.9, 'USD'], ['LQ-000123', 'F001-000457', '30/11/2026', 1382.02, 'PEN']]);
    const wb = XLSX.utils.book_new(); XLSX.utils.book_append_sheet(wb, ws, 'Facturas'); XLSX.writeFile(wb, 'RETORNO_FACTURAS_TI.xlsx');
  };

  return (
    <div className="card">
      <h2>Importar facturas emitidas por la app de TI</h2>
      <p className="muted" style={{ marginTop: 0 }}>Es el camino de vuelta: cuando la app de TI emite el comprobante ante SUNAT, devuelve un archivo con una fila por liquidación.
        Las filas con el mismo número de factura se agrupan en una sola factura. Si el total difiere de lo liquidado, la diferencia queda en el reporte.
        Una liquidación con sobrecostos del puerto en soles lleva 2 filas: una con su factura en USD y otra con su factura en PEN (columna MONEDA).</p>
      <div className="row"><input type="file" accept=".xlsx,.xls,.csv" onChange={leer} /><button className="btn" onClick={plantilla}>Descargar formato de retorno</button></div>
      {err && <div className="alert alto">{err}</div>}
      {filas && !res && <>
        <table style={{ marginTop: 12 }}><thead><tr><th>Liquidación</th><th>Factura</th><th>Fecha</th><th>Moneda</th><th className="n">Total</th></tr></thead>
          <tbody>{filas.slice(0, 50).map((f, i) => <tr key={i}><td className="mono">{String(f.liquidacion)}</td><td className="mono">{f.factura}</td><td>{f.fecha || 'hoy'}</td><td>{f.moneda}</td><td className="n">{f.total != null ? money(f.total, f.moneda) : 'lo liquidado'}</td></tr>)}</tbody></table>
        {filas.length > 50 && <p className="muted">… y {filas.length - 50} filas más.</p>}
        <div className="row" style={{ justifyContent: 'flex-end', marginTop: 10 }}><button className="btn p" onClick={importar} disabled={!filas.length}>Registrar {filas.length} fila(s)</button></div>
      </>}
      {res && <table style={{ marginTop: 12 }}><thead><tr><th>Factura</th><th className="n">Liquidaciones</th><th>Resultado</th></tr></thead>
        <tbody>{res.map((r) => <tr key={r.numero}><td className="mono">{r.numero}</td><td className="n">{r.liquidaciones}</td>
          <td>{r.ok ? <span className="pill FACTURADA">REGISTRADA</span> : <span style={{ color: 'var(--err)' }}>{r.error}</span>}</td></tr>)}</tbody></table>}
    </div>
  );
}
