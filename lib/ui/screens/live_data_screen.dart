import 'dart:async';
import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/adapters/diagnostic_adapter.dart';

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
    PidDefinition(pid: '0105', titleUa: 'Температура охолоджувальної рідини', unit: '°C', minY: -40, maxY: 130, formula: _temperature),
    PidDefinition(pid: 'ATRV', titleUa: 'Напруга бортмережі (ELM327)', unit: 'В', minY: 10, maxY: 16, formula: _unused),
    PidDefinition(pid: '0142', titleUa: 'Напруга ECU', unit: 'В', minY: 10, maxY: 16, formula: _voltage),
    PidDefinition(pid: '0110', titleUa: 'Витрата повітря MAF', unit: 'г/с', minY: 0, maxY: 150, formula: _maf),
    PidDefinition(pid: '010F', titleUa: 'Температура впуску', unit: '°C', minY: -40, maxY: 100, formula: _temperature),
    PidDefinition(pid: '0111', titleUa: 'Положення дроселя', unit: '%', minY: 0, maxY: 100, formula: _throttle),
    PidDefinition(pid: '0106', titleUa: 'Коротка корекція палива STFT', unit: '%', minY: -100, maxY: 100, formula: _fuelTrim),
    PidDefinition(pid: '0107', titleUa: 'Довга корекція палива LTFT', unit: '%', minY: -100, maxY: 100, formula: _fuelTrim),
  ];
  static double _unused(List<int> b) => 0;
  static double _rpm(List<int> b) => b.length >= 2 ? (b[0] * 256 + b[1]) / 4 : 0;
  static double _speed(List<int> b) => b.isNotEmpty ? b[0].toDouble() : 0;
  static double _temperature(List<int> b) => b.isNotEmpty ? (b[0] - 40).toDouble() : 0;
  static double _voltage(List<int> b) => b.length >= 2 ? (b[0] * 256 + b[1]) / 1000 : 0;
  static double _maf(List<int> b) => b.length >= 2 ? (b[0] * 256 + b[1]) / 100 : 0;
  static double _throttle(List<int> b) => b.isNotEmpty ? b[0] * 100 / 255 : 0;
  static double _fuelTrim(List<int> b) => b.isNotEmpty ? (b[0] - 128) * 100 / 128 : 0;

  PidDefinition _selected = _pids.first;
  final List<FlSpot> _points = [];
  double _value = 0, _x = 0;
  bool _polling = false, _alive = true;

  @override
  void initState() { super.initState(); _poll(); }

  @override
  void dispose() { _alive = false; super.dispose(); }

  Future<void> _poll() async {
    if (_polling) return;
    _polling = true;
    try {
      while (_alive && mounted && widget.adapter.isConnected) {
        final selected = _selected;
        try {
          final raw = await widget.adapter.sendCommand(
            selected.pid == 'ATRV' ? 'ATRV' : selected.pid,
            timeout: const Duration(seconds: 5),
          );
          var value = selected.pid == 'ATRV'
              ? _parseAdapterVoltage(raw)
              : parseObdPid(selected.pid, raw);
          // Some Golf IV ECUs do not implement PID 0142; use adapter voltage.
          if (selected.pid == '0142' && value == null) {
            final adapterVoltage = await widget.adapter.sendCommand(
              'ATRV',
              timeout: const Duration(seconds: 3),
            );
            value = _parseAdapterVoltage(adapterVoltage);
          }
          if (value != null && mounted && selected == _selected) {
            setState(() {
              _value = value;
              _x += 1;
              _points.add(FlSpot(_x, value));
              if (_points.length > 50) _points.removeAt(0);
            });
          }
        } catch (_) {}
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    } finally { _polling = false; }
  }

  double? _parseAdapterVoltage(String raw) {
    final match = RegExp(r'([0-9]+(?:\.[0-9]+)?)\s*V?', caseSensitive: false)
        .firstMatch(raw.replaceAll('>', '').trim());
    return double.tryParse(match?.group(1) ?? '');
  }

  void _select(PidDefinition? pid) {
    if (pid == null) return;
    setState(() { _selected = pid; _points.clear(); _x = 0; _value = 0; });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [Text('LIVE DATA'), Text('ПОТОЧНІ ПАРАМЕТРИ ДВИГУНА', style: TextStyle(fontSize: 9, letterSpacing: 1.1, color: Color(0xFF91A4A9)))])),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DropdownButtonFormField<PidDefinition>(
            initialValue: _selected,
            decoration: const InputDecoration(labelText: 'Параметр'),
            items: _pids.map((p) => DropdownMenuItem(value: p, child: Text(p.titleUa))).toList(),
            onChanged: _select,
          ),
          const SizedBox(height: 16),
          Card(color: const Color(0xFF14251F), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: colors.primary.withValues(alpha: 0.25))), child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(children: [
              Text(_selected.titleUa.toUpperCase(), style: const TextStyle(fontSize: 11, letterSpacing: 1.2, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Text('${_value.toStringAsFixed(1)} ${_selected.unit}',
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold, color: colors.onPrimaryContainer)),
            ]),
          )),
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


/// Parses a Mode 01 PID response after removing ELM prompts and status text.
double? parseObdPid(String pid, String rawResponse) {
  final withoutStatus = rawResponse
      .replaceAll(RegExp(r'SEARCHING\.{0,3}', caseSensitive: false), '')
      .replaceAll('>', '');
  final clean = withoutStatus.replaceAll(RegExp(r'[^0-9A-Fa-f]'), '').toUpperCase();
  final normalizedPid = pid.toUpperCase();
  if (!RegExp(r'^01[0-9A-F]{2}$').hasMatch(normalizedPid)) return null;
  final expectedHeader = '41' + normalizedPid.substring(2);
  final idx = clean.indexOf(expectedHeader);
  if (idx < 0) return null;

  final dataHex = clean.substring(idx + expectedHeader.length);
  final requiredBytes = const {
    '010C': 2, '010D': 1, '0105': 1, '0142': 2,
    '0110': 2, '010F': 1, '0111': 1, '0106': 1, '0107': 1,
  }[normalizedPid];
  if (requiredBytes == null || dataHex.length < requiredBytes * 2) return null;
  final bytes = <int>[];
  for (var i = 0; i < requiredBytes * 2; i += 2) {
    final byte = int.tryParse(dataHex.substring(i, i + 2), radix: 16);
    if (byte == null) return null;
    bytes.add(byte);
  }
  return switch (normalizedPid) {
    '010C' => (bytes[0] * 256 + bytes[1]) / 4.0,
    '010D' => bytes[0].toDouble(),
    '0105' || '010F' => (bytes[0] - 40).toDouble(),
    '0110' => (bytes[0] * 256 + bytes[1]) / 100.0,
    '0111' => bytes[0] * 100 / 255.0,
    '0106' || '0107' => (bytes[0] - 128) * 100 / 128.0,
    '0142' => (bytes[0] * 256 + bytes[1]) / 1000.0,
    _ => null,
  };
}
