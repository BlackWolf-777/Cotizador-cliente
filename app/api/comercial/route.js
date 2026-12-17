import { q, tx } from '@/lib/db';
import { ok, fail } from '@/lib/api';
import { validarFicha } from '@/lib/comercial';
import { negar, usuarioDe } from '@/lib/perfil';

export const runtime = 'nodejs';

// POST { ficha, accion: 'validar' | 'guardar' }
// Valida con las mismas reglas de la ficha Excel. "validar" ejecuta la carga real y la deshace; "guardar" crea la nueva versión.
export async function POST(req) {
  try {
    const { ficha: entrada, accion = 'validar' } = await req.json();
    if (!entrada?.acuerdo) return fail('Falta el acuerdo');
    if (JSON.stringify(entrada).length > 500_000) return fail('El acuerdo es demasiado grande');
    if (accion === 'guardar') { const n = negar(req, 'comercial'); if (n) return fail(n, 403); }
    const { ficha, errores, avisos } = validarFicha(entrada);
    if (errores.length) return ok({ errores, avisos, resultado: null });
    // Nueva versión de un acuerdo: mantiene la familia del código anterior (BETA-IMPO-FCL-2026-08 → BETA-IMPO-FCL-2026-12)
    if (ficha.acuerdo.version_de && !ficha.acuerdo.codigo && /^\d{4}-\d{2}/.test(ficha.acuerdo.vigente_desde || '')) {
      const [prev] = await q('SELECT codigo FROM tarifas.tarifario WHERE id = $1', [ficha.acuerdo.version_de]);
      if (prev && /-\d{4}-\d{2}/.test(prev.codigo)) {
        const base = prev.codigo.replace(/-\d{4}-\d{2}(-\d+)?/, '-' + ficha.acuerdo.vigente_desde.slice(0, 7));
        const usados = new Set((await q('SELECT codigo FROM tarifas.tarifario WHERE codigo = $1 OR codigo LIKE $1 || \'-%\'', [base])).map((r) => r.codigo));
        let cod = base, n = 1;
        while (usados.has(cod)) cod = `${base}-${++n}`;
        ficha.acuerdo.codigo = cod;
      }
    }
    try {
      const resultado = await tx(async (c) => {
        const r = await c.query('SELECT tarifas.cargar_ficha($1::jsonb, $2, $3) AS r', [JSON.stringify(ficha), usuarioDe(req), 'Módulo Comercial']);
        return { ...r.rows[0].r, rollback: accion !== 'guardar' };
      });
      delete resultado.rollback;
      return ok({ errores, avisos, resultado, guardado: accion === 'guardar' });
    } catch (e) {
      return ok({ errores: [{ donde: 'Base de datos', msg: e.message }], avisos, resultado: null });
    }
  } catch (e) { return fail(e); }
}
