'use client';
import { useState } from 'react';
import { useRouter } from 'next/navigation';
import { money } from '@/lib/format';

const hoy = () => new Date().toLocaleDateString('en-CA', { timeZone: 'America/Lima' });

// Emisión de la factura electrónica: arma el XML UBL 2.1 (lo que se envía a SUNAT) y registra la factura
export default function Emitir({ ids, sugerido, ruc, total, moneda = 'USD' }) {
  const router = useRouter();
  const [abierto, setAbierto] = useState(false);
  const [f, setF] = useState({ serie: sugerido.split('-')[0], numero: sugerido, fecha: hoy(), dias_credito: 30 });
  const [st, setSt] = useState(null);
  async function emitir() {
    setSt({ cargando: true });
    const r = await fetch('/api/facturacion', { method: 'POST', headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ accion: 'emitir', ids, moneda, ...f }) }).then((x) => x.json());
    if (r.error) setSt({ error: r.error }); else router.push(`/facturacion/prefactura?factura=${r.factura_id}`);
  }
  return (
    <div className="card bl no-print">
      {!abierto ? <div className="row" style={{ justifyContent: 'space-between', alignItems: 'center' }}>
        <span>Revisa la pre-factura{moneda === 'PEN' ? ' en soles' : ''}. Si está conforme, emítela: se genera la factura electrónica y su XML para SUNAT.</span>
        <button className="btn p" disabled={!ruc} onClick={() => setAbierto(true)}>Emitir factura electrónica</button>
      </div> : <>
        <h2>Emitir factura electrónica · {money(total, moneda)}</h2>
        <div className="row">
          <label className="f">Serie<input value={f.serie} style={{ width: 80 }} onChange={(e) => setF({ ...f, serie: e.target.value.toUpperCase(), numero: '' })} /></label>
          <label className="f">Número (vacío = siguiente)<input value={f.numero} onChange={(e) => setF({ ...f, numero: e.target.value.toUpperCase() })} placeholder={`${f.serie}-00000001`} /></label>
          <label className="f">Fecha de emisión<input type="date" value={f.fecha} onChange={(e) => setF({ ...f, fecha: e.target.value })} /></label>
          <label className="f">Días de crédito<input type="number" min="0" value={f.dias_credito} style={{ width: 90 }} onChange={(e) => setF({ ...f, dias_credito: e.target.value })} /></label>
          <button className="btn p" disabled={st?.cargando} onClick={emitir}>{st?.cargando ? 'Emitiendo…' : 'Confirmar emisión'}</button>
          <button className="btn" onClick={() => setAbierto(false)}>Cancelar</button>
        </div>
        <p className="muted" style={{ fontSize: 12, marginBottom: 0 }}>En el piloto el envío a SUNAT es simulado: el sistema arma el XML (UBL 2.1) y registra la factura.
          En producción, la app de TI lo firma con el certificado digital de la empresa y lo envía al OSE/SUNAT.</p>
      </>}
      {!ruc && <div className="alert alto">El cliente no tiene RUC: complétalo antes de emitir.</div>}
      {st?.error && <div className="alert alto">{st.error}</div>}
    </div>
  );
}
