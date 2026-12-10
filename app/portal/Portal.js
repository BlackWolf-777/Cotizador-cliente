'use client';
import { useEffect, useState } from 'react';
import Solicitud from '@/components/tr/Solicitud';
import Historial from '@/components/tr/Historial';
import Vacios from '@/components/tr/Vacios';
import { api } from '@/components/tr/comun';

const TABS = [['nueva', 'Nueva solicitud', 'Por BL o booking'], ['servicios', 'Mis servicios', 'Estado y horas'], ['vacios', 'Vacíos por devolver', 'Sobreestadía']];

// Portal del cliente: registra sus solicitudes de transporte (solo BL a su nombre) y sigue sus servicios.
export default function Portal() {
  const [tab, setTab] = useState('nueva');
  const [cli, setCli] = useState(null);
  useEffect(() => { api('/api/transporte?vista=maestros').then((r) => setCli(r.cliente)).catch(() => {}); }, []);
  async function salir() { await fetch('/api/acceso', { method: 'DELETE' }); window.location.href = '/acceso'; }
  return (
    <>
      <div className="blhead"><div><h1 style={{ margin: 0 }}>Transporte</h1><span className="muted">{cli || ''}</span></div>
        <button className="btn sm" onClick={salir}>Salir</button></div>
      <div className="tabs-op tr-tabs" style={{ gridTemplateColumns: 'repeat(3, minmax(0, 1fr))' }}>
        {TABS.map(([k, t, s]) => <a key={k} href="#" className={tab === k ? 'on' : ''} onClick={(e) => { e.preventDefault(); setTab(k); }}><b>{t}</b><small>{s}</small></a>)}
      </div>
      {tab === 'nueva' && <Solicitud portal />}
      {tab === 'servicios' && <Historial portal />}
      {tab === 'vacios' && <Vacios />}
    </>
  );
}
