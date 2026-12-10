import { q } from '@/lib/db';
import { ok, fail } from '@/lib/api';
import { negar, usuarioDe } from '@/lib/perfil';

export async function GET(_req, { params }) {
  const { id } = await params;
  const r = await q('SELECT * FROM liq.liquidacion WHERE id = $1', [id]);
  if (!r[0]) return fail('No existe', 404);
  const versiones = await q(
    `SELECT id, version, estado, total, total_pen, emitido_en, emitido_por, factura_numero, anulado_motivo
     FROM liq.liquidacion WHERE bl = $1 AND contenedor = $2 ORDER BY version DESC`, [r[0].bl, r[0].contenedor]);
  const eventos = await q(`SELECT e.*, l.version FROM liq.evento e JOIN liq.liquidacion l ON l.id = e.liquidacion_id
    WHERE l.bl = $1 AND l.contenedor = $2 ORDER BY e.en, e.id`, [r[0].bl, r[0].contenedor]);
  // Una factura por moneda: USD y, si hay sobrecostos del puerto en soles, otra en PEN
  const facturas = await q(`SELECT f.*, (SELECT numero FROM liq.factura n WHERE n.referencia_id = f.id LIMIT 1) nota_credito
    FROM liq.factura_liquidacion fl JOIN liq.factura f ON f.id = fl.factura_id
    WHERE fl.liquidacion_id = $1 AND f.tipo = 'FACTURA' ORDER BY f.moneda DESC, f.id`, [id]);
  const [{ pendientes }] = await q('SELECT liq.monedas_pendientes($1) pendientes', [id]);
  return ok({ liquidacion: r[0], versiones, eventos, factura: facturas[0] || null, facturas, monedas_pendientes: pendientes });
}

// Acciones: { accion: 'facturar', factura, usuario } | { accion: 'anular', motivo, usuario }
export async function POST(req, { params }) {
  const { id } = await params;
  try {
    const b = await req.json();
    const u = usuarioDe(req);
    const n = negar(req, b.accion === 'anular' ? 'anular_liquidacion' : 'facturar');
    if (n) return fail(n, 403);
    if (b.accion === 'facturar') await q('SELECT liq.registrar_factura(ARRAY[$1::bigint], $2, current_date, NULL, $3, $4, NULL, $5)',
      [id, b.factura, u, 'MANUAL', b.moneda || 'USD']);
    else if (b.accion === 'anular') await q('SELECT liq.anular($1, $2, $3)', [id, b.motivo, u]);
    else return fail('Acción no reconocida');
    return ok({ ok: true });
  } catch (e) { return fail(e); }
}
