// Perfiles del piloto (sin contraseña): cada usuario elige su perfil en la barra lateral.
// En la versión corporativa el perfil vendrá del inicio de sesión de Microsoft 365 que administre TI.
export const PERFILES = {
  EJECUTIVO: { nombre: 'Ejecutivo', desc: 'Cotiza, emite y sigue el estado de sus liquidaciones' },
  FACTURACION: { nombre: 'Facturación', desc: 'Revisa, observa y registra las facturas' },
  SUPERVISOR: { nombre: 'Supervisor', desc: 'Todo lo anterior y carga de tarifarios' },
  CONSULTA: { nombre: 'Consulta', desc: 'Solo lectura y reportes' },
};

const PERMISOS = {
  emitir: ['EJECUTIVO', 'SUPERVISOR'],
  anular_liquidacion: ['EJECUTIVO', 'SUPERVISOR'],
  cargar_ficha: ['EJECUTIVO', 'SUPERVISOR'],
  facturar: ['FACTURACION', 'SUPERVISOR'],
};

export const perfilValido = (p) => (PERFILES[p] ? p : 'EJECUTIVO');
export const puede = (perfil, accion) => (PERMISOS[accion] || []).includes(perfilValido(perfil));

const MENSAJE = {
  emitir: 'Tu perfil no emite liquidaciones (solo Ejecutivo o Supervisor).',
  anular_liquidacion: 'Tu perfil no anula liquidaciones.',
  cargar_ficha: 'Tu perfil no carga tarifarios.',
  facturar: 'Solo Facturación o Supervisor pueden hacer esto.',
};

// En las rutas API: devuelve un mensaje de error si el perfil de la cookie no puede hacer la acción
export function negar(req, accion) {
  const p = perfilValido(req.cookies.get('perfil')?.value);
  return puede(p, accion) ? null : MENSAJE[accion];
}
export const usuarioDe = (req) => {
  const u = req.cookies.get('usuario')?.value;
  return u ? decodeURIComponent(u) : null;
};
