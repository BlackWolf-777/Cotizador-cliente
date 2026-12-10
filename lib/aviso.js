// Aviso al cotizar cuando ya hay una liquidación activa para el mismo servicio
export function avisoActiva(a) {
  if (a.tipo === 'FCL_BK' && a.estado === 'EMITIDA') return `Incluido en la liquidación del booking LQ-${String(a.id).padStart(6, '0')} (pendiente de facturar). Para corregirla, anúlala o pide a facturación que la observe.`;
  if (a.estado === 'FACTURADA') return `Ya facturado (factura ${a.factura_numero}). Para volver a liquidar, facturación debe anular la factura con nota de crédito.`;
  if (a.estado === 'EN_REVISION') return `Facturación está revisando LQ-${String(a.id).padStart(6, '0')}. Pide que la observe si necesitas corregirla.`;
  if (a.estado === 'OBSERVADA') return `LQ-${String(a.id).padStart(6, '0')} v${a.version} fue observada por facturación. Corrige y emite: la nueva versión la reemplaza.`;
  return `Ya fue emitida: LQ-${String(a.id).padStart(6, '0')} v${a.version} pendiente de facturar (${Number(a.total).toFixed(2)}). No se puede emitir de nuevo: para corregirla, anúlala desde la liquidación o pide a facturación que la observe.`;
}
