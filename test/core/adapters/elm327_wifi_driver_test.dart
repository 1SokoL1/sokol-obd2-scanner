import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sokol_obd2_scanner/core/adapters/diagnostic_adapter.dart';

void main() {
  group('Elm327WifiDriver transport', () {
    late ServerSocket server;
    late Elm327WifiDriver driver;
    late StreamSubscription<Socket> serverSubscription;
    late int acceptedConnections;
    late List<String> receivedCommands;

    setUp(() async {
      acceptedConnections = 0;
      receivedCommands = [];
      server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      serverSubscription = server.listen((client) {
        acceptedConnections++;
        final pending = StringBuffer();
        client.listen((bytes) {
          for (final byte in bytes) {
            if (byte == 13) {
              final command = pending.toString();
              pending.clear();
              receivedCommands.add(command);
              if (command == '010D') {
                // Simulate a response arriving after the caller has timed out.
                Future<void>.delayed(const Duration(milliseconds: 80), () {
                  client.add(ascii.encode('NO DATA\r\n>'));
                });
              } else if (command.isEmpty) {
                client.add(ascii.encode('>'));
              } else if (command == '010C') {
                client.add(ascii.encode('41 0C'));
                Future<void>.delayed(const Duration(milliseconds: 15), () {
                  client.add(ascii.encode(' 1A F8\r\n>'));
                });
              } else if (command == 'ATZ') {
                client.add(ascii.encode('ELM327 v1.5\r\n>'));
              } else if (command == '0100') {
                client.add(ascii.encode('41 00 BE 3E B8 11\r\n>'));
              } else {
                client.add(ascii.encode('OK\r\n>'));
              }
            } else {
              pending.write(String.fromCharCode(byte));
            }
          }
        });
      });
      driver = Elm327WifiDriver(host: '127.0.0.1', port: server.port);
      await driver.connect();
    });

    tearDown(() async {
      await driver.disconnect();
      await serverSubscription.cancel();
      await server.close();
    });

    test('reassembles a response split across TCP packets', () async {
      final response = await driver.sendCommand('010C');
      expect(response.replaceAll(RegExp(r'\s+'), ' '), '41 0C 1A F8');
    });


    test('serializes concurrent commands until each ELM prompt', () async {
      final startIndex = receivedCommands.length;
      final first = driver.sendCommand('010C');
      final second = driver.sendCommand('010D');

      await Future.wait([first, second]);

      final transactionCommands = receivedCommands.skip(startIndex).toList();
      expect(transactionCommands, ['010C', '010D'],
          reason: 'the second command must not be written before the first prompt');
    });

    test('reconnects when a late response arrives during the drain window', () async {
      await expectLater(
        driver.sendCommand('010D', timeout: const Duration(milliseconds: 40)),
        throwsA(isA<TimeoutException>()),
      );
      final response = await driver.sendCommand('010C');
      expect(response.replaceAll(RegExp(r'\s+'), ' '), '41 0C 1A F8');
      expect(acceptedConnections, greaterThan(1),
          reason: 'late response should force a clean TCP reconnect');
    });
  });
}
