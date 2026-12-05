import 'dart:async';
import 'dart:convert';
import 'dart:io';

enum BusProtocol { auto, can500k11bit, klineKwp2000, klineIso9141 }

class ModuleTarget {
  final String id, name, canTx, canRx, klineAddr;
  const ModuleTarget({required this.id, required this.name, required this.canTx, required this.canRx, required this.klineAddr});
}

abstract class DiagnosticAdapter {
  String get name;
  bool get isConnected;
  bool get supportsKw1281;
  bool get supportsVagTp20;
  bool get supportsIsoTpLarge;
  Future<void> connect();
  Future<void> disconnect();
  Future<double> readBatteryVoltage();
  Future<void> selectModule(ModuleTarget module, BusProtocol protocol);
  Future<String> sendCommand(String command, {Duration timeout = const Duration(seconds: 4)});
}

class Elm327WifiDriver implements DiagnosticAdapter {
  Elm327WifiDriver({this.host = '192.168.0.10', this.port = 35000});
  final String host;
  final int port;
  Socket? _socket;
  StreamSubscription<List<int>>? _subscription;
  final StringBuffer _buffer = StringBuffer();
  Completer<String>? _pending;
  Future<void> _queue = Future<void>.value();
  static const Set<String> _blockedSids = {'34', '35', '36', '37', '38'};

  @override String get name => 'ELM327 Wi-Fi (' + host + ':' + port.toString() + ')';
  @override bool get isConnected => _socket != null;
  @override bool get supportsKw1281 => false;
  @override bool get supportsVagTp20 => false;
  @override bool get supportsIsoTpLarge => false;

  @override
  Future<void> connect() async {
    if (isConnected) return;
    final socket = await Socket.connect(host, port, timeout: const Duration(seconds: 7));
    _socket = socket;
    _subscription = socket.listen(_onData, onError: (Object e) {
      _failPending(e);
      _socket = null;
    }, onDone: () {
      _failPending(StateError('Адаптер закрив з’єднання.'));
      _socket = null;
    }, cancelOnError: true);
    try {
      for (final cmd in ['ATZ', 'ATE0', 'ATL0', 'ATS0', 'ATH1', 'ATSP0']) {
        await sendCommand(cmd, timeout: const Duration(seconds: 8));
      }
    } catch (_) {
      await disconnect();
      rethrow;
    }
  }

  void _onData(List<int> bytes) {
    _buffer.write(ascii.decode(bytes, allowInvalid: true));
    final text = _buffer.toString();
    final index = text.indexOf('>');
    if (index < 0) return;
    final response = text.substring(0, index).trim();
    final rest = text.substring(index + 1);
    _buffer..clear()..write(rest);
    final pending = _pending;
    if (pending != null && !pending.isCompleted) pending.complete(response);
  }

  void _failPending(Object error) {
    final pending = _pending;
    if (pending != null && !pending.isCompleted) pending.completeError(error);
    _pending = null;
  }

  @override
  Future<void> disconnect() async {
    _failPending(StateError('З’єднання розірвано.'));
    await _subscription?.cancel();
    _subscription = null;
    final socket = _socket;
    _socket = null;
    await socket?.close();
  }

  @override
  Future<double> readBatteryVoltage() async {
    final raw = await sendCommand('ATRV');
    final match = RegExp(r'([0-9]+(?:\.[0-9]+)?)\s*V?', caseSensitive: false).firstMatch(raw);
    return double.tryParse(match?.group(1) ?? '') ?? 0.0;
  }

  @override
  Future<void> selectModule(ModuleTarget module, BusProtocol protocol) async {
    switch (protocol) {
      case BusProtocol.can500k11bit:
        await sendCommand('ATSP6');
        await sendCommand('ATSH ' + module.canTx);
        await sendCommand('ATCRA ' + module.canRx);
        break;
      case BusProtocol.klineKwp2000:
        await sendCommand('ATSP5');
        await sendCommand('ATSH ' + module.klineAddr.replaceAll(' ', ''));
        break;
      case BusProtocol.klineIso9141:
        await sendCommand('ATSP3');
        await sendCommand('ATSH ' + module.klineAddr.replaceAll(' ', ''));
        break;
      case BusProtocol.auto:
        await sendCommand('ATSP0');
        break;
    }
  }

  void _checkSafety(String command) {
    final value = command.trim().toUpperCase();
    if (value.startsWith('AT')) return;
    final compact = value.replaceAll(RegExp(r'\s+'), '');
    if (compact.length < 2 || !RegExp(r'^[0-9A-F]+$').hasMatch(compact)) {
      throw const FormatException('Команда має бути HEX або AT-командою.');
    }
    final sid = compact.substring(0, 2);
    if (_blockedSids.contains(sid)) {
      throw SecurityException('SID ' + sid + ' заблоковано SafetyGuard.');
    }
  }

  @override
  Future<String> sendCommand(String command, {Duration timeout = const Duration(seconds: 4)}) {
    _checkSafety(command);
    final result = Completer<String>();
    final task = _queue.then((_) async {
      final socket = _socket;
      if (socket == null) throw StateError('Адаптер не підключено.');
      final pending = Completer<String>();
      _pending = pending;
      _buffer.clear();
      socket.write(command.trim() + '\r');
      await socket.flush();
      try {
        final response = await pending.future.timeout(timeout);
        if (!result.isCompleted) result.complete(response);
      } catch (error, stack) {
        if (!result.isCompleted) result.completeError(error, stack);
        rethrow;
      } finally {
        if (identical(_pending, pending)) _pending = null;
      }
    });
    _queue = task.then<void>((_) {}, onError: (Object error, StackTrace stack) {
      if (!result.isCompleted) result.completeError(error, stack);
    });
    return result.future;
  }
}

class SecurityException implements Exception {
  const SecurityException(this.message);
  final String message;
  @override String toString() => message;
}
