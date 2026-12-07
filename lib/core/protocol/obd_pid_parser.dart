/// Decodes standard OBD-II Mode 01 responses. Returns null for errors,
/// unsupported PIDs, truncated frames, and responses without the expected SID/PID.
double? parseObdPid(String pid, String rawResponse) {
  final normalizedPid = pid.toUpperCase();
  if (!RegExp(r'^01[0-9A-F]{2}$').hasMatch(normalizedPid)) return null;

  final upper = rawResponse.toUpperCase();
  if (RegExp(r'NO DATA|UNABLE TO CONNECT|STOPPED|ERROR|\?').hasMatch(upper)) {
    return null;
  }

  final withoutStatus = upper
      .replaceAll(RegExp(r'SEARCHING\.{0,3}'), '')
      .replaceAll('>', '');
  final clean = withoutStatus.replaceAll(RegExp(r'[^0-9A-F]'), '');
  final expectedHeader = '41${normalizedPid.substring(2)}';
  final idx = clean.indexOf(expectedHeader);
  if (idx < 0) return null;

  final dataHex = clean.substring(idx + expectedHeader.length);
  const requiredBytes = <String, int>{
    '010C': 2, '010D': 1, '0105': 1, '010B': 1, '0142': 2,
    '0110': 2, '010F': 1, '0111': 1, '0106': 1, '0107': 1,
  };
  final count = requiredBytes[normalizedPid];
  if (count == null || dataHex.length < count * 2) return null;

  final bytes = <int>[];
  for (var i = 0; i < count * 2; i += 2) {
    final byte = int.tryParse(dataHex.substring(i, i + 2), radix: 16);
    if (byte == null) return null;
    bytes.add(byte);
  }

  return switch (normalizedPid) {
    '010C' => (bytes[0] * 256 + bytes[1]) / 4.0,
    '010D' => bytes[0].toDouble(),
    '010B' => bytes[0].toDouble(),
    '0105' || '010F' => (bytes[0] - 40).toDouble(),
    '0110' => (bytes[0] * 256 + bytes[1]) / 100.0,
    '0111' => bytes[0] * 100 / 255.0,
    '0106' || '0107' => (bytes[0] - 128) * 100 / 128.0,
    '0142' => (bytes[0] * 256 + bytes[1]) / 1000.0,
    _ => null,
  };
}
