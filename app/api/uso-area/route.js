import { q } from '@/lib/db';
import { ok, fail } from '@/lib/api';
import { negar, usuarioDe } from '@/lib/perfil';

// Uso de área del puerto: liquidación aparte por cliente y rango de fechas.
// POST { accion: 'buscar' | 'emitir', parte_id, desde, hasta, excluir: [servicio_id], usuario }
export async function POST(req) {
  try {
    const { accion = 'buscar', parte_id, desde, hasta, excluir = [], usuario = usuarioDe(req) } = await req.json();
    if (!parte_id || !desde || !hasta) return fail('Elige el cliente y el rango de fechas');
    if (accion === 'emitir') {
      const n = negar(req, 'emitir'); if (n) return fail(n, 403);
      const [r] = await q('SELECT * FROM liq.emitir_uso_area($1, $2::date, $3::date, $4::jsonb, $5)',
        [parte_id, desde, hasta, JSON.stringify(excluir), usuario || null]);
      return ok(r);
    }
    const filas = await q(`SELECT u.*, l.estado AS liq_estado FROM liq.uso_area($1::date, $2::date) u
      LEFT JOIN liq.liquidacion l ON l.id = u.liquidacion_id
      WHERE u.parte_id = $3 ORDER BY u.estado DESC, u.fecha, u.contenedor`, [desde, hasta, parte_id]);
    const emitidas = await q(`SELECT id, bl, estado, total, total_pen, emitido_en, emitido_por, factura_numero,
        (json#>>'{servicio,desde}') desde, (json#>>'{servicio,hasta}') hasta
      FROM liq.liquidacion WHERE tipo = 'USO_AREA' AND cliente_id = $1 AND estado NOT IN ('REEMPLAZADA')
      ORDER BY emitido_en DESC LIMIT 20`, [parte_id]);
    return ok({ filas, emitidas });
  } catch (e) { return fail(e); }
}
