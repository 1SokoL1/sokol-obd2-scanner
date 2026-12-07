import 'package:flutter_test/flutter_test.dart';
import 'package:sokol_obd2_scanner/core/dtc/dtc_parser.dart';

void main() {
  group('ObdDtcParser Mode 03', () {

    test('decodes the Golf IV example 4301030171 into P0103 and P0171', () {
      final result = ObdDtcParser.parseMode03Response('4301030171');
      expect(result.isSuccess, isTrue);
      expect(result.codes, ['P0103', 'P0171']);
    });

    test('decodes the same codes with K-Line header and spacing', () {
      final result = ObdDtcParser.parseMode03Response(
        '48 6B 10 43 01 03 01 71\\r\\n>',
      );
      expect(result.isSuccess, isTrue);
      expect(result.codes, ['P0103', 'P0171']);
    });

    test('parses standard codes and ignores empty slots', () {
      const raw = '43 01 02 11 28 00 00\r\n>';
      final result = ObdDtcParser.parseMode03Response(raw);
      expect(result.isSuccess, isTrue);
      expect(result.codes, ['P0102', 'P1128']);
    });

    test('parses K-Line header and trailing checksum', () {
      const raw = 'BUS INIT: ...OK\r\n48 6B 10 43 03 00 04 20 00 00 8A\r\n>';
      final result = ObdDtcParser.parseMode03Response(raw);
      expect(result.isSuccess, isTrue);
      expect(result.codes, ['P0300', 'P0420']);
    });

    test('NO DATA and zero slots mean no stored codes', () {
      final noData = ObdDtcParser.parseMode03Response('NO DATA\r\n>');
      final zeros = ObdDtcParser.parseMode03Response('43 00 00 00 00\r\n>');
      expect(noData.isSuccess, isTrue);
      expect(noData.codes, isEmpty);
      expect(zeros.isSuccess, isTrue);
      expect(zeros.codes, isEmpty);
    });

    test('parses multiple ECU lines and removes duplicates', () {
      const raw = '48 6B 10 43 01 02\r\n48 6B 11 43 04 20\r\n>';
      final result = ObdDtcParser.parseMode03Response(raw);
      expect(result.isSuccess, isTrue);
      expect(result.codes, ['P0102', 'P0420']);
    });

    test('reports adapter errors and missing positive response', () {
      expect(ObdDtcParser.parseMode03Response('UNABLE TO CONNECT').isSuccess, isFalse);
      expect(ObdDtcParser.parseMode03Response('SEARCHING...').isSuccess, isFalse);
    });
  });

  group('ObdDtcParser Mode 07', () {
    test('NO DATA is a successful empty pending-code response', () {
      final result = ObdDtcParser.parseMode07Response('NO DATA\r\n>');
      expect(result.isSuccess, isTrue);
      expect(result.codes, isEmpty);
    });

    test('parses pending codes with real CRLF terminators', () {
      final result = ObdDtcParser.parseMode07Response('47 01 02\r\n>');
      expect(result.isSuccess, isTrue);
      expect(result.codes, ['P0102']);
    });

    test('parses pending codes from multiple ECU lines', () {
      final result = ObdDtcParser.parseMode07Response(
        '48 6B 10 47 01 02\r\n48 6B 11 47 04 20\r\n>',
      );
      expect(result.isSuccess, isTrue);
      expect(result.codes, ['P0102', 'P0420']);
    });
  });

  group('ObdDtcParser Mode 04', () {
    test('accepts positive response 44', () {
      expect(ObdDtcParser.parseMode04Response('44\r\n>'), isTrue);
      expect(ObdDtcParser.parseMode04Response('48 6B 10 44 C5\r\n>'), isTrue);
    });

    test('rejects errors and 44 occurring only after another service byte', () {
      expect(ObdDtcParser.parseMode04Response('UNABLE TO CONNECT'), isFalse);
      expect(ObdDtcParser.parseMode04Response('48 6B 10 03 44\r\n>'), isFalse);
    });
  });
}
