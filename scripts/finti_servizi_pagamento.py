#!/usr/bin/env python3
"""SumUp, Stripe e Satispay finti, per `check_pagamenti_online.sh`.

Parlano come la documentazione pubblica dei tre servizi. Come finisce un
pagamento lo decidono gli ultimi due centesimi dell'importo:

  00 riesce    01 rifiutato    02 rifiutato prima di partire
  03 errore 500 all'invio    04 resta in attesa finché non si annulla
  05 riesce proprio mentre si annulla
"""
import base64
import hashlib
import json
import subprocess
import sys
import tempfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

PORTA, CHIAVE_PUBBLICA = int(sys.argv[1]), sys.argv[2]
pagamenti = {}  # riferimento -> {"cents", "stato", "letture"}


def nuovo(cents):
    riferimento = f"rif_{len(pagamenti) + 1}_{cents}"
    pagamenti[riferimento] = {"cents": cents, "stato": "attesa", "letture": 0}
    return riferimento


def leggi(riferimento):
    p = pagamenti[riferimento]
    p["letture"] += 1
    # Il primo sguardo trova sempre il cliente che cerca la carta.
    if p["stato"] == "attesa" and p["letture"] > 1:
        p["stato"] = {0: "ok", 1: "no"}.get(p["cents"] % 100, "attesa")
    return p


def annulla(riferimento):
    p = pagamenti[riferimento]
    if p["stato"] == "attesa":
        p["stato"] = "ok" if p["cents"] % 100 == 5 else "annullato"
    return p


class Servizio(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def rispondi(self, codice, corpo=None):
        dati = json.dumps(corpo or {}).encode()
        self.send_response(codice)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(dati)))
        self.end_headers()
        self.wfile.write(dati)

    def gestisci(self):
        self.corpo = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        percorso = urlparse(self.path)
        pezzi = percorso.path.strip("/").split("/")
        domanda = parse_qs(percorso.query)
        if pezzi[0] in ("v0.1", "v2.1"):
            return self.sumup(pezzi, domanda)
        if pezzi[0] == "v1":
            return self.stripe(pezzi)
        if pezzi[0] == "g_business":
            return self.satispay(pezzi)
        self.rispondi(404)

    do_GET = do_POST = do_PUT = gestisci

    def sumup(self, pezzi, domanda):
        if self.headers.get("Authorization") != "Bearer sumup-prova":
            return self.rispondi(401, {"detail": "chiave sbagliata"})
        if pezzi[-1] == "transactions":
            p = leggi(domanda["client_transaction_id"][0])
            stato = {"ok": "SUCCESSFUL", "no": "FAILED"}.get(p["stato"])
            if not stato:
                return self.rispondi(404, {"detail": "not found"})
            return self.rispondi(200, {"status": stato, "transaction_code": "TX" + str(p["cents"])})
        if pezzi[-1] == "status":
            fermo = not any(p["stato"] == "attesa" for p in pagamenti.values())
            return self.rispondi(200, {"data": {
                "status": "ONLINE", "state": "IDLE" if fermo else "WAITING_FOR_CARD"}})
        if pezzi[-1] == "terminate":
            for riferimento in pagamenti:
                annulla(riferimento)
            return self.rispondi(202)
        if pezzi[-1] == "readers":
            if self.command == "POST":
                corpo = json.loads(self.corpo)
                return self.rispondi(201, {"id": "rdr_nuovo", "name": corpo["name"]})
            return self.rispondi(200, {"items": [{"id": "rdr_1", "name": "Solo cassa"}]})
        totale = json.loads(self.corpo)["total_amount"]
        assert totale["currency"] == "EUR" and totale["minor_unit"] == 2, totale
        if totale["value"] % 100 == 2:
            return self.rispondi(422, {"detail": "reader offline"})
        if totale["value"] % 100 == 3:
            return self.rispondi(500)
        self.rispondi(201, {"data": {"client_transaction_id": nuovo(totale["value"])}})

    def stripe(self, pezzi):
        if self.headers.get("Authorization") != "Bearer sk_test_prova":
            return self.rispondi(401, {"error": {"message": "chiave sbagliata"}})
        campi = {k: v[0] for k, v in parse_qs(self.corpo.decode()).items()}
        if pezzi[1] == "payment_intents":
            if len(pezzi) == 2:
                assert campi["currency"] == "eur" and self.headers.get("Idempotency-Key"), campi
                return self.rispondi(200, {"id": nuovo(int(campi["amount"]))})
            p = pagamenti[pezzi[2]]
            if pezzi[-1] == "cancel":
                if p["stato"] == "ok" or (p["cents"] % 100 == 5 and annulla(pezzi[2])):
                    return self.rispondi(400, {"error": {"message": "already succeeded"}})
                p["stato"] = "annullato"
            stato = {"ok": "succeeded", "annullato": "canceled"}
            return self.rispondi(200, {"status": stato.get(p["stato"], "requires_payment_method")})
        if pezzi[-1] == "process_payment_intent":
            cents = pagamenti[campi["payment_intent"]]["cents"] % 100
            if cents == 2:
                return self.rispondi(400, {"error": {"message": "reader offline"}})
            if cents == 3:
                # Il lettore ha incassato e la risposta si è persa.
                pagamenti[campi["payment_intent"]]["stato"] = "ok"
                return self.rispondi(500)
            Servizio.ultimo = campi["payment_intent"]
            return self.rispondi(200, {})
        if pezzi[-1] == "cancel_action":
            return self.rispondi(200, {})
        if pezzi[-1] == "readers":
            return self.rispondi(200, {"data": [{"id": "tmr_1", "label": "S700 cassa"}]})
        p = leggi(Servizio.ultimo) if Servizio.ultimo else {"stato": "attesa"}
        azione = {"status": "failed" if p["stato"] == "no" else "in_progress",
                  "failure_message": "Fondi insufficienti",
                  "process_payment_intent": {"payment_intent": Servizio.ultimo}}
        self.rispondi(200, {"status": "online", "action": azione})

    ultimo = None

    def satispay(self, pezzi):
        if not self.firma_valida():
            return self.rispondi(401, {"message": "firma non valida"})
        if len(pezzi) == 4:
            p = annulla(pezzi[3]) if self.command == "PUT" else leggi(pezzi[3])
            if self.command == "PUT":
                assert json.loads(self.corpo) == {"action": "CANCEL"}, self.corpo
            stato = {"ok": "ACCEPTED", "annullato": "CANCELED", "no": "CANCELED"}
            return self.rispondi(200, {"status": stato.get(p["stato"], "PENDING")})
        if self.command == "GET":
            return self.rispondi(200, {"data": []})
        corpo = json.loads(self.corpo)
        assert corpo["flow"] == "MATCH_CODE" and self.headers.get("Idempotency-Key"), corpo
        if corpo["amount_unit"] % 100 == 2:
            return self.rispondi(403, {"message": "shop not enabled"})
        if corpo["amount_unit"] % 100 == 3:
            return self.rispondi(500)
        riferimento = nuovo(corpo["amount_unit"])
        self.rispondi(200, {"id": riferimento, "code_identifier": "S6Y-PAY--" + riferimento})

    def firma_valida(self):
        digest = "SHA-256=" + base64.b64encode(hashlib.sha256(self.corpo).digest()).decode()
        autorizzazione = self.headers.get("Authorization") or ""
        if 'keyId="chiave-prova"' not in autorizzazione or self.headers.get("Digest") != digest:
            return False
        testo = "\n".join([
            f"(request-target): {self.command.lower()} {self.path}",
            f"host: {self.headers['Host']}", f"date: {self.headers['Date']}", f"digest: {digest}"])
        with tempfile.NamedTemporaryFile() as firma:
            firma.write(base64.b64decode(autorizzazione.split('signature="')[1].rstrip('"')))
            firma.flush()
            return subprocess.run(
                ["openssl", "dgst", "-sha256", "-verify", CHIAVE_PUBBLICA, "-signature", firma.name],
                input=testo.encode(), capture_output=True).returncode == 0


ThreadingHTTPServer(("0.0.0.0", PORTA), Servizio).serve_forever()
