/// OBD-II Mode 03/07/04 response parser for ELM327 adapters.
class DtcParseResult {
  const DtcParseResult({
    this.codes = const [],
    this.errorMessage,
    this.isSuccess = true,
  });

  final List<String> codes;
  final String? errorMessage;
  final bool isSuccess;
}

class ObdDtcParser {
  static const _errorTokens = <String>[
    'UNABLETOCONNECT', 'NODATAERROR', 'CANERROR', 'BUSERROR', 'ERROR', 'STOPPED',
  ];

  /// Parses stored DTCs returned by OBD-II Mode 03 (positive response 43).
  static DtcParseResult parseMode03Response(String rawResponse) =>
      _parseModeResponse(rawResponse, '43', '03');

  /// Parses pending DTCs returned by OBD-II Mode 07 (positive response 47).
  static DtcParseResult parseMode07Response(String rawResponse) =>
      _parseModeResponse(rawResponse, '47', '07');

  static DtcParseResult _parseModeResponse(
    String rawResponse,
    String positiveService,
    String requestedMode,
  ) {
    final cleaned = _cleanResponse(rawResponse);
    if (cleaned.isEmpty || cleaned.contains('NODATA')) {
      return const DtcParseResult();
    }
    final error = _findError(cleaned);
    if (error != null) {
      return DtcParseResult(
        isSuccess: false,
        errorMessage: 'Помилка зв’язку з ECU ($error): $rawResponse',
      );
    }

    final frames = _extractModeFrames(rawResponse, positiveService);
    if (frames.isEmpty) {
      return DtcParseResult(
        isSuccess: false,
        errorMessage: 'Не знайдено позитивної відповіді $positiveService на команду $requestedMode: $rawResponse',
      );
    }

    final codes = <String>[];
    for (final frame in frames) {
      var payload = frame;
      // Some K-Line ELM responses include one trailing checksum byte.
      if (payload.length % 4 == 2) {
        payload = payload.substring(0, payload.length - 2);
      }
      final completeLength = payload.length - (payload.length % 4);
      for (var i = 0; i < completeLength; i += 4) {
        final pair = payload.substring(i, i + 4);
        if (pair == '0000') continue;
        final code = _decodeTwoBytesToDtc(pair);
        if (code != null && !codes.contains(code)) codes.add(code);
      }
    }
    return DtcParseResult(codes: List.unmodifiable(codes));
  }

  /// Parses Mode 04. Success requires a positive response service byte 44.
  static bool parseMode04Response(String rawResponse) {
    final cleaned = _cleanResponse(rawResponse);
    if (_findError(cleaned) != null || cleaned.contains('NODATA')) {
      return false;
    }
    return _extractModeFrames(rawResponse, '44').isNotEmpty;
  }

  static String? _decodeTwoBytesToDtc(String hex4) {
    if (hex4.length != 4 || !RegExp(r'^[0-9A-F]{4}$').hasMatch(hex4)) {
      return null;
    }
    final firstByte = int.tryParse(hex4.substring(0, 2), radix: 16);
    if (firstByte == null) return null;
    const systems = ['P', 'C', 'B', 'U'];
    final system = systems[(firstByte & 0xC0) >> 6];
    final firstDigit = (firstByte & 0x30) >> 4;
    final secondDigit = (firstByte & 0x0F).toRadixString(16).toUpperCase();
    return '$system$firstDigit$secondDigit${hex4.substring(2)}';
  }

  static String _cleanResponse(String raw) =>
      raw.toUpperCase().replaceAll(RegExp(r'\\s+|>'), '');

  static String? _findError(String cleaned) {
    for (final token in _errorTokens) {
      if (cleaned.contains(token)) return token;
    }
    return null;
  }

  /// Extracts payloads after a positive service byte, ignoring K-Line headers.
  static List<String> _extractModeFrames(String raw, String service) {
    final frames = <String>[];
    for (final line in raw.toUpperCase().split(RegExp(r'[\\r\\n]+'))) {
      final compact = line.replaceAll(RegExp(r'[^0-9A-F]'), '');
      if (compact.isEmpty) continue;
      final index = compact.indexOf(service);
      if (index >= 0 && index <= 6) frames.add(compact.substring(index + service.length));
    }
    if (frames.isEmpty) {
      final compact = raw.toUpperCase().replaceAll(RegExp(r'[^0-9A-F]'), '');
      final index = compact.indexOf(service);
      if (index >= 0 && index <= 6) frames.add(compact.substring(index + service.length));
    }
    return frames;
  }
}
