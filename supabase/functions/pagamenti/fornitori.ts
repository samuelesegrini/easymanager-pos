// SumUp, Stripe e Satispay, dietro la stessa interfaccia.
//
// La distinzione che regge tutto è fra un RIFIUTO e un SILENZIO. Se il servizio
// risponde «no» prima di cominciare, il cliente non ha pagato e si può
// riprovare. Se la rete cade, o risponde 500, l'importo può essere partito: è
// `incerto`, e nessuno ripassa la carta finché non si sa.

export type Stato =
  | "in_corso" | "incerto" | "approvato" | "negato" | "annullato" | "non_inviato";

export interface Pagamento {
  attempt_id: string;
  reader: string;
  amount_cents: number;
  provider_reference: string | null;
  cancel_requested_at: string | null;
}

export interface Esito {
  stato: Stato;
  /// Il codice da scrivere sull'incasso, quando è approvato.
  riferimento?: string;
  dettaglio?: string;
}

export interface Avvio extends Esito {
  /// Il testo del QR da mostrare al cliente, per chi non ha un lettore.
  qr?: string;
}

export interface Lettore {
  id: string;
  nome: string;
}

export interface Fornitore {
  /// Manda l'importo. `ricorda` salva il riferimento appena lo si conosce: se la
  /// funzione muore subito dopo, il pagamento si può ancora cercare.
  avvia(p: Pagamento, ricorda: (riferimento: string) => Promise<void>): Promise<Avvio>;
  stato(p: Pagamento): Promise<Esito>;
  /// Chiede di fermarsi. Non dice com'è finita: lo dice `stato`.
  annulla(p: Pagamento): Promise<void>;
  /// Se il lettore è pronto; altrimenti il motivo.
  prova(reader: string): Promise<string | null>;
  lettori(): Promise<Lettore[]>;
  abbina?(codice: string, nome: string): Promise<Lettore>;
}

/// Il servizio ha risposto, e ha detto di no.
class Rifiuto extends Error {
  constructor(readonly codice: number, messaggio: string) {
    super(messaggio);
  }
}

/// Una chiave che manca non è un errore di rete: non è partito niente.
export class NonConfigurato extends Error {}

function segreto(nome: string): string {
  const valore = Deno.env.get(nome);
  if (!valore) throw new NonConfigurato(`manca ${nome} fra i segreti delle funzioni`);
  return valore;
}

type Json = Record<string, any>;

async function chiama(url: string, richiesta: RequestInit): Promise<Json> {
  const risposta = await fetch(url, { ...richiesta, signal: AbortSignal.timeout(15_000) });
  const testo = await risposta.text();
  let corpo: Json = {};
  try {
    corpo = testo ? JSON.parse(testo) : {};
  } catch {
    // Una pagina d'errore al posto del JSON: basta il codice.
  }
  if (risposta.ok) return corpo;
  const messaggio = corpo.error?.message ?? corpo.detail ?? corpo.message ??
    corpo.errors?.detail ?? corpo.title ?? `HTTP ${risposta.status}`;
  // 408 e 409 non dicono se la richiesta precedente è passata.
  if (risposta.status >= 500 || risposta.status === 408 || risposta.status === 409) {
    throw new Error(String(messaggio));
  }
  throw new Rifiuto(risposta.status, String(messaggio));
}

/// Un rifiuto prima di cominciare è l'unico errore che autorizza a riprovare.
function esitoDi(errore: unknown): Avvio {
  if (errore instanceof Rifiuto || errore instanceof NonConfigurato) {
    return { stato: "non_inviato", dettaglio: errore.message };
  }
  return { stato: "incerto", dettaglio: errore instanceof Error ? errore.message : String(errore) };
}

// MARK: - SumUp (Cloud API, lettori Solo)

function sumup(): Fornitore {
  const base = Deno.env.get("SUMUP_URL") ?? "https://api.sumup.com";
  const locale = () => `${base}/v0.1/merchants/${encodeURIComponent(segreto("SUMUP_MERCHANT_CODE"))}`;
  const lettore = (id: string) => `${locale()}/readers/${encodeURIComponent(id)}`;
  const testata = () => ({
    Authorization: `Bearer ${segreto("SUMUP_API_KEY")}`,
    "Content-Type": "application/json",
  });
  const leggi = (url: string) => chiama(url, { headers: testata() });
  const manda = (url: string, corpo?: Json) =>
    chiama(url, { method: "POST", headers: testata(), body: corpo && JSON.stringify(corpo) });

  return {
    async avvia(p, ricorda) {
      try {
        const risposta = await manda(`${lettore(p.reader)}/checkout`, {
          total_amount: { value: p.amount_cents, currency: "EUR", minor_unit: 2 },
        });
        const id = risposta.data?.client_transaction_id;
        if (!id) return { stato: "incerto", dettaglio: "SumUp non ha dato un riferimento" };
        await ricorda(id);
        return { stato: "in_corso" };
      } catch (errore) {
        return esitoDi(errore);
      }
    },

    async stato(p) {
      if (!p.provider_reference) return { stato: "incerto" };
      const url = `${base}/v2.1/merchants/${encodeURIComponent(segreto("SUMUP_MERCHANT_CODE"))}` +
        `/transactions?client_transaction_id=${encodeURIComponent(p.provider_reference)}`;
      let transazione: Json;
      try {
        transazione = await leggi(url);
      } catch (errore) {
        // La transazione nasce quando il cliente avvicina la carta: prima non c'è.
        if (!(errore instanceof Rifiuto && errore.codice === 404)) throw errore;
        // Dopo un annullo, un lettore tornato fermo senza transazione non ha
        // incassato niente. Qualche secondo di margine, perché una carta letta
        // all'ultimo può ancora comparire.
        const chiesto = p.cancel_requested_at ? Date.parse(p.cancel_requested_at) : NaN;
        if (Date.now() - chiesto > 5_000) {
          const { data } = await leggi(`${lettore(p.reader)}/status`);
          if (data?.state === "IDLE") return { stato: "annullato" };
        }
        return { stato: "in_corso" };
      }
      switch (transazione.status) {
        case "SUCCESSFUL":
          return { stato: "approvato", riferimento: transazione.transaction_code ?? p.provider_reference };
        case "FAILED":
          return { stato: "negato", dettaglio: "Rifiutato da SumUp" };
        case "CANCELLED":
          return { stato: "annullato" };
        default:
          return { stato: "in_corso" };
      }
    },

    async annulla(p) {
      await manda(`${lettore(p.reader)}/terminate`);
    },

    async prova(reader) {
      const { data } = await leggi(`${lettore(reader)}/status`);
      return data?.status === "ONLINE" ? null : "Il lettore SumUp è spento o senza rete";
    },

    async lettori() {
      const { items } = await leggi(`${locale()}/readers`);
      return (items ?? []).map((r: Json) => ({ id: r.id, nome: r.name ?? r.id }));
    },

    async abbina(codice, nome) {
      const r = await manda(`${locale()}/readers`, { pairing_code: codice, name: nome });
      return { id: r.id, nome: r.name ?? nome };
    },
  };
}

// MARK: - Stripe Terminal (guidato dal server: WisePOS E, S700, S710)

function stripe(): Fornitore {
  const base = `${Deno.env.get("STRIPE_URL") ?? "https://api.stripe.com"}/v1`;
  const lettore = (id: string) => `${base}/terminal/readers/${encodeURIComponent(id)}`;
  const testata = () => ({ Authorization: `Bearer ${segreto("STRIPE_SECRET_KEY")}` });
  const leggi = (url: string) => chiama(url, { headers: testata() });
  const manda = (url: string, campi: Record<string, string> = {}, chiave?: string) =>
    chiama(url, {
      method: "POST",
      headers: { ...testata(), ...(chiave ? { "Idempotency-Key": chiave } : {}) },
      body: new URLSearchParams(campi),
    });

  /// Chiude il pagamento e dice com'è finito davvero: se nel frattempo la carta
  /// è passata Stripe rifiuta l'annullo, e il pagamento risulta riuscito.
  async function chiudi(id: string): Promise<Json> {
    try {
      return await manda(`${base}/payment_intents/${id}/cancel`);
    } catch (errore) {
      if (!(errore instanceof Rifiuto)) throw errore;
      return await leggi(`${base}/payment_intents/${id}`);
    }
  }

  return {
    async avvia(p, ricorda) {
      let intento: Json;
      try {
        intento = await manda(`${base}/payment_intents`, {
          amount: String(p.amount_cents),
          currency: "eur",
          "payment_method_types[]": "card_present",
          capture_method: "automatic",
        }, p.attempt_id);
        await ricorda(intento.id);
      } catch (errore) {
        // Un intento senza lettore non può incassare niente, nemmeno se la
        // risposta si è persa: qui il dubbio non c'è.
        return { stato: "non_inviato", dettaglio: esitoDi(errore).dettaglio };
      }
      try {
        await manda(`${lettore(p.reader)}/process_payment_intent`, { payment_intent: intento.id });
        return { stato: "in_corso" };
      } catch (errore) {
        const esito = esitoDi(errore);
        // Anche un «non raggiungo il lettore» può essere falso: si chiude
        // l'intento, che è l'unica cosa che il lettore potrebbe incassare.
        const { status } = await chiudi(intento.id).catch(() => ({ status: "" }));
        return status === "canceled"
          ? { stato: "non_inviato", dettaglio: esito.dettaglio }
          : { stato: "incerto", dettaglio: esito.dettaglio };
      }
    },

    async stato(p) {
      if (!p.provider_reference) return { stato: "incerto" };
      const id = p.provider_reference;
      const esito = ({ status }: Json): Esito =>
        status === "succeeded"
          ? { stato: "approvato", riferimento: id }
          : status === "canceled"
          ? { stato: "annullato" }
          : { stato: "in_corso" };

      const adesso = esito(await leggi(`${base}/payment_intents/${id}`));
      if (adesso.stato !== "in_corso") return adesso;
      const { action } = await leggi(lettore(p.reader));
      const mio = action?.process_payment_intent?.payment_intent === id;
      if (!mio || action.status !== "failed") return { stato: "in_corso" };
      // Il lettore ha finito male. L'intento resterebbe pagabile: si chiude, e
      // solo allora si dice che non ha pagato.
      const chiuso = esito(await chiudi(id));
      if (chiuso.stato !== "annullato") return chiuso;
      return action.failure_code === "customer_canceled"
        ? { stato: "annullato" }
        : { stato: "negato", dettaglio: action.failure_message ?? "Carta rifiutata" };
    },

    async annulla(p) {
      // Il lettore può aver già finito: conta chiudere l'intento.
      await manda(`${lettore(p.reader)}/cancel_action`).catch(() => {});
      if (p.provider_reference) await chiudi(p.provider_reference);
    },

    async prova(reader) {
      const { status } = await leggi(lettore(reader));
      return status === "online" ? null : "Il lettore Stripe è spento o senza rete";
    },

    async lettori() {
      const { data } = await leggi(`${base}/terminal/readers?limit=100`);
      return (data ?? []).map((r: Json) => ({ id: r.id, nome: r.label || r.serial_number || r.id }));
    },
  };
}

// MARK: - Satispay (codice QR, un pagamento per volta)

const inBase64 = (byte: ArrayBuffer) => btoa(String.fromCharCode(...new Uint8Array(byte)));

async function chiavePrivata(): Promise<CryptoKey> {
  const pem = segreto("SATISPAY_PRIVATE_KEY").replaceAll("\\n", "\n");
  const contenuto = pem.replace(/-----[^-]+-----/g, "").replace(/\s/g, "");
  try {
    return await crypto.subtle.importKey(
      "pkcs8",
      Uint8Array.from(atob(contenuto), (c) => c.charCodeAt(0)),
      { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
      false,
      ["sign"],
    );
  } catch {
    throw new NonConfigurato("SATISPAY_PRIVATE_KEY non è una chiave PKCS#8 leggibile");
  }
}

function satispay(): Fornitore {
  const base = Deno.env.get("SATISPAY_URL") ?? "https://authservices.satispay.com";
  const pagamenti = "/g_business/v1/payments";

  async function firmata(
    metodo: string, percorso: string, corpo?: Json, altre: Record<string, string> = {},
  ): Promise<Json> {
    const testo = corpo ? JSON.stringify(corpo) : "";
    const byte = new TextEncoder();
    const digest = `SHA-256=${inBase64(await crypto.subtle.digest("SHA-256", byte.encode(testo)))}`;
    const date = new Date().toUTCString();
    const daFirmare = [
      `(request-target): ${metodo.toLowerCase()} ${percorso}`,
      `host: ${new URL(base).host}`,
      `date: ${date}`,
      `digest: ${digest}`,
    ].join("\n");
    const firma = inBase64(
      await crypto.subtle.sign("RSASSA-PKCS1-v1_5", await chiavePrivata(), byte.encode(daFirmare)),
    );
    return await chiama(base + percorso, {
      method: metodo,
      headers: {
        Accept: "application/json",
        "Content-Type": "application/json",
        Date: date,
        Digest: digest,
        Authorization: `Signature keyId="${segreto("SATISPAY_KEY_ID")}", algorithm="rsa-sha256", ` +
          `headers="(request-target) host date digest", signature="${firma}"`,
        ...altre,
      },
      body: testo || undefined,
    });
  }

  return {
    async avvia(p, ricorda) {
      try {
        const risposta = await firmata("POST", pagamenti, {
          flow: "MATCH_CODE",
          amount_unit: p.amount_cents,
          currency: "EUR",
          // Un QR fotografato e pagato dopo troverebbe il conto già chiuso.
          expiration_date: new Date(Date.now() + 5 * 60_000).toISOString(),
        }, { "Idempotency-Key": p.attempt_id });
        if (!risposta.id || !risposta.code_identifier) {
          return { stato: "incerto", dettaglio: "Satispay non ha dato il codice" };
        }
        await ricorda(risposta.id);
        return { stato: "in_corso", qr: risposta.code_identifier };
      } catch (errore) {
        // Un codice che nessuno ha visto non lo può pagare nessuno: anche se la
        // risposta si è persa, il cliente non ha niente da inquadrare.
        return { stato: "non_inviato", dettaglio: esitoDi(errore).dettaglio };
      }
    },

    async stato(p) {
      if (!p.provider_reference) return { stato: "incerto" };
      const { status } = await firmata("GET", `${pagamenti}/${p.provider_reference}`);
      switch (status) {
        case "ACCEPTED":
          return { stato: "approvato", riferimento: p.provider_reference };
        case "CANCELED":
          return { stato: "annullato" };
        default:
          return { stato: "in_corso" };
      }
    },

    async annulla(p) {
      // `CANCEL` e non `CANCEL_OR_REFUND`: se il cliente ha appena pagato, si
      // tiene il pagamento e lo si registra, non lo si rimborsa di nascosto.
      if (p.provider_reference) {
        await firmata("PUT", `${pagamenti}/${p.provider_reference}`, { action: "CANCEL" });
      }
    },

    async prova() {
      await firmata("GET", `${pagamenti}?limit=1`);
      return null;
    },

    lettori: () => Promise.resolve([]),
  };
}

export const fornitori: Record<string, () => Fornitore> = { sumup, stripe, satispay };
