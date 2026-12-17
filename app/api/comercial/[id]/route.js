import { ok, fail } from '@/lib/api';
import { fichaDeTarifario } from '@/lib/comercial';

export const runtime = 'nodejs';

// Acuerdo listo para editar (montos actuales como base de la nueva versión)
export async function GET(_req, { params }) {
  try {
    const { id } = await params;
    if (!/^\d+$/.test(id)) return fail('Tarifario no válido');
    const f = await fichaDeTarifario(Number(id));
    return f ? ok(f) : fail('No existe ese tarifario', 404);
  } catch (e) { return fail(e); }
}
