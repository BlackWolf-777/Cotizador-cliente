import { q } from '@/lib/db';
import { ok, fail } from '@/lib/api';
import { negar, usuarioDe } from '@/lib/perfil';

// POST { filas: [{ rubro, puerto, codigo_material, descripcion, categoria }] } → guarda el maestro (Facturación o Supervisor)
export async function POST(req) {
  const n = negar(req, 'facturar'); if (n) return fail(n, 403);
  try {
    const { filas = [] } = await req.json();
    let guardadas = 0;
    for (const f of filas) {
      if (!Number(f.rubro)) continue;
      await q(`INSERT INTO tarifas.codigo_facturacion (rubro, puerto, codigo_material, descripcion, categoria, actualizado_por, actualizado_en)
        VALUES ($1, $2, nullif(trim($3), ''), nullif(trim($4), ''), $5, $6, now())
        ON CONFLICT (rubro, puerto) DO UPDATE SET codigo_material = EXCLUDED.codigo_material, descripcion = EXCLUDED.descripcion,
          categoria = EXCLUDED.categoria, actualizado_por = EXCLUDED.actualizado_por, actualizado_en = now()`,
        [Number(f.rubro), f.puerto || 'TODOS', f.codigo_material || '', f.descripcion || '', f.categoria || 'DT', usuarioDe(req)]);
      guardadas++;
    }
    return ok({ guardadas });
  } catch (e) { return fail(e); }
}
