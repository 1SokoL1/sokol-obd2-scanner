import '../adapters/diagnostic_adapter.dart';
import 'dtc_description_database.dart';
import 'dtc_parser.dart';

enum DtcStatus {
  confirmed,
  pending,
}

class DtcItem {
  const DtcItem({
    required this.code,
    required this.description,
    required this.status,
  });

  final String code;
  final String description;
  final DtcStatus status;
}

class DtcDetails {
  const DtcDetails({
    required this.code,
    required this.description,
    this.isPending = false,
  });

  final String code;
  final String description;
  final bool isPending;
}

class DtcScanResult {
  const DtcScanResult({this.items = const [], this.error});

  final List<DtcItem> items;
  final String? error;

  bool get hasError => error != null;
  bool get isEmpty => items.isEmpty && error == null;
}

/// Combines ELM327 commands, DTC parsing, and the offline Ukrainian code database.
class DtcService {
  DtcService(
    this.adapter, {
    DtcDescriptionDatabase? descriptionDatabase,
  }) : _descriptionDatabase =
           descriptionDatabase ?? DtcDescriptionDatabase();

  final DiagnosticAdapter adapter;
  final DtcDescriptionDatabase _descriptionDatabase;

  /// Reads the local descriptions once. A missing/broken asset does not stop scanning.
  Future<void> initDatabase() async {
    try {
      await _descriptionDatabase.load();
    } catch (_) {
      // Scanning remains available; descriptions fall back to generic hints.
    }
  }

  Future<String> getDescription(String code) async {
    final normalized = code.trim().toUpperCase();
    try {
      final description =
          await _descriptionDatabase.descriptionOrFallback(normalized);
      if (!description.startsWith('Опис для коду ')) return description;
    } catch (_) {
      // Use the generic classification below if the asset cannot be loaded.
    }

    if (normalized.startsWith('P1') || normalized.startsWith('P3')) {
      return 'Специфічний код виробника — потрібна детальна розшифровка';
    }
    if (normalized.startsWith('P0') || normalized.startsWith('P2')) {
      return 'Стандартний код несправності двигуна / трансмісії OBD-II';
    }
    if (normalized.startsWith('C')) {
      return 'Несправність шасі / гальмівної системи (ABS/ESP)';
    }
    if (normalized.startsWith('B')) {
      return 'Несправність кузовної електроніки (Airbag / комфорт)';
    }
    if (normalized.startsWith('U')) {
      return 'Помилка обміну даними між електронними блоками';
    }
    return 'Невідомий код несправності';
  }

  /// Reads confirmed (Mode 03) and pending (Mode 07) emissions-related DTCs.
  Future<DtcScanResult> readAllDtcs() async {
    await initDatabase();

    final raw03 = await adapter.sendCommand(
      '03',
      timeout: const Duration(seconds: 5),
    );
    final parsed03 = ObdDtcParser.parseMode03Response(raw03);
    if (!parsed03.isSuccess) {
      return DtcScanResult(error: parsed03.errorMessage);
    }

    final items = <DtcItem>[];
    for (final code in parsed03.codes) {
      items.add(DtcItem(
        code: code,
        description: await getDescription(code),
        status: DtcStatus.confirmed,
      ));
    }

    // Mode 07 is optional; older ECUs may respond with NO DATA.
    try {
      final raw07 = await adapter.sendCommand(
        '07',
        timeout: const Duration(seconds: 3),
      );
      final parsed07 = ObdDtcParser.parseMode07Response(raw07);
      if (parsed07.isSuccess) {
        for (final code in parsed07.codes) {
          if (items.any((item) => item.code == code)) continue;
          items.add(DtcItem(
            code: code,
            description: await getDescription(code),
            status: DtcStatus.pending,
          ));
        }
      }
    } catch (_) {
      // Unsupported Mode 07 or a timeout does not invalidate Mode 03 results.
    }

    return DtcScanResult(items: List.unmodifiable(items));
  }

  /// Synchronous-style API name for callers; loads the asset on first use.
  Future<String> describeCode(String code) => getDescription(code);

  /// Detailed view model: true means the code came from Mode 07.
  Future<List<DtcDetails>> readDetailedDtcs() async {
    final result = await readAllDtcs();
    if (result.hasError) {
      throw StateError(result.error!);
    }
    return List.unmodifiable(result.items.map((item) => DtcDetails(
      code: item.code,
      description: item.description,
      isPending: item.status == DtcStatus.pending,
    )));
  }

  /// Backwards-compatible Mode 03-only API.
  Future<DtcParseResult> readStoredCodes() async {
    final response = await adapter.sendCommand(
      '03',
      timeout: const Duration(seconds: 8),
    );
    return ObdDtcParser.parseMode03Response(response);
  }

  /// Clears emissions-related DTCs (Mode 04).
  /// The UI must obtain explicit user confirmation before calling this.
  Future<bool> clearDtcs() async {
    final response = await adapter.sendCommand(
      '04',
      timeout: const Duration(seconds: 5),
    );
    return ObdDtcParser.parseMode04Response(response);
  }

  Future<bool> clearStoredCodes() => clearDtcs();
}
