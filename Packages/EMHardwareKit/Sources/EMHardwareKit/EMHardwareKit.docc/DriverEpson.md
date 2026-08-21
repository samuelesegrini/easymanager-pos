# Guida driver Epson

Come i driver `EMEpsonEPOS` devono conformarsi ai contratti di `EMHardwareKit`.

## Panoramica

`EMEpsonEPOS` e' il primo consumer concreto della nuova API hardware. Espone `EpsonPrintDevice` per stampanti TM e `EpsonFiscalDevice` per registratori telematici Epson.

> Important: Il package Epson traduce XML e HTTP; non decide policy di checkout, sospesi o capability UI. Quelle regole restano nei package applicativi.

## Stampa

`EpsonPrintDevice` riceve ``PrintDocument`` e lo serializza nel dialetto ePOS-Print. Errori di carta, coperchio, endpoint e risposta malformata diventano ``HardwareIssue``.

## Fiscalita

`EpsonFiscalDevice` riceve ``FiscalReceipt`` e ``FiscalRefund``. Se il dispositivo non restituisce il numero fiscale, il driver fallisce invece di restituire un esito fittizio.

## Diagnostica

I driver Epson devono implementare health check non distruttivi: niente avanzamento carta inutile, niente documento fiscale emesso durante un controllo stato.

## Topics

- ``PrintDevice``
- ``FiscalDevice``
- ``PrintDocument``
- ``FiscalReceipt``
- ``FiscalRefund``
- ``HardwareIssue``
