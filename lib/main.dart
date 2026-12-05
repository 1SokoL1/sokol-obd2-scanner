import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'ui/screens/first_run_screen.dart';

void main() => runApp(const SokolApp());

class SokolApp extends StatelessWidget {
  const SokolApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'SOKOL OBD2',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF176B52)),
          useMaterial3: true,
        ),
        routes: {'/terminal': (_) => const TerminalScreen()},
        home: const FirstRunScreen(),
      );
}

class TerminalScreen extends StatefulWidget {
  const TerminalScreen({super.key});

  @override
  State<TerminalScreen> createState() => _TerminalScreenState();
}

class _TerminalScreenState extends State<TerminalScreen> {
  final _hostController = TextEditingController(text: '192.168.0.10');
  final _portController = TextEditingController(text: '35000');
  final _commandController = TextEditingController();
  final _logController = ScrollController();

  Socket? _socket;
  StreamSubscription<List<int>>? _subscription;
  final List<String> _log = [];
  bool _connecting = false;
  bool _testing = false;

  // ELM327 accepts one request at a time. A request completes at the '>' prompt.
  Future<void> _commandQueue = Future<void>.value();
  Completer<String>? _pendingResponse;
  String _receiveBuffer = '';

  bool get _connected => _socket != null;

  void _writeLog(String message) {
    if (!mounted) return;
    setState(() {
      _log.add('${DateTime.now().toIso8601String().substring(11, 19)}  $message');
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_logController.hasClients) {
        _logController.jumpTo(_logController.position.maxScrollExtent);
      }
    });
  }

  void _handleIncoming(List<int> bytes) {
    final chunk = ascii.decode(bytes, allowInvalid: true);
    _writeLog('RX: $chunk');
    _receiveBuffer += chunk;

    final promptIndex = _receiveBuffer.indexOf('>');
    if (promptIndex >= 0) {
      final response = _receiveBuffer.substring(0, promptIndex).trim();
      final remainder = _receiveBuffer.substring(promptIndex + 1);
      _receiveBuffer = remainder;
      final completer = _pendingResponse;
      if (completer != null && !completer.isCompleted) {
        completer.complete(response);
      }
    }
  }

  Future<void> _connect() async {
    if (_connected || _connecting) return;
    final host = _hostController.text.trim();
    final port = int.tryParse(_portController.text.trim());

    if (host.isEmpty || port == null || port < 1 || port > 65535) {
      _writeLog('Помилка: перевір IP-адресу та порт.');
      return;
    }

    setState(() => _connecting = true);
    try {
      final socket = await Socket.connect(
        host,
        port,
        timeout: const Duration(seconds: 7),
      );
      _socket = socket;
      _subscription = socket.listen(
        _handleIncoming,
        onError: (Object error) {
          _writeLog('Помилка сокета: $error');
          _failPending('Помилка з’єднання: $error');
          _disconnect();
        },
        onDone: () {
          _writeLog('З’єднання закрито адаптером.');
          _failPending('Адаптер закрив з’єднання.');
          _disconnect();
        },
        cancelOnError: true,
      );
      _writeLog('Підключено до $host:$port');
    } on SocketException catch (error) {
      _writeLog('Не вдалося підключитися: ${error.message}');
    } on TimeoutException {
      _writeLog('Час очікування підключення вичерпано.');
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  void _failPending(String message) {
    final completer = _pendingResponse;
    if (completer != null && !completer.isCompleted) {
      completer.completeError(StateError(message));
    }
    _pendingResponse = null;
  }

  Future<void> _disconnect() async {
    _failPending('З’єднання розірвано.');
    final subscription = _subscription;
    _subscription = null;
    if (subscription != null) await subscription.cancel();
    final socket = _socket;
    _socket = null;
    await socket?.close();
    if (mounted) setState(() {});
    _writeLog('Від’єднано.');
  }

  Future<String> _sendCommand(String command) {
    final completer = Completer<String>();
    final task = _commandQueue.then((_) async {
      final socket = _socket;
      if (socket == null) throw StateError('Немає з’єднання з адаптером.');

      _receiveBuffer = '';
      _pendingResponse = completer;
      _writeLog('TX: $command');
      socket.write('$command\r');
      await socket.flush();

      try {
        final response = await completer.future.timeout(
          const Duration(seconds: 12),
          onTimeout: () => throw TimeoutException(
            'Немає символу запрошення > після команди $command',
          ),
        );
        _writeLog('Відповідь $command завершена символом >');
        return response;
      } finally {
        if (identical(_pendingResponse, completer)) {
          _pendingResponse = null;
        }
      }
    });

    _commandQueue = task.then<void>((_) {}, onError: (Object error) {
      _writeLog('Помилка команди $command: $error');
    });
    return task;
  }

  Future<void> _sendManual(String command) async {
    final normalized = command.trim().toUpperCase();
    if (normalized.isEmpty) return;
    try {
      final response = await _sendCommand(normalized);
      _writeLog('RAW [$normalized]: $response');
    } catch (error) {
      _writeLog('Не виконано $normalized: $error');
    }
  }

  Future<void> _runConnectionTest() async {
    if (!_connected || _testing) return;
    setState(() => _testing = true);
    _writeLog('--- ПОЧАТОК ТЕСТУ ELM327 ---');
    try {
      final reset = await _sendCommand('ATZ');
      _writeLog('ATZ: ${reset.isEmpty ? "(порожня відповідь)" : reset}');
      for (final command in ['ATE0', 'ATL0', 'ATSP0']) {
        final response = await _sendCommand(command);
        _writeLog('$command: $response');
      }
      final rpmResponse = await _sendCommand('010C');
      _writeLog('010C RAW: $rpmResponse');
      final rpm = _decodeRpm(rpmResponse);
      _writeLog(rpm == null
          ? 'RPM: відповідь не містить коректних байтів 41 0C.'
          : 'RPM: $rpm об/хв');
      _writeLog('--- ТЕСТ ЗАВЕРШЕНО ---');
    } catch (error) {
      _writeLog('Тест перервано: $error');
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  int? _decodeRpm(String response) {
    final hex = response.toUpperCase().replaceAll(RegExp(r'[^0-9A-F]'), '');
    final match = RegExp(r'410C([0-9A-F]{4})').firstMatch(hex);
    if (match == null) return null;
    final value = int.tryParse(match.group(1)!, radix: 16);
    if (value == null) return null;
    return value ~/ 4;
  }

  void _clearLog() => setState(_log.clear);

  @override
  void dispose() {
    _failPending('Екран закрито.');
    _subscription?.cancel();
    _socket?.destroy();
    _hostController.dispose();
    _portController.dispose();
    _commandController.dispose();
    _logController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('SOKOL OBD2 — Термінал'),
          actions: [
            IconButton(
              tooltip: 'Очистити журнал',
              onPressed: _clearLog,
              icon: const Icon(Icons.delete_sweep_outlined),
            ),
          ],
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _hostController,
                                keyboardType: TextInputType.url,
                                decoration: const InputDecoration(
                                  labelText: 'IP адаптера',
                                  hintText: '192.168.0.10',
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            SizedBox(
                              width: 104,
                              child: TextField(
                                controller: _portController,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(labelText: 'Порт'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Icon(
                              _connected ? Icons.wifi : Icons.wifi_off,
                              color: _connected ? Colors.green : Colors.grey,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(_connected ? 'З’єднано' : 'Не підключено'),
                            ),
                            FilledButton(
                              onPressed: _connecting
                                  ? null
                                  : (_connected ? _disconnect : _connect),
                              child: Text(_connecting
                                  ? 'Підключення…'
                                  : (_connected ? 'Від’єднати' : 'Підключити')),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: _connected && !_testing ? _runConnectionTest : null,
                  icon: const Icon(Icons.play_arrow),
                  label: Text(_testing ? 'Тест виконується…' : 'Тест зв’язку (ATZ → RPM)'),
                ),
                const SizedBox(height: 8),
                const Text('Ручні команди',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _connected && !_testing
                            ? () => _sendManual('ATZ')
                            : null,
                        child: const Text('ATZ'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _connected && !_testing
                            ? () => _sendManual('010C')
                            : null,
                        child: const Text('010C — RPM'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _commandController,
                  textCapitalization: TextCapitalization.characters,
                  decoration: InputDecoration(
                    labelText: 'Власна AT-команда / OBD-запит',
                    hintText: 'Наприклад, ATI або 010D',
                    suffixIcon: IconButton(
                      onPressed: _connected && !_testing
                          ? () {
                              final command = _commandController.text;
                              _commandController.clear();
                              _sendManual(command);
                            }
                          : null,
                      icon: const Icon(Icons.send),
                    ),
                  ),
                  onSubmitted: _connected && !_testing ? _sendManual : null,
                ),
                const SizedBox(height: 12),
                const Text('Сирий журнал обміну',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF101714),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.all(12),
                    child: _log.isEmpty
                        ? const Align(
                            alignment: Alignment.topLeft,
                            child: Text(
                              'TX-команди та RX-відповіді з’являться тут.',
                              style: TextStyle(color: Colors.white70),
                            ),
                          )
                        : ListView.builder(
                            controller: _logController,
                            itemCount: _log.length,
                            itemBuilder: (context, index) => Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: SelectableText(
                                _log[index],
                                style: const TextStyle(
                                  color: Color(0xFF9FE3B5),
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Спочатку підключи телефон до Wi-Fi адаптера. IP та порт залежать від моделі; 192.168.0.10:35000 — лише початкові значення.',
                  style: TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ],
            ),
          ),
        ),
      );
}
