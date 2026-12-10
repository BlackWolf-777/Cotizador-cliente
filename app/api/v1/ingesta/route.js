import { q, tx } from '@/lib/db';
import { ok, fail } from '@/lib/api';
import { llaveValida } from '@/lib/integracion';

export const maxDuration = 60;

// POST /api/v1/ingesta   (encabezado x-api-key)
// Envío directo de datos por TI, sin pasar por /cargar. Mismo contrato que las tablas ingesta.* (columnas en minúsculas):
//   { "tipo": "AS400" | "MOVILIZACIONES" | "SERV_ADICIONALES", "lote": "AS400-2026-12-10", "filas": [ {...}, ... ], "procesar": false }
//   Se envía en bloques de hasta 2.000 filas con "procesar": false y al final una llamada con "procesar": true (puede ir sin filas).
//   Respuesta del cierre: { importacion, filas, aceptadas, rechazadas, repetidas, detalle:[{fila, motivo}] }
const TABLA = { AS400: 'ingesta.as400', DT: 'ingesta.as400', MOVILIZACIONES: 'ingesta.movilizacion', SERV_ADICIONALES: 'ingesta.servicio_adicional' };

export async function POST(req) {
  const k = llaveValida(req); if (!k.ok) return fail(k.error, k.status);
  try {
    const b = await req.json();
    const tipo = String(b.tipo || '').toUpperCase();
    const tabla = TABLA[tipo];
    if (!tabla) return fail('tipo debe ser AS400, MOVILIZACIONES o SERV_ADICIONALES');
    const lote = String(b.lote || '').trim();
    if (!lote) return fail('Falta lote (un nombre único por envío, por ejemplo AS400-2026-12-10)');
    const filas = Array.isArray(b.filas) ? b.filas : [];
    if (filas.length > 2000) return fail('Máximo 2.000 filas por llamada: envía en bloques');
    let recibidas = 0;
    if (filas.length) {
      // jsonb_populate_recordset solo toma las columnas del contrato: lo demás se ignora
      const [{ inicio }] = await q(`SELECT coalesce(max(fila), 0) inicio FROM ${tabla} WHERE lote = $1`, [lote]);
      const ahora = new Date().toISOString();
      const datos = filas.map((f, i) => ({ ...f, lote, fila: Number(inicio) + i + 1, recibido_en: ahora }));
      const r = await q(`INSERT INTO ${tabla} SELECT * FROM jsonb_populate_recordset(NULL::${tabla}, $1::jsonb) RETURNING 1`, [JSON.stringify(datos)]);
      recibidas = r.length;
    }
    if (!b.procesar) return ok({ lote, recibidas });
    const r = await tx(async (c) => (await c.query('SELECT ingesta.procesar($1, $2, $3) r', [tipo, lote, b.usuario || 'integracion'])).rows[0].r);
    return ok({ lote, recibidas, ...r });
  } catch (e) { return fail(e); }
}
