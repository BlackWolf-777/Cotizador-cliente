'use client';
import Link from 'next/link';
import { usePathname } from 'next/navigation';

export const ESTADOS = {
  POR_CONFIRMAR: 'Por confirmar', REGISTRADO: 'Registrado', ASIGNADO: 'Asignado', RETIRADO: 'Retirado',
  EN_PLANTA: 'En planta', SALIO_PLANTA: 'Salió de planta', ENTREGADO: 'Entregado', CANCELADO: 'Cancelado',
};
// Siguiente paso de cada estado (lo registra el monitor con la hora real)
export const SIGUIENTE = {
  IMPO: { ASIGNADO: ['RETIRADO', 'Salió del DT'], RETIRADO: ['EN_PLANTA', 'Llegó a planta'], EN_PLANTA: ['SALIO_PLANTA', 'Salió de planta'], SALIO_PLANTA: ['ENTREGADO', 'Vacío devuelto'] },
  EXPO: { ASIGNADO: ['RETIRADO', 'Retiró el vacío'], RETIRADO: ['EN_PLANTA', 'Llegó a planta'], EN_PLANTA: ['SALIO_PLANTA', 'Salió de planta (lleno)'], SALIO_PLANTA: ['ENTREGADO', 'Entregado en DT / puerto'] },
};
export const TAMANOS = ['STANDARD 20', 'STANDARD 40', 'HIGH CUBE 40', 'HIGH CUBE 20', 'REEFER 20', 'REEFER HIGH CUBE 40', 'OPEN TOP 20', 'OPEN TOP 40', 'FLAT RACK 20', 'FLAT RACK 40', 'ISOTANQUE 20'];
export const TIPOS_CARGA = ['GENERAL', 'IMO', 'IQBF', 'REFRIGERADOS', 'REFRIGERADOS - COLD TREATMENT', 'SOBREDIMENSIONADA', 'SUELTA'];

export const Estado = ({ e }) => <span className={`pill tr-${e}`}>{ESTADOS[e] || e}</span>;
export const hoy = () => new Date().toLocaleDateString('en-CA', { timeZone: 'America/Lima' });
export const manana = () => { const d = new Date(hoy() + 'T12:00:00'); d.setDate(d.getDate() + 1); return d.toLocaleDateString('en-CA'); };
export const ddmm = (d) => (d ? String(d).slice(0, 10).split('-').reverse().join('/') : '');
export const hhmm = (t) => (t ? new Date(t).toLocaleString('es-PE', { timeZone: 'America/Lima', day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit', hour12: false }) : '');
// Hora local de Lima para un <input type="datetime-local">
export const ahoraLocal = () => {
  const p = new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Lima', year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', hour12: false })
    .formatToParts(new Date()).reduce((a, x) => ({ ...a, [x.type]: x.value }), {});
  return `${p.year}-${p.month}-${p.day}T${p.hour === '24' ? '00' : p.hour}:${p.minute}`;
};
// datetime-local (hora de Lima, UTC-5 sin horario de verano) → ISO
export const aISO = (v) => (v ? `${v}:00-05:00` : null);

export async function api(url, body) {
  const r = await fetch(url, body ? { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(body) } : { cache: 'no-store' });
  const j = await r.json().catch(() => ({ error: 'Respuesta no válida del servidor' }));
  if (!r.ok || j.error) throw new Error(j.error || `Error ${r.status}`);
  return j;
}

const TABS = [['/transporte', 'Programación', 'Cupos, asignación y avance del día'], ['/transporte/nueva', 'Nueva solicitud', 'Por BL o booking'],
  ['/transporte/vacios', 'Vacíos por devolver', 'Impo con sobreestadía'], ['/transporte/historial', 'Historial', 'Métricas y Excel'],
  ['/transporte/maestros', 'Maestros', 'Direcciones, depósitos, accesos']];
export function TabsTransporte() {
  const p = usePathname();
  const activo = TABS.slice(1).find(([h]) => p.startsWith(h))?.[0] || '/transporte';
  return (
    <div className="tabs-op tr-tabs no-print">
      {TABS.map(([h, t, s]) => <Link key={h} href={h} className={activo === h ? 'on' : ''}><b>{t}</b><small>{s}</small></Link>)}
    </div>
  );
}
