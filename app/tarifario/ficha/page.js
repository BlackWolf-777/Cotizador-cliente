import Link from 'next/link';
import CargarFicha from './CargarFicha';

export const metadata = { title: 'Cargar ficha de acuerdo · Cotizador DT' };

export default function Page() {
  return (
    <>
      <p className="muted" style={{ margin: '0 0 6px' }}><Link href="/tarifario">← Tarifario</Link></p>
      <h1>Cargar ficha de acuerdo comercial</h1>
      <p className="sub">Un solo formato para todos los acuerdos. Llénalo, súbelo y el sistema lo revisa fila por fila antes de crear el tarifario.</p>
      <div className="two">
        <div className="card">
          <h2>1. Descarga el formato</h2>
          <p className="muted" style={{ marginTop: 0 }}>Excel con instrucciones y la hoja Listas con las opciones válidas. Una ficha por cliente (o agencia) y por operación.</p>
          <div className="row"><a className="btn p" href="/api/tarifario/blanco/ficha">Ficha en blanco</a></div>
          <p className="muted" style={{ fontSize: 12, marginBottom: 0 }}>¿Quieres ver una llena? En <Link href="/tarifario">Tarifario</Link>, cada acuerdo tiene “Descargar ficha”:
            así quedaron los acuerdos de ejemplo de esta demo (con cliente y con agencia).</p>
        </div>
        <div className="card">
          <h2>Cómo lo interpreta</h2>
          <ul className="muted" style={{ margin: 0, paddingLeft: 18, fontSize: 13 }}>
            <li><b>Acuerdo</b>: con quién (cliente o agencia), operación, vigencia y días libres.</li>
            <li><b>Conceptos</b>: cada fila es una regla. “¿Cuándo se cobra?” le dice al sistema cuándo y cuántas veces aplicarla.</li>
            <li><b>Periodos CS</b>: almacenaje mensual de carga suelta por periodos y peso, como el acuerdo de carga suelta de ejemplo.</li>
            <li>Nada se sobrescribe: una vigencia nueva cierra la anterior el día previo.</li>
          </ul>
        </div>
      </div>
      <CargarFicha />
    </>
  );
}
