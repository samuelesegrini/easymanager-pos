#!/usr/bin/env python3
"""Un locale finto: stampanti, registratore e POS che rispondono come quelli veri.

    python3 scripts/locale_finto.py

  8050  cassa fiscale Epson (fpmate.cgi)
  8051  stampante cucina, 8052 pizzeria, 8053 bar (ePOS-Print)
  8054  POS con Protocollo 17
  8055  stampante ESC/POS, per i preconti
  8056  il Wi-Fi: porta al Supabase locale (54321), e si può staccare
  8059  la pagina da guardare: http://127.0.0.1:8059

Dalla pagina si leggono i fogli usciti e si guastano gli apparecchi, uno alla
volta. `scripts/collaudo.sh` fa le stesse cose dalle prove:

  GET  /stato                          tutto quello che è successo, in JSON
  POST /guasto?chi=cassa&modo=muto     un guasto, finché non se ne mette un altro
  POST /azzera                         fogli buttati, apparecchi a posto

Non è un registratore vero: controlla solo quello che i documenti pubblici dicono,
e che una prova passi qui non rende un modello «provato».
"""
import html
import json
import re
import socket
import sys
import threading
import time
from datetime import datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse
from xml.etree import ElementTree
from zoneinfo import ZoneInfo

MODI = {
    "ok": "acceso",
    "spento": "spento: nessuno risponde",
    "muto": "esegue, ma la risposta si perde",
    "fermo": "collegato, ma non risponde",
    "carta": "carta finita",
    "rifiuta": "rifiuta",
}
serratura = threading.RLock()


class Apparecchio:
    """Un apparecchio in ascolto su una porta. Spento, la porta è chiusa davvero."""

    def __init__(self, nome, porta):
        self.nome, self.porta, self.modo = nome, porta, "ok"
        self.fogli = []
        self.ascolto = None
        self.accendi()

    def accendi(self):
        self.ascolto = socket.create_server(("127.0.0.1", self.porta), backlog=16)
        threading.Thread(target=self.accetta, args=(self.ascolto,), daemon=True).start()

    def imposta(self, modo):
        with serratura:
            prima, self.modo = self.modo, modo
            if modo == "spento" and prima != "spento":
                # `shutdown` sveglia chi è fermo in `accept`: senza, su Linux la
                # porta resterebbe aperta fino alla connessione successiva.
                try:
                    self.ascolto.shutdown(socket.SHUT_RDWR)
                except OSError:
                    pass
                self.ascolto.close()
            elif prima == "spento" and modo != "spento":
                self.accendi()

    def accetta(self, ascolto):
        while True:
            try:
                filo, _ = ascolto.accept()
            except OSError:
                return
            threading.Thread(target=self.servi, args=(filo,), daemon=True).start()

    def servi(self, filo):
        with filo:
            try:
                filo.settimeout(120)
                while self.modo == "fermo":
                    time.sleep(0.1)
                self.parla(filo)
            except OSError:
                pass

    def esce(self, tipo, testo, **altro):
        with serratura:
            self.fogli.append({"tipo": tipo, "testo": testo, "ora": datetime.now().strftime("%H:%M:%S"), **altro})

    def azzera(self):
        self.fogli.clear()


class Epson(Apparecchio):
    """Il web service delle Epson: un XML per richiesta, un `<response>` per risposta."""

    def parla(self, filo):
        dati = b""
        while b"\r\n\r\n" not in dati:
            pezzo = filo.recv(65536)
            if not pezzo:
                return
            dati += pezzo
        testa, corpo = dati.split(b"\r\n\r\n", 1)
        lungo = re.search(rb"content-length:\s*(\d+)", testa, re.I)
        while len(corpo) < int(lungo.group(1) if lungo else 0):
            pezzo = filo.recv(65536)
            if not pezzo:
                return
            corpo += pezzo
        if self.modo == "carta":
            esito, dentro = "EPTR_REC_EMPTY", ""
        elif self.modo == "rifiuta":
            esito, dentro = "PRINTER ERROR", ""
        else:
            with serratura:
                esito, dentro = self.esegui(ElementTree.fromstring(corpo))
        if self.modo == "muto":
            return
        risposta = (
            f'<?xml version="1.0" encoding="utf-8"?><response success="{"false" if esito else "true"}" '
            f'code="{esito or ""}" status="2">{dentro}</response>'
        ).encode()
        filo.sendall(
            b"HTTP/1.1 200 OK\r\nContent-Type: text/xml\r\nConnection: close\r\n"
            + f"Content-Length: {len(risposta)}\r\n\r\n".encode() + risposta)


def nome(elemento):
    return elemento.tag.rsplit("}", 1)[-1]


class Stampante(Epson):
    def esegui(self, radice):
        elementi = list(radice.iter())
        testo = "".join(e.text or "" for e in elementi if nome(e) == "text")
        if testo.strip():
            self.esce("stampa", testo.rstrip("\n"))
        if any(nome(e) == "pulse" for e in elementi):
            self.esce("cassetto", "cassetto aperto")
        return None, ""


def centesimi(importo):
    # Il formato del driver: cifre, punto, due decimali. Altro è un errore.
    if not re.fullmatch(r"\d+\.\d\d", importo or ""):
        raise ValueError(importo)
    return int(importo.replace(".", ""))


class Registratore(Epson):
    def __init__(self, *argomenti):
        self.azzera_contatori()
        super().__init__(*argomenti)

    def azzera_contatori(self):
        self.numero, self.zeta, self.vendite, self.resi = 0, 1, 0, 0

    def azzera(self):
        super().azzera()
        self.azzera_contatori()

    def esegui(self, radice):
        gruppo = radice if nome(radice).startswith("printer") else next(iter(radice))
        comandi = [(nome(c), c.attrib) for c in gruppo]
        try:
            for comando, _ in comandi:
                if comando == "printXReport":
                    self.esce("rapporto X", f"VENDITE {self.vendite / 100:.2f}\nRESI {self.resi / 100:.2f}")
                elif comando == "printZReport":
                    self.esce("chiusura", f"Z {self.zeta:04}\nVENDITE {self.vendite / 100:.2f}\nRESI {self.resi / 100:.2f}",
                              zeta=self.zeta, vendite=self.vendite, resi=self.resi)
                    self.zeta, self.numero, self.vendite, self.resi = self.zeta + 1, 0, 0, 0
                elif comando == "openDrawer":
                    self.esce("cassetto", "cassetto aperto")
                elif comando == "queryPrinterStatus":
                    return None, ("<lastTransmissionOutcome>0</lastTransmissionOutcome>"
                                  f"<lastTransmissionDate>{datetime.now(ZoneInfo('Europe/Rome')):%d/%m/%Y}</lastTransmissionDate>")
            if any(c == "beginFiscalReceipt" for c, _ in comandi):
                return self.documento(comandi)
        except (KeyError, ValueError) as problema:
            return f"PARSER_ERROR {problema}", ""
        return None, ""

    def documento(self, comandi):
        if comandi[-1][0] != "endFiscalReceipt":
            return "FP_NO_ANSWER", ""
        righe, totale, pagato, reso, reparti, pagamenti = [], 0, 0, False, {}, []
        for comando, a in comandi:
            if comando in ("printRecItem", "printRecRefund"):
                if pagato:
                    return "EPTR_REC_ORDER", ""
                importo = int(a["quantity"]) * centesimi(a["unitPrice"])
                reso = reso or comando == "printRecRefund"
                totale += importo
                reparti[a["department"]] = reparti.get(a["department"], 0) + importo
                righe.append(f'{a["quantity"]} x {a["description"]}  {importo / 100:.2f}')
            elif comando == "printRecItemAdjustment":
                importo = centesimi(a["amount"])
                totale -= importo
                reparti[a["department"]] = reparti.get(a["department"], 0) - importo
                righe.append(f'{a["description"]}  -{importo / 100:.2f}')
            elif comando == "printRecMessage":
                righe.append(a["message"])
            elif comando == "printRecLotteryID":
                righe.append(f'LOTTERIA {a["code"]}')
            elif comando == "printRecTotal":
                pagato += centesimi(a["payment"])
                pagamenti.append([a["paymentType"], centesimi(a["payment"])])
                righe.append(f'{a["description"]}  {int(centesimi(a["payment"])) / 100:.2f}')
        # Un documento che non pareggia, o un reparto sceso sotto zero, la RT non lo chiude.
        if pagato < totale or totale <= 0 or min(reparti.values()) < 0:
            return "EPTR_REC_TOTAL", ""
        self.numero += 1
        if reso:
            self.resi += totale
        else:
            self.vendite += totale
        numero = f"{self.numero:04}"
        righe.append(f"DOC {self.zeta:04}-{numero}  TOTALE {totale / 100:.2f}")
        self.esce("reso" if reso else "scontrino", "\n".join(righe), numero=numero,
                  zeta=self.zeta, totale=totale, reparti=reparti, pagamenti=pagamenti)
        return None, f"<fiscalReceiptNumber>{numero}</fiscalReceiptNumber><zRepNumber>{self.zeta}</zRepNumber>"


class Pos(Apparecchio):
    """Protocollo 17, con il controllo LRC sul solo contenuto."""

    ultimo = None
    stan = 0

    def azzera(self):
        super().azzera()
        self.ultimo = None

    @staticmethod
    def busta(testo):
        controllo = 0x7F
        for byte in testo.encode():
            controllo ^= byte
        return b"\x02" + testo.encode() + b"\x03" + bytes([controllo])

    def parla(self, filo):
        dati = b""
        while True:
            while not (b"\x02" in dati and b"\x03" in dati[dati.index(b"\x02"):-1]):
                pezzo = filo.recv(4096)
                if not pezzo:
                    return
                dati += pezzo
            inizio = dati.index(b"\x02")
            fine = dati.index(b"\x03", inizio)
            messaggio = dati[inizio + 1:fine].decode()
            giusto = self.busta(messaggio) == dati[inizio:fine + 2]
            dati = dati[fine + 2:]
            filo.sendall((b"\x06" if giusto else b"\x15") + b"\x03\x7a")
            if giusto and not self.rispondi(filo, messaggio):
                return

    def rispondi(self, filo, messaggio):
        terminale, codice = messaggio[:8], messaggio[9]
        if codice == "s":
            filo.sendall(self.busta(terminale + "0s0"))
        elif codice == "G" and self.ultimo:
            filo.sendall(self.busta(terminale + self.ultimo))
        elif codice == "G":
            filo.sendall(self.busta(terminale + "0E09"))
        elif codice == "P":
            importo = int(messaggio[23:31])
            filo.sendall(b"\x01INSERIRE CARTA      \x04")
            time.sleep(0.2)
            if self.modo in ("rifiuta", "carta"):
                self.ultimo = "0E01" + "CARTA RIFIUTATA".ljust(24)
            else:
                Pos.stan += 1
                adesso = datetime.now()
                self.ultimo = ("0E00" + "************1234567" + "CLI" + "654321"
                               + adesso.strftime("%j%H%M") + "1" + "00000000001" + f"{Pos.stan:06}" + "000099")
                self.esce("pagamento", f"PAGATO {importo / 100:.2f}\nSTAN {Pos.stan:06}", totale=importo)
            if self.modo == "muto":
                return False
            filo.sendall(self.busta(terminale + self.ultimo))
        return True


class Termica(Apparecchio):
    """ESC/POS: toglie i comandi e tiene il testo, solo per leggerlo."""

    def parla(self, filo):
        dati = b""
        filo.settimeout(1.5)
        while True:
            try:
                pezzo = filo.recv(4096)
            except TimeoutError:
                break
            if not pezzo:
                break
            dati += pezzo
            # DLE EOT n: chiede lo stato. Il bit 1 e il 4 sono sempre accesi.
            if self.modo != "muto" and re.search(rb"\x10\x04.", pezzo, re.S):
                filo.sendall(b"\x72" if self.modo == "carta" else b"\x12")
        if self.modo in ("carta", "rifiuta"):
            return
        testo = re.sub(rb"\x10\x04.|\x1d\x56\x42.|\x1d[V!aBL].|\x1b[!aEtRdM].|\x1b\x70...|\x1b@|[\x00-\x09\x0b-\x1f]",
                       b"", dati, flags=re.S).decode("cp858", "replace")
        if testo.strip():
            self.esce("stampa", testo.strip("\n"))


class WiFi(Apparecchio):
    """Un ponte verso Supabase. Un iPad che passa di qui può restare senza rete."""

    fili = ()

    def imposta(self, modo):
        super().imposta(modo)
        # Le connessioni già aperte cadono con la rete, Realtime compreso.
        if modo != "ok":
            for filo in list(self.fili):
                try:
                    filo.shutdown(socket.SHUT_RDWR)
                except OSError:
                    pass
            self.fili = set()

    def parla(self, filo):
        with socket.create_connection(("127.0.0.1", 54321)) as server:
            filo.settimeout(None)
            with serratura:
                self.fili = set(self.fili) | {filo, server}
            andata = threading.Thread(target=self.passa, args=(filo, server), daemon=True)
            andata.start()
            if self.modo == "muto":
                # La richiesta arriva ed è eseguita; la risposta non torna.
                server.recv(65536)
                return
            self.passa(server, filo)

    @staticmethod
    def passa(da, a):
        try:
            while pezzo := da.recv(65536):
                a.sendall(pezzo)
            a.shutdown(socket.SHUT_WR)
        except OSError:
            pass


APPARECCHI = {
    "cassa": Registratore("Cassa fiscale", 8050),
    "cucina": Stampante("Stampante cucina", 8051),
    "pizzeria": Stampante("Stampante pizzeria", 8052),
    "bar": Stampante("Stampante bar", 8053),
    "pos": Pos("POS", 8054),
    "preconti": Termica("Stampante preconti", 8055),
    "rete": WiFi("Wi-Fi", 8056),
}

STILE = """
body{font:15px system-ui;margin:0;padding:20px;background:#eceff1;color:#1c2326}
h1{font-size:20px;margin:0 0 16px} main{display:flex;gap:16px;align-items:flex-start;flex-wrap:wrap}
section{width:250px} h2{font-size:15px;margin:0 0 6px}
select{width:100%;font:inherit;padding:6px;margin-bottom:10px}
.guasto select{outline:3px solid #c0392b}
pre{background:#fff;margin:0 0 8px;padding:12px;font:12px/1.45 ui-monospace,monospace;white-space:pre-wrap;box-shadow:0 1px 3px #0003}
small{color:#5b676d;display:block}
"""


def pagina():
    colonne = []
    for chi, a in APPARECCHI.items():
        scelte = "".join(
            f'<option value="{m}"{" selected" if m == a.modo else ""}>{d}</option>' for m, d in MODI.items())
        fogli = "".join(
            f'<pre><small>{f["ora"]} · {f["tipo"]}</small>{html.escape(f["testo"])}</pre>' for f in reversed(a.fogli[-30:]))
        colonne.append(
            f'<section class="{"" if a.modo == "ok" else "guasto"}"><h2>{a.nome}</h2>'
            f"<select aria-label=\"Stato di {a.nome}\" onchange=\"fetch('/guasto?chi={chi}&modo='+this.value,"
            f"{{method:'POST'}}).then(leggi)\">{scelte}</select>{fogli}</section>")
    return "".join(colonne)


INTERA = f"""<!doctype html><html lang="it"><meta charset="utf-8"><title>Locale finto</title>
<meta name="viewport" content="width=device-width"><style>{STILE}</style><h1>Locale finto: che cosa è uscito</h1>
<main></main><script>
let prima=''
async function leggi(){{
  const testo=await (await fetch('/fogli')).text()
  if(testo!==prima&&document.activeElement.tagName!=='SELECT'){{prima=testo;document.querySelector('main').innerHTML=testo}}
}}
document.addEventListener('change',()=>document.activeElement.blur())
leggi();setInterval(leggi,1000)
</script></html>"""


class Regia(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def rispondi(self, codice, corpo, tipo="application/json"):
        dati = (corpo if isinstance(corpo, str) else json.dumps(corpo)).encode()
        self.send_response(codice)
        self.send_header("Content-Type", f"{tipo}; charset=utf-8")
        self.send_header("Content-Length", str(len(dati)))
        self.end_headers()
        self.wfile.write(dati)

    def do_GET(self):
        with serratura:
            if self.path == "/stato":
                self.rispondi(200, {k: {"modo": a.modo, "fogli": a.fogli} for k, a in APPARECCHI.items()})
            elif self.path == "/fogli":
                self.rispondi(200, pagina(), "text/html")
            else:
                self.rispondi(200, INTERA, "text/html")

    def do_POST(self):
        indirizzo = urlparse(self.path)
        scelte = {k: v[0] for k, v in parse_qs(indirizzo.query).items()}
        with serratura:
            if indirizzo.path == "/azzera":
                for a in APPARECCHI.values():
                    a.imposta("ok")
                    a.azzera()
                return self.rispondi(200, {})
            if indirizzo.path == "/guasto" and scelte.get("chi") in APPARECCHI and scelte.get("modo") in MODI:
                APPARECCHI[scelte["chi"]].imposta(scelte["modo"])
                return self.rispondi(200, {})
        self.rispondi(400, {"errore": "chi o modo sconosciuti"})


if __name__ == "__main__":
    print("Locale finto: http://127.0.0.1:8059", flush=True)
    try:
        ThreadingHTTPServer(("127.0.0.1", 8059), Regia).serve_forever()
    except KeyboardInterrupt:
        sys.exit(0)
