import { q } from '@/lib/db';
import { pdfLiquidaciones } from '@/lib/pdf_liquidacion';
import { usuarioDe } from '@/lib/perfil';

export const runtime = 'nodejs';

// Pre-liquidación en PDF. ?ids=12  (una)  ·  ?ids=8,9,10,11  (todo el BL en un solo documento)
export async function GET(req) {
  try {
    const p = new URL(req.url).searchParams;
    const ids = (p.get('ids') || '').split(',').map((x) => Number(x)).filter(Boolean).slice(0, 60);
    if (!ids.length) return new Response('Indica la liquidación', { status: 400 });
    const liqs = await q(`SELECT * FROM liq.liquidacion WHERE id = ANY($1::bigint[]) AND estado NOT IN ('REEMPLAZADA','ANULADA')
                          ORDER BY contenedor, id`, [ids]);
    if (!liqs.length) return new Response('Liquidación no encontrada o anulada', { status: 404 });
    if (new Set(liqs.map((l) => l.facturar_ruc ?? l.facturar_razon)).size > 1)
      return new Response('Las liquidaciones son de clientes distintos: descárgalas por separado', { status: 400 });
    const sj = liqs[0].json.servicio || {};
    const [extra] = liqs[0].tipo === 'FCL_BK' ? [{ bl_padre: sj.bl_padre, orden_servicio: sj.orden_servicio, nave: sj.nave, numero_viaje: sj.numero_viaje }]
      : liqs[0].tipo === 'FCL' ? await q(`SELECT bl_padre, orden_servicio, nave, numero_viaje FROM dt.contenedor
      WHERE contenedor = $1 AND bk = $2 LIMIT 1`, [liqs[0].contenedor, liqs[0].bl]) : [{}];
    const bytes = await pdfLiquidaciones(liqs, { usuario: p.get('usuario') || usuarioDe(req), extra: extra || {} });
    const nombre = `PreLiquidacion_${liqs.length > 1 ? 'BL_' + liqs[0].bl : 'LQ-' + String(liqs[0].id).padStart(6, '0')}.pdf`.replace(/[^A-Za-z0-9_.-]/g, '_');
    return new Response(bytes, { headers: { 'content-type': 'application/pdf', 'content-disposition': `attachment; filename="${nombre}"` } });
  } catch (e) { return new Response(e.message, { status: 500 }); }
}

// Pre-liquidación de una cotización aún no emitida (no se guarda nada).
// POST { items: [{ contenedor, bl, ajustes }], fecha, simular, usuario }
export async function POST(req) {
  const { pool } = await import('@/lib/db');
  const client = await pool.connect();
  try {
    const { items = [], fecha, simular = null } = await req.json();
    const usuario = usuarioDe(req);
    if (!items.length || !fecha) return new Response('Falta la cotización', { status: 400 });
    await client.query('BEGIN READ ONLY');
    if (simular) await client.query("SELECT set_config('liq.tarifario_simulado', $1, true)", [simular]);
    const liqs = [];
    for (const it of items.slice(0, 60)) {
      const { rows: [{ j }] } = await client.query('SELECT liq.cotizar_json($1, $2::date, $3, $4::jsonb) j',
        [it.contenedor, fecha, it.bl || null, JSON.stringify(it.ajustes || {})]);
      liqs.push({ id: null, json: j, tipo: 'FCL', bl: j.servicio.bl, contenedor: j.servicio.contenedor, fecha_retiro: j.servicio.fecha_retiro,
                  facturar_razon: j.cliente?.razon_social, facturar_ruc: j.cliente?.ruc, emitido_por: usuario });
    }
    if (new Set(liqs.map((l) => l.facturar_ruc ?? l.facturar_razon)).size > 1)
      return new Response('Los contenedores son de clientes distintos: descárgalos por separado', { status: 400 });
    const { rows: [extra] } = await client.query(`SELECT bl_padre, orden_servicio, nave, numero_viaje FROM dt.contenedor
      WHERE contenedor = $1 AND bk = $2 LIMIT 1`, [liqs[0].contenedor, liqs[0].bl]);
    const bytes = await pdfLiquidaciones(liqs, { usuario: usuario || usuarioDe(req), extra: extra || {} });
    const nombre = `PreLiquidacion_${liqs.length > 1 ? 'BL_' + liqs[0].bl : liqs[0].contenedor}_sin_emitir.pdf`.replace(/[^A-Za-z0-9_.-]/g, '_');
    return new Response(bytes, { headers: { 'content-type': 'application/pdf', 'content-disposition': `attachment; filename="${nombre}"` } });
  } catch (e) { return new Response(e.message, { status: 500 }); }
  finally { await client.query('ROLLBACK').catch(() => {}); client.release(); }
}
