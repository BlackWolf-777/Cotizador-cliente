import { NextResponse } from 'next/server';
import { leerTokenCliente, huellaAcceso } from '@/lib/portal';

// Rutas que puede usar un cliente con acceso al portal de transporte
const PORTAL = ['/portal', '/api/transporte', '/api/portal', '/logo.png'];

// --- Demo pública (DEMO_MODE=1) ---
// Lecturas que viajan por POST (simulaciones): se permiten. Todo lo demás que no sea GET se rechaza aquí,
// y si algo pasara, la base lo rechaza igual porque la app usa un usuario de solo lectura.
const DEMO_LECTURAS = ['/api/cotizar', '/api/cs/mensual', '/api/cs/deposito', '/api/uso-area', '/api/liquidacion/pdf', '/api/fichas'];
const DEMO_BLOQUEADAS = ['/acceso', '/portal', '/api/v1/', '/api/acceso', '/api/portal'];
const LIMITE_CUERPO = 64 * 1024, LIMITE_FICHA = 1024 * 1024, LIMITE_MIN = 40;
const visitas = new Map(); // ip -> { n, desde } (por instancia; tope de solicitudes por minuto)
function demasiadas(ip) {
  const ahora = Date.now(), v = visitas.get(ip);
  if (!v || ahora - v.desde > 60000) { visitas.set(ip, { n: 1, desde: ahora }); if (visitas.size > 5000) visitas.clear(); return false; }
  return ++v.n > LIMITE_MIN;
}
const negar = (msg, status = 403) => NextResponse.json({ error: msg }, { status });

function demo(req) {
  const { pathname } = req.nextUrl;
  if (DEMO_BLOQUEADAS.some((p) => pathname === p || pathname.startsWith(p.endsWith('/') ? p : p + '/'))) {
    if (pathname.startsWith('/api/')) return negar('No disponible en la demo pública.');
    return NextResponse.redirect(new URL('/', req.url));
  }
  if (!pathname.startsWith('/api/')) return NextResponse.next();
  const ip = (req.headers.get('x-forwarded-for') || '').split(',')[0].trim() || 'local';
  if (demasiadas(ip)) return negar('Demasiadas solicitudes seguidas. Espera un minuto.', 429);
  if (req.method === 'GET' || req.method === 'HEAD') return NextResponse.next();
  if (!DEMO_LECTURAS.includes(pathname)) return negar('Esta es una demo de solo lectura: puedes simular cotizaciones, pero no se guardan cambios.');
  const largo = Number(req.headers.get('content-length') || 0);
  if (!largo || largo > (pathname === '/api/fichas' ? LIMITE_FICHA : LIMITE_CUERPO)) return negar('Solicitud demasiado grande para la demo.', 413);
  return NextResponse.next();
}

// Si APP_CLAVE está definida, se pide una clave para entrar (piloto).
//   * Clave del piloto → acceso interno (cookie "acceso").
//   * Clave de un cliente → solo el portal de transporte (cookie "cli", firmada).
export async function proxy(req) {
  if (process.env.DEMO_MODE === '1') return demo(req);
  const clave = process.env.APP_CLAVE;
  const { pathname } = req.nextUrl;
  if (pathname.startsWith('/acceso') || pathname.startsWith('/api/acceso') || pathname.startsWith('/_next')) return NextResponse.next();
  // La API de integración (sistema a sistema) usa su propia llave: x-api-key
  if (pathname.startsWith('/api/v1/')) return NextResponse.next();

  const cli = await leerTokenCliente(req.cookies.get('cli')?.value);
  if (cli) {
    if (PORTAL.some((p) => pathname === p || pathname.startsWith(p + '/'))) return NextResponse.next();
    if (pathname.startsWith('/api/')) return NextResponse.json({ error: 'No autorizado' }, { status: 401 });
    return NextResponse.redirect(new URL('/portal', req.url));
  }
  if (clave && req.cookies.get('acceso')?.value !== await huellaAcceso(clave)) {
    if (pathname.startsWith('/api/')) return NextResponse.json({ error: 'No autorizado' }, { status: 401 });
    return NextResponse.redirect(new URL('/acceso', req.url));
  }
  // Huella: todo lo que se registra lleva el nombre de quien lo hizo (campo "Tu nombre")
  if (pathname.startsWith('/api/') && req.method !== 'GET' && !decodeURIComponent(req.cookies.get('usuario')?.value || '').trim())
    return NextResponse.json({ error: 'Escribe tu nombre en "Tu nombre" (menú de la izquierda): todo lo que registras lleva tu huella.' }, { status: 400 });
  return NextResponse.next();
}
export const config = { matcher: ['/((?!_next/static|_next/image|favicon.ico).*)'] };
