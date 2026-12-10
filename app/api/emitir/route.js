import { q } from '@/lib/db';
import { ok, fail } from '@/lib/api';
import { negar, usuarioDe } from '@/lib/perfil';

export async function POST(req) {
  try {
    const n = negar(req, 'emitir'); if (n) return fail(n, 403);
    const { contenedor, fecha, bl, ajustes = {}, origen = 'REAL' } = await req.json();
    const usuario = usuarioDe(req);
    const r = await q('SELECT * FROM liq.emitir($1, $2::date, $3, $4::jsonb, $5, $6)',
      [contenedor, fecha, bl || null, JSON.stringify(ajustes), usuario, origen]);
    return ok(r[0]);
  } catch (e) { return fail(e); }
}
