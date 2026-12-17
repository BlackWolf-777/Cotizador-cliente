import { q } from '@/lib/db';
import { ok, fail } from '@/lib/api';
import { negar, usuarioDe } from '@/lib/perfil';

export const runtime = 'nodejs';

// PUT { tipo_servicio, bl, contenedor, imo: true|false } → el ejecutivo marca como IMO una carga que la data del DT registró
// como seca (o deshace su cambio). Queda quién y cuándo; recargar la data del DT no lo pisa.
export async function PUT(req) {
  try {
    const n = negar(req, 'emitir'); if (n) return fail(n, 403);
    const { tipo_servicio, bl, contenedor, imo } = await req.json();
    if (!['IMPO', 'EXPO'].includes(tipo_servicio) || !bl || !contenedor) return fail('Falta el contenedor, su BL o la operación');
    const [r] = await q('SELECT dt.marcar_imo($1, $2, $3, $4, $5) r', [tipo_servicio, String(bl), String(contenedor), imo === true, usuarioDe(req)]);
    return ok(r.r);
  } catch (e) { return fail(e); }
}
