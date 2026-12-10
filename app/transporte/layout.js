import { TabsTransporte } from '@/components/tr/comun';

export const metadata = { title: 'Transporte · Cotizador DT' };

// Módulo de transporte: reemplaza el registro de servicios en Carcool
export default function LayoutTransporte({ children }) {
  return (
    <>
      <div className="blhead"><h1 style={{ margin: 0 }}>Transporte</h1>
        <span className="muted">Solicitudes por BL desde la data del DT · cupos por turno · seguimiento con hora</span></div>
      <TabsTransporte />
      {children}
    </>
  );
}
