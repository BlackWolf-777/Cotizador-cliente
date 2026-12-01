'use client';
import { useState } from 'react';
import { useRouter } from 'next/navigation';

const hoy = () => new Date().toLocaleDateString('en-CA', { timeZone: 'America/Lima' });

export default function Acciones({ factura }) {
  const router = useRouter();
  const [pago, setPago] = useState(hoy());
  const [motivo, setMotivo] = useState('');
  const [nc, setNc] = useState('');
  const [msg, setMsg] = useState(null);
  async function llamar(body) {
    const r = await fetch('/api/facturacion', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(body) }).then((x) => x.json());
    if (r.error) setMsg(r.error); else { setMsg(null); router.refresh(); }
  }
  return (
    <div className="two">
      {factura.estado === 'EMITIDA' && <div className="card"><h2>Registrar el pago</h2>
        <div className="row"><label className="f">Fecha de cancelación<input type="date" value={pago} onChange={(e) => setPago(e.target.value)} /></label>
          <button className="btn p" onClick={() => llamar({ accion: 'pagar', factura_id: factura.id, fecha: pago })}>Marcar como cancelada</button></div></div>}
      <div className="card"><h2>Anular con nota de crédito</h2>
        <p className="muted" style={{ marginTop: 0, fontSize: 13 }}>Las liquidaciones quedan anuladas y el ejecutivo puede volver a liquidar.</p>
        <div className="row"><label className="f">N° de nota de crédito<input value={nc} onChange={(e) => setNc(e.target.value)} placeholder="FC01-000045" /></label>
          <label className="f" style={{ flex: 1 }}>Motivo<input value={motivo} onChange={(e) => setMotivo(e.target.value)} placeholder="Ej. error en la fecha de retiro" /></label>
          <button className="btn d" disabled={!motivo.trim()} onClick={() => llamar({ accion: 'anular', factura_id: factura.id, motivo, nota_credito: nc })}>Anular factura</button></div></div>
      {msg && <div className="alert alto">{msg}</div>}
    </div>
  );
}
