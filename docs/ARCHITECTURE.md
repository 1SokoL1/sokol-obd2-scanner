# SOKOL layered diagnostic architecture

```text
SOKOL UI — Service Catalog
        ↓
Compatibility Validator + Vehicle Profile + ECU Discovery
        ↓
JSON Script Runner
        ↓
Protocol Layer — UDS (ISO 14229) / KWP2000 (ISO 14230)
        ↓
Transport Layer — ELM327 Wi-Fi TCP → CAN / K-Line
```

## Layer responsibilities

1. **UI/catalog:** lists procedures, displays compatibility status, obtains explicit confirmations.
2. **Vehicle Profile / ECU Discovery:** gathers VIN (Mode 09 PID 02 where supported), make/model/year, ECU identification (UDS ReadDataByIdentifier only where supported), discovered modules, protocol and addressing. Unknown values remain unknown.
3. **Compatibility Validator:** fail-closed checks make/year, exact profile, ECU identity/part number, protocol, bus and script verification status. VIN alone is not proof of support.
4. **JSON Script Runner:** executes typed steps in sequence, validates positive and negative responses, aborts on timeout/rejection/unexpected response. Does not implement vehicle-specific procedures in UI code.
5. **Protocol layer:** handles UDS/KWP services, addressing and transport framing. UDS payloads must not be sent as if every ELM adapter accepts raw ISO-TP frames; multi-frame ISO-TP support is required where applicable.
6. **Transport layer:** owns socket connection, ELM initialization, command queue, prompt handling, timeouts and adapter errors. Current MVP is ELM327 Wi-Fi TCP; CAN/K-Line capabilities depend on adapter and vehicle wiring.

## Current catalog seed

`assets/scripts/` includes two illustrative catalog entries: Oil Reset VAG CAN (2008–2024) and throttle adaptation K-Line (1998–2007). Both are deliberately `enabled=false` and `verified=false`; ECU headers and write commands are null/omitted until verified for a specific ECU. For the user's Golf IV (2004), the Oil Reset sample is out of its declared year range. Throttle adaptation remains unavailable until exact ECU identity, protocol and factory procedure are confirmed.

## Safety requirements

- Never infer ECU addresses from make/model alone.
- Do not treat `714`, `77E`, `2E 05 00 00` or `31 3C 00` as universal VAG values.
- Security Access algorithms must not be guessed or generalized.
- High-risk procedures require explicit confirmation, precondition checks and stable vehicle power.
- A command being transmitted is not proof of success; require a positive ECU response and post-condition verification where possible.
- Do not enable a script until reviewed and tested against the exact ECU software/hardware variant.
