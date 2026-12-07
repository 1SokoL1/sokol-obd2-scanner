import 'package:material_ui/material_ui.dart';
import '../../core/adapters/diagnostic_adapter.dart';

class TerminalScreen extends StatefulWidget {
  const TerminalScreen({super.key, required this.adapter});
  final DiagnosticAdapter adapter;

  @override
  State<TerminalScreen> createState() => _TerminalScreenState();
}

class _TerminalScreenState extends State<TerminalScreen> {
  final _commandController = TextEditingController();
  final _logController = ScrollController();
  final List<String> _log = [];
  bool _sending = false;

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

  Future<void> _send(String command) async {
    final normalized = command.trim().toUpperCase();
    if (normalized.isEmpty || _sending) return;
    if (!widget.adapter.isConnected) {
      _writeLog('Помилка: адаптер не підключено.');
      return;
    }
    setState(() => _sending = true);
    _writeLog('TX: $normalized');
    try {
      final response = await widget.adapter.sendCommand(normalized);
      _writeLog('RX: ${response.isEmpty ? '(порожня відповідь)' : response}');
    } catch (error) {
      _writeLog('ПОМИЛКА: $error');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _runConnectionTest() async {
    await _send('ATI');
    await _send('010C');
  }

  @override
  void dispose() {
    _commandController.dispose();
    _logController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('ДІАГНОСТИЧНИЙ ТЕРМІНАЛ'),
          actions: [
            IconButton(
              tooltip: 'Очистити журнал',
              onPressed: () => setState(_log.clear),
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
                    child: Row(
                      children: [
                        Icon(
                          widget.adapter.isConnected ? Icons.wifi : Icons.wifi_off,
                          color: widget.adapter.isConnected ? Colors.green : Colors.grey,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(widget.adapter.isConnected
                              ? 'Спільне з’єднання ELM327 активне'
                              : 'Адаптер не підключено. Поверніться на головний екран.'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: _sending || !widget.adapter.isConnected ? null : _runConnectionTest,
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Тест зв’язку (ATI → RPM)'),
                ),
                const SizedBox(height: 12),
                const Text('Ручна команда', style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                TextField(
                  controller: _commandController,
                  textCapitalization: TextCapitalization.characters,
                  decoration: InputDecoration(
                    labelText: 'AT-команда або OBD-запит',
                    hintText: 'Наприклад, ATI або 010D',
                    suffixIcon: IconButton(
                      onPressed: _sending
                          ? null
                          : () {
                              final command = _commandController.text;
                              _commandController.clear();
                              _send(command);
                            },
                      icon: const Icon(Icons.send),
                    ),
                  ),
                  onSubmitted: _sending ? null : _send,
                ),
                const SizedBox(height: 12),
                const Text('Журнал обміну', style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF0B1114),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFF293A40)),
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
                  'Термінал використовує той самий TCP-сокет і чергу, що й інші екрани діагностики.',
                  style: TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ],
            ),
          ),
        ),
      );
}
