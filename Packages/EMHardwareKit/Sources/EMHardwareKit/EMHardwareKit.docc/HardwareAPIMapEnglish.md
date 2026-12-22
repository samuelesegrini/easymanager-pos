# Hardware API Map English

A compact map of the public hardware API.

## Overview

Use this page when integrating a new package or driver with `EMHardwareKit`.

| Area | API | Purpose |
| --- | --- | --- |
| Routing | ``HardwareHub`` | Registers, resolves, and serializes configured devices. |
| Identity | ``HardwareDeviceID`` / ``HardwareEndpoint`` | Stable per-instance IDs and optional physical endpoints. |
| Capabilities | ``HardwareRole`` / ``HardwareCapability`` | Extensible descriptions of what a device can do. |
| Printing | ``PrintDevice`` / ``PrintDocument`` | Non-fiscal production prints and courtesy documents. |
| Payments | ``PaymentDevice`` / ``PaymentOutcome`` | Electronic payment requests and results. |
| Uncertain payments | ``PaymentInquiryDevice`` / ``PaymentRecord`` / ``HardwareHub/lastPayment(on:)`` | What happened to a payment whose answer was lost. |
| Cash drawer | ``CashDrawerDevice`` / ``HardwareHub/openCashDrawer()`` | Opens the drawer wired to a printer or fiscal register. |
| Scanning | ``ScanDevice`` | Barcode and QR sessions. |
| Customer display | ``CustomerDisplayDevice`` | Courtesy display beside the till. |
| Serialization | ``HardwareHub/print(_:department:)`` / ``HardwareHub/withPrintDevice(department:perform:)`` | Routed operations keep each device on its lane. |
| Diagnostics | ``HardwareDiagnosticSnapshot`` / ``HardwareStatus`` / ``HardwareIssue`` | Observed health and typed failures. |
| Readiness | ``HardwareReadiness`` / ``HardwareReadinessRequirement`` | Can this flow start? |

Fiscal devices, receipts, and the Italian transmission model live in `EMFiscalIT`. `Money` lives in `EMMoney`.

## Topics

- ``HardwareHub``
- ``HardwareDevice``
- ``PrintDevice``
- ``PaymentDevice``
- ``ScanDevice``
- ``CustomerDisplayDevice``
- ``HardwareIssue``
- ``HardwareStatus``
