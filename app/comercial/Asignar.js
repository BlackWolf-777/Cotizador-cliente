'use client';
import { useState } from 'react';
import { useRouter } from 'next/navigation';

// Comercial a cargo de la cuenta (cliente o agencia). Se elige de la lista o se escribe uno nuevo.
export default function Asignar({ clienteId, actual, nombres }) {
  const router = useRouter();
  const [st, setSt] = useState(null);
  async function guardar(valor) {
    let nombre = valor;
    if (valor === '__otro') { nombre = window.prompt('Nombre del comercial a cargo de esta cuenta:', ''); if (nombre == null) return; }
    setSt('…');
    const r = await fetch('/api/comercial/asignar', { method: 'PUT', headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ cliente_id: clienteId, comercial: nombre }) }).then((x) => x.json());
    if (r.error) { setSt(null); window.alert(r.error); return; }
    setSt(null); router.refresh();
  }
  return (
    <select className="com-asig" value={actual || ''} disabled={!!st} onChange={(e) => guardar(e.target.value)} title="Comercial a cargo de la cuenta">
      <option value="">Sin asignar</option>
      {nombres.map((n) => <option key={n} value={n}>{n}</option>)}
      <option value="__otro">Otro…</option>
    </select>
  );
}
