import '../adapters/diagnostic_adapter.dart';
import '../protocol/supported_pid_parser.dart';

class EcuIdentification {
  const EcuIdentification({
    required this.supportedPids,
    this.supportedPidBitmapValid = false,
    this.vin,
    this.calibrationIds = const [],
    this.cvns = const [],
    this.ecuNames = const [],
    this.notes = const [],
  });

  final Set<String> supportedPids;
  final bool supportedPidBitmapValid;
  final String? vin;
  final List<String> calibrationIds;
  final List<String> cvns;
  final List<String> ecuNames;
  final List<String> notes;

  bool get hasMode09Data =>
      calibrationIds.isNotEmpty || cvns.isNotEmpty || ecuNames.isNotEmpty;
}

/// Reads standard OBD identity and capability data from the engine ECU.
/// Missing Mode 09 services are informational and never fail the connection.
class EcuIdentificationService {
  EcuIdentificationService(this.adapter);

  final DiagnosticAdapter adapter;

  Future<EcuIdentification> identify() async {
    final notes = <String>[];
    final supported = <String>{};

    final response0100 = await _safeCommand('0100', notes);
    final baseMask = parseSupportedPids(response0100, baseOffset: 0x00);
    final bitmapValid = baseMask.isNotEmpty || _hasValidBitmap(response0100, 0x00);
    supported.addAll(baseMask);
    if (!bitmapValid) {
      notes.add('ЕБУ не повернув коректну маску PID 0100. Фільтрація за PID не застосовується.');
    }

    if (bitmapValid && supportsNextPidRange(supported, baseOffset: 0x00)) {
      final response0120 = await _safeCommand('0120', notes);
      supported.addAll(parseSupportedPids(response0120, baseOffset: 0x20));
    }

    final vinRaw = await _safeCommand('0902', notes);
    final calidRaw = await _safeCommand('0904', notes);
    final cvnRaw = await _safeCommand('0906', notes);
    final nameRaw = await _safeCommand('090A', notes);

    return EcuIdentification(
      supportedPids: Set.unmodifiable(supported),
      supportedPidBitmapValid: bitmapValid,
      vin: _parseMode09Vin(vinRaw),
      calibrationIds: _parseMode09Ascii(calidRaw, 0x04, recordBytes: 16),
      cvns: _parseCvns(cvnRaw),
      ecuNames: _parseMode09Ascii(nameRaw, 0x0A),
      notes: List.unmodifiable(notes),
    );
  }

  Future<String> _safeCommand(String command, List<String> notes) async {
    try {
      final response = await adapter.sendCommand(
        command,
        timeout: const Duration(seconds: 6),
      );
      final upper = response.toUpperCase();
      if (upper.contains('NO DATA') || upper.contains('UNABLE TO CONNECT') ||
          upper.contains('ERROR') || upper.contains('?')) {
        notes.add('$command: ЕБУ не підтримує або не надав відповідь.');
        return '';
      }
      return response;
    } catch (error) {
      notes.add('$command: $error');
      return '';
    }
  }

  bool _hasValidBitmap(String raw, int baseOffset) {
    final clean = raw.toUpperCase().replaceAll(RegExp(r'[^0-9A-F]'), '');
    final marker = '41${baseOffset.toRadixString(16).padLeft(2, '0').toUpperCase()}';
    final index = clean.indexOf(marker);
    return index >= 0 && clean.length >= index + marker.length + 8 &&
        int.tryParse(clean.substring(index + marker.length, index + marker.length + 8), radix: 16) != null;
  }

  String? _parseMode09Vin(String raw) {
    final payload = _payload(raw, 0x02);
    if (payload.length < 36) return null;
    final count = int.tryParse(payload.substring(0, 2), radix: 16);
    if (count == null || count < 1) return null;
    final data = payload.substring(2);
    final decoded = _decodeAscii(data);
    final match = RegExp(r'[A-HJ-NPR-Z0-9]{17}').firstMatch(decoded);
    return match?.group(0);
  }

  String _payload(String raw, int pid) {
    final clean = raw.toUpperCase().replaceAll(RegExp(r'[^0-9A-F]'), '');
    final marker = '49${pid.toRadixString(16).padLeft(2, '0').toUpperCase()}';
    final index = clean.indexOf(marker);
    return index < 0 ? '' : clean.substring(index + marker.length);
  }

  List<String> _parseMode09Ascii(String raw, int pid, {int? recordBytes}) {
    final payload = _payload(raw, pid);
    if (payload.length < 2) return const [];
    final count = int.tryParse(payload.substring(0, 2), radix: 16);
    if (count == null || count == 0) return const [];

    final data = payload.substring(2);
    if (recordBytes != null) {
      final values = <String>[];
      for (var i = 0; i < count && (i + 1) * recordBytes * 2 <= data.length; i++) {
        final record = data.substring(i * recordBytes * 2, (i + 1) * recordBytes * 2);
        final decoded = _decodeAscii(record).trim();
        if (decoded.isNotEmpty) values.add(decoded);
      }
      return values;
    }

    final decoded = _decodeAscii(data).replaceAll(RegExp(r'[\x00-\x1F]+'), ' ').trim();
    return decoded.isEmpty ? const [] : [decoded];
  }

  List<String> _parseCvns(String raw) {
    final payload = _payload(raw, 0x06);
    if (payload.length < 2) return const [];
    final count = int.tryParse(payload.substring(0, 2), radix: 16);
    if (count == null || count == 0) return const [];
    final data = payload.substring(2);
    final values = <String>[];
    for (var i = 0; i < count && (i + 1) * 8 <= data.length; i++) {
      values.add(data.substring(i * 8, (i + 1) * 8).toUpperCase());
    }
    return values;
  }

  String _decodeAscii(String hex) {
    final output = StringBuffer();
    for (var i = 0; i + 1 < hex.length; i += 2) {
      final byte = int.tryParse(hex.substring(i, i + 2), radix: 16);
      if (byte == null) continue;
      if (byte >= 0x20 && byte <= 0x7E) output.writeCharCode(byte);
    }
    return output.toString();
  }
}
