import 'dart:async';
import 'dart:io';
import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import '../../core/adapters/diagnostic_adapter.dart';
import '../../core/models/vehicle_profile.dart';
import '../../core/protocol/obd_pid_parser.dart';
import '../../core/services/live_data_poller.dart';

class PidDefinition {
  const PidDefinition({required this.pid, required this.titleUa, required this.unit, required this.minY, required this.maxY, required this.formula});
  final String pid, titleUa, unit;
  final double minY, maxY;
  final double Function(List<int>) formula;
}

class LiveDataScreen extends StatefulWidget {
  const LiveDataScreen({super.key, required this.adapter, this.supportedPids, this.supportedPidBitmapValid = false, this.engineCode = 'Не вибрано', this.profile});
  final DiagnosticAdapter adapter;
  final Set<String>? supportedPids;
  final bool supportedPidBitmapValid;
  final String engineCode;
  final VehicleProfile? profile;
  @override
  State<LiveDataScreen> createState() => _LiveDataScreenState();
}

class _LiveDataScreenState extends State<LiveDataScreen> {
  static const _pids = [
    PidDefinition(pid: '010C', titleUa: 'Оберти двигуна', unit: 'об/хв', minY: 0, maxY: 6000, formula: _rpm),
    PidDefinition(pid: '010D', titleUa: 'Швидкість автомобіля', unit: 'км/год', minY: 0, maxY: 220, formula: _speed),
    PidDefinition(pid: '0105', titleUa: 'Температура охолоджувальної рідини G62', unit: '°C', minY: -40, maxY: 130, formula: _temperature),
    PidDefinition(pid: '010B', titleUa: 'Наддув турбіни (відносний)', unit: 'bar', minY: -0.5, maxY: 2.0, formula: _boostBar),
    PidDefinition(pid: '010B', titleUa: 'Абсолютний тиск MAP G71', unit: 'кПа abs', minY: 0, maxY: 260, formula: _map),
    PidDefinition(pid: 'ATRV', titleUa: 'Напруга бортмережі (ELM327)', unit: 'В', minY: 10, maxY: 16, formula: _unused),
    PidDefinition(pid: '0142', titleUa: 'Напруга ECU', unit: 'В', minY: 10, maxY: 16, formula: _voltage),
    PidDefinition(pid: '0110', titleUa: 'Витрата повітря MAF G70', unit: 'г/с', minY: 0, maxY: 150, formula: _maf),
    PidDefinition(pid: '010F', titleUa: 'Температура впускного повітря IAT', unit: '°C', minY: -40, maxY: 100, formula: _temperature),
  ];
  static double _unused(List<int> b) => 0;
  static double _rpm(List<int> b) => b.length >= 2 ? (b[0] * 256 + b[1]) / 4 : 0;
  static double _speed(List<int> b) => b.isNotEmpty ? b[0].toDouble() : 0;
  static double _map(List<int> b) => b.isNotEmpty ? b[0].toDouble() : 0;
  static double _boostBar(List<int> b) => b.isNotEmpty ? (b[0] - 100) / 100.0 : 0;
  static double _temperature(List<int> b) => b.isNotEmpty ? (b[0] - 40).toDouble() : 0;
  static double _voltage(List<int> b) => b.length >= 2 ? (b[0] * 256 + b[1]) / 1000 : 0;
  static double _maf(List<int> b) => b.length >= 2 ? (b[0] * 256 + b[1]) / 100 : 0;
  static double _throttle(List<int> b) => b.isNotEmpty ? b[0] * 100 / 255 : 0;
  static double _fuelTrim(List<int> b) => b.isNotEmpty ? (b[0] - 128) * 100 / 128 : 0;

  PidDefinition get _selectedFallback => _availablePids.isNotEmpty ? _availablePids.first : _pids.first;
  List<PidDefinition> get _availablePids {
    if (!widget.supportedPidBitmapValid) return _pids;
    final supported = widget.supportedPids ?? const <String>{};
    return _pids.where((item) => item.pid == 'ATRV' || supported.contains(item.pid)).toList();
  }

  late PidDefinition _selected = _selectedFallback;
  final List<FlSpot> _points = [];
  double _value = 0, _x = 0;
  bool _alive = true, _hasValue = false;
  late final LiveDataPoller _poller;
  final Map<String, String> _latestRaw = {};
  bool _usingAdapterVoltageFallback = false;
  String? _statusMessage;
  DateTime? _overboostSince;
  bool _overboostWarning = false;
  static const _enginePreferenceKey = 'sokol.vehicle.engine_code';
  String _engineCode = 'Не вибрано';
  bool _isRecording = false;
  final List<String> _tripRows = ['timestamp,rpm,map_kpa_abs,boost_bar,maf_g_s'];
  final Map<String, double> _tripValues = {};

  @override
  void initState() {
    super.initState();
    _engineCode = widget.engineCode;
    _poller = LiveDataPoller(widget.adapter, supportedPids: widget.supportedPids, supportedPidBitmapValid: widget.supportedPidBitmapValid);
    WakelockPlus.enable();
    _loadEngineCode();
    _poller.start(
      _handlePollData,
      additionalPid: () => _selected.pid,
      onError: (pid, error) {
        if (mounted && _alive) {
          setState(() => _statusMessage = 'Помилка читання $pid: $error');
        }
      },
    );
  }

  @override
  void dispose() {
    _alive = false;
    _poller.stop();
    WakelockPlus.disable();
    super.dispose();
  }

  Future<void> _loadEngineCode() async {
    if (widget.engineCode != 'Не вибрано') return;
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() => _engineCode = prefs.getString(_enginePreferenceKey) ?? 'Не вибрано');
  }

  void _captureTripSample(String pid, String raw) {
    if (!_isRecording || !const {'010C', '010B', '0110'}.contains(pid)) return;
    final value = parseObdPid(pid, raw);
    if (value == null) return;
    _tripValues[pid] = value;
    final timestamp = DateTime.now().toIso8601String();
    final rpm = _tripValues['010C']?.toStringAsFixed(0) ?? '';
    final map = _tripValues['010B'];
    final mapText = map?.toStringAsFixed(1) ?? '';
    final boostText = map == null ? '' : ((map - 100) / 100).toStringAsFixed(2);
    final maf = _tripValues['0110']?.toStringAsFixed(2) ?? '';
    _tripRows.add('$timestamp,$rpm,$mapText,$boostText,$maf');
  }

  void _toggleRecording() {
    setState(() {
      _isRecording = !_isRecording;
      if (_isRecording) {
        _tripRows
          ..clear()
          ..add('timestamp,rpm,map_kpa_abs,boost_bar,maf_g_s');
        _tripValues.clear();
      }
    });
  }

  Future<void> _exportTripCsv() async {
    if (_tripRows.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('У логу ще немає даних.')));
      return;
    }
    try {
      final directory = await getApplicationDocumentsDirectory();
      final stamp = DateTime.now().toIso8601String().replaceAll(':', '-');
      final file = File('${directory.path}/sokol_trip_$stamp.csv');
      await file.writeAsString('\uFEFF${_tripRows.join('\n')}');
      await Share.shareXFiles([XFile(file.path)], text: 'SOKOL OBD2 — лог поїздки');
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Не вдалося експортувати CSV: $error')));
    }
  }

  void _handlePollData(String pid, String raw) {
    _latestRaw[pid] = raw;
    if (!mounted || !_alive) return;
    _captureTripSample(pid, raw);
    if (pid != _selected.pid) return;

    var value = pid == 'ATRV'
        ? _parseAdapterVoltage(raw)
        : parseObdPid(pid, raw);
    final isBoostValue = _selected.pid == '010B' && _selected.unit == 'bar';
    // parseObdPid returns absolute MAP in kPa; convert only for the boost view.
    if (value != null && isBoostValue) value = (value - 100) / 100.0;
    var usingFallback = false;

    // PID 0142 is not part of every ECU's supported set. The poller also
    // samples ATRV in its slow group; use the latest adapter reading instead
    // of inserting an extra blocking request into the high-priority cycle.
    if (pid == '0142' && value == null) {
      value = _parseAdapterVoltage(_latestRaw['ATRV'] ?? '');
      usingFallback = value != null;
    }

    if (value == null) {
      _overboostSince = null;
      _overboostWarning = false;
      setState(() {
        _hasValue = false;
        _usingAdapterVoltageFallback = false;
        _statusMessage = 'ЕБУ не надав цей параметр. PID може не підтримуватися.';
        _points.clear();
        _x = 0;
      });
      return;
    }

    if (isBoostValue && value! > 1.55) {
      _overboostSince ??= DateTime.now();
      _overboostWarning = DateTime.now().difference(_overboostSince!) >= const Duration(seconds: 3);
    } else {
      _overboostSince = null;
      _overboostWarning = false;
    }

    setState(() {
      _value = value!;
      _hasValue = true;
      _usingAdapterVoltageFallback = usingFallback;
      _statusMessage = usingFallback
          ? 'PID 0142 недоступний. Показано останню напругу, виміряну адаптером ELM327.'
          : null;
      _x += 1;
      _points.add(FlSpot(_x, value!));
      if (_points.length > 50) _points.removeAt(0);
    });
  }

  double? _parseAdapterVoltage(String raw) {
    final match = RegExp(r'([0-9]+(?:\.[0-9]+)?)\s*V?', caseSensitive: false)
        .firstMatch(raw.replaceAll('>', '').trim());
    final voltage = double.tryParse(match?.group(1) ?? '');
    if (voltage == null || voltage < 5 || voltage > 20) return null;
    return voltage;
  }

  String? _referenceForPid(String pid) {
    final baseline = widget.profile?.referenceRanges.value ?? const <String, String>{};
    return switch (pid) {
      '010C' => baseline['rpm_idle'] ?? 'Орієнтир для прогрітого двигуна на холостому ходу: приблизно 860–903 об/хв. Точне значення залежить від коду двигуна та ECU.',
      '0105' => baseline['coolant_warm'] ?? 'Після повного прогрівання орієнтир температури ОР: приблизно 85–92 °C. Перевіряйте фактичне значення G62.',
      '0110' => baseline['maf_idle'] ?? _mafReference(),
      '010B' => baseline['boost'] ?? _boostReference(),
      '010F' => baseline['iat'] ?? 'Показує температуру повітря на впуску. Після інтеркулера температура змінюється залежно від навантаження та погоди.',
      _ => null,
    };
  }

  String _mafReference() {
    const ranges = {
      'AGP': '3,5–5,0', 'AQM': '3,5–5,0',
      'ALH': '3,8–5,5', 'ASV': '3,8–5,5',
      'AXR': '4,0–5,8', 'ATD': '4,0–5,8',
      'ASZ': '4,2–6,2', 'ARL': '4,5–6,5',
    };
    final range = ranges[_engineCode];
    if (range == null) return 'Орієнтири MAF на холостому ходу залежать від коду двигуна. Оберіть код у профілі авто; EGR і прошивка також впливають.';
    return 'Орієнтир MAF на холостому ходу для $_engineCode: $range г/с. Значення залежить від EGR, прошивки та умов вимірювання.';
  }

  String _boostReference() {
    if (_selected.unit != 'bar') return 'PID 010B показує абсолютний тиск у кПа. На заглушеному двигуні значення близьке до атмосферного.';
    const ranges = {
      'AGP': 'без турбіни; близько 0,0 bar наддуву',
      'AQM': 'без турбіни; близько 0,0 bar наддуву',
      'ALH': '190–210 кПа abs (+0,9–1,1 bar)',
      'ASV': '190–210 кПа abs (+0,9–1,1 bar)',
      'AXR': '200–215 кПа abs (+1,0–1,15 bar)',
      'ATD': '200–215 кПа abs (+1,0–1,15 bar)',
      'ASZ': '230–240 кПа abs (+1,3–1,4 bar)',
      'ARL': '245–255 кПа abs (+1,45–1,55 bar)',
    };
    final range = ranges[_engineCode];
    return range == null
        ? 'Наддув розраховується як (MAP − 100 кПа) / 100. Оберіть код двигуна для довідкового діапазону.'
        : 'Орієнтир для $_engineCode: $range. Це довідкові значення під навантаженням, не заводська межа для кожного ECU.';
  }

  void _select(PidDefinition? pid) {
    if (pid == null) return;
    setState(() {
      _selected = pid;
      _points.clear();
      _x = 0;
      _value = 0;
      _hasValue = false;
      _usingAdapterVoltageFallback = false;
      _statusMessage = null;
      _overboostSince = null;
      _overboostWarning = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isBoostValue = _selected.pid == '010B' && _selected.unit == 'bar';
    final boostAlert = isBoostValue && _overboostWarning;
    return Scaffold(
      appBar: AppBar(title: const Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [Text('LIVE DATA'), Text('ДИЗЕЛЬНІ ПАРАМЕТРИ 1.9 TDI / SDI', style: TextStyle(fontSize: 9, letterSpacing: 1.1, color: Color(0xFF91A4A9)))])),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DropdownButtonFormField<PidDefinition>(
            initialValue: _selected,
            decoration: const InputDecoration(labelText: 'Параметр'),
            items: _availablePids.map((p) => DropdownMenuItem(value: p, child: Text(p.titleUa))).toList(),
            onChanged: _select,
          ),
          Text(_selected.pid == 'ATRV'
              ? 'Джерело параметра: [ELM327] · напруга з адаптера'
              : (widget.supportedPidBitmapValid && _selected.pid.startsWith('01')
                  ? 'Джерело параметра: [ECU] · PID заявлений блоком'
                  : 'Джерело параметра: [ECU не підтверджено] · очікуємо відповідь'),
            style: const TextStyle(fontSize: 10, color: Color(0xFF91A4A9))),
          if (_referenceForPid(_selected.pid) case final reference?) ...[
            const SizedBox(height: 8),
            Text('$reference [REFERENCE BASELINE]', style: const TextStyle(fontSize: 11, color: Color(0xFF91A4A9))),
          ],
          const SizedBox(height: 16),
          Card(color: boostAlert ? const Color(0xFF3A171B) : const Color(0xFF14251F), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: boostAlert ? const Color(0xFFFF5964) : colors.primary.withValues(alpha: 0.25), width: boostAlert ? 2 : 1)), child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(children: [
              Text((_usingAdapterVoltageFallback ? 'НАПРУГА АДАПТЕРА ELM327' : _selected.titleUa).toUpperCase(), style: const TextStyle(fontSize: 11, letterSpacing: 1.2, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Text(_hasValue ? '${_value.toStringAsFixed(isBoostValue ? 2 : 1)} ${_selected.unit}' : '—',
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold, color: boostAlert ? const Color(0xFFFF6972) : colors.onPrimaryContainer)),
              if (boostAlert) ...[
                const SizedBox(height: 8),
                const Text('УВАГА: МОЖЛИВЕ ПЕРЕДУВАННЯ ТУРБІНИ', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFFFF6972), fontWeight: FontWeight.w900, fontSize: 11)),
                const Text('Наддув понад 1,55 bar тримається більше 3 секунд. Перевірте N75, вакуумні магістралі та геометрію турбіни.', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFFFFB5B9), fontSize: 11)),
              ],
            ]),
          )),
          if (_statusMessage != null) ...[
            const SizedBox(height: 8),
            Text(_statusMessage!, style: const TextStyle(color: Color(0xFFFFC36B), fontSize: 12)),
          ],
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: _toggleRecording,
                icon: Icon(_isRecording ? Icons.stop_circle_outlined : Icons.fiber_manual_record),
                label: Text(_isRecording ? 'ЗУПИНИТИ CSV-ЛОГ' : 'ЗАПИС ЛОГУ (CSV)'),
                style: FilledButton.styleFrom(backgroundColor: _isRecording ? const Color(0xFFB93845) : null),
              ),
              OutlinedButton.icon(
                onPressed: _tripRows.length > 1 && !_isRecording ? _exportTripCsv : null,
                icon: const Icon(Icons.ios_share),
                label: Text('ЕКСПОРТ CSV · ${_tripRows.length > 1 ? _tripRows.length - 1 : 0}'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Text('ГРАФІК У РЕАЛЬНОМУ ЧАСІ', style: TextStyle(fontSize: 11, letterSpacing: 1.2, fontWeight: FontWeight.w900, color: Color(0xFF91A4A9))),
          const SizedBox(height: 10),
          Expanded(child: Container(padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: const Color(0xFF131D21), borderRadius: BorderRadius.circular(18), border: Border.all(color: const Color(0xFF293A40))), child: _points.length < 2 ? const Center(child: Text('Очікування відповіді від ЕБУ…')) : LineChart(LineChartData(
            minY: _selected.minY, maxY: _selected.maxY,
            gridData: const FlGridData(show: true),
            borderData: FlBorderData(show: true),
            titlesData: const FlTitlesData(
              topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
              rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
              bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
            ),
            lineBarsData: [LineChartBarData(
              spots: _points, isCurved: true, color: colors.primary, barWidth: 2,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(show: true, color: colors.primary.withValues(alpha: 0.12)),
            )],
          )))),
          const SizedBox(height: 10),
          Text(widget.adapter.isConnected ? 'Підключено: ${widget.adapter.name}' : 'З’єднання з адаптером втрачено.'),
        ]),
      ),
    );
  }
}
