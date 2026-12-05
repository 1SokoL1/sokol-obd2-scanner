# SOKOL OBD2 Scanner — MVP plan

## Stage 1: ELM327 terminal
- Connect to an ELM327 Wi-Fi adapter over TCP.
- Allow manual commands and quick buttons for ATZ and 010C.
- Display raw TX/RX traffic.
- The adapter Wi-Fi network must be joined manually in the phone's system settings.
- IP address and TCP port are configurable because ELM327 clones vary.

## Stage 2: command transport and parser
- Introduce a single-command queue.
- Send the next command only after the ELM prompt character `>` is received.
- Add timeout, cancellation, and disconnect handling.
- Parse ELM status responses and OBD-II payloads separately.

## Stage 3: diagnostic UI and local DTC database
- Add read/clear generic powertrain DTCs (Mode 03 / Mode 04).
- Add supported live PIDs and a dashboard.
- Store DTC descriptions locally.
- Clearly label unsupported vehicle-specific modules and commands.

## Initial hardware profile
- Adapter: ELM327 Wi-Fi clone, exact model unknown.
- Observed Wi-Fi SSID: WIFLOBDII.
- Initial target vehicle: Volkswagen Golf IV 1.9 TDI PD, 2004.

## Important limitations
A generic ELM327 adapter normally provides generic OBD-II access. It does not guarantee access to VAG-specific modules such as ABS, SRS, immobilizer, or coding/adaptations. Those require compatible hardware and vehicle-specific protocols.

## First hardware test
1. Join the adapter's Wi-Fi network in iOS/Android settings.
2. Confirm the adapter's actual IP address and TCP port from its manual or a known-good diagnostic app.
3. Enter those values in the terminal screen and connect.
4. Send `ATZ`; expect an adapter identification/reset response ending in `>`.
5. Send `010C`; with ignition on and engine running, expect an OBD response such as `41 0C A B` (or a negative/no-data response if unsupported).
