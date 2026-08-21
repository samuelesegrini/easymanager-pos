# Hardware API Map English

A compact map of the public hardware API.

## Overview

Use this page when integrating a new package or driver with `EMHardwareKit`.

| Area | API | Purpose |
| --- | --- | --- |
| Routing | ``HardwareHub`` | Registers and resolves configured devices. |
| Identity | ``HardwareDeviceID`` / ``HardwareEndpoint`` | Stable IDs and optional physical endpoints. |
| Capabilities | ``HardwareRole`` / ``HardwareCapability`` | Describes what a device can do. |
| Printing | ``PrintDevice`` / ``PrintDocument`` | Non-fiscal production prints and courtesy documents. |
| Fiscal | ``FiscalDevice`` / ``HardwareFiscalDocument`` | Fiscal sales, refunds, closes, and transmission checks. |
| Payments | ``PaymentDevice`` / ``PaymentOutcome`` | Electronic payment requests and results. |
| Scanning | ``ScanDevice`` | Barcode and QR streams. |
| Diagnostics | ``HardwareDiagnosticSnapshot`` / ``HardwareIssue`` | Admin health checks and typed failures. |
| Money | ``Money`` | Integer cents and stable formatting. |

## Topics

- ``HardwareHub``
- ``HardwareDevice``
- ``PrintDevice``
- ``FiscalDevice``
- ``PaymentDevice``
- ``ScanDevice``
- ``HardwareIssue``
- ``Money``
