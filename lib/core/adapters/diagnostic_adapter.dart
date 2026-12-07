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
  // Single serialized command lane. Each transaction owns the socket until
  // _exchangeRaw receives the ELM prompt ('>') or times out and recovery runs.
  // The tail is always converted back to a successful Future so one failed
  // command never permanently blocks all commands queued behind it.
  Future<void> _queue = Future<void>.value();
  bool _isOutOfSync = false;
  bool _isDraining = false;
  bool _unexpectedDataDuringDrain = false;
  bool _disposed = false;

  static const Set<String> _blockedSids = {'34', '35', '36', '37', '38'};

  @override String get name => 'ELM327 Wi-Fi ($host:$port)';
  @override bool get isConnected => _socket != null && !_disposed;
  @override bool get supportsKw1281 => false;
  @override bool get supportsVagTp20 => false;
  @override bool get supportsIsoTpLarge => false;

  @override
  Future<void> connect() async {
    if (isConnected) return;
    _disposed = false;
    await _openSocket();
    try {
      await _initializeAdapter();
      _isOutOfSync = false;
    } catch (_) {
      await _closeSocket();
      rethrow;
    }
  }

  Future<void> _openSocket() async {
    final socket = await Socket.connect(host, port, timeout: const Duration(seconds: 7));
    _socket = socket;
    _subscription = socket.listen(
      _onData,
      onError: (Object error, StackTrace stack) {
        _failPending(error, stack);
        _socket = null;
      },
      onDone: () {
        _failPending(StateError('Адаптер закрив з’єднання.'));
        _socket = null;
      },
      cancelOnError: true,
    );
  }

  Future<void> _initializeAdapter() async {
    // Basic ELM reset and predictable response formatting.
    await _exchangeRaw('ATZ', const Duration(seconds: 3));
    for (final command in ['ATE0', 'ATL0', 'ATS0', 'ATH0']) {
      await _exchangeRaw(command, const Duration(seconds: 3));
    }

    // Golf IV K-Line: prefer KWP2000 Fast Init (ELM protocol 5),
    // then fall back to ISO 9141-2 (ELM protocol 3).
    if (!await initElmForGolf4()) {
      throw StateError(
        'ЕБУ не відповів на стандартний OBD-II запит 0100 через KWP2000 або ISO 9141-2. На окремих ранніх Golf IV 1.9 TDI/SDI може використовуватися VAG KWP1281; цей ELM327-драйвер поки не реалізує KWP1281. Відсутність відповіді 0100 сама по собі не доводить несправність адаптера чи ЕБУ.',
      );
    }
  }

  /// Initializes the ELM327 for the Golf IV K-Line OBD-II connection.
  /// The first 0100 request triggers the ECU protocol initialization.
  Future<bool> initElmForGolf4() async {
    await _exchangeRaw('ATSP5', const Duration(seconds: 3));
    var response = await _tryPid0100(const Duration(seconds: 10));

    if (!_isPid0100Response(response)) {
      await _exchangeRaw('ATSP3', const Duration(seconds: 3));
      response = await _tryPid0100(const Duration(seconds: 12));
    }

    if (!_isPid0100Response(response)) return false;

    // ELM timing units are approximately 4 ms; 0x32 is about 200 ms.
    await _exchangeRaw('ATST32', const Duration(seconds: 3));
    await _exchangeRaw('ATAT1', const Duration(seconds: 3));
    return true;
  }

  Future<String> _tryPid0100(Duration timeout) async {
    try {
      return await _exchangeRaw('0100', timeout);
    } on TimeoutException {
      // Do not send ATSP3 while a delayed K-Line reply may still be in flight.
      // Drain the adapter first so the fallback command cannot consume stale data.
      try {
        await _resync();
      } catch (_) {
        // A timed-out prompt cannot be trusted. Reopen TCP and reset the ELM
        // before switching protocols, otherwise a stale reply can be misread.
        await _resetElmForProtocolFallback();
      }
      return '';
    }
  }

  Future<void> _resetElmForProtocolFallback() async {
    await _closeSocket();
    await _openSocket();
    await _exchangeRaw('ATZ', const Duration(seconds: 3));
    for (final command in ['ATE0', 'ATL0', 'ATS0', 'ATH0']) {
      await _exchangeRaw(command, const Duration(seconds: 3));
    }
    _buffer.clear();
    _isOutOfSync = false;
  }

  bool _isPid0100Response(String response) {
    final normalized = response
        .toUpperCase()
        .replaceAll(RegExp(r'[^0-9A-F]'), '');
    return normalized.contains('4100');
  }

  void _onData(List<int> bytes) {
    if (_isDraining && (_pending == null || _pending!.isCompleted)) {
      _unexpectedDataDuringDrain = true;
    }
    _buffer.write(ascii.decode(bytes, allowInvalid: true));
    var received = _buffer.toString();
    var promptIndex = received.indexOf('>');
    while (promptIndex >= 0) {
      final response = received.substring(0, promptIndex).trim();
      received = received.substring(promptIndex + 1);
      final pending = _pending;
      if (pending != null && !pending.isCompleted) {
        pending.complete(response);
      } else if (_isDraining) {
        _unexpectedDataDuringDrain = true;
      }
      promptIndex = received.indexOf('>');
    }
    _buffer..clear()..write(received);
  }

  void _failPending(Object error, [StackTrace? stack]) {
    final pending = _pending;
    if (pending != null && !pending.isCompleted) pending.completeError(error, stack);
    _pending = null;
  }

  Future<String> _exchangeRaw(String command, Duration timeout) async {
    final socket = _socket;
    if (socket == null) throw StateError('Адаптер не підключено.');
    if (_pending != null) throw StateError('Попередня команда ще очікує відповідь.');
    _buffer.clear();
    final pending = Completer<String>();
    _pending = pending;
    try {
      socket.add(ascii.encode(command.isEmpty ? '\r' : '$command\r'));
      await socket.flush();
      return await pending.future.timeout(timeout);
    } on TimeoutException {
      _isOutOfSync = true;
      _buffer.clear();
      rethrow;
    } catch (_) {
      _isOutOfSync = true;
      rethrow;
    } finally {
      if (identical(_pending, pending)) _pending = null;
    }
  }

  Future<void> _resync() async {
    // Drain twice, then watch a quiet window. Any unsolicited bytes or prompt
    // during that window means the old transaction may still be arriving.
    _isDraining = true;
    _unexpectedDataDuringDrain = false;
    _buffer.clear();
    try {
      await _exchangeRaw('', const Duration(milliseconds: 750));
      await _exchangeRaw('', const Duration(milliseconds: 750));
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (_unexpectedDataDuringDrain || _buffer.isNotEmpty) {
        _buffer.clear();
        throw StateError('Після Drain надійшли запізнілі байти; потрібне перепідключення.');
      }
      _isOutOfSync = false;
    } finally {
      _isDraining = false;
    }
  }

  Future<void> _reconnectAndInitialize() async {
    await _closeSocket();
    await _openSocket();
    await _initializeAdapter();
    _buffer.clear();
    _isOutOfSync = false;
  }

  Future<void> _recoverSynchronization() async {
    if (!_isOutOfSync) return;
    try {
      await _resync();
    } catch (_) {
      try {
        await _reconnectAndInitialize();
      } catch (error) {
        await _closeSocket();
        _isOutOfSync = true;
        throw StateError('Не вдалося відновити зв’язок з ELM327 після Drain та Reconnect: $error');
      }
    }
  }

  Future<void> _closeSocket() async {
    _failPending(StateError('З’єднання з адаптером перезапущено.'));
    await _subscription?.cancel();
    _subscription = null;
    final socket = _socket;
    _socket = null;
    await socket?.close();
    _buffer.clear();
  }

  @override
  Future<void> disconnect() async {
    _disposed = true;
    await _closeSocket();
    _isOutOfSync = false;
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
        await sendCommand('ATSH ${module.canTx}');
        await sendCommand('ATCRA ${module.canRx}');
        break;
      case BusProtocol.klineKwp2000:
        await sendCommand('ATSP5');
        await sendCommand('ATSH ${module.klineAddr.replaceAll(' ', '')}');
        break;
      case BusProtocol.klineIso9141:
        await sendCommand('ATSP3');
        await sendCommand('ATSH ${module.klineAddr.replaceAll(' ', '')}');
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
    if (_blockedSids.contains(compact.substring(0, 2))) {
      throw SecurityException('SID ${compact.substring(0, 2)} заблоковано SafetyGuard.');
    }
  }

  @override
  /// Enqueues one ELM transaction. A later command cannot write to the TCP
  /// socket until this command has completed at the ELM '>' prompt and any
  /// required timeout recovery has finished.
  Future<String> sendCommand(String command, {Duration timeout = const Duration(seconds: 4)}) {
    _checkSafety(command);
    final task = _queue.then((_) async {
      if (!isConnected) throw StateError('Адаптер не підключено.');
      await _recoverSynchronization();
      try {
        return await _exchangeRaw(command.trim(), timeout);
      } on TimeoutException {
        _isOutOfSync = true;
        rethrow;
      }
    });
    _queue = task.then<void>((_) {}, onError: (Object error, StackTrace stack) {});
    return task;
  }
}

class SecurityException implements Exception {
  const SecurityException(this.message);
  final String message;
  @override String toString() => message;
}
