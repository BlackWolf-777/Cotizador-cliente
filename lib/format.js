export const usd = (n) => (n == null || n === '' ? '—' :
  Number(n).toLocaleString('en-US', { style: 'currency', currency: 'USD', minimumFractionDigits: 2 }));
export const num = (n) => Number(n).toLocaleString('es-PE', { maximumFractionDigits: 2 });
export const fecha = (d) => {
  if (!d) return '—';
  const s = typeof d === 'string' ? d : d.toISOString();
  const [y, m, dd] = s.slice(0, 10).split('-');
  return `${dd}/${m}/${y}`;
};
export const fechaHora = (d) => d ? new Date(d).toLocaleString('es-PE', { dateStyle: 'short', timeStyle: 'short', timeZone: 'America/Lima' }) : '—';
export const r2 = (n) => Math.round((Number(n) + Number.EPSILON) * 100) / 100;
// Montos en su moneda: USD → $ 1,234.50 · PEN → S/ 1,234.50
export const SIMBOLO = { USD: '$', PEN: 'S/' };
export const NOMBRE_MONEDA = { USD: 'dólares (USD)', PEN: 'soles (S/)' };
export const money = (n, moneda = 'USD') => (n == null || n === '' ? '—' : moneda === 'PEN'
  ? 'S/ ' + Number(n).toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 })
  : usd(n));
// Total de una liquidación en todas sus monedas: "$ 953.56 + S/ 1,382.02"
export const montos = (usdTotal, penTotal) => [Number(usdTotal) ? usd(usdTotal) : null, Number(penTotal) ? money(penTotal, 'PEN') : null]
  .filter(Boolean).join(' + ') || usd(0);
