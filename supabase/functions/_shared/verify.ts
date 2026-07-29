// Verifica della firma dei webhook.
//
// Le funzioni webhook girano con `verify_jwt = false`: chi chiama è un partner, non
// un utente autenticato. Quindi la firma è l'UNICA difesa — se salta questa, chiunque
// conosca l'URL può inserire ordini nel locale. Nessuna scorciatoia, nessun bypass
// "solo in sviluppo".

/// Confronto a tempo costante: un confronto normale (`a === b`) esce al primo byte
/// diverso e lascia misurare quanto ci mette, il che permette di indovinare la firma
/// un byte per volta.
function constantTimeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

function toHex(buffer: ArrayBuffer): string {
  return Array.from(new Uint8Array(buffer))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

/// Verifica che `signature` sia l'HMAC-SHA256 esadecimale di `rawBody` con `secret`.
export async function isSignatureValid(
  rawBody: string,
  signature: string | null,
  secret: string | undefined,
): Promise<boolean> {
  // Senza segreto configurato non si accetta NIENTE: un'integrazione non
  // configurata deve rifiutare, non aprirsi.
  if (!secret || !signature) return false;

  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const mac = await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(rawBody));
  return constantTimeEqual(toHex(mac), signature.trim().toLowerCase());
}

/// Risposta breve in JSON, con lo stato voluto.
export function json(status: number, body: Record<string, unknown>): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}
