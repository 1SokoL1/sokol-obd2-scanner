import 'package:material_ui/material_ui.dart';

import '../../core/adapters/diagnostic_adapter.dart';
import '../../core/dtc/dtc_service.dart';

class DtcScreen extends StatefulWidget {
  const DtcScreen({super.key, required this.adapter});

  final DiagnosticAdapter adapter;

  @override
  State<DtcScreen> createState() => _DtcScreenState();
}

class _DtcScreenState extends State<DtcScreen> {
  late final DtcService _service;
  DtcScanResult? _result;
  bool _scanning = false;
  bool _clearing = false;
  String? _operationError;

  @override
  void initState() {
    super.initState();
    _service = DtcService(widget.adapter);
  }

  Future<void> _scan() async {
    if (_scanning || !widget.adapter.isConnected) return;
    setState(() {
      _scanning = true;
      _operationError = null;
    });
    try {
      final result = await _service.readAllDtcs();
      if (!mounted) return;
      setState(() => _result = result);
    } catch (error) {
      if (!mounted) return;
      setState(() => _operationError = 'Не вдалося виконати сканування: $error');
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<void> _clear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Очистити помилки?'),
        content: const Text(
          'Перед очищенням увімкніть запалювання та заглушіть двигун. '
          'Команда Mode 04 очистить emissions-related DTC і може скинути Check Engine. '
          'Спочатку збережіть коди та усуньте причину несправності. Продовжити?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Скасувати'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Очистити'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _clearing) return;

    setState(() {
      _clearing = true;
      _operationError = null;
    });
    try {
      final cleared = await _service.clearDtcs();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(cleared
              ? 'ECU підтвердив команду очищення. Повторно проскануйте автомобіль.'
              : 'ECU не підтвердив очищення помилок.'),
        ),
      );
      if (cleared) await _scan();
    } catch (error) {
      if (mounted) setState(() => _operationError = 'Помилка очищення: $error');
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    return Scaffold(
      appBar: AppBar(title: const Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [Text('ПОМИЛКИ DTC'), Text('ДІАГНОСТИКА ТА СТАНИ НЕСПРАВНОСТЕЙ', style: TextStyle(fontSize: 9, letterSpacing: 1.1, color: Color(0xFF91A4A9)))])),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'СКАНУВАННЯ БЛОКА КЕРУВАННЯ',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Mode 03 — підтверджені помилки; Mode 07 — очікувані помилки. '
                    'Підтримка Mode 07 залежить від ECU.',
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(
                        widget.adapter.isConnected ? Icons.wifi : Icons.wifi_off,
                        size: 18,
                        color: widget.adapter.isConnected
                            ? Colors.green
                            : Theme.of(context).colorScheme.error,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        widget.adapter.isConnected
                            ? 'ELM327: підключено'
                            : 'ELM327: немає з’єднання',
                        style: TextStyle(
                          color: widget.adapter.isConnected
                              ? Colors.green
                              : Theme.of(context).colorScheme.error,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _scanning || !widget.adapter.isConnected ? null : _scan,
                    icon: _scanning
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.search),
                    label: Text(_scanning ? 'Сканування…' : 'Зчитати помилки'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _clearing || _scanning || !widget.adapter.isConnected
                        ? null
                        : _clear,
                    icon: const Icon(Icons.delete_outline),
                    label: Text(_clearing ? 'Очищення…' : 'Очистити помилки (Mode 04)'),
                  ),
                ],
              ),
            ),
          ),
          if (_operationError != null) ...[
            const SizedBox(height: 8),
            Text(_operationError!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
          if (result != null) ...[
            const SizedBox(height: 12),
            if (result.hasError)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    result.error!,
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ),
              )
            else if (result.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('Підтверджених та очікуваних помилок не знайдено.'),
                ),
              )
            else ...[
              Text('Знайдено кодів: ${result.items.length}',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              for (final item in result.items)
                Card(
                  child: ListTile(
                    leading: Icon(
                      item.status == DtcStatus.confirmed
                          ? Icons.error_outline
                          : Icons.pending_outlined,
                      color: item.status == DtcStatus.confirmed
                          ? Theme.of(context).colorScheme.error
                          : Theme.of(context).colorScheme.tertiary,
                    ),
                    title: Text(item.code, style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text(item.description),
                    trailing: Text(
                      item.status == DtcStatus.confirmed ? 'Підтверджена' : 'Очікувана',
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                ),
            ],
          ],
          const SizedBox(height: 12),
          const Text(
            'Примітка: стандартний ELM327 читає насамперед OBD-II дані двигуна. '
            'Цей екран не означає повне сканування ABS, Airbag, коробки передач чи інших блоків VAG.',
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ],
      ),
    );
  }
}
