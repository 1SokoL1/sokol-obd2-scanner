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
    PidDefinition(pid: '0105', titleUa: 'Температура ОЖ', unit: '°C', minY: -20, maxY: 130, formula: _coolant),
    PidDefinition(pid: '0111', titleUa: 'Положення дроселя', unit: '%', minY: 0, maxY: 100, formula: _throttle),
  ];
  static double _rpm(List<int> b) => b.length >= 2 ? (b[0] * 256 + b[1]) / 4 : 0;
  static double _coolant(List<int> b) => b.isNotEmpty ? (b[0] - 40).toDouble() : 0;
  static double _throttle(List<int> b) => b.isNotEmpty ? b[0] * 100 / 255 : 0;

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
          final raw = await widget.adapter.sendCommand(selected.pid, timeout: const Duration(seconds: 3));
          final value = _parse(raw, selected);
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

  double? _parse(String raw, PidDefinition pid) {
    final hex = raw.toUpperCase().replaceAll(RegExp(r'[^0-9A-F]'), '');
    final marker = '41${pid.pid.substring(2)}';
    final index = hex.indexOf(marker);
    if (index < 0) return null;
    final data = hex.substring(index + marker.length);
    final bytes = <int>[];
    for (var i = 0; i + 2 <= data.length; i += 2) {
      final value = int.tryParse(data.substring(i, i + 2), radix: 16);
      if (value != null) bytes.add(value);
    }
    return pid.formula(bytes);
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
