import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'diagnostic_adapter.dart';

/// JSON-lines TCP client. Requires a separately installed bridge service on PC.
class J2534BridgeDriver implements DiagnosticAdapter {
  J2534BridgeDriver({required this.bridgeHost, this.bridgePort = 25340});
  final String bridgeHost;
  final int bridgePort;
  Socket? _socket;
  StreamSubscription<String>? _subscription;
  final List<String> _lines = [];
  Completer<String>? _pending;
  Future<void> _queue = Future<void>.value();

  @override
  String get name => 'J2534 Bridge ($bridgeHost:$bridgePort)';
  @override
  bool get isConnected => _socket != null;
  @override
  bool get supportsKw1281 => false;
  @override
  bool get supportsVagTp20 => false;
  @override
  bool get supportsIsoTpLarge => false;

  @override
  Future<void> connect() async {
    if (isConnected) return;
    final socket = await Socket.connect(bridgeHost, bridgePort, timeout: const Duration(seconds: 5));
    _socket = socket;
    _subscription = socket
        .cast<List<int>>()
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          final waiter = _pending;
          if (waiter != null && !waiter.isCompleted) {
            waiter.complete(line);
          } else {
            _lines.add(line);
          }
        }, onError: (Object error) {
          final waiter = _pending;
          if (waiter != null && !waiter.isCompleted) waiter.completeError(error);
        }, onDone: () {
          _socket = null;
          final waiter = _pending;
          if (waiter != null && !waiter.isCompleted) waiter.completeError(StateError('J2534 Bridge закрив з’єднання.'));
        });
    await sendCommand(jsonEncode({'api': 'PassThruOpen'}));
  }

  @override
  Future<void> disconnect() async {
    if (_socket != null) {
      try { await sendCommand(jsonEncode({'api': 'PassThruClose'})); } catch (_) {}
    }
    await _subscription?.cancel();
    _subscription = null;
    final socket = _socket;
    _socket = null;
    await socket?.close();
  }

  @override
  Future<double> readBatteryVoltage() async {
    final decoded = jsonDecode(await sendCommand(jsonEncode({'api': 'PassThruIoctl', 'ioctl': 'READ_VBATT'})));
    if (decoded is! Map || decoded['vbatt_mv'] is! num) {
      throw const FormatException('Bridge повернув некоректну напругу АКБ.');
    }
    return (decoded['vbatt_mv'] as num).toDouble() / 1000.0;
  }

  @override
  Future<void> selectModule(ModuleTarget module, BusProtocol protocol) async {
    final proto = protocol == BusProtocol.can500k11bit ? 'ISO15765' : 'ISO9141';
    await sendCommand(jsonEncode({'api': 'PassThruConnect', 'protocol': proto, 'tx': module.canTx, 'rx': module.canRx}));
  }

  @override
  Future<String> sendCommand(String payload, {Duration timeout = const Duration(seconds: 4)}) {
    final result = Completer<String>();
    final task = _queue.then((_) async {
      final socket = _socket;
      if (socket == null) throw StateError('J2534 Bridge не підключено.');
      final waiter = Completer<String>();
      _pending = waiter;
      socket.write('$payload\\n');
      await socket.flush();
      try {
        result.complete(await waiter.future.timeout(timeout));
      } finally {
        if (identical(_pending, waiter)) _pending = null;
      }
    });
    _queue = task.then<void>((_) {}, onError: (Object e, StackTrace st) {
      if (!result.isCompleted) result.completeError(e, st);
    });
    return result.future;
  }
}
