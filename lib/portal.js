// Acceso de clientes al portal de transporte.
// La cookie "cli" lleva <cliente_id>.<acceso_id>.<firma>; la firma es un HMAC-SHA256 con la clave del piloto,
// así el cliente no puede cambiar su número para ver lo de otro. Funciona en el proxy (proxy.js) y en las rutas API.
const SECRETO = () => `portal:${process.env.APP_CLAVE || 'piloto-local'}`;
const enc = new TextEncoder();
const hex = (buf) => [...new Uint8Array(buf)].map((b) => b.toString(16).padStart(2, '0')).join('');

async function firma(texto) {
  const key = await crypto.subtle.importKey('raw', enc.encode(SECRETO()), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  return hex(await crypto.subtle.sign('HMAC', key, enc.encode(texto)));
}

export async function sha256(texto) {
  return hex(await crypto.subtle.digest('SHA-256', enc.encode(String(texto))));
}

export async function tokenCliente(clienteId, accesoId) {
  const base = `${Number(clienteId)}.${Number(accesoId)}`;
  return `${base}.${await firma(base)}`;
}

// Devuelve { cliente_id, acceso_id } si la cookie es válida; si no, null
export async function leerTokenCliente(valor) {
  const m = /^(\d+)\.(\d+)\.([0-9a-f]{64})$/.exec(valor || '');
  if (!m) return null;
  const esperado = await firma(`${m[1]}.${m[2]}`);
  if (esperado.length !== m[3].length) return null;
  let dif = 0;
  for (let i = 0; i < esperado.length; i++) dif |= esperado.charCodeAt(i) ^ m[3].charCodeAt(i);
  return dif === 0 ? { cliente_id: Number(m[1]), acceso_id: Number(m[2]) } : null;
}

// La cookie "acceso" guarda una huella de la clave del piloto, no la clave en texto
export async function huellaAcceso(clave) {
  return firma(`acceso:${clave}`);
}
