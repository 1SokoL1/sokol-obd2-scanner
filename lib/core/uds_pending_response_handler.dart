import 'dart:async';

/// Handles UDS negative response `7F <SID> 78` (ResponsePending).
/// The transport must provide subsequent ECU responses without resending the request.
class UdsPendingResponseHandler {
  const UdsPendingResponseHandler({this.maxWait = const Duration(seconds: 60)});
  final Duration maxWait;

  Future<String> resolve({
    required String initialResponse,
    required Future<String> Function(Duration timeout) waitForNextResponse,
  }) async {
    var response = _normalize(initialResponse);
    final deadline = DateTime.now().add(maxWait);
    while (_isPending(response)) {
      final remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero) throw TimeoutException('ECU не надав фінальну відповідь після ResponsePending.', maxWait);
      response = _normalize(await waitForNextResponse(remaining));
      if (response.isEmpty) throw const FormatException('Порожня відповідь ECU під час очікування фінального результату.');
    }
    return response;
  }

  bool _isPending(String response) => RegExp(r'^7F[0-9A-F]{2}78').hasMatch(response);
  String _normalize(String response) => response.toUpperCase().replaceAll(RegExp(r'[^0-9A-F]'), '');
}
