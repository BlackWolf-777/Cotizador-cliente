import { q } from '@/lib/db';
import { ok, fail } from '@/lib/api';
import { negar, usuarioDe } from '@/lib/perfil';

export const runtime = 'nodejs';

// PUT { cliente_id, comercial } → asigna (o quita, con comercial vacío) el ejecutivo comercial de una cuenta
export async function PUT(req) {
  try {
    const n = negar(req, 'comercial'); if (n) return fail(n, 403);
    const { cliente_id, comercial } = await req.json();
    if (!Number.isInteger(Number(cliente_id))) return fail('Cuenta no válida');
    const nombre = String(comercial || '').trim().replace(/\s+/g, ' ');
    if (nombre.length > 60) return fail('El nombre del comercial es demasiado largo');
    const r = await q(`UPDATE core.cliente SET comercial = $2, comercial_actualizado_por = $3, comercial_actualizado_en = now()
                       WHERE id = $1 RETURNING id, razon_social, comercial`, [Number(cliente_id), nombre || null, usuarioDe(req)]);
    if (!r.length) return fail('No existe esa cuenta', 404);
    return ok(r[0]);
  } catch (e) { return fail(e); }
}
