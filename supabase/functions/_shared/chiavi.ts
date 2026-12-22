// Le chiavi del progetto, come le trova una Edge Function.
//
// Supabase sta ritirando `anon` e `service_role` (inizio 2027) in favore di
// chiavi con un nome, che arrivano in un dizionario JSON. Si usano quelle
// quando ci sono, e le vecchie altrimenti: un progetto passa dalle une alle
// altre dalla sua pagina di impostazioni, senza ripubblicare le funzioni.

function chiave(nuove: string, vecchia: string): string {
  const dizionario = Deno.env.get(nuove);
  if (dizionario) {
    const predefinita = JSON.parse(dizionario).default;
    if (predefinita) return predefinita;
  }
  const valore = Deno.env.get(vecchia);
  if (!valore) throw new Error(`manca la chiave del progetto: ${nuove} o ${vecchia}`);
  return valore;
}

/// La chiave pubblica, quella che sta anche dentro l'app: da sola non apre niente.
export const chiavePubblica = () => chiave("SUPABASE_PUBLISHABLE_KEYS", "SUPABASE_ANON_KEY");

/// La chiave di servizio: scavalca ogni policy. Non esce mai dalle funzioni.
export const chiaveDiServizio = () => chiave("SUPABASE_SECRET_KEYS", "SUPABASE_SERVICE_ROLE_KEY");
