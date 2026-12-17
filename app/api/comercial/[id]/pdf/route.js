import { q } from '@/lib/db';
import { fail } from '@/lib/api';
import { textosPropuesta } from '@/lib/comercial';
import { pdfPropuesta } from '@/lib/pdf_propuesta';
import { usuarioDe } from '@/lib/perfil';

export const runtime = 'nodejs';

// Propuesta / acuerdo comercial en PDF de un tarifario (cualquier versión)
export async function GET(req, { params }) {
  try {
    const { id } = await params;
    if (!/^\d+$/.test(id)) return fail('Tarifario no válido');
    const [t] = await q(`SELECT t.*, c.razon_social, c.ruc, c.tipo tipo_parte, c.comercial FROM tarifas.tarifario t JOIN core.cliente c ON c.id = t.cliente_id WHERE t.id = $1`, [id]);
    if (!t) return fail('No existe ese tarifario', 404);
    const reglas = await q('SELECT * FROM tarifas.regla WHERE tarifario_id = $1 AND activo ORDER BY orden, id', [id]);
    const periodos = await q('SELECT * FROM tarifas.cs_periodo WHERE tarifario_id = $1 ORDER BY periodo', [id]);
    const buf = await pdfPropuesta({ t, reglas, periodos, textos: await textosPropuesta(t.operacion), usuario: usuarioDe(req) });
    const nombre = `PROPUESTA_${String(t.codigo).replace(/[^A-Za-z0-9._-]+/g, '_')}.pdf`;
    return new Response(buf, { headers: { 'content-type': 'application/pdf', 'content-disposition': `inline; filename="${nombre}"` } });
  } catch (e) { return fail(e); }
}
