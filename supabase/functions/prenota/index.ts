// La pagina con cui un cliente prenota e disdice (`web/prenota`).
//
// PERCHÉ NON CHIAMA IL DATABASE DA SOLA
//
// La pagina la apre chiunque. Se parlasse col database, `anon` dovrebbe poter
// chiamare qualcosa, e oggi non può niente. Qui passa solo quello che serve alla
// pagina, e se c'è posto lo decide il database (`web_booking_create`).
//
// CHI CHIAMA
//
// Nessun token: un cliente non ne ha. La prenotazione è protetta dalla chiave
// che il suo telefono ha inventato, e che viaggia nel corpo e mai
// nell'indirizzo, perché gli indirizzi finiscono nei log.

import { createClient } from "jsr:@supabase/supabase-js@2";
import { chiaveDiServizio } from "../_shared/chiavi.ts";

// Il browser chiede il permesso perché la pagina sta su un altro dominio. Non ci
// sono cookie né token da rubare: vale per tutti.
const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  "Access-Control-Allow-Headers": "content-type",
  "Access-Control-Max-Age": "86400",
};

/// I rifiuti del database che la pagina sa spiegare. Il resto è un guasto.
const RIFIUTI: Record<string, [number, string]> = {
  EMCAP: [409, "pieno"],
  EMLIM: [429, "troppe"],
  "23514": [400, "dati"],
  "22023": [400, "dati"],
  "22007": [400, "dati"],
  "22008": [400, "dati"],
};

function rispondi(stato: number, corpo: unknown): Response {
  return new Response(JSON.stringify(corpo), {
    status: stato,
    headers: { ...CORS, "Content-Type": "application/json", "Cache-Control": "no-store" },
  });
}

/// Da dove arriva la richiesta, come impronta: basta a contare, non a risalire.
async function origine(req: Request): Promise<string> {
  const ip = req.headers.get("cf-connecting-ip") ??
    req.headers.get("x-forwarded-for")?.split(",")[0].trim() ?? "";
  const dati = new TextEncoder().encode(`${ip}|${chiaveDiServizio()}`);
  const impronta = new Uint8Array(await crypto.subtle.digest("SHA-256", dati));
  return Array.from(impronta, (b) => b.toString(16).padStart(2, "0")).join("");
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: CORS });
  const db = createClient(Deno.env.get("SUPABASE_URL")!, chiaveDiServizio());

  async function chiama(funzione: string, parametri: Record<string, unknown> = {}) {
    const { data, error } = await db.rpc(funzione, parametri);
    if (error) {
      const [stato, errore] = RIFIUTI[error.code] ?? [500, "guasto"];
      if (stato === 500) console.error(funzione, error.code, error.message);
      return rispondi(stato, { errore });
    }
    return data === null ? rispondi(404, { errore: "assente" }) : rispondi(200, data);
  }

  if (req.method === "GET") {
    const domanda = new URL(req.url).searchParams;
    const giorno = domanda.get("giorno");
    if (!giorno) return await chiama("web_booking_info");
    const coperti = Number(domanda.get("coperti"));
    if (!/^\d{4}-\d{2}-\d{2}$/.test(giorno) || !Number.isInteger(coperti) || coperti < 1 || coperti > 50) {
      return rispondi(400, { errore: "dati" });
    }
    return await chiama("web_booking_slots", { p_day: giorno, p_covers: coperti });
  }
  if (req.method !== "POST") return rispondi(405, { errore: "metodo" });

  let corpo: Record<string, unknown>;
  try {
    corpo = await req.json();
  } catch {
    return rispondi(400, { errore: "dati" });
  }
  const testo = (campo: string) => typeof corpo?.[campo] === "string" ? corpo[campo] as string : null;

  switch (testo("azione")) {
    case "prenota": {
      const inizio = new Date(testo("inizio") ?? "");
      const coperti = corpo.coperti;
      if (Number.isNaN(inizio.getTime()) || !Number.isInteger(coperti)) {
        return rispondi(400, { errore: "dati" });
      }
      return await chiama("web_booking_create", {
        p_key: testo("chiave"),
        p_starts_at: inizio.toISOString(),
        p_covers: coperti,
        p_name: testo("nome"),
        p_phone: testo("telefono"),
        p_note: testo("nota"),
        p_origin: await origine(req),
      });
    }
    case "leggi":
      return await chiama("web_booking_get", { p_key: testo("chiave") });
    case "disdici":
      return await chiama("web_booking_cancel", { p_key: testo("chiave") });
    default:
      return rispondi(400, { errore: "dati" });
  }
});
