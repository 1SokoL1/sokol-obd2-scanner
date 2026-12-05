import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

void main() {
  runApp(const SokolApp());
}

class SokolApp extends StatelessWidget {
  const SokolApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SOKOL OBD2',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF176B52)),
        useMaterial3: true,
      ),
      home: const TerminalScreen(),
    );
  }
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
        (bytes) => _writeLog('RX: ${ascii.decode(bytes, allowInvalid: true)}'),
        onError: (Object error) {
          _writeLog('Помилка сокета: $error');
          _disconnect();
        },
        onDone: () {
          _writeLog('З’єднання закрито адаптером.');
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

  Future<void> _disconnect() async {
    final subscription = _subscription;
    _subscription = null;
    if (subscription != null) await subscription.cancel();
    final socket = _socket;
    _socket = null;
    await socket?.close();
    if (mounted) setState(() {});
    _writeLog('Від’єднано.');
  }

  void _send(String command) {
    final socket = _socket;
    final normalized = command.trim();
    if (socket == null) {
      _writeLog('Спочатку підключи адаптер.');
      return;
    }
    if (normalized.isEmpty) return;

    _writeLog('TX: $normalized');
    socket.write('$normalized\r');
    socket.flush();
  }

  void _clearLog() {
    setState(_log.clear);
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _socket?.destroy();
    _hostController.dispose();
    _portController.dispose();
    _commandController.dispose();
    _logController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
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
                            child: Text(
                              _connecting
                                  ? 'Підключення…'
                                  : (_connected ? 'Від’єднати' : 'Підключити'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Швидкі команди',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _connected ? () => _send('ATZ') : null,
                      child: const Text('ATZ — перезапуск'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _connected ? () => _send('010C') : null,
                      child: const Text('010C — оберти'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _commandController,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  labelText: 'Власна AT-команда / OBD-запит',
                  hintText: 'Наприклад, ATI або 010D',
                  suffixIcon: IconButton(
                    onPressed: _connected
                        ? () {
                            _send(_commandController.text);
                            _commandController.clear();
                          }
                        : null,
                    icon: const Icon(Icons.send),
                  ),
                ),
                onSubmitted: _connected ? _send : null,
              ),
              const SizedBox(height: 12),
              const Text(
                'Сирий журнал обміну',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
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
                            'Тут з’являться TX-команди та RX-відповіді адаптера.',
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
                'Примітка: телефон спочатку потрібно вручну підключити до Wi-Fi мережі адаптера. IP і порт залежать від моделі ELM327.',
                style: TextStyle(fontSize: 11, color: Colors.grey),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
