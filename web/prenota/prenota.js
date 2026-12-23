// La pagina di prenotazione. Che cosa è libero lo dice sempre il server: qui si
// mostra e si chiede.
import { FUNZIONE } from "./config.js";
import { TESTI } from "./testi.js";

const $ = (id) => document.getElementById(id);
const modulo = $("modulo");
let lingua = navigator.language.startsWith("it") ? "it" : "en";
let locale = null;        // nome, telefono e limiti del locale
let mostrata = null;      // la prenotazione a schermo
let schermata = "attesa";
let richiestaOrari = 0;

// La chiave della prenotazione la inventa questo telefono. Riprovare dopo un
// errore usa la stessa, così il server riconosce la richiesta già arrivata. Sta
// dopo il `#`, la parte dell'indirizzo che il browser non manda a nessuno.
const nuovaChiave = () => Array.from(crypto.getRandomValues(new Uint8Array(16)),
  (b) => b.toString(16).padStart(2, "0")).join("");
let chiave = /^#[0-9a-f]{32}$/.test(location.hash) ? location.hash.slice(1) : nuovaChiave();

const t = (voce, ...argomenti) => {
  const testo = TESTI[lingua][voce];
  return typeof testo === "function" ? testo(...argomenti) : testo;
};

/// Risponde `{ stato, dati }`; `stato` 0 vuol dire che non si sa com'è andata.
async function chiedi(domanda, corpo) {
  try {
    const risposta = await fetch(FUNZIONE + domanda, {
      ...(corpo && {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(corpo),
      }),
      signal: AbortSignal.timeout(20_000),
    });
    return { stato: risposta.status, dati: await risposta.json() };
  } catch {
    return { stato: 0, dati: { errore: "guasto" } };
  }
}

function errore(dati) {
  const voce = ["pieno", "troppe", "dati"].includes(dati?.errore) ? dati.errore : "guasto";
  return t(voce, locale?.phone);
}

function mostra(nome) {
  schermata = nome;
  for (const id of ["attesa", "chiusa", "modulo", "prenotazione"]) $(id).hidden = id !== nome;
}

function scrivi(id, testo) {
  $(id).textContent = testo ?? "";
  $(id).hidden = !testo;
}

// --- Le parole ---------------------------------------------------------------

function traduci() {
  document.documentElement.lang = lingua;
  $("lingua").textContent = lingua === "it" ? "English" : "Italiano";
  $("lingua").lang = lingua === "it" ? "en" : "it";
  for (const nodo of document.querySelectorAll("[data-t]")) nodo.textContent = t(nodo.dataset.t);
  document.title = locale?.name ? `${t("titolo")} · ${locale.name}` : t("titolo");
  if (!locale) return;
  $("locale").textContent = locale.name;
  scrivi("contatti", locale.phone && t("contatti", locale.phone));
  $("privacy").textContent = t("privacy", locale);
  $("chiusa-testo").textContent = t("chiusaTesto", locale.phone);
  $("gruppi").textContent = t("gruppi", locale.max_party, locale.phone);
  $("piede").hidden = !locale.name;
}

$("lingua").addEventListener("click", () => {
  lingua = lingua === "it" ? "en" : "it";
  traduci();
  for (const id of ["giorno-errore", "nome-errore", "telefono-errore", "esito"]) scrivi(id, "");
  if (schermata === "modulo") caricaOrari();
  if (schermata === "prenotazione") disegna(mostrata);
});

// --- Gli orari ---------------------------------------------------------------

async function caricaOrari() {
  const turno = ++richiestaOrari;
  const scelto = new FormData(modulo).get("inizio");
  const elenco = $("orari-elenco");
  const giorno = $("giorno");
  delete $("orari").dataset.invalido;
  elenco.replaceChildren();
  if (!giorno.value || !giorno.validity.valid) {
    $("orari-stato").textContent = t("scegliGiorno");
    return;
  }
  $("orari-stato").textContent = t("cercoOrari");
  const { stato, dati } = await chiedi(`?giorno=${giorno.value}&coperti=${$("coperti").value}`);
  // Nel frattempo si è chiesto un altro giorno: questa risposta non serve più.
  if (turno !== richiestaOrari) return;
  if (stato !== 200) {
    $("orari-stato").textContent = errore(dati);
    return;
  }
  elenco.replaceChildren(...dati.map((orario, i) => {
    const radio = Object.assign(document.createElement("input"), {
      type: "radio", name: "inizio", id: `orario-${i}`, value: orario.starts_at,
      disabled: !orario.available, checked: orario.available && orario.starts_at === scelto,
    });
    const etichetta = Object.assign(document.createElement("label"), {
      htmlFor: radio.id, textContent: orario.time,
    });
    if (!orario.available) radio.setAttribute("aria-label", `${orario.time}, ${t("pienoVoce")}`);
    const casella = document.createElement("div");
    casella.append(radio, etichetta);
    return casella;
  }));
  $("orari-stato").textContent = dati.length === 0 ? t("nessunOrario")
    : dati.some((o) => o.available) ? "" : t("tuttoPieno");
}

$("coperti").addEventListener("change", caricaOrari);
$("giorno").addEventListener("change", () => { controlla("giorno"); caricaOrari(); });
$("orari-elenco").addEventListener("change", () => {
  delete $("orari").dataset.invalido;
  $("orari-stato").textContent = "";
});

// --- Il modulo ---------------------------------------------------------------

const REGOLE = {
  giorno: ["scegliGiorno", (campo) => campo.value !== "" && campo.validity.valid],
  nome: ["erroreNome", (campo) => campo.value.trim().length >= 2],
  telefono: ["erroreTelefono", (campo) => {
    const cifre = campo.value.replace(/\D/g, "").length;
    return cifre >= 8 && cifre <= 15;
  }],
};

function controlla(id) {
  const [voce, vale] = REGOLE[id];
  const valido = vale($(id));
  $(id).setAttribute("aria-invalid", String(!valido));
  scrivi(`${id}-errore`, valido ? "" : t(voce));
  return valido;
}

for (const id of ["nome", "telefono"]) {
  $(id).addEventListener("blur", () => { if ($(id).value) controlla(id); });
  $(id).addEventListener("input", () => {
    $(id).removeAttribute("aria-invalid");
    scrivi(`${id}-errore`, "");
  });
}

modulo.addEventListener("submit", async (evento) => {
  evento.preventDefault();
  if ($("invia").disabled) return;
  scrivi("esito", "");
  const campi = new FormData(modulo);
  const sbagliati = Object.keys(REGOLE).filter((id) => !controlla(id));
  if (!sbagliati.includes("giorno") && !campi.get("inizio")) {
    $("orari").dataset.invalido = "";
    // Se non c'è nemmeno un orario libero, la frase che lo dice c'è già.
    const libero = $("orari-elenco").querySelector("input:enabled");
    if (libero) $("orari-stato").textContent = t("scegliOrario");
    (libero ?? $("giorno")).focus();
    return;
  }
  if (sbagliati.length) return $(sbagliati[0]).focus();

  $("invia").disabled = true;
  const { stato, dati } = await chiedi("", {
    azione: "prenota", chiave, inizio: campi.get("inizio"), coperti: Number(campi.get("coperti")),
    nome: campi.get("nome"), telefono: campi.get("telefono"), nota: campi.get("nota"),
  });
  $("invia").disabled = false;
  if (stato === 200) {
    history.replaceState(null, "", `#${chiave}`);
    disegna(dati);
    $("prenotazione-titolo").focus();
    return;
  }
  scrivi("esito", errore(dati));
  if (dati?.errore === "pieno") await caricaOrari();
});

// --- La prenotazione ---------------------------------------------------------

function disegna(p) {
  mostrata = p;
  $("prenotazione-titolo").textContent = p.status === "disdetta" ? t("disdetta")
    : p.cancellable ? t("confermata") : t("passata");
  // Il giorno e l'ora sono quelli del locale, non del telefono di chi guarda.
  const giorno = new Intl.DateTimeFormat(lingua === "it" ? "it-IT" : "en-GB",
    { weekday: "long", day: "numeric", month: "long", timeZone: "UTC" }).format(new Date(`${p.day}T12:00:00Z`));
  $("p-quando").textContent = `${giorno}, ${p.time}`;
  $("p-coperti").textContent = p.covers;
  $("p-nome").textContent = p.name;
  $("p-indirizzo").textContent = locale.address;
  $("p-indirizzo-riga").hidden = !locale.address;
  $("azioni").hidden = !p.cancellable;
  $("nuova").hidden = p.cancellable;
  $("p-esito").textContent = "";
  mostra("prenotazione");
}

$("condividi").addEventListener("click", async () => {
  try {
    if (navigator.share) {
      await navigator.share({ title: t("tavoloDa", locale.name), url: location.href });
    } else {
      await navigator.clipboard.writeText(location.href);
      $("p-esito").textContent = t("copiato");
    }
  } catch { /* Ha chiuso il foglio di condivisione. */ }
});

$("calendario").addEventListener("click", () => {
  const ora = (data) => new Date(data).toISOString().replace(/[-:]|\.\d{3}/g, "");
  const testo = (s) => s.replace(/[\\;,]/g, "\\$&").replace(/\r?\n/g, "\\n");
  const righe = [
    "BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//EasyManager//Prenota//IT", "BEGIN:VEVENT",
    `UID:${mostrata.starts_at}-${mostrata.covers}@easymanager`, `DTSTAMP:${ora(Date.now())}`,
    `DTSTART:${ora(mostrata.starts_at)}`, `DTEND:${ora(mostrata.ends_at)}`,
    `SUMMARY:${testo(t("tavoloDa", locale.name))}`, `LOCATION:${testo(locale.address)}`,
    `DESCRIPTION:${testo(location.href)}`, "END:VEVENT", "END:VCALENDAR", "",
  ];
  const indirizzo = URL.createObjectURL(new Blob([righe.join("\r\n")], { type: "text/calendar" }));
  Object.assign(document.createElement("a"), { href: indirizzo, download: "prenotazione.ics" }).click();
  setTimeout(() => URL.revokeObjectURL(indirizzo), 10_000);
});

$("disdici").addEventListener("click", () => {
  $("conferma").returnValue = "";
  $("conferma").showModal();
});
$("conferma").addEventListener("close", async () => {
  if ($("conferma").returnValue !== "si") return;
  $("disdici").disabled = true;
  const { stato, dati } = await chiedi("", { azione: "disdici", chiave });
  $("disdici").disabled = false;
  if (stato === 200) {
    disegna(dati);
    $("prenotazione-titolo").focus();
  } else {
    $("p-esito").textContent = stato === 400 ? t("nonDisdice", locale.phone) : errore(dati);
  }
});

$("nuova").addEventListener("click", (evento) => {
  evento.preventDefault();
  location.assign(location.pathname);
});
// Un altro link di prenotazione aperto nella stessa scheda.
addEventListener("hashchange", () => location.reload());

// --- L'apertura --------------------------------------------------------------

async function apri() {
  traduci();
  const { stato, dati } = await chiedi("");
  if (stato !== 200) {
    $("attesa").textContent = t("guasto");
    return;
  }
  locale = dati;
  traduci();
  if (location.hash.slice(1) === chiave) {
    const letta = await chiedi("", { azione: "leggi", chiave });
    if (letta.stato === 200) return disegna(letta.dati);
    $("attesa").textContent = letta.stato === 404 ? t("assente") : errore(letta.dati);
    return;
  }
  if (!locale.enabled) return mostra("chiusa");
  $("coperti").replaceChildren(...Array.from({ length: locale.max_party },
    (_, i) => new Option(i + 1, i + 1, i === 1, i === 1)));
  Object.assign($("giorno"), { min: locale.first_day, max: locale.last_day, value: locale.first_day });
  mostra("modulo");
  await caricaOrari();
}
apri();
