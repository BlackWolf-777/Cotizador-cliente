import { q } from '@/lib/db';
import { ok, fail } from '@/lib/api';
import { negar, usuarioDe } from '@/lib/perfil';

// Liquidación consolidada del booking / BL: una sola liquidación con los conceptos agrupados.
// POST { bl, contenedores: [..], fecha, ajustes: { CONTENEDOR: {incluir, excluir, cantidades} }, usuario }
export async function POST(req) {
  try {
    const n = negar(req, 'emitir'); if (n) return fail(n, 403);
    const { bl, contenedores = [], fecha, ajustes = {} } = await req.json();
    const usuario = usuarioDe(req);
    if (!bl || !fecha || contenedores.length < 2) return fail('Indica el BL, la fecha y al menos 2 contenedores');
    const r = await q('SELECT * FROM liq.emitir_bk($1, $2::text[], $3::date, $4::jsonb, $5)',
      [bl, contenedores, fecha, JSON.stringify(ajustes), usuario || null]);
    return ok(r[0]);
  } catch (e) { return fail(e); }
}
