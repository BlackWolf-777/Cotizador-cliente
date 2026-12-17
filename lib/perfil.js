// Perfiles del piloto (sin contraseña): cada usuario elige su perfil en la barra lateral.
// En la versión corporativa el perfil vendrá del inicio de sesión de Microsoft 365 que administre TI.
export const PERFILES = {
  EJECUTIVO: { nombre: 'Ejecutivo', desc: 'Cotiza, emite y sigue el estado de sus liquidaciones' },
  FACTURACION: { nombre: 'Facturación', desc: 'Revisa, observa y registra las facturas' },
  SUPERVISOR: { nombre: 'Supervisor', desc: 'Todo lo anterior y carga de tarifarios' },
  COMERCIAL: { nombre: 'Comercial', desc: 'Actualiza los acuerdos comerciales y descarga la propuesta en PDF' },
  CONSULTA: { nombre: 'Consulta', desc: 'Solo lectura y reportes' },
  TRANSPORTE: { nombre: 'Transporte', desc: 'Cupos por turno, asigna placa y conductor, registra el avance de cada servicio' },
};

const PERMISOS = {
  emitir: ['EJECUTIVO', 'SUPERVISOR'],
  anular_liquidacion: ['EJECUTIVO', 'SUPERVISOR'],
  cargar_ficha: ['EJECUTIVO', 'SUPERVISOR'],
  facturar: ['FACTURACION', 'SUPERVISOR'],
  transporte_solicitar: ['EJECUTIVO', 'SUPERVISOR', 'TRANSPORTE'],
  transporte_operar: ['TRANSPORTE', 'SUPERVISOR'],
  transporte_reprogramar: ['EJECUTIVO', 'TRANSPORTE', 'SUPERVISOR'],
  transporte_maestros: ['EJECUTIVO', 'TRANSPORTE', 'SUPERVISOR'],
  accesos_cliente: ['SUPERVISOR'],
  comercial: ['COMERCIAL', 'SUPERVISOR'],
};

export const perfilValido = (p) => (PERFILES[p] ? p : 'EJECUTIVO');
export const puede = (perfil, accion) => (PERMISOS[accion] || []).includes(perfilValido(perfil));

const MENSAJE = {
  emitir: 'Tu perfil no emite liquidaciones (solo Ejecutivo o Supervisor).',
  anular_liquidacion: 'Tu perfil no anula liquidaciones.',
  cargar_ficha: 'Tu perfil no carga tarifarios.',
  facturar: 'Solo Facturación o Supervisor pueden hacer esto.',
  transporte_solicitar: 'Tu perfil no registra solicitudes de transporte.',
  transporte_operar: 'Solo Transporte o Supervisor confirman, asignan y registran el avance.',
  transporte_maestros: 'Tu perfil no edita direcciones, depósitos ni zonas.',
  transporte_reprogramar: 'Tu perfil no reprograma ni cancela servicios de transporte.',
  accesos_cliente: 'Solo Supervisor crea accesos de clientes.',
  comercial: 'Solo Comercial o Supervisor actualizan acuerdos comerciales.',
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
