import 'package:flutter_test/flutter_test.dart';
import 'package:sokol_obd2_scanner/core/protocol/supported_pid_parser.dart';

void main() {
  group('parseSupportedPids', () {
    test('decodes PID 01-20 bitmap without spaces', () {
      final result = parseSupportedPids('4100BE3EB813');
      expect(result, containsAll(['0105', '010B', '010C', '010D', '0110']));
      expect(result, contains('0120'));
    });

    test('decodes PID 21-40 bitmap with spaces and prompt', () {
      final result = parseSupportedPids('41 20 80 00 00 01 >', baseOffset: 0x20);
      expect(result, contains('0121'));
      expect(result, contains('0140'));
    });

    test('returns empty set for truncated or invalid responses', () {
      expect(parseSupportedPids('NO DATA'), isEmpty);
      expect(parseSupportedPids('4100AABB'), isEmpty);
      expect(parseSupportedPids('4120FFFFFFFF', baseOffset: 0x10), isEmpty);
    });

    test('detects continuation PID 0120', () {
      expect(supportsNextPidRange({'010C', '0120'}), isTrue);
      expect(supportsNextPidRange({'010C'}), isFalse);
    });
  });
}
