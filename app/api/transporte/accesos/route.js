import { randomBytes } from 'crypto';
import { q } from '@/lib/db';
import { ok, fail } from '@/lib/api';
import { negar, usuarioDe } from '@/lib/perfil';
import { contexto } from '@/lib/tr';
import { sha256 } from '@/lib/portal';

export const runtime = 'nodejs';
export const dynamic = 'force-dynamic';

// Accesos de clientes al portal de transporte (solo Supervisor).
// La clave se muestra una sola vez al crearla; en la base solo queda su huella SHA-256.
export async function GET(req) {
  const ctx = await contexto(req);
  if (ctx.portal || ctx.error) return fail('No autorizado', 403);
  return ok({ accesos: await q(`SELECT a.id, a.nombre, a.activo, a.creado_por, a.creado_en, k.razon_social, k.ruc
                                FROM tr.acceso_cliente a JOIN core.cliente k ON k.id = a.cliente_id ORDER BY a.activo DESC, k.razon_social, a.nombre`) });
}

export async function POST(req) {
  try {
    const ctx = await contexto(req);
    if (ctx.portal || ctx.error) return fail('No autorizado', 403);
    const n = negar(req, 'accesos_cliente');
    if (n) return fail(n, 403);
    const b = await req.json();
    if (b.accion === 'desactivar' || b.accion === 'activar') {
      await q(`UPDATE tr.acceso_cliente SET activo = $2 WHERE id = $1`, [b.id, b.accion === 'activar']);
      return ok({ ok: true });
    }
    const nombre = String(b.nombre || '').trim();
    if (!b.cliente_id || nombre.length < 3) return fail('Elige el cliente e indica el nombre de la persona');
    const clave = randomBytes(9).toString('base64url');
    const [a] = await q(`INSERT INTO tr.acceso_cliente (cliente_id, nombre, clave_hash, creado_por) VALUES ($1, $2, $3, $4) RETURNING id`,
      [b.cliente_id, nombre, await sha256(clave), usuarioDe(req)]);
    return ok({ id: a.id, clave });
  } catch (e) { return fail(e); }
}
