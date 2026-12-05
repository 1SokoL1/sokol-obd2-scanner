/// ISO 15765-2 / ISO-TP payload reassembly for 11-bit or 29-bit CAN frames.
/// Input data must be raw CAN frame bytes (not an already reassembled ELM text payload).
class IsoTpCanFrame {
  const IsoTpCanFrame({required this.canId, required this.data});
  final int canId;
  final List<int> data;
}

class IsoTpReassembler {
  IsoTpReassembler({this.maxPayloadLength = 1024 * 1024});
  final int maxPayloadLength;
  int? _activeCanId;
  int? _expectedLength;
  int _nextSequence = 1;
  final List<int> _payload = [];

  bool get isReceiving => _expectedLength != null;

  /// Returns a complete diagnostic payload, or null while more frames are needed.
  List<int>? add(IsoTpCanFrame frame) {
    if (frame.data.isEmpty) throw const FormatException('Empty ISO-TP CAN frame.');
    final pciType = (frame.data[0] >> 4) & 0x0F;
    switch (pciType) {
      case 0x0: // Single Frame
        _reset();
        var headerLength = 1;
        var length = frame.data[0] & 0x0F;
        if (length == 0) {
          if (frame.data.length < 2) throw const FormatException('Truncated extended Single Frame.');
          length = frame.data[1];
          headerLength = 2;
        }
        if (length <= 0 || frame.data.length < headerLength + length) {
          throw const FormatException('Invalid ISO-TP Single Frame length.');
        }
        return frame.data.sublist(headerLength, headerLength + length);

      case 0x1: // First Frame
        if (frame.data.length < 2) throw const FormatException('Truncated ISO-TP First Frame.');
        final length = ((frame.data[0] & 0x0F) << 8) | frame.data[1];
        if (length == 0) throw const FormatException('32-bit ISO-TP lengths are not supported by this parser.');
        if (length <= frame.data.length - 2 || length > maxPayloadLength) {
          throw FormatException('Invalid or excessive ISO-TP payload length: $length.');
        }
        _activeCanId = frame.canId;
        _expectedLength = length;
        _payload
          ..clear()
          ..addAll(frame.data.skip(2));
        _nextSequence = 1;
        return null;

      case 0x2: // Consecutive Frame
        if (_expectedLength == null || _activeCanId != frame.canId) {
          throw const FormatException('Unexpected ISO-TP Consecutive Frame.');
        }
        final sequence = frame.data[0] & 0x0F;
        if (sequence != _nextSequence) {
          _reset();
          throw FormatException('ISO-TP sequence mismatch: expected $_nextSequence, got $sequence.');
        }
        _nextSequence = (_nextSequence + 1) & 0x0F;
        _payload.addAll(frame.data.skip(1));
        final expected = _expectedLength!;
        if (_payload.length >= expected) {
          final complete = _payload.sublist(0, expected);
          _reset();
          return complete;
        }
        return null;

      case 0x3: // Flow Control is consumed by the transmitter, not payload reassembly.
        return null;

      default:
        throw FormatException('Unsupported ISO-TP PCI type: $pciType.');
    }
  }

  /// Flow Control Continue-To-Send frame. Send through a raw-CAN transport only;
  /// ELM327 adapters configured for automatic ISO-TP flow control handle this themselves.
  static List<int> buildContinueToSend({int blockSize = 0, int stMin = 0}) {
    if (blockSize < 0 || blockSize > 255 || stMin < 0 || stMin > 255) {
      throw RangeError('ISO-TP Flow Control parameters must be bytes.');
    }
    return [0x30, blockSize, stMin];
  }

  void _reset() {
    _activeCanId = null;
    _expectedLength = null;
    _payload.clear();
    _nextSequence = 1;
  }
}
