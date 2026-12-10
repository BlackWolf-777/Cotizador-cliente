import { Pool } from 'pg';

const g = globalThis;
export const pool =
  g.__pool ||
  new Pool({
    connectionString: process.env.DATABASE_URL,
    ssl: /localhost|127\.0\.0\.1|\/var\/run/.test(process.env.DATABASE_URL || '') ? false : { rejectUnauthorized: false },
    max: 5,
  });
if (!g.__pool) g.__pool = pool;

export async function q(sql, params = []) {
  const r = await pool.query(sql, params);
  return r.rows;
}

export function errorMsg(e) {
  const m = (e && e.message ? e.message : String(e)).replace(/^error:\s*/i, '');
  // Demo pública: la base es de solo lectura
  if (/read-only transaction|permission denied/i.test(m) && process.env.DEMO_MODE === '1')
    return 'Esta es una demo de solo lectura: puedes simular cotizaciones, pero no se guardan cambios.';
  // Demo pública: no mostrar detalles de conexión (usuario, servidor) a los visitantes
  if (process.env.DEMO_MODE === '1' && /role |password|authentication|connect|ECONN|ENOTFOUND|timeout|terminat/i.test(m))
    return 'La base de datos no respondió. Vuelve a intentarlo en unos segundos.';
  return m;
}

// Ejecuta fn(client) dentro de una transacción. Si fn devuelve { rollback: true, ... } se deshace igual.
export async function tx(fn) {
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    const r = await fn(client);
    await client.query(r && r.rollback ? 'ROLLBACK' : 'COMMIT');
    return r;
  } catch (e) {
    await client.query('ROLLBACK').catch(() => {});
    throw e;
  } finally { client.release(); }
}
