import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
  final _vinController = TextEditingController(text: 'WVWZZZ1JZ5W043801');
  static const _vinPreferenceKey = 'sokol.vehicle.vin';
  String _vinSource = 'manual';
  String _vinMessage = 'VIN внесено вручну. Натисніть «Зберегти VIN».';
  Elm327WifiDriver? _adapter;
  DetectedVehicle? _vehicle;
  bool _busy = false;
  String _message = 'Підключіть пристрій до Wi-Fi мережі адаптера перед початком.';

  @override
  void initState() {
    super.initState();
    _loadSavedVin();
  }

  Future<void> _loadSavedVin() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_vinPreferenceKey);
    if (!mounted) return;
    if (saved != null && _isValidVin(saved)) {
      setState(() {
        _vinController.text = saved;
        _vinMessage = 'Збережений VIN завантажено.';
        _vinSource = 'manual';
      });
    }
  }

  bool _isValidVin(String value) => RegExp(r'^[A-HJ-NPR-Z0-9]{17}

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
      setState(() { _adapter = adapter; _message = 'З’єднання встановлено. Читаємо дані автомобіля…'; });
      final detected = await AutoVinService(adapter).identifyVehicle();
      final manualVin = _vinController.text.trim().toUpperCase();
      final hasManualVin = _isValidVin(manualVin);
      final vehicle = DetectedVehicle(
        vin: detected.vin.isNotEmpty ? detected.vin : (hasManualVin ? manualVin : ''),
        make: detected.vin.isNotEmpty ? detected.make : (hasManualVin ? 'Volkswagen (ручний профіль)' : detected.make),
        year: detected.vin.isNotEmpty ? detected.year : (hasManualVin ? 2004 : detected.year),
        batteryVoltage: detected.batteryVoltage,
      );
      if (!mounted) return;
      setState(() {
        _vehicle = vehicle;
        _vinSource = detected.vin.isNotEmpty ? 'ecu' : (hasManualVin ? 'manual' : 'unknown');
        _message = detected.vin.isNotEmpty
            ? 'Автомобіль розпізнано за VIN, отриманим з ECU.'
            : (hasManualVin
                ? 'ECU не повернув VIN. Використовується збережений VIN профілю.'
                : 'Адаптер підключено. VIN не вдалося прочитати або знайти у профілі.');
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
    _vinController.dispose();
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
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('Профіль автомобіля', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            const Text('Volkswagen Golf IV · 1.9 TDI · 2004', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            TextField(
              controller: _vinController,
              textCapitalization: TextCapitalization.characters,
              maxLength: 17,
              decoration: const InputDecoration(labelText: 'VIN автомобіля', hintText: '17 символів'),
              onChanged: (value) => setState(() => _vinMessage = _isValidVin(value) ? 'VIN має правильний формат.' : 'Перевірте VIN: потрібно 17 символів.'),
            ),
            FilledButton.icon(onPressed: _saveVin, icon: const Icon(Icons.save_outlined), label: const Text('Зберегти VIN')),
            const SizedBox(height: 4),
            Text(_vinMessage, style: const TextStyle(fontSize: 12, color: Colors.grey)),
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
              _info('VIN', vehicle.vin.isEmpty ? 'Не прочитано' : vehicle.vin),
              _info('Джерело VIN', _vinSource == 'ecu' ? 'ECU автомобіля' : (_vinSource == 'manual' ? 'Введено вручну' : 'Невідоме')),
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
).hasMatch(value.trim().toUpperCase());

  Future<void> _saveVin() async {
    final vin = _vinController.text.trim().toUpperCase();
    if (!_isValidVin(vin)) {
      setState(() => _vinMessage = 'VIN має містити рівно 17 допустимих символів (без I, O, Q).');
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_vinPreferenceKey, vin);
    if (!mounted) return;
    setState(() {
      _vinController.text = vin;
      _vinSource = 'manual';
      _vinMessage = 'VIN збережено на цьому пристрої.';
    });
  }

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
      setState(() { _adapter = adapter; _message = 'З’єднання встановлено. Читаємо дані автомобіля…'; });
      final vehicle = await AutoVinService(adapter).identifyVehicle();
      if (!mounted) return;
      setState(() {
        _vehicle = vehicle;
        _message = vehicle.vin.isEmpty
            ? 'Адаптер підключено. VIN не вдалося прочитати — це не заважає перевірити Live Data.'
            : 'Автомобіль розпізнано за VIN.';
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
              _info('VIN', vehicle.vin.isEmpty ? 'Не прочитано' : vehicle.vin),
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
