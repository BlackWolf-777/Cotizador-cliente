import * as XLSX from 'xlsx';
import { tx } from '@/lib/db';
import { ok, fail } from '@/lib/api';
import { leerFicha } from '@/lib/ficha';
import { negar, usuarioDe } from '@/lib/perfil';

export const runtime = 'nodejs';

// POST { archivo: nombre, base64, accion: 'validar' | 'cargar', usuario }
// Siempre vuelve a leer el Excel en el servidor. "validar" ejecuta la carga y la deshace (prueba real contra la base).
export async function POST(req) {
  try {
    const { archivo, base64, accion = 'validar', usuario } = await req.json();
    if (!base64) return fail('Adjunta la ficha en Excel');
    if (base64.length > 3_000_000) return fail('El archivo es demasiado grande para una ficha');
    if (accion === 'cargar') {
      if (process.env.DEMO_MODE === '1') return fail('En la demo pública la ficha se revisa completa, pero no se guarda: así los tarifarios de ejemplo no cambian.', 403);
      const n = negar(req, 'cargar_ficha'); if (n) return fail(n, 403);
    }
    const wb = XLSX.read(Buffer.from(base64, 'base64'), { type: 'buffer', cellDates: true });
    const { ficha, errores, avisos } = leerFicha(XLSX, wb);
    if (errores.length) return ok({ ficha, errores, avisos, resultado: null });
    const quien = usuario || usuarioDe(req);
    try {
      const resultado = await tx(async (c) => {
        const r = await c.query('SELECT tarifas.cargar_ficha($1::jsonb, $2, $3) AS r', [JSON.stringify(ficha), quien, archivo || null]);
        return { ...r.rows[0].r, rollback: accion !== 'cargar' };
      });
      delete resultado.rollback;
      return ok({ ficha, errores, avisos, resultado, cargado: accion === 'cargar' });
    } catch (e) {
      return ok({ ficha, errores: [{ donde: 'Base de datos', msg: e.message }], avisos, resultado: null });
    }
  } catch (e) { return fail(e); }
}
