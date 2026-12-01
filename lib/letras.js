// Importe en letras, como en la factura: "SEISCIENTOS DIECISIETE CON 02/100 DÓLARES AMERICANOS"
const U = ['', 'UNO', 'DOS', 'TRES', 'CUATRO', 'CINCO', 'SEIS', 'SIETE', 'OCHO', 'NUEVE', 'DIEZ', 'ONCE', 'DOCE', 'TRECE', 'CATORCE',
  'QUINCE', 'DIECISÉIS', 'DIECISIETE', 'DIECIOCHO', 'DIECINUEVE', 'VEINTE', 'VEINTIUNO', 'VEINTIDÓS', 'VEINTITRÉS', 'VEINTICUATRO',
  'VEINTICINCO', 'VEINTISÉIS', 'VEINTISIETE', 'VEINTIOCHO', 'VEINTINUEVE'];
const D = ['', '', '', 'TREINTA', 'CUARENTA', 'CINCUENTA', 'SESENTA', 'SETENTA', 'OCHENTA', 'NOVENTA'];
const C = ['', 'CIENTO', 'DOSCIENTOS', 'TRESCIENTOS', 'CUATROCIENTOS', 'QUINIENTOS', 'SEISCIENTOS', 'SETECIENTOS', 'OCHOCIENTOS', 'NOVECIENTOS'];

function menorMil(n) {
  if (n === 0) return '';
  if (n === 100) return 'CIEN';
  const c = Math.floor(n / 100), r = n % 100;
  const dec = r < 30 ? U[r] : D[Math.floor(r / 10)] + (r % 10 ? ' Y ' + U[r % 10] : '');
  return [C[c], dec].filter(Boolean).join(' ');
}
function entero(n) {
  if (n === 0) return 'CERO';
  const millones = Math.floor(n / 1e6), miles = Math.floor((n % 1e6) / 1000), resto = n % 1000;
  const p = [];
  if (millones) p.push(millones === 1 ? 'UN MILLÓN' : entero(millones) + ' MILLONES');
  if (miles) p.push(miles === 1 ? 'MIL' : menorMil(miles).replace(/UNO$/, 'UN') + ' MIL');
  if (resto) p.push(menorMil(resto));
  return p.join(' ');
}
export function enLetras(monto, moneda = 'DÓLARES AMERICANOS') {
  const cent = Math.round(Number(monto) * 100);
  return `${entero(Math.floor(cent / 100))} CON ${String(cent % 100).padStart(2, '0')}/100 ${moneda}`;
}
