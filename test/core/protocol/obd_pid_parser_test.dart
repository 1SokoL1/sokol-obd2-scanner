import 'package:flutter_test/flutter_test.dart';
import 'package:sokol_obd2_scanner/core/protocol/obd_pid_parser.dart';

void main() {
  group('parseObdPid', () {
    test('decodes RPM from a spaced response', () {
      expect(parseObdPid('010C', 'SEARCHING...\r\n41 0C 1A F8\r\n>'), 1726.0);
    });
    test('decodes speed and coolant temperature', () {
      expect(parseObdPid('010D', '41 0D 64>'), 100.0);
      expect(parseObdPid('0105', '41 05 7B'), 83.0);
    });
    test('decodes voltage and MAF', () {
      expect(parseObdPid('0142', '41 42 38 40'), 14.4);
      expect(parseObdPid('0110', '41 10 03 E8'), 10.0);
    });
    test('decodes absolute manifold pressure and intake air temperature', () {
      expect(parseObdPid('010B', '41 0B 64'), 100.0);
      expect(parseObdPid('010F', '41 0F 50'), 40.0);
    });
    test('decodes throttle and fuel trims', () {
      expect(parseObdPid('0111', '41 11 FF'), 100.0);
      expect(parseObdPid('0106', '41 06 80'), 0.0);
      expect(parseObdPid('0107', '41 07 A0'), 25.0);
    });
    test('returns null for unsupported, negative, and truncated replies', () {
      expect(parseObdPid('010C', 'NO DATA'), isNull);
      expect(parseObdPid('010C', 'UNABLE TO CONNECT'), isNull);
      expect(parseObdPid('010C', '41 0D 20'), isNull);
      expect(parseObdPid('0120', '41 20 FF FF FF FF'), isNull);
      expect(parseObdPid('ATRV', '14.2V'), isNull);
      expect(parseObdPid('010C', '41 0C 1A'), isNull);
    });
  });
}
