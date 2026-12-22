// Webhook delle prenotazioni dai portali (TheFork, Reserve with Google).
//
// Stesso flusso del webhook delivery: firma prima di tutto, diario, import
// idempotente. La differenza è che qui i portali sono due e parlano forme diverse:
// il portale si sceglie dal percorso (`/booking-webhook/thefork`), non indovinando
// dal contenuto — indovinare significherebbe accettare payload ambigui.
//
// **La prenotazione entra sempre senza tavolo**: un portale non conosce la sala, e
// assegnare un tavolo da fuori scavalcherebbe il vincolo anti-sovrapposizione. Lo
// assegna la cassa dall'agenda, dove il vincolo protegge davvero.

import { createClient } from "jsr:@supabase/supabase-js@2";
import { chiaveDiServizio } from "../_shared/chiavi.ts";
import { isSignatureValid, json } from "../_shared/verify.ts";

interface Parsed {
  externalRef: string;
  name: string;
  phone: string | null;
  startsAt: Date;
  endsAt: Date;
  covers: number;
  note: string | null;
}

/// TheFork (copre anche TripAdvisor): ISO 8601 e durata in minuti.
function parseTheFork(p: Record<string, any>): Parsed {
  const ref = p.reservationId?.trim();
  if (!ref) throw new Error("manca reservationId");
  const start = p.dateTime ? new Date(p.dateTime) : null;
  if (!start || Number.isNaN(start.getTime())) throw new Error("data e ora non valide");
  const name = [p.guest?.firstName, p.guest?.lastName].filter(Boolean).join(" ");
  return {
    externalRef: ref,
    name: name || "Prenotazione TheFork",
    phone: p.guest?.phone ?? null,
    startsAt: start,
    endsAt: new Date(start.getTime() + (p.durationMinutes ?? 120) * 60_000),
    covers: Math.max(p.partySize ?? 2, 1),
    note: p.specialRequest ?? null,
  };
}

/// Reserve with Google: secondi epoch, e per giunta come stringhe.
function parseGoogle(p: Record<string, any>): Parsed {
  const ref = p.bookingId?.trim();
  if (!ref) throw new Error("manca bookingId");
  const startSec = Number(p.startSec);
  if (!Number.isFinite(startSec)) throw new Error("startSec non valido");
  const durationSec = Number(p.durationSec ?? 7200);
  const name = [p.userInformation?.givenName, p.userInformation?.familyName]
    .filter(Boolean).join(" ");
  return {
    externalRef: ref,
    name: name || "Prenotazione Google",
    phone: p.userInformation?.telephone ?? null,
    startsAt: new Date(startSec * 1000),
    endsAt: new Date((startSec + (Number.isFinite(durationSec) ? durationSec : 7200)) * 1000),
    covers: Math.max(p.partySize ?? 2, 1),
    note: null,
  };
}

const PORTALS: Record<string, { parse: (p: Record<string, any>) => Parsed; secretEnv: string }> = {
  thefork: { parse: parseTheFork, secretEnv: "THEFORK_WEBHOOK_SECRET" },
  google: { parse: parseGoogle, secretEnv: "GOOGLE_WEBHOOK_SECRET" },
};

Deno.serve(async (req) => {
  if (req.method !== "POST") return json(405, { error: "metodo non consentito" });

  const source = new URL(req.url).pathname.split("/").filter(Boolean).pop() ?? "";
  const portal = PORTALS[source];
  if (!portal) return json(404, { error: `portale sconosciuto: ${source}` });

  const rawBody = await req.text();
  if (!await isSignatureValid(rawBody, req.headers.get("x-webhook-signature"),
                              Deno.env.get(portal.secretEnv))) {
    return json(401, { error: "firma non valida" });
  }

  let payload: Record<string, any>;
  try {
    payload = JSON.parse(rawBody);
  } catch {
    return json(400, { error: "JSON non leggibile" });
  }

  const supabase = createClient(
    Deno.env.get("SUPABASE_URL")!,
    chiaveDiServizio(),
  );

  const externalId = payload.reservationId ?? payload.bookingId ?? crypto.randomUUID();
  await supabase.from("webhook_events").upsert({
    source,
    external_id: externalId,
    kind: "reservation.created",
    payload,
  }, { onConflict: "source,external_id" });

  let parsed: Parsed;
  try {
    parsed = portal.parse(payload);
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    await supabase.from("webhook_events")
      .update({ error: message, processed_at: new Date().toISOString() })
      .eq("source", source).eq("external_id", externalId);
    return json(400, { error: message });
  }

  const request = {
    p_source: source,
    p_external_ref: parsed.externalRef,
    p_name: parsed.name,
    p_phone: parsed.phone,
    p_starts_at: parsed.startsAt.toISOString(),
    p_ends_at: parsed.endsAt.toISOString(),
    p_covers: parsed.covers,
    p_note: parsed.note,
  };
  // Come per gli ordini: la richiesta resta sull'evento, per riprovarla
  // dall'app (`retry_webhook_event`, migrazione 00037).
  await supabase.from("webhook_events")
    .update({ import_request: request })
    .eq("source", source).eq("external_id", externalId);

  const { data, error } = await supabase.rpc("import_external_reservation", request);

  if (error) {
    await supabase.from("webhook_events")
      .update({ error: error.message, processed_at: new Date().toISOString() })
      .eq("source", source).eq("external_id", externalId);
    return json(500, { error: error.message });
  }

  await supabase.from("webhook_events")
    .update({ processed_at: new Date().toISOString(), error: null })
    .eq("source", source).eq("external_id", externalId);

  return json(200, { reservation_id: data });
});
