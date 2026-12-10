// Demo pública (DEMO_MODE=1): cualquiera puede mirar y simular, nadie puede modificar.
// La protección real está en la base: la app se conecta con un usuario de solo lectura.
// Esta capa solo da mensajes claros y limita el tamaño y la frecuencia de lo que se envía.
export const DEMO = process.env.DEMO_MODE === '1';
export const MAX_CONTENEDORES = 3;
export const MENSAJE_DEMO = 'Esta es una demo de solo lectura: puedes simular cotizaciones y recorrer todo, pero no se guardan cambios.';
