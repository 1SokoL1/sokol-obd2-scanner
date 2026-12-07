import 'dart:async';

import '../adapters/diagnostic_adapter.dart';

/// Priority-based polling for slow ELM327 K-Line connections.
///
/// RPM and vehicle speed are requested every cycle. Slower-changing values
/// are requested once every five cycles. All requests go through the adapter's
/// single serialized command queue and wait for its ELM prompt before continuing.
class LiveDataPoller {
  LiveDataPoller(this.adapter, {this.supportedPids, this.supportedPidBitmapValid = false});

  final DiagnosticAdapter adapter;
  final Set<String>? supportedPids;
  final bool supportedPidBitmapValid;

  static const List<String> _fastPids = ['010C', '010D'];
  static const List<String> _slowPids = ['0105', '010B', '0110', 'ATRV'];

  static const Duration _cycleGap = Duration(milliseconds: 50);
  static const Duration _disconnectedPause = Duration(milliseconds: 500);
  static const Duration _errorPause = Duration(milliseconds: 300);
  static const Duration _commandTimeout = Duration(seconds: 5);

  bool _isRunning = false;
  int _tick = 0;
  Future<void>? _loopFuture;

  bool get isRunning => _isRunning;

  void start(
    void Function(String pid, String rawResponse) onData, {
    String? Function()? additionalPid,
    void Function(String pid, Object error)? onError,
  }) {
    if (_isRunning) return;
    _isRunning = true;
    _loopFuture = _loop(
      onData,
      additionalPid: additionalPid,
      onError: onError,
    );
  }

  Future<void> stop() async {
    _isRunning = false;
    await _loopFuture;
    _loopFuture = null;
  }

  Future<void> _loop(
    void Function(String pid, String rawResponse) onData, {
    String? Function()? additionalPid,
    void Function(String pid, Object error)? onError,
  }) async {
    while (_isRunning) {
      if (!adapter.isConnected) {
        await Future<void>.delayed(_disconnectedPause);
        continue;
      }

      var hadError = false;
      final available = supportedPidBitmapValid ? (supportedPids ?? const <String>{}) : null;
      final scheduled = <String>{
        ..._fastPids.where((pid) => available == null || available.contains(pid)),
      };

      if (_tick % 5 == 0) {
        scheduled.addAll(_slowPids.where((pid) => pid == 'ATRV' || available == null || available.contains(pid)));
        final extra = additionalPid?.call()?.trim().toUpperCase();
        if (extra != null && extra.isNotEmpty &&
            (!extra.startsWith('01') || available == null || available.contains(extra))) {
          scheduled.add(extra);
        }
      }

      // Keep fast PIDs first, followed by the slow group, then any selected
      // extra PID. Set insertion order preserves this priority.
      for (final pid in scheduled) {
        if (!_isRunning) break;
        if (!adapter.isConnected) break;

        try {
          final response = await adapter.sendCommand(
            pid,
            timeout: _commandTimeout,
          );
          if (_isRunning) onData(pid, response);
        } catch (error) {
          hadError = true;
          onError?.call(pid, error);
          // A single unsupported PID must not starve RPM/speed on later cycles.
        }
      }

      _tick++;
      await Future<void>.delayed(hadError ? _errorPause : _cycleGap);
    }
  }
}
