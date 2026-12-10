import { pool } from '@/lib/db';
import { ok, fail } from '@/lib/api';
import { DEMO, MAX_CONTENEDORES } from '@/lib/demo';

const ES_CONTENEDOR = /^[A-Z]{4}\d{7}$/;
const NOMBRE = { IMPO: 'importación', EXPO: 'exportación' };

// Recibe contenedores y/o BL. Un BL se expande a todos sus contenedores según la data del DT.
// Si algo no está en la data del DT, no se cotiza: se devuelve "no hay información".
//   modo:    IMPO | EXPO (pestaña desde la que se cotiza). En EXPO la fecha la pone la data del DT (salida al puerto).
//   simular: código de un tarifario para ver cómo quedaría con él (no se puede emitir).
export async function POST(req) {
  const client = await pool.connect();
  try {
    const { entradas = [], fecha, modo = null, simular = null } = await req.json();
    if (!fecha) return fail('Indique la fecha de retiro');
    const lista = [...new Set(entradas.map((c) => String(c).toUpperCase().trim()).filter(Boolean))].slice(0, DEMO ? MAX_CONTENEDORES : 60);
    let recortado = DEMO && new Set(entradas.map((c) => String(c).toUpperCase().trim()).filter(Boolean)).size > MAX_CONTENEDORES;
    const q = async (sql, params = []) => (await client.query(sql, params)).rows;

    // La simulación vale solo dentro de esta transacción (no afecta a nadie más) y siempre se deshace
    await client.query('BEGIN READ ONLY');
    if (simular) await client.query("SELECT set_config('liq.tarifario_simulado', $1, true)", [simular]);

    const objetivos = []; // { contenedor, bl, entrada }
    const out = [];
    for (const e of lista) {
      if (ES_CONTENEDOR.test(e)) { objetivos.push({ contenedor: e, bl: null, entrada: e }); continue; }
      const cnts = await q('SELECT contenedor FROM liq.contenedores_de_bl($1)', [e]);
      if (!cnts.length) out.push({ contenedor: e, entrada: e, ok: false, error: `No hay información del BL ${e} en la data del DT` });
      else cnts.forEach((c) => objetivos.push({ contenedor: c.contenedor, bl: e, entrada: e }));
    }

    // Demo pública: hasta 3 contenedores por consulta (un BL se cuenta por sus contenedores)
    if (DEMO && objetivos.length > MAX_CONTENEDORES) { objetivos.length = MAX_CONTENEDORES; recortado = true; }
    const vistos = new Set();
    for (const o of objetivos) {
      if (vistos.has(o.contenedor)) continue;
      vistos.add(o.contenedor);
      try {
        await client.query('SAVEPOINT c');
        const [{ j }] = await q('SELECT liq.cotizar_json($1, $2::date, $3) AS j', [o.contenedor, fecha, o.bl]);
        const op = j.servicio.operacion;
        if (modo && op && op !== modo) {
          out.push({ contenedor: o.contenedor, entrada: o.entrada, ok: false, dt: { bk: j.servicio.bl, cliente: j.cliente.razon_social, tipo_servicio: op },
            error: `El contenedor ${o.contenedor} (BL ${j.servicio.bl}) es de ${NOMBRE[op]}: cotízalo en la pestaña ${NOMBRE[op][0].toUpperCase() + NOMBRE[op].slice(1)}` });
          continue;
        }
        const lineas = await q('SELECT * FROM liq.cotizar($1, $2::date, $3)', [o.contenedor, fecha, o.bl]);
        // Liquidación vigente: la del contenedor o la consolidada del booking que lo incluye
        const activa = await q(`SELECT (v).id, (v).version, (v).estado, (v).total, (v).factura_numero, (v).tipo
           FROM (SELECT liq.liquidacion_vigente($1, $2) v) z WHERE (v).id IS NOT NULL`, [o.contenedor, j.servicio.bl]);
        out.push({ contenedor: o.contenedor, entrada: o.entrada, ok: true, lineas, json: j, activa: activa[0] || null,
          simulacion: j.acuerdo?.tipo === 'SIMULACION' });
      } catch (e) {
        await client.query('ROLLBACK TO SAVEPOINT c');
        const valido = await q('SELECT core.iso6346_valido($1) v', [o.contenedor]);
        // Si está en la data del DT (p. ej. sin acuerdo comercial), se muestra con sus datos de la data del DT
        const dt = await q(`SELECT c.bk, c.bl_padre, c.cliente, c.agencia_aduana, c.tipo_servicio, c.operador_portuario, c.tamano_cnt,
            c.clase_cnt, c.tipo_carga, c.fecha_ingreso_balanza, c.fecha_salida_balanza
          FROM liq.contenedor_dt($1, greatest($2::date, current_date), $3) c WHERE c.contenedor IS NOT NULL`, [o.contenedor, fecha, o.bl]);
        out.push({ contenedor: o.contenedor, entrada: o.entrada, ok: false, error: e.message, isoValido: valido[0].v, dt: dt[0] || null,
          sinAcuerdo: /No hay acuerdo comercial/.test(e.message) });
      }
    }
    // Operaciones directas (no ingresan al DT): de la data del DT (stand by) o solo de las facturas del puerto
    if (modo) for (const e of lista) {
      const ds = await q('SELECT * FROM liq.operaciones_directas($1) WHERE tipo_servicio = $2', [e, modo]);
      if (!ds.length) continue;
      for (let i = out.length - 1; i >= 0; i--) {
        const x = out[i];
        if (x.entrada === e && !x.ok && /No hay información|stand by|cotízalo en la pestaña|le falta/.test(x.error || '')) out.splice(i, 1);
      }
      for (const d of ds) if (!out.some((x) => x.directa && x.contenedor === d.contenedor && x.directa.bl === d.bl))
        out.push({ contenedor: d.contenedor, entrada: e, ok: false, directa: d });
    }
    return ok({ resultados: out, aviso: recortado ? `En la demo se cotizan hasta ${MAX_CONTENEDORES} contenedores por consulta: se tomaron los primeros ${MAX_CONTENEDORES}.` : null });
  } catch (e) { return fail(e, 500); }
  finally {
    await client.query('ROLLBACK').catch(() => {});
    client.release();
  }
}
