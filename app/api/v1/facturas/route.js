import { tx } from '@/lib/db';
import { ok, fail } from '@/lib/api';
import { llaveValida } from '@/lib/integracion';

// POST /api/v1/facturas   (encabezado x-api-key)
// Retorno desde el sistema que emite ante SUNAT: { "factura": "F154-00091221", "fecha": "2026-11-27", "total": 617.02,
//   "liquidaciones": ["LQ-000123"], "usuario": "app-facturacion" }  → registra la factura y marca las liquidaciones como facturadas
export async function POST(req) {
  const k = llaveValida(req); if (!k.ok) return fail(k.error, k.status);
  try {
    const b = await req.json();
    const ids = (b.liquidaciones || []).map((x) => Number(String(x).replace(/\D/g, ''))).filter(Boolean);
    if (!b.factura || !ids.length) return fail('Indica factura y liquidaciones');
    const r = await tx(async (c) => (await c.query('SELECT liq.registrar_factura($1::bigint[], $2, $3::date, $4, $5, $6) id',
      [ids, b.factura, b.fecha || null, b.total ?? null, b.usuario || 'integracion', 'IMPORTADO'])).rows[0]);
    return ok({ ok: true, factura_id: Number(r.id) });
  } catch (e) { return fail(e); }
}
