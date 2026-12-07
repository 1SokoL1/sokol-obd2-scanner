import 'dart:async';
import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/adapters/diagnostic_adapter.dart';
import '../../core/protocol/obd_pid_parser.dart';
import '../../core/services/live_data_poller.dart';

class PidDefinition {
  const PidDefinition({required this.pid, required this.titleUa, required this.unit, required this.minY, required this.maxY, required this.formula});
  final String pid, titleUa, unit;
  final double minY, maxY;
  final double Function(List<int>) formula;
}

class LiveDataScreen extends StatefulWidget {
  const LiveDataScreen({super.key, required this.adapter});
  final DiagnosticAdapter adapter;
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
  // Standard PID 010B reports absolute pressure in kPa. Convert to gauge boost.
  static double _boostBar(List<int> b) => b.isNotEmpty ? (b[0] - 100) / 100.0 : 0;
  static double _temperature(List<int> b) => b.isNotEmpty ? (b[0] - 40).toDouble() : 0;
  static double _voltage(List<int> b) => b.length >= 2 ? (b[0] * 256 + b[1]) / 1000 : 0;
  static double _maf(List<int> b) => b.length >= 2 ? (b[0] * 256 + b[1]) / 100 : 0;
  static double _throttle(List<int> b) => b.isNotEmpty ? b[0] * 100 / 255 : 0;
  static double _fuelTrim(List<int> b) => b.isNotEmpty ? (b[0] - 128) * 100 / 128 : 0;

  PidDefinition _selected = _pids.first;
  final List<FlSpot> _points = [];
  double _value = 0, _x = 0;
  bool _alive = true, _hasValue = false;
  late final LiveDataPoller _poller;
  final Map<String, String> _latestRaw = {};
  bool _usingAdapterVoltageFallback = false;
  String? _statusMessage;
  DateTime? _overboostSince;
  bool _overboostWarning = false;

  @override
  void initState() {
    super.initState();
    _poller = LiveDataPoller(widget.adapter);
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
    super.dispose();
  }

  void _handlePollData(String pid, String raw) {
    _latestRaw[pid] = raw;
    if (!mounted || !_alive || pid != _selected.pid) return;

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

  String? _referenceForPid(String pid) => switch (pid) {
    '010C' => 'Орієнтир для прогрітого двигуна на холостому ходу: приблизно 860–903 об/хв. Точне значення залежить від коду двигуна та ECU.',
    '0105' => 'Після повного прогрівання орієнтир температури ОР: приблизно 85–92 °C. Перевіряйте фактичне значення G62.',
    '0110' => 'Для прогрітого 1.9 TDI на холостому ходу часто орієнтуються приблизно на 3,5–5,5 г/с. EGR, прошивка та стан двигуна змінюють показник.',
    '010B' => _selected.unit == 'bar'
        ? 'Показано відносний наддув: (MAP − 100 кПа) / 100. На заглушеному двигуні очікується близько 0,00 bar. Орієнтир під навантаженням залежить від коду двигуна та прошивки.'
        : 'PID 010B показує абсолютний тиск у кПа. На заглушеному двигуні значення зазвичай близьке до атмосферного тиску.',
    '010F' => 'Показує температуру повітря на впуску. Після інтеркулера температура змінюється залежно від навантаження та погоди.',
    _ => null,
  };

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
            items: _pids.map((p) => DropdownMenuItem(value: p, child: Text(p.titleUa))).toList(),
            onChanged: _select,
          ),
          if (_referenceForPid(_selected.pid) case final reference?) ...[\n            const SizedBox(height: 8),\n            Text(reference, style: const TextStyle(fontSize: 11, color: Color(0xFF91A4A9))),\n          ],\n          const SizedBox(height: 16),\n          Card(color: boostAlert ? const Color(0xFF3A171B) : const Color(0xFF14251F), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: boostAlert ? const Color(0xFFFF5964) : colors.primary.withValues(alpha: 0.25), width: boostAlert ? 2 : 1)), child: Padding(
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
