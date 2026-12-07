enum DataConfidence {
  verifiedByEcu,
  userVerified,
  referenceBaseline,
}

class ProfileValue<T> {
  const ProfileValue({required this.value, required this.confidence, this.source});
  final T? value;
  final DataConfidence confidence;
  final String? source;
}

/// Vehicle facts are kept separate from calibration/reference guidance.
class VehicleProfile {
  const VehicleProfile({
    this.ecuVin,
    this.userVin,
    this.engineCode,
    this.supportedPids = const {},
    this.supportedPidBitmapValid = false,
    this.calibrationIds = const [],
    this.cvns = const [],
    this.ecuNames = const [],
    this.adapterBatteryVoltage,
    this.referenceRanges = const {},
  });

  final ProfileValue<String>? ecuVin;
  final ProfileValue<String>? userVin;
  final ProfileValue<String>? engineCode;
  final ProfileValue<Set<String>> supportedPids;
  final bool supportedPidBitmapValid;
  final ProfileValue<List<String>> calibrationIds;
  final ProfileValue<List<String>> cvns;
  final ProfileValue<List<String>> ecuNames;
  final ProfileValue<double>? adapterBatteryVoltage;
  final Map<String, String> referenceRanges;

  bool get ecuReportsMapPid => supportedPidBitmapValid &&
      (supportedPids.value?.contains('010B') ?? false);
}
