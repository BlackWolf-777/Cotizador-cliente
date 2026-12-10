import { q } from '@/lib/db';
import { ok, fail } from '@/lib/api';
import { negar, usuarioDe } from '@/lib/perfil';

// "Solicitado por": el ejecutivo indica qué cliente/agencia pidió el servicio de un BL (cuando no figura en la data del DT).
// POST { bl, parte_id (null = quitar), motivo, usuario }
export async function POST(req) {
  try {
    const n = negar(req, 'emitir'); if (n) return fail(n, 403);
    const { bl, parte_id = null, motivo = null } = await req.json();
    const usuario = usuarioDe(req);
    if (!bl) return fail('Falta el BL');
    await q('SELECT liq.solicitante_set($1, $2, $3, $4)', [bl, parte_id, motivo, usuario || null]);
    return ok({ bl, parte_id });
  } catch (e) { return fail(e); }
}
