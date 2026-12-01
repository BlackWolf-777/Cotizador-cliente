import { ok, fail } from '@/lib/api';
import { cotizarIntegracion, llaveValida } from '@/lib/integracion';

export const runtime = 'nodejs';

// POST /api/v1/cotizar   (encabezado x-api-key)
// { "bl": "QGD1984604" }  ó  { "contenedores": ["TLLU7825627"] }  + "fecha_retiro": "2026-12-01" (opcional, por defecto hoy)
export async function POST(req) {
  const k = llaveValida(req); if (!k.ok) return fail(k.error, k.status);
  try {
    const b = await req.json();
    const fecha = b.fecha_retiro || new Date().toLocaleDateString('en-CA', { timeZone: 'America/Lima' });
    const r = await cotizarIntegracion({ bl: b.bl, contenedores: b.contenedores || (b.contenedor ? [b.contenedor] : []), fecha_retiro: fecha });
    return r.ok ? ok(r) : fail(r.error, 404);
  } catch (e) { return fail(e); }
}
