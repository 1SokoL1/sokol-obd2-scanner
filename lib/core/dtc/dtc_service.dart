import '../adapters/diagnostic_adapter.dart';
import 'dtc_parser.dart';

/// High-level Mode 03/04 operations over the serialized ELM command queue.
class DtcService {
  DtcService(this.adapter);

  final DiagnosticAdapter adapter;

  /// Reads emissions-related stored DTCs (Mode 03).
  /// A longer timeout allows K-Line initialization/search on older vehicles.
  Future<DtcParseResult> readStoredCodes() async {
    final response = await adapter.sendCommand(
      '03',
      timeout: const Duration(seconds: 8),
    );
    return ObdDtcParser.parseMode03Response(response);
  }

  /// Clears emissions-related diagnostic information (Mode 04).
  /// The caller must obtain explicit user confirmation before invoking this.
  Future<bool> clearStoredCodes() async {
    final response = await adapter.sendCommand(
      '04',
      timeout: const Duration(seconds: 8),
    );
    return ObdDtcParser.parseMode04Response(response);
  }
}
