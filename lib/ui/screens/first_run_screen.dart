import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/adapters/diagnostic_adapter.dart';
import '../../core/models/vehicle_profile.dart';
import '../../core/services/auto_vin_service.dart';
import '../../core/protocol/readiness_parser.dart';
import '../../core/services/ecu_identification_service.dart';
import 'dtc_screen.dart';
import 'live_data_screen.dart';
import 'terminal_screen.dart';

class FirstRunScreen extends StatefulWidget {
  const FirstRunScreen({super.key});

  @override
  State<FirstRunScreen> createState() => _FirstRunScreenState();
}

class _FirstRunScreenState extends State<FirstRunScreen> {
  static const _vinPreferenceKey = 'sokol.vehicle.vin';
  static const _enginePreferenceKey = 'sokol.vehicle.engine_code';
  static const _engineCodes = ['Не вибрано', 'AGP', 'AQM', 'ALH', 'ASV', 'AXR', 'ATD', 'ASZ', 'ARL'];

  final _host = TextEditingController(text: '192.168.0.10');
  final _port = TextEditingController(text: '35000');
  final _vinController = TextEditingController(text: 'WVWZZZ1JZ5W043801');

  Elm327WifiDriver? _adapter;
  DetectedVehicle? _vehicle;
  bool _busy = false;
  String _engineCode = 'Не вибрано';
  ReadinessStatus? _readiness;
  String? _readinessMessage;
  EcuIdentification? _ecuIdentification;
  VehicleProfile? _profile;
  String _vinSource = 'manual';
  String _vinMessage = 'VIN із фото технічного номера. Збережіть його у профілі.';
  String _message = 'Підключіть пристрій до Wi-Fi мережі адаптера перед початком.';

  @override
  void initState() {
    super.initState();
    _loadSavedVin();
  }

  Map<String, String> _referenceRangesForEngine(String code) {
    const ranges = {
      'AGP': 'Атмосферний дизель SDI · наддув не застосовується',
      'AQM': 'Атмосферний дизель SDI · наддув не застосовується',
      'ALH': 'Орієнтир наддуву 190–210 кПа abs',
      'ASV': 'Орієнтир наддуву 190–210 кПа abs',
      'AXR': 'Орієнтир наддуву 200–215 кПа abs',
      'ATD': 'Орієнтир наддуву 200–215 кПа abs',
      'ASZ': 'Орієнтир наддуву 230–240 кПа abs',
      'ARL': 'Орієнтир наддуву 245–255 кПа abs',
    };
    final value = ranges[code];
    if (code == 'Не вибрано') return const {
      'rpm_idle': 'Орієнтир ХХ 860–903 об/хв',
      'coolant_warm': 'Орієнтир після прогрівання 85–92 °C',
      'iat': 'Температура впуску залежить від погоди та навантаження',
    };
    final maf = const {
      'AGP': '3,5–5,0 г/с на холостому ходу', 'AQM': '3,5–5,0 г/с на холостому ходу',
      'ALH': '3,8–5,5 г/с на холостому ходу', 'ASV': '3,8–5,5 г/с на холостому ходу',
      'AXR': '4,0–5,8 г/с на холостому ходу', 'ATD': '4,0–5,8 г/с на холостому ходу',
      'ASZ': '4,2–6,2 г/с на холостому ходу', 'ARL': '4,5–6,5 г/с на холостому ходу',
    }[code];
    return {
      if (value != null) 'boost': value,
      if (maf != null) 'maf_idle': maf,
      'rpm_idle': 'Орієнтир ХХ 860–903 об/хв',
      'coolant_warm': 'Орієнтир після прогрівання 85–92 °C',
      'iat': 'Температура впуску залежить від погоди та навантаження',
    };
  }

  bool _isValidVin(String value) =>
      RegExp(r'^[A-HJ-NPR-Z0-9]{17}$').hasMatch(value.trim().toUpperCase());

  Future<void> _loadSavedVin() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_vinPreferenceKey);
    final savedEngine = prefs.getString(_enginePreferenceKey);
    if (!mounted) return;

    setState(() {
      if (savedEngine != null && _engineCodes.contains(savedEngine)) {
        _engineCode = savedEngine;
      }
      if (saved != null && _isValidVin(saved)) {
        _vinController.text = saved;
        _vinMessage = 'Збережений VIN завантажено з профілю.';
        _vinSource = 'manual';
      }
    });
  }

  Future<void> _saveVin() async {
    final vin = _vinController.text.trim().toUpperCase();
    if (!_isValidVin(vin)) {
      setState(() {
        _vinMessage = 'VIN має містити рівно 17 символів (без I, O та Q).';
      });
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_vinPreferenceKey, vin);
    if (!mounted) return;

    setState(() {
      _vinController.text = vin;
      _vinSource = 'manual';
      _vinMessage = 'VIN збережено на цьому пристрої.';
      if (_vehicle != null && _vehicle!.vin.isEmpty) {
        _vehicle = DetectedVehicle(
          vin: vin,
          make: 'Volkswagen (ручний профіль)',
          year: 2004,
          batteryVoltage: _vehicle!.batteryVoltage,
        );
      }
    });
  }

  Future<void> _connect() async {
    final port = int.tryParse(_port.text.trim());
    if (_host.text.trim().isEmpty || port == null || port < 1 || port > 65535) {
      setState(() => _message = 'Перевірте IP-адресу та TCP-порт адаптера.');
      return;
    }

    setState(() {
      _busy = true;
      _message = 'Підключення до адаптера…';
      _vehicle = null;
    });

    final adapter = Elm327WifiDriver(host: _host.text.trim(), port: port);
    try {
      await adapter.connect();
      if (!mounted) {
        await adapter.disconnect();
        return;
      }

      setState(() {
        _adapter = adapter;
        _message = 'З’єднання встановлено. Читаємо дані автомобіля…';
      });

      final detected = await AutoVinService(adapter).identifyVehicle();
      ReadinessStatus? readiness;
      EcuIdentification? ecuIdentification;
      try {
        ecuIdentification = await EcuIdentificationService(adapter).identify();
      } catch (_) {
        // ECU identity extensions are optional; keep the OBD connection alive.
      }
      String? readinessMessage;
      try {
        final readinessRaw = await adapter.sendCommand('0101', timeout: const Duration(seconds: 5));
        readiness = parseReadinessPid0101(readinessRaw);
        if (readiness == null) readinessMessage = 'ЕБУ не надав коректну відповідь PID 0101.';
      } catch (error) {
        readinessMessage = 'Readiness PID 0101 недоступний: $error';
      }
      final manualVin = _vinController.text.trim().toUpperCase();
      final hasManualVin = _isValidVin(manualVin);
      final ecuVin = (ecuIdentification?.vin?.length == 17)
          ? ecuIdentification!.vin!
          : detected.vin;
      final useEcuVin = ecuVin.length == 17;

      final vehicle = DetectedVehicle(
        vin: useEcuVin ? ecuVin : (hasManualVin ? manualVin : ''),
        make: useEcuVin
            ? (detected.make == 'Не визначено' ? 'Volkswagen / ECU VIN' : detected.make)
            : (hasManualVin ? 'Volkswagen (ручний профіль)' : detected.make),
        year: useEcuVin ? detected.year : (hasManualVin ? 2004 : detected.year),
        batteryVoltage: detected.batteryVoltage,
      );

      final profile = VehicleProfile(
        ecuVin: useEcuVin
            ? ProfileValue(value: ecuVin, confidence: DataConfidence.verifiedByEcu, source: 'ECU response · Mode 09 / UDS F190')
            : null,
        userVin: !useEcuVin && hasManualVin
            ? ProfileValue(value: manualVin, confidence: DataConfidence.userVerified, source: 'Ручний профіль')
            : null,
        engineCode: _engineCode != 'Не вибрано'
            ? ProfileValue(value: _engineCode, confidence: DataConfidence.userVerified, source: 'Наклейка автомобіля')
            : null,
        referenceRanges: ProfileValue(
          value: _referenceRangesForEngine(_engineCode),
          confidence: DataConfidence.referenceBaseline,
          source: 'Довідкові межі SOKOL · не заводська карта ECU',
        ),
        supportedPids: ecuIdentification?.supportedPidBitmapValid == true
            ? ProfileValue(value: ecuIdentification!.supportedPids, confidence: DataConfidence.verifiedByEcu, source: 'Mode 01 · 0100/0120')
            : null,
        supportedPidBitmapValid: ecuIdentification?.supportedPidBitmapValid ?? false,
        calibrationIds: (ecuIdentification?.calibrationIds.isNotEmpty ?? false) ? ProfileValue(value: ecuIdentification!.calibrationIds, confidence: DataConfidence.verifiedByEcu, source: 'Mode 09 · 0904') : null,
        cvns: (ecuIdentification?.cvns.isNotEmpty ?? false) ? ProfileValue(value: ecuIdentification!.cvns, confidence: DataConfidence.verifiedByEcu, source: 'Mode 09 · 0906') : null,
        ecuNames: (ecuIdentification?.ecuNames.isNotEmpty ?? false) ? ProfileValue(value: ecuIdentification!.ecuNames, confidence: DataConfidence.verifiedByEcu, source: 'Mode 09 · 090A') : null,
        adapterBatteryVoltage: detected.batteryVoltage > 0 ? ProfileValue(value: detected.batteryVoltage, confidence: DataConfidence.verifiedByEcu, source: 'ELM327 · ATRV') : null,
      );

      if (!mounted) return;
      setState(() {
        _vehicle = vehicle;
        _profile = profile;
        _readiness = readiness;
        _readinessMessage = readinessMessage;
        _ecuIdentification = ecuIdentification;
        _vinSource = useEcuVin ? 'ecu' : (hasManualVin ? 'manual' : 'unknown');
        _message = useEcuVin
            ? 'Автомобіль розпізнано за VIN, отриманим з ECU.'
            : (hasManualVin
                ? 'ECU не повернув VIN. Використовується VIN із профілю автомобіля.'
                : 'Адаптер підключено. VIN не отримано з ECU і не задано вручну.');
      });
    } catch (error) {
      await adapter.disconnect();
      if (!mounted) return;
      setState(() {
        _adapter = null;
        _message = 'Помилка підключення: $error';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _disconnect() async {
    await _adapter?.disconnect();
    if (!mounted) return;
    setState(() {
      _adapter = null;
      _vehicle = null;
      _readiness = null;
      _readinessMessage = null;
      _ecuIdentification = null;
      _profile = null;
      _message = 'Адаптер від’єднано.';
    });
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
    const accent = Color(0xFF35D39A);
    const muted = Color(0xFF91A4A9);

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.13),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: accent.withValues(alpha: 0.35)),
              ),
              child: const Icon(Icons.radar_rounded, color: accent, size: 21),
            ),
            const SizedBox(width: 10),
            const Text('SOKOL OBD2'),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                decoration: BoxDecoration(
                  color: (connected ? accent : muted).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(30),
                  border: Border.all(color: (connected ? accent : muted).withValues(alpha: 0.35)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.circle, size: 8, color: connected ? accent : muted),
                    const SizedBox(width: 7),
                    Text(
                      connected ? 'ONLINE' : 'OFFLINE',
                      style: TextStyle(
                        color: connected ? accent : muted,
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 32),
            children: [
              const Text(
                'ПАНЕЛЬ КЕРУВАННЯ',
                style: TextStyle(
                  color: accent,
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 2,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Діагностика автомобіля',
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontSize: 26),
              ),
              const SizedBox(height: 5),
              const Text('Професійний інструмент діагностики SOKOL', style: TextStyle(color: muted)),
              const SizedBox(height: 18),

              // Vehicle identity card
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: const Color(0xFF14251F),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: accent.withValues(alpha: 0.28)),
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF18352B), Color(0xFF111B1E)],
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Icon(Icons.directions_car_filled_rounded, color: accent, size: 27),
                        ),
                        const SizedBox(width: 13),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('ПОТОЧНИЙ АВТОМОБІЛЬ', style: TextStyle(color: Color(0xFF9AB8AA), fontSize: 10, letterSpacing: 1.3, fontWeight: FontWeight.w800)),
                              SizedBox(height: 4),
                              Text('Volkswagen Golf IV', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
                            ],
                          ),
                        ),
                        Icon(Icons.verified_rounded, color: accent.withValues(alpha: 0.9), size: 22),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _VehicleTag(label: _engineCode == 'Не вибрано' ? 'Двигун не підтверджено' : _engineCode),
                        const _VehicleTag(label: '2004 · профіль'),
                        const _VehicleTag(label: '74 кВт · профіль'),
                        const _VehicleTag(label: 'МКПП · профіль'),
                        if (vehicle.batteryVoltage > 0)
                          _VehicleTag(label: '${vehicle.batteryVoltage.toStringAsFixed(1)} В · ELM327'),
                      ],
                    ),
                    const SizedBox(height: 15),
                    const Divider(color: Color(0xFF315044), height: 1),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Icon(Icons.fingerprint, color: Color(0xFF9AB8AA), size: 17),
                        const SizedBox(width: 8),
                        Expanded(
                          child: SelectableText(
                            vehicle.vin.isEmpty ? 'VIN не задано' : vehicle.vin,
                            style: const TextStyle(color: Color(0xFFD5E8DE), fontSize: 13, fontWeight: FontWeight.w700, letterSpacing: 1),
                          ),
                        ),
                        Text(_vinSource == 'ecu' ? '[ECU]' : (_vinSource == 'manual' ? '[USER VERIFIED]' : '[НЕ ПІДТВЕРДЖЕНО]'),
                          style: const TextStyle(color: Color(0xFF91A4A9), fontSize: 9, fontWeight: FontWeight.w800)),
                        TextButton(
                          onPressed: _saveVin,
                          child: const Text('ЗБЕРЕГТИ', style: TextStyle(color: accent, fontSize: 10, fontWeight: FontWeight.w900)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Connection panel
              _SectionHeading(title: 'ПІДКЛЮЧЕННЯ', trailing: connected ? 'З’ЄДНАНО' : 'ОЧІКУЄ З’ЄДНАННЯ', active: connected),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFF131D21),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFF293A40)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.wifi_tethering_rounded, color: accent, size: 20),
                        const SizedBox(width: 9),
                        const Expanded(child: Text('ELM327 Wi-Fi', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
                        Text('TCP', style: TextStyle(color: muted, fontSize: 11, fontWeight: FontWeight.w800)),
                      ],
                    ),
                    const SizedBox(height: 14),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final wide = constraints.maxWidth > 520;
                        final fields = [
                          SizedBox(
                            width: wide ? (constraints.maxWidth - 12) * 0.68 : constraints.maxWidth,
                            child: TextField(
                              controller: _host,
                              enabled: !connected && !_busy,
                              decoration: const InputDecoration(labelText: 'IP-адреса адаптера', prefixIcon: Icon(Icons.lan_outlined)),
                            ),
                          ),
                          SizedBox(
                            width: wide ? (constraints.maxWidth - 12) * 0.32 : constraints.maxWidth,
                            child: TextField(
                              controller: _port,
                              enabled: !connected && !_busy,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(labelText: 'TCP-порт', prefixIcon: Icon(Icons.settings_ethernet)),
                            ),
                          ),
                        ];
                        return Wrap(spacing: 12, runSpacing: 10, children: fields);
                      },
                    ),
                    const SizedBox(height: 13),
                    FilledButton.icon(
                      onPressed: _busy ? null : (connected ? _disconnect : _connect),
                      icon: _busy
                          ? const SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2))
                          : Icon(connected ? Icons.link_off_rounded : Icons.wifi_rounded),
                      label: Text(_busy ? 'ВИКОНУЄТЬСЯ ПІДКЛЮЧЕННЯ…' : (connected ? 'ВІД’ЄДНАТИ АДАПТЕР' : 'ПІДКЛЮЧИТИ ТА ВИЗНАЧИТИ АВТО')),
                    ),
                    const SizedBox(height: 10),
                    Text(_message, style: TextStyle(color: connected ? accent : muted, fontSize: 12)),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              Card(
                color: const Color(0xFF131D21),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Icon(Icons.engineering_outlined, color: _readiness?.milOn == true ? const Color(0xFFFF5964) : accent),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('САМОКОНТРОЛЬ ЕБУ · PID 0101', style: TextStyle(fontSize: 10, letterSpacing: 1, fontWeight: FontWeight.w900)),
                            const SizedBox(height: 4),
                            Text(
                              _readiness == null
                                  ? (_readinessMessage ?? 'Статус MIL очікує підключення')
                                  : 'MIL: ${_readiness!.milOn ? 'УВІМКНЕНО' : 'ВИМКНЕНО'} · DTC у пам’яті: ${_readiness!.storedDtcCount}',
                              style: TextStyle(fontSize: 12, color: _readiness?.milOn == true ? const Color(0xFFFF6972) : muted, fontWeight: FontWeight.w700),
                            ),
                            if (_readiness != null) ...[
                              const SizedBox(height: 3),
                              Text(
                                'Монітори ECU · B: 0x${_readiness!.supportedMonitorByteB.toRadixString(16).padLeft(2, '0').toUpperCase()} · C: 0x${_readiness!.incompleteMonitorByteC.toRadixString(16).padLeft(2, '0').toUpperCase()}',
                                style: const TextStyle(fontSize: 10, color: Color(0xFF91A4A9)),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Card(
                color: const Color(0xFF131D21),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('ІДЕНТИФІКАЦІЯ ЕБУ · MODE 01 / 09',
                        style: TextStyle(fontSize: 10, letterSpacing: 1, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 8),
                      Text('Код двигуна: $_engineCode [Профіль]',
                        style: const TextStyle(fontSize: 11, color: Color(0xFF91A4A9))),
                      Text(_ecuIdentification?.supportedPidBitmapValid == true
                          ? 'PID заявлено ЕБУ: ${_ecuIdentification!.supportedPids.length} [ECU]'
                          : 'Маска PID не підтверджена — показуємо доступні параметри без фільтра [ECU]'),
                      if (_ecuIdentification?.supportedPidBitmapValid == true &&
                          !_ecuIdentification!.supportedPids.contains('010B'))
                        const Text('PID 010B (MAP) не заявлений цією прошивкою. Це не доводить фізичну відсутність датчика.',
                          style: TextStyle(fontSize: 11, color: Color(0xFFFFC36B))),
                      if (_ecuIdentification?.calibrationIds.isNotEmpty == true)
                        _ecuInfoRow('CALID [ECU]', _ecuIdentification!.calibrationIds.join(', ')),
                      if (_ecuIdentification?.cvns.isNotEmpty == true)
                        _ecuInfoRow('CVN [ECU]', _ecuIdentification!.cvns.join(', ')),
                      if (_ecuIdentification?.ecuNames.isNotEmpty == true)
                        _ecuInfoRow('ECU NAME [ECU]', _ecuIdentification!.ecuNames.join(', ')),
                      if (_ecuIdentification?.calibrationIds.isEmpty ?? true)
                        const Text('CALID не надано стандартним Mode 09. Для частини VAG EDC15 потрібне окреме VAG-читання.',
                          style: TextStyle(fontSize: 11, color: Color(0xFF91A4A9))),
                      if (_ecuIdentification?.notes.isNotEmpty == true)
                        Text(_ecuIdentification!.notes.join('\\n'),
                          style: const TextStyle(fontSize: 10, color: Color(0xFF91A4A9))),
                      const SizedBox(height: 4),
                      const Text('CVN — контрольна сума калібрування. Вона сама по собі не доводить, що прошивка заводська: потрібне порівняння з еталоном виробника. [ECU] — дані з блока; [Профіль] — довідкові дані користувача.',
                        style: TextStyle(fontSize: 10, color: Color(0xFF91A4A9))),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _SectionHeading(title: 'ДІАГНОСТИЧНІ МОДУЛІ', trailing: 'ОБЕРІТЬ ФУНКЦІЮ'),
              const SizedBox(height: 10),
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns = constraints.maxWidth >= 850 ? 3 : (constraints.maxWidth >= 520 ? 2 : 1);
                  final gap = 10.0;
                  final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
                  return Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [
                      SizedBox(
                        width: width,
                        child: _moduleCard(
                          context,
                          icon: Icons.monitor_heart_outlined,
                          title: 'Live Data',
                          subtitle: 'Поточні параметри та графіки',
                          enabled: connected,
                          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => LiveDataScreen(adapter: _adapter!, supportedPids: _ecuIdentification?.supportedPids, supportedPidBitmapValid: _ecuIdentification?.supportedPidBitmapValid ?? false, engineCode: _engineCode, profile: _profile))),
                        ),
                      ),
                      SizedBox(
                        width: width,
                        child: _moduleCard(
                          context,
                          icon: Icons.warning_amber_rounded,
                          title: 'Помилки DTC',
                          subtitle: 'Зчитування та очищення кодів',
                          enabled: connected,
                          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => DtcScreen(adapter: _adapter!))),
                          warning: true,
                        ),
                      ),
                      SizedBox(
                        width: width,
                        child: _moduleCard(
                          context,
                          icon: Icons.terminal_rounded,
                          title: 'Діагностичний термінал',
                          subtitle: 'Ручне надсилання OBD-команд',
                          enabled: connected,
                          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => TerminalScreen(adapter: _adapter!))),
                        ),
                      ),
                      SizedBox(
                        width: width,
                        child: _moduleCard(
                          context,
                          icon: Icons.directions_car_filled_outlined,
                          title: 'Профіль авто',
                          subtitle: 'VIN та ідентифікація автомобіля',
                          enabled: true,
                          onTap: () => _showVehicleProfile(context),
                        ),
                      ),
                      SizedBox(
                        width: width,
                        child: _moduleCard(
                          context,
                          icon: Icons.build_circle_outlined,
                          title: 'Сервісні функції',
                          subtitle: 'Обслуговування та адаптації',
                          enabled: false,
                          onTap: () {},
                          comingSoon: true,
                        ),
                      ),
                      SizedBox(
                        width: width,
                        child: _moduleCard(
                          context,
                          icon: Icons.settings_outlined,
                          title: 'Налаштування',
                          subtitle: 'Параметри сканера',
                          enabled: true,
                          onTap: () => _showSettings(context),
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: const Color(0xFF11191D),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFF29383D)),
                ),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline_rounded, color: Color(0xFF8EA3A8), size: 18),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Стандартний ELM327 зазвичай забезпечує доступ до OBD-II системи двигуна. Доступ до ABS, Airbag, коробки передач, кодування та спеціальних процедур VAG залежить від адаптера й підтримки конкретного блока.',
                        style: TextStyle(color: Color(0xFF8EA3A8), fontSize: 11, height: 1.45),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              const Center(
                child: Text('SOKOL OBD2  •  DIAGNOSTIC PLATFORM  •  v0.1.0',
                  style: TextStyle(color: Color(0xFF53666C), fontSize: 9, letterSpacing: 1.1, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _ecuInfoRow(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 112, child: Text(label, style: const TextStyle(color: Color(0xFF91A4A9), fontSize: 10))),
            Expanded(child: SelectableText(value, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600))),
          ],
        ),
      );

  Widget _moduleCard(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required bool enabled,
    required VoidCallback onTap,
    bool warning = false,
    bool comingSoon = false,
  }) {
    final accent = warning ? const Color(0xFFFFC36A) : const Color(0xFF35D39A);
    return Opacity(
      opacity: enabled ? 1 : 0.48,
      child: Material(
        color: const Color(0xFF131D21),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            constraints: const BoxConstraints(minHeight: 112),
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFF293A40)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(color: accent.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(11)),
                      child: Icon(icon, color: accent, size: 21),
                    ),
                    const Spacer(),
                    if (comingSoon)
                      const Text('СКОРО', style: TextStyle(color: Color(0xFF84979C), fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1))
                    else
                      Icon(Icons.arrow_outward_rounded, color: enabled ? const Color(0xFF82979C) : const Color(0xFF53666C), size: 17),
                  ],
                ),
                const SizedBox(height: 12),
                Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                const SizedBox(height: 4),
                Text(subtitle, style: const TextStyle(color: Color(0xFF84979C), fontSize: 11)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showVehicleProfile(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF131D21),
      builder: (context) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(context).viewInsets.bottom + 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('ПРОФІЛЬ АВТОМОБІЛЯ', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.2)),
              const SizedBox(height: 14),
              const Text('Volkswagen Golf IV · 1.9 TDI / SDI · 2004'),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: _engineCode,
                decoration: const InputDecoration(labelText: 'Код двигуна'),
                items: _engineCodes.map((code) => DropdownMenuItem(value: code, child: Text(code))).toList(),
                onChanged: (code) async {
                  if (code == null) return;
                  final prefs = await SharedPreferences.getInstance();
                  await prefs.setString(_enginePreferenceKey, code);
                  if (mounted) setState(() => _engineCode = code);
                },
              ),
              const SizedBox(height: 6),
              const Text('Код двигуна шукайте на наклейці в багажнику біля запасного колеса або на кожусі ременя ГРМ. У профілі він має статус [USER VERIFIED], доки не підтверджений окремим ECU-запитом.', style: TextStyle(color: Color(0xFF91A4A9), fontSize: 11)),
              const SizedBox(height: 12),
              TextField(
                controller: _vinController,
                textCapitalization: TextCapitalization.characters,
                maxLength: 17,
                decoration: const InputDecoration(labelText: 'VIN автомобіля', prefixIcon: Icon(Icons.fingerprint)),
                onChanged: (_) => setState(() {}),
              ),
              Text(_vinMessage, style: const TextStyle(color: Color(0xFF91A4A9), fontSize: 12)),
              const SizedBox(height: 12),
              FilledButton.icon(onPressed: _saveVin, icon: const Icon(Icons.save_outlined), label: const Text('ЗБЕРЕГТИ VIN')),
            ],
          ),
        ),
      ),
    );
  }

  void _showSettings(BuildContext context) {
    showAboutDialog(
      context: context,
      applicationName: 'SOKOL OBD2',
      applicationVersion: '0.1.0',
      applicationLegalese: 'Професійна діагностична платформа. Темна тема активна.',
    );
  }
}

class _VehicleTag extends StatelessWidget {
  const _VehicleTag({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xFF244638),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFF37634E)),
        ),
        child: Text(label, style: const TextStyle(color: Color(0xFFC5E7D4), fontSize: 11, fontWeight: FontWeight.w700)),
      );
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title, this.trailing, this.active = false});
  final String title;
  final String? trailing;
  final bool active;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(child: Text(title, style: const TextStyle(color: Color(0xFFA9BABE), fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1.35))),
          if (trailing != null)
            Text(trailing!, style: TextStyle(color: active ? const Color(0xFF35D39A) : const Color(0xFF73878C), fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1)),
        ],
      );
  }
  Widget _info(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            SizedBox(width: 125, child: Text(label, style: const TextStyle(color: Colors.grey))),
            Expanded(child: SelectableText(value, style: const TextStyle(fontWeight: FontWeight.w600))),
          ],
        ),
      );
}
