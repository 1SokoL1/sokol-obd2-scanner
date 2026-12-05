import 'package:flutter_test/flutter_test.dart';
import 'package:sokol_obd2_scanner/core/iso_tp_reassembler.dart';
import 'package:sokol_obd2_scanner/core/uds_pending_response_handler.dart';

void main() {
  group('IsoTpReassembler', () {
    test('returns Single Frame payload', () {
      final parser = IsoTpReassembler();
      expect(parser.add(const IsoTpCanFrame(canId: 0x7E8, data: [0x03, 0x41, 0x0C, 0x1A, 0, 0, 0, 0])), [0x41, 0x0C, 0x1A]);
    });

    test('joins First Frame and Consecutive Frames', () {
      final parser = IsoTpReassembler();
      expect(parser.add(const IsoTpCanFrame(canId: 0x7E8, data: [0x10, 0x0A, 0x62, 0xF1, 0x90, 0x56, 0x57, 0x57])), isNull);
      expect(parser.add(const IsoTpCanFrame(canId: 0x7E8, data: [0x21, 0x5A, 0x5A, 0x5A, 0x31, 0x4A, 0x58, 0x5A])), [0x62, 0xF1, 0x90, 0x56, 0x57, 0x57, 0x5A, 0x5A, 0x5A, 0x31]);
      expect(parser.isReceiving, isFalse);
    });

    test('rejects out-of-sequence Consecutive Frame', () {
      final parser = IsoTpReassembler();
      parser.add(const IsoTpCanFrame(canId: 0x7E8, data: [0x10, 0x0A, 1, 2, 3, 4, 5, 6]));
      expect(() => parser.add(const IsoTpCanFrame(canId: 0x7E8, data: [0x22, 7, 8, 9, 10, 0, 0, 0])), throwsFormatException);
    });
  });

  test('waits through one or more UDS ResponsePending replies', () async {
    final queued = <String>['7F 31 78', '71 01 00'];
    const handler = UdsPendingResponseHandler();
    final result = await handler.resolve(
      initialResponse: '7F 31 78',
      waitForNextResponse: (_) async => queued.removeAt(0),
    );
    expect(result, '710100');
  });
}
