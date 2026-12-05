import 'diagnostic_adapter.dart';

/// STN-family Wi-Fi transport. Capabilities are enabled only after STI identifies
/// an STN device; exact TP 2.0 support still depends on adapter firmware/protocol.
class Stn2120Driver extends Elm327WifiDriver {
  Stn2120Driver({super.host = '192.168.0.10', super.port = 35000});

  bool _verifiedStn = false;

  @override
  String get name => 'STN / vLinker / OBDLink ($host:$port)';

  @override
  bool get supportsVagTp20 => false; // TP 2.0 handshake not implemented/verified yet

  @override
  bool get supportsIsoTpLarge => _verifiedStn;

  @override
  Future<void> connect() async {
    await super.connect();
    try {
      final identity = (await sendCommand('STI')).toUpperCase();
      _verifiedStn = identity.contains('STN');
      if (!_verifiedStn) {
        throw StateError('Команда STI не підтвердила адаптер сімейства STN: $identity');
      }
      await sendCommand('ATAL');
    } catch (_) {
      await disconnect();
      rethrow;
    }
  }
}
