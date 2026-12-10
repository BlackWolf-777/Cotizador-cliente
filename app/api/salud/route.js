import { q } from '@/lib/db';
import { ok, fail } from '@/lib/api';
import { usuarioDe } from '@/lib/perfil';

// GET  → indicadores del tablero (core.salud)
// POST { accion: 'firmar' } → firma con tu nombre los registros antiguos sin usuario
export async function GET() {
  try { return ok((await q('SELECT core.salud() s'))[0].s); } catch (e) { return fail(e, 500); }
}
export async function POST(req) {
  try {
    const b = await req.json();
    if (b.accion === 'firmar') return ok((await q('SELECT core.firmar_sin_huella($1) r', [usuarioDe(req)]))[0].r);
    return fail('Acción no reconocida');
  } catch (e) { return fail(e); }
}
