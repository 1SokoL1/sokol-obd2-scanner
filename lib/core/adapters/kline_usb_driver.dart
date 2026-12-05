import 'dart:async';
import 'dart:typed_data';
import 'package:usb_serial/usb_serial.dart';
import 'diagnostic_adapter.dart';

/// Android USB-serial transport foundation for KKL interfaces.
/// This is not yet a validated KW1281 implementation: usb_serial does not
/// expose a portable 5-baud init/break primitive required by many VAG ECUs.
class KLineUsbDriver implements DiagnosticAdapter {
  UsbPort? _port;
  StreamSubscription<Uint8List>? _subscription;
  final List<int> _received = [];
  final Completer<void> _unused = Completer<void>();

  @override
  String get name => 'USB K-Line / KKL (transport foundation)';
  @override
  bool get isConnected => _port != null;
  @override
  bool get supportsKw1281 => false;
  @override
  bool get supportsVagTp20 => false;
  @override
  bool get supportsIsoTpLarge => false;

  @override
  Future<void> connect() async {
    final devices = await UsbSerial.listDevices();
    if (devices.isEmpty) throw StateError('USB KKL не знайдено. Перевірте OTG та дозвіл USB.');
    final port = await devices.first.create();
    if (port == null || !await port.open()) throw StateError('Не вдалося відкрити USB-порт.');
    _port = port;
    await port.setPortParameters(10400, UsbPort.DATABITS_8, UsbPort.STOPBITS_1, UsbPort.PARITY_NONE);
    _subscription = port.inputStream?.listen(_received.addAll, onError: (Object e) {
      _received.clear();
    });
  }

  @override
  Future<void> disconnect() async {
    await _subscription?.cancel();
    _subscription = null;
    final port = _port;
    _port = null;
    await port?.close();
    _received.clear();
  }

  @override
  Future<double> readBatteryVoltage() async =>
      throw UnsupportedError('USB KKL зазвичай не передає вимір напруги АКБ.');

  @override
  Future<void> selectModule(ModuleTarget module, BusProtocol protocol) async {
    if (_port == null) throw StateError('USB K-Line не підключено.');
    throw UnsupportedError(
      'KW1281 5-baud init ще не реалізовано/перевірено. Не надсилаємо запити до ABS/SRS, щоб не створювати хибну діагностику.',
    );
  }

  @override
  Future<String> sendCommand(String command, {Duration timeout = const Duration(seconds: 4)}) async {
    if (_port == null) throw StateError('USB K-Line не підключено.');
    throw UnsupportedError('Сирий USB-транспорт готовий, але кадрування та підтвердження KW1281 ще не реалізовані.');
  }
}
