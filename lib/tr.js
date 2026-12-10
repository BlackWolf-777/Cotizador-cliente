import { q } from '@/lib/db';
import { leerTokenCliente } from '@/lib/portal';
import { perfilValido, usuarioDe } from '@/lib/perfil';

// Quién llama: un cliente del portal (solo lo suyo) o un usuario interno con su perfil
export async function contexto(req) {
  const t = await leerTokenCliente(req.cookies.get('cli')?.value);
  if (t) {
    const [a] = await q(`SELECT a.id, a.nombre, a.cliente_id, k.razon_social, k.ruc FROM tr.acceso_cliente a
                         JOIN core.cliente k ON k.id = a.cliente_id WHERE a.id = $1 AND a.cliente_id = $2 AND a.activo`, [t.acceso_id, t.cliente_id]);
    if (!a) return { error: 'Tu acceso fue desactivado. Coordina con tu ejecutivo.' };
    return { portal: true, cliente_id: a.cliente_id, cliente: a.razon_social, usuario: `${a.nombre} (cliente)` };
  }
  return { portal: false, cliente_id: null, perfil: perfilValido(req.cookies.get('perfil')?.value), usuario: usuarioDe(req) };
}

// Columnas que se listan en pantalla y en el Excel
export const COLS_SERVICIO = `id, operacion, bk, contenedor, cliente_id, cliente, ruc, naviera, tamano, tipo_carga, direccion_id, direccion, zona,
  to_char(fecha_cita, 'YYYY-MM-DD') fecha_cita, turno, deposito_retiro, deposito_entrega, to_char(fecha_sobreestadia, 'YYYY-MM-DD') fecha_sobreestadia,
  resguardo, facturar_a, referencia, comentarios, estado, sobre_cupo, placa, conductor, fuente, origen, registrado_por, creado_en,
  asignado, retirado, en_planta, salio_planta, entregado, horas_en_planta, dias_a_sobreestadia`;

export const hoyLima = () => new Date().toLocaleDateString('en-CA', { timeZone: 'America/Lima' });
