import 'dart:convert';

import 'package:flutter/services.dart';

/// Loads Ukrainian human-readable descriptions for standard and VAG DTCs.
class DtcDescriptionDatabase {
  DtcDescriptionDatabase({AssetBundle? bundle}) : _bundle = bundle ?? rootBundle;

  static const assetPath = 'assets/dtc_codes_uk.json';

  final AssetBundle _bundle;
  Map<String, String>? _cache;

  Future<void> load() async {
    if (_cache != null) return;
    final source = await _bundle.loadString(assetPath);
    final decoded = jsonDecode(source);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Некоректний формат бази DTC');
    }
    _cache = decoded.map(
      (key, value) => MapEntry(key.toUpperCase(), value.toString()),
    );
  }

  Future<String?> lookup(String code) async {
    await load();
    return _cache?[code.trim().toUpperCase()];
  }

  Future<Map<String, String>> all() async {
    await load();
    return Map.unmodifiable(_cache!);
  }

  Future<String> descriptionOrFallback(String code) async {
    final normalized = code.trim().toUpperCase();
    return await lookup(normalized) ??
        'Опис для коду $normalized відсутній у локальній базі SOKOL.';
  }
}
