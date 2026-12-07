import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sokol_obd2_scanner/core/adapters/diagnostic_adapter.dart';
import 'package:sokol_obd2_scanner/core/services/live_data_poller.dart';

class _FakeAdapter implements DiagnosticAdapter {
  final List<String> commands = [];
  bool connected = true;

  @override
  String get name => 'fake';

  @override
  bool get isConnected => connected;

  @override
  bool get supportsKw1281 => false;

  @override
  bool get supportsVagTp20 => false;

  @override
  bool get supportsIsoTpLarge => false;

  @override
  Future<void> connect() async => connected = true;

  @override
  Future<void> disconnect() async => connected = false;

  @override
  Future<double> readBatteryVoltage() async => 12.4;

  @override
  Future<void> selectModule(ModuleTarget module, BusProtocol protocol) async {}

  @override
  Future<String> sendCommand(
    String command, {
    Duration timeout = const Duration(seconds: 4),
  }) async {
    commands.add(command);
    return 'response:$command';
  }
}

void main() {
  test('polls RPM and speed every cycle and slow PIDs every fifth cycle', () async {
    final adapter = _FakeAdapter();
    final poller = LiveDataPoller(adapter);
    final received = <String>[];
    final completed = Completer<void>();

    poller.start((pid, raw) {
      received.add(pid);
      // First cycle has five PIDs, followed by two fast PIDs on cycle two.
      if (received.length >= 7 && !completed.isCompleted) {
        completed.complete();
      }
    });

    await completed.future.timeout(const Duration(seconds: 2));
    await poller.stop();

    expect(
      adapter.commands.take(7).toList(),
      ['010C', '010D', '0105', '0110', 'ATRV', '010C', '010D'],
    );
  });

  test('adds the selected extra PID only on the slow cadence', () async {
    final adapter = _FakeAdapter();
    final poller = LiveDataPoller(adapter);
    var ticks = 0;
    final completed = Completer<void>();

    poller.start(
      (pid, raw) {
        if (pid == '010F') ticks++;
        if (ticks == 1 && !completed.isCompleted) completed.complete();
      },
      additionalPid: () => '010F',
    );

    await completed.future.timeout(const Duration(seconds: 2));
    await poller.stop();

    expect(adapter.commands, ['010C', '010D', '0105', '0110', 'ATRV', '010F']);
  });
}
