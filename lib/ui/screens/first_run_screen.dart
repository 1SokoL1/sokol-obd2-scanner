import 'package:material_ui/material_ui.dart';
import '../../core/adapters/diagnostic_adapter.dart';
import '../../core/services/auto_vin_service.dart';
import 'live_data_screen.dart';
import 'dtc_screen.dart';
import 'terminal_screen.dart';

class FirstRunScreen extends StatefulWidget {
  const FirstRunScreen({super.key});
  @override
  State<FirstRunScreen> createState() => _FirstRunScreenState();
}

class _FirstRunScreenState extends State<FirstRunScreen> {
  final _host = TextEditingController(text: '192.168.0.10');
  final _port = TextEditingController(text: '35000');
  final _savedVin = TextEditingController();
  Elm327WifiDriver? _adapter;
  DetectedVehicle? _vehicle;
  bool _busy = false;
  String _message = 'Підключіть iPhone до Wi-Fi мережі адаптера перед початком.';

  Future<void> _connect() async {
    final port = int.tryParse(_port.text.trim());
    if (_host.text.trim().isEmpty || port == null || port < 1 || port > 65535) {
      setState(() => _message = 'Перевірте IP-адресу та TCP-порт адаптера.');
      return;
    }
    setState(() { _busy = true; _message = 'Підключення до адаптера…'; _vehicle = null; });
    final adapter = Elm327WifiDriver(host: _host.text.trim(), port: port);
    try {
      await adapter.connect();
      if (!mounted) { await adapter.disconnect(); return; }
      setState(() { _adapter = adapter; _message = 'Адаптер підключено. Ініціалізуємо ISO 9141-2…'; });

      // Для Golf IV спочатку перевіряємо зв'язок з ЕБУ на підтвердженому K-Line.
      final protocolReady = await adapter.initGolf4Iso9141();
      if (!protocolReady) {
        throw StateError(
          'ЕБУ не відповів по ISO 9141-2. Перевірте запалювання, OBD-роз’єм і адаптер.',
        );
      }

      if (!mounted) return;
      setState(() => _message = 'ЕБУ відповів по ISO 9141-2. Читаємо VIN та напругу…');

      // AutoVinService читає ATRV, пробує VIN через 0902, потім UDS 22F190,
      // а якщо ECU не повернув повний VIN — використовує введений VIN профілю.
      final vehicle = await AutoVinService(adapter).identifyVehicle(
        savedManualVin: _savedVin.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _vehicle = vehicle;
        _message = vehicle.vin == 'Не визначено'
            ? 'ЕБУ відповів. VIN не отримано — можна продовжити діагностику Live Data.'
            : 'Підключено (ISO 9141-2). VIN визначено: ${vehicle.vinSource}.';
      });
    } catch (e) {
      await adapter.disconnect();
      if (!mounted) return;
      setState(() { _adapter = null; _message = 'Помилка підключення: $e'; });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _disconnect() async {
    await _adapter?.disconnect();
    if (!mounted) return;
    setState(() { _adapter = null; _vehicle = null; _message = 'Адаптер від’єднано.'; });
  }

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    _savedVin.dispose();
    _adapter?.disconnect();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final connected = _adapter?.isConnected ?? false;
    final vehicle = _vehicle;
    return Scaffold(
      appBar: AppBar(title: const Text('SOKOL OBD2')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('Підключення ELM327 Wi-Fi', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            TextField(controller: _host, decoration: const InputDecoration(labelText: 'IP-адреса адаптера')),
            const SizedBox(height: 8),
            TextField(controller: _port, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'TCP-порт')),
            const SizedBox(height: 8),
            TextField(
              controller: _savedVin,
              textCapitalization: TextCapitalization.characters,
              maxLength: 17,
              decoration: const InputDecoration(
                labelText: 'VIN автомобіля (якщо відомий)',
                hintText: '17 символів, резерв із профілю',
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _busy ? null : (connected ? _disconnect : _connect),
              icon: Icon(connected ? Icons.link_off : Icons.wifi),
              label: Text(_busy ? 'Зачекайте…' : (connected ? 'Від’єднати адаптер' : 'Підключити та визначити авто')),
            ),
          ]),
        )),
        const SizedBox(height: 12),
        Card(child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Стан системи', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text(_message),
            if (vehicle != null) ...[
              const Divider(),
              _info('VIN', vehicle.vin),
              _info('Джерело VIN', vehicle.vinSource),
              _info('Марка', vehicle.make),
              _info('Модельний рік', vehicle.year == 0 ? 'Не визначено' : vehicle.year.toString()),
              _info('Напруга АКБ', vehicle.batteryVoltage == 0 ? 'Не отримано' : '${vehicle.batteryVoltage.toStringAsFixed(1)} В'),
            ],
          ]),
        )),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: connected ? () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => LiveDataScreen(adapter: _adapter!),
          )) : null,
          icon: const Icon(Icons.show_chart),
          label: const Text('Відкрити Live Data'),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: connected ? () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => DtcScreen(adapter: _adapter!),
          )) : null,
          icon: const Icon(Icons.warning_amber_outlined),
          label: const Text('Зчитати помилки DTC'),
        ),
        OutlinedButton(
          onPressed: connected ? () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => TerminalScreen(adapter: _adapter!),
          )) : null,
          child: const Text('Відкрити діагностичний термінал'),
        ),
        const SizedBox(height: 8),
        const Text(
          'Увага: стандартний ELM327 зазвичай читає двигун через OBD-II. Доступ до ABS, Airbag, панелі приладів, кодування та сервісних процедур Golf IV цим адаптером не гарантований.',
          style: TextStyle(fontSize: 12, color: Colors.grey),
        ),
      ]),
    );
  }

  Widget _info(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(children: [
      SizedBox(width: 125, child: Text(label, style: const TextStyle(color: Colors.grey))),
      Expanded(child: SelectableText(value, style: const TextStyle(fontWeight: FontWeight.w600))),
    ]),
  );
}
