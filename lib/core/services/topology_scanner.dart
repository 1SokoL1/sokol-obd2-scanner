import '../adapters/diagnostic_adapter.dart';

enum ModuleStatus { onlineOk, onlineFaults, offline, unsupported }

class ScannedModuleResult {
  const ScannedModuleResult({required this.module, required this.status, this.dtcCodes = const [], this.message});
  final ModuleTarget module;
  final ModuleStatus status;
  final List<String> dtcCodes;
  final String? message;
}

class TopologyScanner {
  const TopologyScanner(this.adapter);
  final DiagnosticAdapter adapter;

  static const modules = [
    ModuleTarget(id: '01', name: 'Двигун (ECU)', canTx: '7E0', canRx: '7E8', klineAddr: '81 10 F1'),
    ModuleTarget(id: '02', name: 'Трансмісія (TCM)', canTx: '7E1', canRx: '7E9', klineAddr: '81 18 F1'),
    ModuleTarget(id: '03', name: 'ABS / ESP', canTx: '713', canRx: '77D', klineAddr: '81 28 F1'),
    ModuleTarget(id: '15', name: 'Airbag (SRS)', canTx: '715', canRx: '77F', klineAddr: '81 58 F1'),
    ModuleTarget(id: '17', name: 'Панель приладів', canTx: '717', canRx: '77F', klineAddr: '81 60 F1'),
  ];

  Stream<ScannedModuleResult> scanAllModules(BusProtocol protocol) async* {
    for (final module in modules) {
      // Generic ELM327 OBD-II cannot be assumed to address VAG ABS/SRS/cluster modules.
      if (module.id != '01') {
        yield ScannedModuleResult(
          module: module,
          status: ModuleStatus.unsupported,
          message: 'Потрібен сумісний VAG-адаптер та підтверджена адреса блока.',
        );
        continue;
      }
      try {
        await adapter.selectModule(module, protocol);
        final raw = await adapter.sendCommand('03', timeout: const Duration(seconds: 3));
        final upper = raw.toUpperCase();
        if (raw.trim().isEmpty || upper.contains('NO DATA') || upper.contains('ERROR') || upper.contains('UNABLE TO CONNECT')) {
          yield ScannedModuleResult(module: module, status: ModuleStatus.offline, message: raw);
        } else {
          final codes = _extractDtcs(raw);
          yield ScannedModuleResult(module: module, status: codes.isEmpty ? ModuleStatus.onlineOk : ModuleStatus.onlineFaults, dtcCodes: codes);
        }
      } catch (e) {
        yield ScannedModuleResult(module: module, status: ModuleStatus.offline, message: e.toString());
      }
    }
  }

  List<String> _extractDtcs(String raw) {
    final compact = raw.toUpperCase().replaceAll(RegExp(r'[^0-9A-F]'), '');
    final index = compact.indexOf('43');
    if (index < 0) return [];
    final payload = compact.substring(index + 2);
    final result = <String>[];
    const prefixes = ['P', 'C', 'B', 'U'];
    for (var i = 0; i + 4 <= payload.length; i += 4) {
      final a = int.parse(payload.substring(i, i + 2), radix: 16);
      final b = int.parse(payload.substring(i + 2, i + 4), radix: 16);
      if (a == 0 && b == 0) continue;
      final prefix = prefixes[(a >> 6) & 3];
      final digit = ((a >> 4) & 3).toString();
      final nibble = (a & 15).toRadixString(16).toUpperCase();
      result.add(prefix + digit + nibble + b.toRadixString(16).toUpperCase().padLeft(2, '0'));
    }
    return result;
  }
}
