// Utilidades compartidas de liquidaciones (cliente y servidor)
export const codigoLq = (id) => 'LQ-' + String(id).padStart(6, '0');

export const ESTADOS = {
  EMITIDA: 'Por facturar', EN_REVISION: 'En revisión', OBSERVADA: 'Observada', FACTURADA: 'Facturada',
  REEMPLAZADA: 'Reemplazada', ANULADA: 'Anulada',
};

// Dónde corrige el ejecutivo una liquidación observada (vuelve a emitirla y reemplaza la versión)
export function urlCorregir(l) {
  const f = String(l.fecha_retiro || '').slice(0, 10);
  if (l.tipo === 'CS_MENSUAL') return `/carga-suelta/mensual?mes=${f.slice(0, 7)}`;
  if (l.tipo === 'CS_DEPOSITO') return `/carga-suelta/deposito?bl=${encodeURIComponent(l.bl)}`;
  return `/cotizar?bl=${encodeURIComponent(l.contenedor)}&fecha=${f}`;
}

export const tipoCorto = (t) => (t === 'CS_MENSUAL' ? 'C/S mensual' : t === 'CS_DEPOSITO' ? 'C/S depósito' : null);

// Código con que se factura una línea: el de material si está en el maestro (por puerto o general); si no, el rubro
export function codigoFactura(codigos, rubro, puerto) {
  if (rubro == null) return { codigo: null, esMaterial: false };
  const c = codigos.find((x) => Number(x.rubro) === Number(rubro) && x.puerto === puerto && x.codigo_material)
    || codigos.find((x) => Number(x.rubro) === Number(rubro) && x.puerto === 'TODOS' && x.codigo_material);
  return c ? { codigo: c.codigo_material, esMaterial: true } : { codigo: String(rubro), esMaterial: false };
}
