/// Parses the supported Mode 01 PID bitmap returned by 0100, 0120, etc.
Set<String> parseSupportedPids(String rawResponse, {int baseOffset = 0x00}) {
  if (baseOffset < 0 || baseOffset > 0xE0 || baseOffset % 0x20 != 0) {
    return <String>{};
  }

  final clean = rawResponse
      .toUpperCase()
      .replaceAll(RegExp(r'[^0-9A-F]'), '');
  final header = '41${baseOffset.toRadixString(16).padLeft(2, '0').toUpperCase()}';
  final index = clean.indexOf(header);
  if (index < 0 || clean.length < index + header.length + 8) {
    return <String>{};
  }

  final maskHex = clean.substring(index + header.length, index + header.length + 8);
  final mask = int.tryParse(maskHex, radix: 16);
  if (mask == null) return <String>{};

  final supported = <String>{};
  for (var bit = 0; bit < 32; bit++) {
    if ((mask & (1 << (31 - bit))) != 0) {
      final pidNumber = baseOffset + bit + 1;
      supported.add('01${pidNumber.toRadixString(16).padLeft(2, '0').toUpperCase()}');
    }
  }
  return supported;
}

/// True when the ECU says the next 32-PID bitmap is available.
bool supportsNextPidRange(Set<String> supportedPids, {int baseOffset = 0x00}) {
  final nextPid = baseOffset + 0x20;
  final value = '01${nextPid.toRadixString(16).padLeft(2, '0').toUpperCase()}';
  return supportedPids.contains(value);
}
