import '../adapters/diagnostic_adapter.dart';

class DetectedVehicle {
  const DetectedVehicle({required this.vin, required this.make, required this.year, required this.batteryVoltage});
  final String vin;
  final String make;
  final int year;
  final double batteryVoltage;
}

class AutoVinService {
  const AutoVinService(this.adapter);
  final DiagnosticAdapter adapter;

  Future<DetectedVehicle> identifyVehicle() async {
    var voltage = 0.0;
    try { voltage = await adapter.readBatteryVoltage(); } catch (_) {}
    var vin = '';
    try {
      vin = _parseVin(await adapter.sendCommand('0902'));
    } catch (_) {}
    if (vin.length != 17) {
      try { vin = _parseVin(await adapter.sendCommand('22F190')); } catch (_) {}
    }
    return DetectedVehicle(
      vin: vin,
      make: vin.length == 17 ? _decodeMake(vin) : 'Не визначено',
      year: vin.length == 17 ? _decodeYear(vin) : 0,
      batteryVoltage: voltage,
    );
  }

  String _parseVin(String raw) {
    final bytes = RegExp(r'[0-9A-Fa-f]{2}').allMatches(raw)
        .map((m) => int.parse(m.group(0)!, radix: 16));
    final chars = StringBuffer();
    for (final b in bytes) {
      if ((b >= 48 && b <= 57) || (b >= 65 && b <= 90)) chars.writeCharCode(b);
    }
    return RegExp(r'[A-HJ-NPR-Z0-9]{17}').firstMatch(chars.toString())?.group(0) ?? '';
  }

  String _decodeMake(String vin) {
    const map = {
      'WVW': 'Volkswagen', 'WV1': 'Volkswagen', 'WV2': 'Volkswagen', '3VW': 'Volkswagen',
      'WAU': 'Audi', 'WUA': 'Audi', 'TMB': 'Škoda', 'VSS': 'SEAT',
      'WBA': 'BMW', 'WBS': 'BMW', 'WDB': 'Mercedes-Benz', 'WDD': 'Mercedes-Benz',
      'JTD': 'Toyota', 'SB1': 'Toyota', 'WF0': 'Ford', '1FA': 'Ford', 'VF1': 'Renault',
    };
    final wmi = vin.substring(0, 3);
    return map[wmi] ?? 'Автомобіль (' + wmi + ')';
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
