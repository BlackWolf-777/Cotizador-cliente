import { usuarioDe } from '@/lib/perfil';
import { q } from '@/lib/db';
import { ok, fail } from '@/lib/api';
import { negar } from '@/lib/perfil';

// Cliente con acuerdo de carga suelta vigente (en el piloto hay uno solo)
const rucCS = async () => (await q(`SELECT k.ruc FROM tarifas.tarifario t JOIN core.cliente k ON k.id = t.cliente_id
  WHERE t.operacion = 'CARGA_SUELTA' ORDER BY t.vigente_desde DESC LIMIT 1`))[0]?.ruc;

// POST {mes:'2026-11', ajustes, accion: 'cotizar'|'emitir', usuario}
export async function POST(req) {
  try {
    const { mes, ajustes = {}, accion = 'cotizar', ruc: r0 } = await req.json();
    const ruc = r0 || await rucCS();
    const usuario = usuarioDe(req);
    const fecha = `${mes}-01`;
    if (accion === 'emitir') {
      const n = negar(req, 'emitir'); if (n) return fail(n, 403);
      const [r] = await q('SELECT * FROM cs.emitir_mensual($1, $2::date, $3::jsonb, $4)', [ruc, fecha, JSON.stringify(ajustes), usuario]);
      return ok(r);
    }
    const [{ lineas, json }] = await q('SELECT cs.mensual_lineas($1, $2::date) AS lineas, cs.mensual_json($1, $2::date, $3::jsonb) AS json',
      [ruc, fecha, JSON.stringify(ajustes)]);
    const [activa] = await q(`SELECT id, version, estado, factura_numero, total FROM liq.liquidacion
      WHERE bl = $1 AND contenedor = $2 AND estado IN ('EMITIDA','EN_REVISION','OBSERVADA','FACTURADA')`, [json.servicio.bl, json.servicio.contenedor]);
    return ok({ lineas, json, activa: activa || null });
  } catch (e) { return fail(e); }
}
