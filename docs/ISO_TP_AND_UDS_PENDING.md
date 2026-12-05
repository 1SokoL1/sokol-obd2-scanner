# ISO-TP and UDS pending response handling

## ISO-TP reassembly

`lib/core/iso_tp_reassembler.dart` accepts raw CAN frames with a CAN identifier and data bytes. It supports Single Frame, 12-bit First Frame lengths, Consecutive Frames, sequence rollover, CAN-ID consistency and bounded payload sizes. It returns the complete UDS/KWP payload only after the declared byte count has arrived. The included Flow Control frame builder creates Continue-To-Send (`30 BS STmin`); the caller must transmit it using a raw-CAN-capable transport.

**ELM327 note:** many ELM327 adapters perform ISO-TP segmentation/reassembly and Flow Control internally when using formatted OBD/ISO-TP mode. Do not feed already-reassembled ELM text responses into this raw-frame parser. The adapter transport must explicitly declare whether it returns raw CAN frames or complete payloads. Cheap clones vary and may not support the required addressing/flow-control behavior.

## UDS ResponsePending

`UdsPendingResponseHandler` recognizes `7F <SID> 78` and waits for subsequent ECU responses until a final response arrives or the 60-second default deadline expires. It does not resend the original request. A transport callback must deliver later ECU frames/messages; if the ELM adapter closes the response with a prompt and cannot deliver unsolicited follow-up data, a transport-specific receive implementation is still required. The Script Runner must not convert ResponsePending into success.

## Script catalog

Fifteen JSON templates are stored under `assets/scripts/` and indexed by `assets/scripts/catalog.json`. They are all disabled and unverified until exact vehicle profile, ECU identity, protocol, addresses, and post-condition checks are validated. These are catalog templates, not fifteen ready-to-run procedures.

## Validation

Unit tests cover Single Frame, multi-frame assembly, sequence errors and repeated ResponsePending. Run `flutter test` and `flutter analyze` in a Flutter environment. These tests have not been run by this commit operation.
