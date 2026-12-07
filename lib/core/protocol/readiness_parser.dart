/// OBD-II Mode 01 PID 01 readiness and MIL status.
class ReadinessStatus {
  const ReadinessStatus({
    required this.milOn,
    required this.storedDtcCount,
    required this.rawA,
    required this.supportedMonitorByteB,
    required this.incompleteMonitorByteC,
  });

  final bool milOn;
  final int storedDtcCount;
  final int rawA;
  final int supportedMonitorByteB;
  final int incompleteMonitorByteC;
}

/// Parses a positive 41 01 response. The first data byte A contains MIL/count;
/// B and C carry monitor availability/completion bits.
ReadinessStatus? parseReadinessPid0101(String rawResponse) {
  final upper = rawResponse.toUpperCase();
  if (RegExp(r'NO DATA|UNABLE TO CONNECT|STOPPED|ERROR|\?').hasMatch(upper)) {
    return null;
  }

  final clean = upper.replaceAll(RegExp(r'[^0-9A-F]'), '');
  final index = clean.indexOf('4101');
  if (index < 0) return null;

  final payload = clean.substring(index + 4);
  if (payload.length < 6) return null;
  final a = int.tryParse(payload.substring(0, 2), radix: 16);
  final b = int.tryParse(payload.substring(2, 4), radix: 16);
  final c = int.tryParse(payload.substring(4, 6), radix: 16);
  if (a == null || b == null || c == null) return null;

  return ReadinessStatus(
    milOn: (a & 0x80) != 0,
    storedDtcCount: a & 0x7F,
    rawA: a,
    supportedMonitorByteB: b,
    incompleteMonitorByteC: c,
  );
}
