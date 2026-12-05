import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;
import 'compatibility_validator.dart';
import 'uds_pending_response_handler.dart';

/// Executes reviewed JSON diagnostic procedures; vehicle commands stay in assets.
class ScriptRunner {
  ScriptRunner({required this.sendCommand, required this.configureBus, required this.showInstruction, required this.confirmAction, required this.onProgress, this.waitForNextResponse, this.validator = const CompatibilityValidator()});
  final Future<String> Function(String command) sendCommand;
  final Future<void> Function(Map<String, dynamic> targetEcu) configureBus;
  final Future<void> Function(String text) showInstruction;
  final Future<bool> Function(String text) confirmAction;
  final void Function(String message) onProgress;
  final Future<String> Function(Duration timeout)? waitForNextResponse;
  final CompatibilityValidator validator;

  Future<Map<String, dynamic>> load(String assetPath) async {
    final decoded = jsonDecode(await rootBundle.loadString(assetPath));
    if (decoded is! Map<String, dynamic>) throw const FormatException('Script root must be a JSON object.');
    return decoded;
  }

  Future<void> runAsset({required String assetPath, required Map<String, dynamic> vehicleProfile}) async =>
      run(script: await load(assetPath), vehicleProfile: vehicleProfile);

  Future<void> run({required Map<String, dynamic> script, required Map<String, dynamic> vehicleProfile}) async {
    final id = script['id'];
    final compatibility = validator.validate(vehicle: vehicleProfile, script: script);
    if (!compatibility.compatible) throw StateError('Запуск ' + id.toString() + ' заблоковано: ' + compatibility.reason);

    // Accept the legacy ecu key while scripts migrate to target_ecu.
    final rawTarget = script['target_ecu'] ?? script['ecu'];
    if (rawTarget is! Map) throw StateError('Для сценарію ' + id.toString() + ' не визначено цільовий ECU.');
    final target = Map<String, dynamic>.from(rawTarget);
    await configureBus(target);

    final preconditions = script['preconditions'];
    if (preconditions is List) {
      for (final condition in preconditions.whereType<String>()) { await showInstruction(condition); }
    }
    final steps = script['steps'];
    if (steps is! List) throw const FormatException('Поле steps має бути масивом.');
    final risk = script['riskLevel'] as String? ?? 'high';
    if (risk == 'high' || risk == 'critical') {
      final accepted = await confirmAction('Процедура "' + id.toString() + '" має рівень ризику "' + risk + '". Переконайтеся, що автомобіль підготовлений, і підтвердіть запуск.');
      if (!accepted) throw StateError('Користувач скасував процедуру.');
    }
    for (var index = 0; index < steps.length; index++) {
      final rawStep = steps[index];
      if (rawStep is! Map<String, dynamic>) throw FormatException('Некоректний крок №' + (index + 1).toString() + '.');
      final type = rawStep['type'];
      onProgress('Крок ' + (index + 1).toString() + '/' + steps.length.toString() + ': ' + type.toString());
      switch (type) {
        case 'instruction':
          final text = rawStep['text'];
          if (text is! String || text.isEmpty) throw const FormatException('instruction.text обов’язковий.');
          await showInstruction(text);
          break;
        case 'confirm':
          final prompt = rawStep['text'];
          if (prompt is! String || prompt.isEmpty) throw const FormatException('confirm.text обов’язковий.');
          if (!await confirmAction(prompt)) throw StateError('Користувач скасував процедуру.');
          break;
        case 'command':
          final command = rawStep['command'];
          if (command is! String || !_isAllowedCommand(command)) throw const FormatException('Команда відсутня або має недозволений формат.');
          var response = await sendCommand(command);
          if (RegExp(r'^\s*7F\s*[0-9A-Fa-f]{2}\s*78').hasMatch(response)) {
            final waitForNext = waitForNextResponse;
            if (waitForNext == null) {
              throw StateError('Транспорт не підтримує отримання відкладеної відповіді після 7F xx 78.');
            }
            response = await const UdsPendingResponseHandler().resolve(
              initialResponse: response,
              waitForNextResponse: waitForNext,
            );
          }
          final expected = rawStep['expectPrefix'];
          if (expected is String && !response.replaceAll(' ', '').toUpperCase().startsWith(expected.replaceAll(' ', '').toUpperCase())) {
            throw StateError('Несподівана відповідь на ' + command + '. Очікувалося "' + expected + '", отримано "' + response + '".');
          }
          final reject = rawStep['rejectPrefixes'];
          if (reject is List && reject.whereType<String>().any((prefix) => response.toUpperCase().contains(prefix.toUpperCase()))) {
            throw StateError('ECU відхилив команду ' + command + ': ' + response);
          }
          if (response.replaceAll(' ', '').toUpperCase().startsWith('7F')) throw StateError('Негативна відповідь ECU: ' + response);
          break;
        case 'success':
          onProgress(rawStep['text'] as String? ?? 'Крок виконано.');
          break;
        case 'delay':
          final milliseconds = rawStep['milliseconds'];
          if (milliseconds is! int || milliseconds < 0 || milliseconds > 30000) throw const FormatException('delay має бути від 0 до 30000 мс.');
          await Future<void>.delayed(Duration(milliseconds: milliseconds));
          break;
        default:
          throw FormatException('Невідомий тип кроку: ' + type.toString());
      }
    }
    onProgress(script['completionMessage'] as String? ?? 'Сценарій завершено.');
  }

  bool _isAllowedCommand(String command) {
    final normalized = command.trim().toUpperCase();
    if (normalized.isEmpty || normalized.contains(RegExp(r'[\r\n>]'))) return false;
    return RegExp(r'^(AT[A-Z0-9]+(?: [A-Z0-9]+)*|[0-9A-F ]+)$').hasMatch(normalized);
  }
}
