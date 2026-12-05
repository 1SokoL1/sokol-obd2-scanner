/// Compatibility checks for service-script metadata and a discovered vehicle profile.
/// Missing identity data fails closed; VIN alone never authorizes a procedure.
class CompatibilityResult {
  const CompatibilityResult(this.compatible, this.reason);
  final bool compatible;
  final String reason;
}

class CompatibilityValidator {
  const CompatibilityValidator();

  CompatibilityResult validate({required Map<String, dynamic> vehicle, required Map<String, dynamic> script}) {
    if (script['enabled'] != true || script['verified'] != true) {
      return const CompatibilityResult(false, 'Сценарій не активований або не пройшов перевірку.');
    }
    final compatibility = script['compatibility'];
    if (compatibility is! Map) return const CompatibilityResult(false, 'Відсутні правила сумісності.');
    final make = vehicle['make'];
    final year = vehicle['year'];
    final ecu = vehicle['ecu_part_number'];
    final ecuId = vehicle['ecu_id'];
    final protocol = vehicle['protocol'];
    if (make is! String || make.isEmpty) return const CompatibilityResult(false, 'Марку автомобіля не визначено.');
    if (year is! int) return const CompatibilityResult(false, 'Рік випуску не визначено.');
    final makes = compatibility['supported_makes'];
    if (makes is List && makes.isNotEmpty && !makes.contains(make)) {
      return CompatibilityResult(false, 'Марка ' + make + ' не підтримується цим сценарієм.');
    }
    final minYear = compatibility['min_year'];
    final maxYear = compatibility['max_year'];
    if (minYear is int && year < minYear || maxYear is int && year > maxYear) {
      return CompatibilityResult(false, 'Рік ' + year.toString() + ' поза підтримуваним діапазоном.');
    }
    final prefixes = compatibility['required_ecu_part_prefixes'];
    if (prefixes is List && prefixes.isNotEmpty) {
      if (ecu is! String || !prefixes.whereType<String>().any(ecu.startsWith)) {
        return const CompatibilityResult(false, 'Номер блока ECU не підтверджений для цього сценарію.');
      }
    }
    final requiredEcuId = compatibility['required_ecu_id'];
    if (requiredEcuId != null && requiredEcuId != ecuId) {
      return const CompatibilityResult(false, 'Ідентифікатор ECU не збігається.');
    }
    final requiredProtocol = script['protocol'];
    if (requiredProtocol != null && requiredProtocol != protocol) {
      return const CompatibilityResult(false, 'Протокол автомобіля не збігається з вимогами сценарію.');
    }
    final vehicleProfiles = script['vehicleProfiles'];
    final profileId = vehicle['profile_id'];
    if (vehicleProfiles is! List || profileId is! String || !vehicleProfiles.contains(profileId)) {
      return const CompatibilityResult(false, 'Точний профіль автомобіля не підтверджений.');
    }

    // Accept both the target_ecu schema and legacy ecu schema, but fail closed
    // unless request/response addressing and bus protocol are explicitly set.
    final target = script['target_ecu'] ?? script['ecu'];
    if (target is! Map) return const CompatibilityResult(false, 'Цільовий ECU не визначено.');
    final tx = target['tx_header'] ?? target['requestAddress'];
    final rx = target['rx_header'] ?? target['responseAddress'];
    final bus = target['bus_type'] ?? target['protocol'];
    if (tx == null || rx == null || bus == null) {
      return const CompatibilityResult(false, 'Адресація та тип шини ECU не підтверджені.');
    }
    return const CompatibilityResult(true, 'Сумісність підтверджена за наявними метаданими.');
  }
}
