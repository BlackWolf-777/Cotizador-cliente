import { q } from '@/lib/db';
import { ok, fail } from '@/lib/api';
import { negar, usuarioDe } from '@/lib/perfil';

export async function GET(_req, { params }) {
  const { id } = await params;
  const r = await q('SELECT * FROM liq.liquidacion WHERE id = $1', [id]);
  if (!r[0]) return fail('No existe', 404);
  const versiones = await q(
    `SELECT id, version, estado, total, emitido_en, emitido_por, factura_numero, anulado_motivo
     FROM liq.liquidacion WHERE bl = $1 AND contenedor = $2 ORDER BY version DESC`, [r[0].bl, r[0].contenedor]);
  const eventos = await q(`SELECT e.*, l.version FROM liq.evento e JOIN liq.liquidacion l ON l.id = e.liquidacion_id
    WHERE l.bl = $1 AND l.contenedor = $2 ORDER BY e.en, e.id`, [r[0].bl, r[0].contenedor]);
  const [factura] = r[0].factura_id ? await q(`SELECT f.*, (SELECT numero FROM liq.factura n WHERE n.referencia_id = f.id LIMIT 1) nota_credito
    FROM liq.factura f WHERE f.id = $1`, [r[0].factura_id]) : [null];
  return ok({ liquidacion: r[0], versiones, eventos, factura });
}

// Acciones: { accion: 'facturar', factura, usuario } | { accion: 'anular', motivo, usuario }
export async function POST(req, { params }) {
  const { id } = await params;
  try {
    const b = await req.json();
    const u = b.usuario || usuarioDe(req);
    const n = negar(req, b.accion === 'anular' ? 'anular_liquidacion' : 'facturar');
    if (n) return fail(n, 403);
    if (b.accion === 'facturar') await q('SELECT liq.marcar_facturada($1, $2, $3)', [id, b.factura, u]);
    else if (b.accion === 'anular') await q('SELECT liq.anular($1, $2, $3)', [id, b.motivo, u]);
    else return fail('Acción no reconocida');
    return ok({ ok: true });
  } catch (e) { return fail(e); }
}
