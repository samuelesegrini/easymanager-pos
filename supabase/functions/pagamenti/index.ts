// I pagamenti che passano da un servizio in rete: SumUp, Stripe, Satispay.
//
// PERCHÉ È UNA EDGE FUNCTION
//
// Le chiavi di questi servizi incassano e rimborsano a nome del locale. Stanno
// nei segreti delle funzioni, e un iPad perso non se le porta via.
//
// CHI DECIDE COSA
//
// Questa funzione non decide né chi può incassare né quanto: lo decide il
// database (`begin_cloud_payment`), chiamato col token della postazione. Da qui
// si può mandare solo l'importo di un tentativo che il conto ha già aperto.
//
// COME RISPONDE
//
// Un esito, anche brutto, è un 200 con il suo `stato`. Un codice d'errore vuol
// dire che la domanda non era valida: 401, 403, 400.

import { createClient } from "jsr:@supabase/supabase-js@2";
import { chiaveDiServizio, chiavePubblica } from "../_shared/chiavi.ts";
import { json } from "../_shared/verify.ts";
import { type Esito, fornitori, NonConfigurato, type Pagamento } from "./fornitori.ts";

interface Richiesta {
  azione?: string;
  dispositivo?: string;
  fornitore?: string;
  codice?: string;
  nome?: string;
}

interface Riga extends Pagamento {
  provider: string;
  status: Esito["stato"];
  receipt_reference: string | null;
  detail: string | null;
  created_at: string;
}

const FINALI = ["approvato", "negato", "annullato", "non_inviato"];
const UUID = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;

Deno.serve(async (req) => {
  if (req.method !== "POST") return json(405, { error: "usa POST" });

  const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  if (!token) return json(401, { error: "serve un token" });
  const url = Deno.env.get("SUPABASE_URL")!;
  const postazione = createClient(url, chiavePubblica(), {
    global: { headers: { Authorization: `Bearer ${token}` } },
  });
  const { data: chi, error: erroreAuth } = await postazione.auth.getUser(token);
  if (erroreAuth || !chi?.user) return json(401, { error: "token non valido" });

  let corpo: Richiesta;
  try {
    corpo = await req.json();
  } catch {
    return json(400, { error: "corpo non leggibile" });
  }

  if (corpo.azione === "lettori" || corpo.azione === "abbina") {
    if (chi.user.app_metadata?.station_role !== "admin") {
      return json(403, { error: "solo l'amministrazione configura i lettori" });
    }
    return await configura(corpo);
  }

  const dispositivo = corpo.dispositivo ?? "";
  if (!UUID.test(dispositivo)) return json(400, { error: "manca il dispositivo" });

  switch (corpo.azione) {
    case "avvia":
      return await avvia(dispositivo);
    case "stato":
    case "annulla":
      return await segui(dispositivo, corpo.azione === "annulla");
    case "prova":
      return await prova(dispositivo);
    default:
      return json(400, { error: "azione sconosciuta" });
  }

  async function aggiorna(tentativo: string, valori: Record<string, unknown>) {
    const { error } = await createClient(url, chiaveDiServizio())
      .from("cloud_payments").update(valori).eq("attempt_id", tentativo);
    if (error) throw new Error(error.message);
  }

  async function avvia(id: string): Promise<Response> {
    const { data, error } = await postazione.rpc("begin_cloud_payment", { p_device_id: id });
    if (error) {
      if (error.code === "42501") return json(403, { error: error.message });
      // Una seconda richiesta per lo stesso importo non dice niente della prima.
      if (error.code === "55006") return json(200, { stato: "incerto", dettaglio: error.message });
      return json(200, { stato: "non_inviato", dettaglio: error.message });
    }
    const riga = data as Riga;
    const esito = await fornitori[riga.provider]().avvia(
      riga, (riferimento) => aggiorna(riga.attempt_id, { provider_reference: riferimento }),
    );
    await aggiorna(riga.attempt_id, { status: esito.stato, detail: esito.dettaglio ?? null });
    return json(200, { ...esito, iniziato: riga.created_at });
  }

  async function segui(id: string, annulla: boolean): Promise<Response> {
    const { data, error } = await postazione.rpc("last_cloud_payment", { p_device_id: id });
    if (error) return json(error.code === "42501" ? 403 : 500, { error: error.message });
    const riga = (data as Riga[])[0];
    if (!riga) return json(200, { stato: null });

    const risposta = (esito: Esito) =>
      json(200, { ...esito, iniziato: riga.created_at, importo: riga.amount_cents });
    if (FINALI.includes(riga.status)) {
      return risposta({
        stato: riga.status,
        riferimento: riga.receipt_reference ?? undefined,
        dettaglio: riga.detail ?? undefined,
      });
    }

    const fornitore = fornitori[riga.provider]();
    if (annulla) {
      if (!riga.cancel_requested_at) {
        await aggiorna(riga.attempt_id, { cancel_requested_at: new Date().toISOString() });
      }
      // Un annullo rifiutato vuol dire quasi sempre che il cliente ha già
      // finito: lo dice lo stato, qui sotto.
      await fornitore.annulla(riga).catch(() => {});
    }
    let esito: Esito;
    try {
      esito = await fornitore.stato(riga);
    } catch (errore) {
      // Non si sa: si dice così, senza toccare quello che era scritto.
      return risposta({ stato: "incerto", dettaglio: messaggio(errore) });
    }
    if (esito.stato !== riga.status) {
      await aggiorna(riga.attempt_id, {
        status: esito.stato,
        receipt_reference: esito.riferimento ?? null,
        detail: esito.dettaglio ?? riga.detail,
      });
    }
    return risposta(esito);
  }

  async function prova(id: string): Promise<Response> {
    const { data } = await postazione.from("devices").select("driver, host").eq("id", id).maybeSingle();
    const fornitore = fornitori[data?.driver ?? ""];
    if (!fornitore) return json(400, { error: "dispositivo sconosciuto" });
    try {
      const problema = await fornitore().prova(data!.host);
      return json(200, { pronto: problema === null, dettaglio: problema });
    } catch (errore) {
      return json(200, { pronto: false, dettaglio: messaggio(errore) });
    }
  }
});

async function configura(corpo: Richiesta): Promise<Response> {
  const fornitore = Object.hasOwn(fornitori, corpo.fornitore ?? "")
    ? fornitori[corpo.fornitore!]()
    : undefined;
  if (!fornitore) return json(400, { error: "fornitore sconosciuto" });
  try {
    if (corpo.azione === "lettori") return json(200, { lettori: await fornitore.lettori() });
    const codice = corpo.codice?.trim();
    if (!fornitore.abbina || !codice) return json(400, { error: "manca il codice del lettore" });
    return json(200, { lettori: [await fornitore.abbina(codice, corpo.nome?.trim() || "EasyManager")] });
  } catch (errore) {
    const stato = errore instanceof NonConfigurato ? 409 : 502;
    return json(stato, { error: messaggio(errore) });
  }
}

function messaggio(errore: unknown): string {
  return errore instanceof Error ? errore.message : String(errore);
}
