'use client';
// Pantalla amable cuando una página falla en el servidor (por ejemplo, la base no responde).
export default function Error({ reset }) {
  return (
    <>
      <h1>No se pudo cargar esta pantalla</h1>
      <div className="alert alto">
        La base de datos no respondió a tiempo. Vuelve a intentarlo en unos segundos.
      </div>
      <button className="btn" onClick={() => reset()}>Reintentar</button>
    </>
  );
}
