import 'package:flutter_test/flutter_test.dart';
import 'package:sokol_obd2_scanner/core/protocol/readiness_parser.dart';

void main() {
  group('parseReadinessPid0101', () {
    test('decodes MIL on and stored DTC count from byte A', () {
      final result = parseReadinessPid0101('41 01 83 07 65 00');
      expect(result, isNotNull);
      expect(result!.milOn, isTrue);
      expect(result.storedDtcCount, 3);
      expect(result.supportedMonitorByteB, 0x07);
      expect(result.incompleteMonitorByteC, 0x65);
    });

    test('decodes MIL off and zero stored DTC count', () {
      final result = parseReadinessPid0101('41 01 00 00 00 00');
      expect(result, isNotNull);
      expect(result!.milOn, isFalse);
      expect(result.storedDtcCount, 0);
    });

    test('returns null for unsupported or truncated response', () {
      expect(parseReadinessPid0101('NO DATA'), isNull);
      expect(parseReadinessPid0101('41 01 80'), isNull);
      expect(parseReadinessPid0101('41 0C 1A F8'), isNull);
    });
  });
}
