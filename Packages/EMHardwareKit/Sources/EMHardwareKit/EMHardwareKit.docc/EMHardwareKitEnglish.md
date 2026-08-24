# EMHardwareKit English

Brand-independent device contracts for restaurant hardware.

## Overview

`EMHardwareKit` defines the async, `Sendable` boundary between an app and physical devices: production printers, payment terminals, scanners, and customer displays.

Three properties are worth knowing before you write a driver.

**No default answers a question the device should answer.** ``HardwareDevice/status()`` and ``HardwareDevice/id`` are requirements without defaults. A driver that cannot report its own state fails to compile rather than reporting `.ready` forever — which is exactly what this package used to do, in production, for every printer in the building.

**One command at a time, per device.** ``HardwareHub`` queues commands by ``HardwareDeviceID``. Two prints to the same printer never interleave; two prints to different printers stay parallel. Use ``HardwareHub/withPrintDevice(department:perform:)`` when an operation spans several commands.

**No retries.** A `notReachable` after a POST does not tell you whether the device executed the command. Retrying is how you print the same document twice. The caller — who knows what was being printed — decides.

Roles and capabilities are extensible values for configuration and diagnostics.
Routed operations remain explicit public APIs so a new device category cannot
bypass per-device serialization. Italian fiscal devices live in `EMFiscalIT`;
`Money` lives in `EMMoney`.

## Topics

- ``HardwareHub``
- ``HardwareDevice``
- ``PrintDevice``
- ``PaymentDevice``
- ``ScanDevice``
- ``CustomerDisplayDevice``
- ``HardwareIssue``
- ``PrintDocument``
