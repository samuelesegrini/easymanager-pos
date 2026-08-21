# EMHardwareKit English

Brand-independent hardware contracts for EasyManager.

## Overview

`EMHardwareKit` defines the async, Sendable boundary between the app and physical devices: production printers, fiscal registers, payment devices, scanners, and diagnostics.

Use ``HardwareHub`` for routing and health checks, depend on capabilities instead of concrete brands, and map every driver failure to ``HardwareIssue``.

## Topics

- ``HardwareHub``
- ``PrintDevice``
- ``FiscalDevice``
- ``PaymentDevice``
- ``ScanDevice``
- ``HardwareIssue``
- ``PrintDocument``
- ``HardwareFiscalDocument``
- ``Money``
