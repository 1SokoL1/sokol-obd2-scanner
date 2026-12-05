import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;

/// Executes reviewed JSON diagnostic procedures; vehicle commands stay in assets.
class ScriptRunner {
  ScriptRunner({required this.sendCommand, required this.showInstruction, required this.confirmAction, required this.onProgress});
  final Future<String> Function(String command) sendCommand;
  final Future<void> Function(String text) showInstruction;
  final Future<bool> Function(String text) confirmAction;
  final void Function(String message) onProgress;

  Future<Map<String, dynamic>> load(String assetPath) async {
    final decoded = jsonDecode(await rootBundle.loadString(assetPath));
    if (decoded is! Map<String, dynamic>) throw const FormatException('Script root must be a JSON object.');
    return decoded;
  }

  Future<void> runAsset({required String assetPath, required String vehicleProfile}) async =>
      run(script: await load(assetPath), vehicleProfile: vehicleProfile);

  Future<void> run({required Map<String, dynamic> script, required String vehicleProfile}) async {
    final id = script['id'];
    if (script['enabled'] != true) throw StateError('Сценарій $id вимкнений: потрібна перевірка сумісності.');
    if (script['verified'] != true) throw StateError('Сценарій $id не пройшов технічну перевірку.');
    final profiles = script['vehicleProfiles'];
    if (profiles is! List || !profiles.contains(vehicleProfile)) throw StateError('Сценарій $id не підтверджений для $vehicleProfile.');
    final protocol = script['protocol'];
    final ecu = script['ecu'];
    if (protocol is! String || protocol.isEmpty || ecu is! Map || ecu['requestAddress'] == null || ecu['responseAddress'] == null) {
      throw StateError('Для сценарію $id не задані перевірені протокол та адреси ECU.');
    }
    final preconditions = script['preconditions'];
    if (preconditions is List) {
      for (final condition in preconditions.whereType<String>()) {
        await showInstruction(condition);
      }
    }
    final steps = script['steps'];
    if (steps is! List) throw const FormatException('Поле steps має бути масивом.');
    final risk = script['riskLevel'] as String? ?? 'high';
    if (risk == 'high' || risk == 'critical') {
      final accepted = await confirmAction('Процедура "$id" має рівень ризику "$risk". Переконайтеся, що автомобіль підготовлений, і підтвердіть запуск.');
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
          final response = await sendCommand(command);
          final expected = rawStep['expectPrefix'];
          if (expected is String && !response.trimLeft().startsWith(expected)) throw StateError('Несподівана відповідь на ' + command + '. Очікувалося "' + expected + '", отримано "' + response + '".');
          final reject = rawStep['rejectPrefixes'];
          if (reject is List && reject.whereType<String>().any((prefix) => response.contains(prefix))) throw StateError('ECU відхилив команду ' + command + ': ' + response);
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
