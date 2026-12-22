// Webhook degli ordini delivery (hub Deliverect).
//
// Il flusso, in quest'ordine e non un altro:
//   1. verifica la firma — se non torna, NIENTE tocca il database;
//   2. registra l'evento grezzo nel diario (`webhook_events`);
//   3. traduce il payload e chiama `import_external_order`, che è idempotente;
//   4. annota nel diario com'è andata.
//
// L'import sta qui e non nell'app perché un ordine deve entrare anche se in quel
// momento nessun iPad del locale è acceso.

import { createClient } from "jsr:@supabase/supabase-js@2";
import { chiaveDiServizio } from "../_shared/chiavi.ts";
import { isSignatureValid, json } from "../_shared/verify.ts";

const SOURCE = "deliverect";

interface DeliverectItem {
  plu?: string;
  name?: string;
  quantity?: number;
  remark?: string;
}
interface DeliverectPayload {
  channelOrderId?: string;
  customer?: { name?: string };
  pickupTime?: string;
  items?: DeliverectItem[];
}

/// Traduce il payload nel nostro dominio. Speculare a `EMDeliverect.parseOrder`
/// lato Swift: entrambe le implementazioni sono provate sugli STESSI file di
/// fixture, così non possono divergere in silenzio.
function parseOrder(payload: DeliverectPayload) {
  const externalRef = payload.channelOrderId?.trim();
  if (!externalRef) throw new Error("manca channelOrderId");
  const items = payload.items ?? [];
  if (items.length === 0) throw new Error("ordine senza righe");

  const lines = items.map((item) => {
    if (!item.plu) throw new Error("riga senza codice piatto (plu)");
    return {
      external_item_ref: item.plu,
      // Il nome serve solo a chi mappa il piatto dall'app (migrazione 00037):
      // l'import lo ignora.
      external_item_name: item.name ?? null,
      quantity: Math.max(item.quantity ?? 1, 1),
      note: item.remark && item.remark.length > 0 ? item.remark : null,
    };
  });

  return { externalRef, customerName: payload.customer?.name ?? null, lines };
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json(405, { error: "metodo non consentito" });

  const rawBody = await req.text();
  const signature = req.headers.get("x-deliverect-signature");

  if (!await isSignatureValid(rawBody, signature, Deno.env.get("DELIVERECT_WEBHOOK_SECRET"))) {
    // Prima di qualunque scrittura: un evento non firmato non esiste.
    return json(401, { error: "firma non valida" });
  }

  let payload: DeliverectPayload;
  try {
    payload = JSON.parse(rawBody);
  } catch {
    return json(400, { error: "JSON non leggibile" });
  }

  const supabase = createClient(
    Deno.env.get("SUPABASE_URL")!,
    chiaveDiServizio(),
  );

  const externalId = payload.channelOrderId ?? crypto.randomUUID();
  // Il diario tiene il payload originale: se l'import sbaglia, si può capire perché.
  // `upsert` perché il portale riprova: lo stesso evento non si annota due volte.
  await supabase.from("webhook_events").upsert({
    source: SOURCE,
    external_id: externalId,
    kind: "order.created",
    payload,
  }, { onConflict: "source,external_id" });

  let parsed;
  try {
    parsed = parseOrder(payload);
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    await supabase.from("webhook_events")
      .update({ error: message, processed_at: new Date().toISOString() })
      .eq("source", SOURCE).eq("external_id", externalId);
    // 400: il payload è sbagliato, ritentarlo non serve a niente.
    return json(400, { error: message });
  }

  const request = {
    p_source: SOURCE,
    p_external_ref: parsed.externalRef,
    p_channel: "delivery",
    p_covers: 1,
    p_customer_name: parsed.customerName,
    p_lines: parsed.lines,
  };
  // La richiesta tradotta resta sull'evento: se l'import fallisce (un piatto
  // non ancora mappato), l'admin la riprova dall'app con `retry_webhook_event`
  // senza aspettare che il portale la rimandi.
  await supabase.from("webhook_events")
    .update({ import_request: request })
    .eq("source", SOURCE).eq("external_id", externalId);

  const { data, error } = await supabase.rpc("import_external_order", request);

  if (error) {
    await supabase.from("webhook_events")
      .update({ error: error.message, processed_at: new Date().toISOString() })
      .eq("source", SOURCE).eq("external_id", externalId);
    // 500: è un problema nostro (piatto non mappato, database). Il portale ritenta,
    // e l'idempotenza fa sì che il ritentativo non duplichi nulla.
    return json(500, { error: error.message });
  }

  await supabase.from("webhook_events")
    .update({ processed_at: new Date().toISOString(), error: null })
    .eq("source", SOURCE).eq("external_id", externalId);

  return json(200, { order_id: data });
});
