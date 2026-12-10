import { NextResponse } from 'next/server';
import { q } from '@/lib/db';
import { sha256, tokenCliente, huellaAcceso } from '@/lib/portal';

const COOKIE = { httpOnly: true, sameSite: 'lax', maxAge: 60 * 60 * 24 * 30, path: '/' };

// Clave del piloto → acceso interno. Clave de un cliente → portal de transporte (solo lo suyo).
// Límite de intentos: 10 claves erradas por IP en 15 minutos (core.intento_acceso)
const MAX_FALLOS = 10;
const ipDe = (req) => (req.headers.get('x-forwarded-for') || '').split(',')[0].trim() || 'desconocida';

export async function POST(req) {
  const { clave } = await req.json();
  const ip = ipDe(req);
  const [{ n }] = await q(`SELECT count(*)::int n FROM core.intento_acceso WHERE ip = $1 AND en > now() - interval '15 minutes'`, [ip]);
  if (n >= MAX_FALLOS) return NextResponse.json({ error: 'Demasiados intentos. Espera 15 minutos.' }, { status: 429 });
  if (clave && (!process.env.APP_CLAVE || clave === process.env.APP_CLAVE)) {
    const res = NextResponse.json({ ok: true, destino: '/' });
    res.cookies.set('acceso', await huellaAcceso(process.env.APP_CLAVE || 'abierto'), COOKIE);
    res.cookies.delete('cli');
    return res;
  }
  if (clave) {
    const [a] = await q(`SELECT a.id, a.cliente_id, a.nombre FROM tr.acceso_cliente a WHERE a.clave_hash = $1 AND a.activo`, [await sha256(clave)]);
    if (a) {
      const res = NextResponse.json({ ok: true, destino: '/portal' });
      res.cookies.set('cli', await tokenCliente(a.cliente_id, a.id), COOKIE);
      res.cookies.set('usuario', encodeURIComponent(a.nombre), { ...COOKIE, httpOnly: false });
      res.cookies.delete('acceso');
      return res;
    }
  }
  await q(`INSERT INTO core.intento_acceso (ip) VALUES ($1)`, [ip]);
  return NextResponse.json({ error: 'Clave incorrecta' }, { status: 401 });
}

// Salir (portal o interno)
export async function DELETE() {
  const res = NextResponse.json({ ok: true });
  res.cookies.delete('cli');
  res.cookies.delete('acceso');
  return res;
}
