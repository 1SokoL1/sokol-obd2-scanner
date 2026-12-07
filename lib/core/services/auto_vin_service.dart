import '../adapters/diagnostic_adapter.dart';

class DetectedVehicle {
  const DetectedVehicle({
    required this.vin,
    required this.make,
    required this.year,
    required this.batteryVoltage,
    this.vinSource = 'Не визначено',
  });

  final String vin;
  final String make;
  final int year;
  final double batteryVoltage;
  final String vinSource;
}

/// Перевіряє VIN з ECU та безпечно використовує збережений VIN профілю,
/// якщо ECU повернув лише фрагмент (наприклад, "WV") або заповнювачі.
class VinResolver {
  static final RegExp _validVinPattern = RegExp(r'^[A-HJ-NPR-Z0-9]{17}$');

  /// Розбирає відповідь Mode 09 PID 02. Неповний або невалідний VIN => null.
  static String? parseValidVinFromEcu(String rawResponse) {
    final clean = rawResponse
        .replaceAll(RegExp(r'[\\s>]'), '')
        .toUpperCase();

    if (clean.contains('NODATA') ||
        clean.contains('ERROR') ||
        clean.contains('UNABLETOCONNECT')) {
      return null;
    }

    // Прибираємо позитивні заголовки 49 02 01 ... 49 02 05.
    final hexPayload = clean.replaceAll(RegExp(r'49020[1-5]'), '');
    if (hexPayload.isEmpty || hexPayload.length.isOdd ||
        !RegExp(r'^[0-9A-F]+$').hasMatch(hexPayload)) {
      return null;
    }

    final asciiBuffer = StringBuffer();
    for (var i = 0; i + 2 <= hexPayload.length; i += 2) {
      final byteVal = int.tryParse(hexPayload.substring(i, i + 2), radix: 16);
      if (byteVal == null) continue;

      // Друковані ASCII-цифри та великі латинські літери.
      // 00, FF, пробіли та інші байти не стають частиною VIN.
      if ((byteVal >= 48 && byteVal <= 57) ||
          (byteVal >= 65 && byteVal <= 90)) {
        asciiBuffer.writeCharCode(byteVal);
      }
    }

    final candidate = asciiBuffer.toString();
    return _validVinPattern.hasMatch(candidate) ? candidate : null;
  }

  static bool isValidVin(String value) {
    final vin = value.trim().toUpperCase();
    return _validVinPattern.hasMatch(vin);
  }

  static ({String vin, String sourceLabel}) resolveFinalVin({
    required String rawEcu0902Response,
    required String? savedManualVin,
  }) {
    final ecuVin = parseValidVinFromEcu(rawEcu0902Response);
    if (ecuVin != null) {
      return (vin: ecuVin, sourceLabel: 'ECU (автоматично)');
    }

    final manual = savedManualVin?.trim().toUpperCase() ?? '';
    if (isValidVin(manual)) {
      return (vin: manual, sourceLabel: 'Профіль (вручну)');
    }

    return (vin: 'Не визначено', sourceLabel: 'Очікує введення');
  }
}

class AutoVinService {
  const AutoVinService(this.adapter);
  final DiagnosticAdapter adapter;

  Future<DetectedVehicle> identifyVehicle({String? savedManualVin}) async {
    var voltage = 0.0;
    try {
      voltage = await adapter.readBatteryVoltage();
    } catch (_) {}

    var rawEcuResponse = '';
    try {
      rawEcuResponse = await adapter.sendCommand('0902');
    } catch (_) {}

    var resolved = VinResolver.resolveFinalVin(
      rawEcu0902Response: rawEcuResponse,
      savedManualVin: savedManualVin,
    );

    // Додаткове читання UDS VIN, якщо Mode 09 повернув неповні дані.
    if (resolved.vin == 'Не визначено') {
      try {
        final udsResponse = await adapter.sendCommand('22F190');
        final udsVin = _parseUdsVin(udsResponse);
        if (udsVin != null) {
          resolved = (vin: udsVin, sourceLabel: 'ECU UDS (автоматично)');
        }
      } catch (_) {}
    }

    // Якщо ECU обома способами не дав повний VIN, зберігаємо ручний із профілю.
    if (resolved.vin == 'Не визначено' && VinResolver.isValidVin(savedManualVin ?? '')) {
      resolved = (
        vin: savedManualVin!.trim().toUpperCase(),
        sourceLabel: 'Профіль (вручну)',
      );
    }

    final vin = resolved.vin;
    return DetectedVehicle(
      vin: vin,
      make: VinResolver.isValidVin(vin) ? _decodeMake(vin) : 'Не визначено',
      year: VinResolver.isValidVin(vin) ? _decodeYear(vin) : 0,
      batteryVoltage: voltage,
      vinSource: resolved.sourceLabel,
    );
  }

  String? _parseUdsVin(String raw) {
    final clean = raw.replaceAll(RegExp(r'[\\s>]'), '').toUpperCase();
    if (clean.contains('NODATA') || clean.contains('ERROR')) return null;

    // Позитивна відповідь на ReadDataByIdentifier F190: 62F190 + VIN ASCII.
    final payload = clean.replaceAll('62F190', '');
    if (payload.isEmpty || payload.length.isOdd ||
        !RegExp(r'^[0-9A-F]+$').hasMatch(payload)) {
      return null;
    }

    final chars = StringBuffer();
    for (var i = 0; i + 2 <= payload.length; i += 2) {
      final byte = int.parse(payload.substring(i, i + 2), radix: 16);
      if ((byte >= 48 && byte <= 57) || (byte >= 65 && byte <= 90)) {
        chars.writeCharCode(byte);
      }
    }
    final candidate = chars.toString();
    return VinResolver.isValidVin(candidate) ? candidate : null;
  }

  String _decodeMake(String vin) {
    const map = {
      'WVW': 'Volkswagen', 'WV1': 'Volkswagen', 'WV2': 'Volkswagen', '3VW': 'Volkswagen',
      'WAU': 'Audi', 'WUA': 'Audi', 'TMB': 'Škoda', 'VSS': 'SEAT',
      'WBA': 'BMW', 'WBS': 'BMW', 'WDB': 'Mercedes-Benz', 'WDD': 'Mercedes-Benz',
      'JTD': 'Toyota', 'SB1': 'Toyota', 'WF0': 'Ford', '1FA': 'Ford', 'VF1': 'Renault',
    };
    final wmi = vin.substring(0, 3);
    return map[wmi] ?? 'Автомобіль ($wmi)';
  }

  int _decodeYear(String vin) {
    const map = {
      'Y': 2000, '1': 2001, '2': 2002, '3': 2003, '4': 2004, '5': 2005,
      '6': 2006, '7': 2007, '8': 2008, '9': 2009, 'A': 2010, 'B': 2011,
      'C': 2012, 'D': 2013, 'E': 2014, 'F': 2015, 'G': 2016, 'H': 2017,
      'J': 2018, 'K': 2019, 'L': 2020, 'M': 2021, 'N': 2022, 'P': 2023,
      'R': 2024, 'S': 2025, 'T': 2026,
    };
    return map[vin[9]] ?? 0;
  }
}
