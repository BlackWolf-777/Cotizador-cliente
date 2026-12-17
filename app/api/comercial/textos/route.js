import { q, tx } from '@/lib/db';
import { ok, fail } from '@/lib/api';
import { negar, usuarioDe } from '@/lib/perfil';

export const runtime = 'nodejs';
const SECCIONES = ['INCLUYE', 'BENEFICIOS', 'CONDICIONES'];
const OPS = ['TODAS', 'IMPO_FCL', 'EXPO_FCL', 'CARGA_SUELTA'];

export async function GET() {
  try { return ok({ textos: await q('SELECT * FROM tarifas.texto_propuesta ORDER BY seccion, operacion, orden, id') }); } catch (e) { return fail(e); }
}

// PUT { textos: [{ operacion, seccion, texto }] } reemplaza todos los textos generales de la propuesta
export async function PUT(req) {
  try {
    const n = negar(req, 'comercial'); if (n) return fail(n, 403);
    const { textos } = await req.json();
    if (!Array.isArray(textos) || textos.length > 200) return fail('Lista de textos no válida');
    const limpios = textos.map((t) => ({ operacion: t.operacion, seccion: t.seccion, texto: String(t.texto || '').trim() })).filter((t) => t.texto);
    for (const t of limpios) {
      if (!OPS.includes(t.operacion) || !SECCIONES.includes(t.seccion)) return fail('Operación o sección no válida');
      if (t.texto.length > 600) return fail('Cada texto debe tener como máximo 600 caracteres');
    }
    const quien = usuarioDe(req);
    await tx(async (c) => {
      await c.query('DELETE FROM tarifas.texto_propuesta');
      let i = 0;
      for (const t of limpios) await c.query('INSERT INTO tarifas.texto_propuesta (operacion, seccion, orden, texto, actualizado_por) VALUES ($1,$2,$3,$4,$5)',
        [t.operacion, t.seccion, (++i) * 10, t.texto, quien]);
    });
    return ok({ guardados: limpios.length });
  } catch (e) { return fail(e); }
}
