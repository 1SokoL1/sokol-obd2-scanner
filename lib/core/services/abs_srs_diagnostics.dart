import '../adapters/diagnostic_adapter.dart';

class ChassisSafetyFault {
  const ChassisSafetyFault({required this.moduleName, required this.code, required this.status, required this.descriptionUa});
  final String moduleName;
  final String code;
  final String status;
  final String descriptionUa;
}

/// Parses UDS ReadDTCInformation positive response (59 02).
/// KW1281 requires a real block/session decoder and is deliberately not guessed here.
class AbsSrsDiagnosticsService {
  AbsSrsDiagnosticsService(this.adapter);
  final DiagnosticAdapter adapter;

  static const absTarget = ModuleTarget(id: '03', name: 'ABS / ESP', canTx: '713', canRx: '77D', klineAddr: '81 28 F1');
  static const srsTarget = ModuleTarget(id: '15', name: 'SRS Airbag', canTx: '715', canRx: '77F', klineAddr: '81 58 F1');

  Future<List<ChassisSafetyFault>> readUdsFaults(ModuleTarget target) async {
    if (!adapter.isConnected) throw StateError('Спочатку підключіть адаптер.');
    if (!adapter.supportsIsoTpLarge && adapter is! Elm327WifiDriver) {
      throw UnsupportedError('Адаптер не заявляє підтримку ISO-TP.');
    }
    await adapter.selectModule(target, BusProtocol.can500k11bit);
    final raw = await adapter.sendCommand('1902FF');
    return parseUdsDtc(target.name, raw);
  }

  Future<bool> clearUdsFaults(ModuleTarget target) async {
    if (!adapter.isConnected) throw StateError('Спочатку підключіть адаптер.');
    await adapter.selectModule(target, BusProtocol.can500k11bit);
    final raw = await adapter.sendCommand('14FFFFFF');
    return raw.replaceAll(RegExp(r'\\s+'), '').toUpperCase().contains('54');
  }

  List<ChassisSafetyFault> parseUdsDtc(String moduleName, String raw) {
    final hex = raw.toUpperCase().replaceAll(RegExp(r'[^0-9A-F]'), '');
    final start = hex.indexOf('5902');
    if (start < 0 || hex.length < start + 8) return const [];
    // 59 02 + statusAvailabilityMask + repeated DTC(3 bytes)+status(1 byte)
    final payload = hex.substring(start + 8);
    final faults = <ChassisSafetyFault>[];
    for (var i = 0; i + 8 <= payload.length; i += 8) {
      final dtc = payload.substring(i, i + 6);
      final status = int.tryParse(payload.substring(i + 6, i + 8), radix: 16) ?? 0;
      faults.add(ChassisSafetyFault(
        moduleName: moduleName,
        code: 'UDS-$dtc',
        status: (status & 0x01) != 0 ? 'Активна (TestFailed)' : 'Збережена / статус неактивний',
        descriptionUa: 'Код DTC $dtc; потрібна розшифровка за базою виробника',
      ));
    }
    return faults;
  }
}
