import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

/// Names an admin gave places on the admin panel's Place Information panel
/// (Firestore `placeNames/{placeId}`), e.g. "CICS Dean Office" → "CCS Dean
/// Office". They replace campus_graph.json's names on the map, in the place
/// lists and in the chatbot; the chatbot still finds a place by its old name.
class PlaceNames {
  static final _collection = FirebaseFirestore.instance.collection(
    'placeNames',
  );

  /// How long [load] reuses the names before reading them again.
  static const _ttl = Duration(minutes: 1);

  static Map<String, String>? _cached;
  static DateTime? _cachedAt;

  /// Place id → new name, from one Firestore read.
  static Map<String, String> _read(QuerySnapshot<Map<String, dynamic>> s) => {
    for (final doc in s.docs)
      if (doc.data()['name'] case final String name when name.trim().isNotEmpty)
        doc.id: name.trim(),
  };

  /// The names as they change, for the map. Until they load, or if they
  /// can't, the map keeps the names it has.
  static Stream<Map<String, String>> watch() => _collection
      .snapshots()
      .map(_read)
      .handleError((Object error) {
        debugPrint('Failed to load place names: $error');
      });

  /// The current names, for the chatbot; none if they can't be read.
  static Future<Map<String, String>> load() async {
    final cachedAt = _cachedAt;
    if (_cached != null &&
        cachedAt != null &&
        DateTime.now().difference(cachedAt) < _ttl) {
      return _cached!;
    }
    try {
      _cached = _read(await _collection.get());
      _cachedAt = DateTime.now();
    } catch (error) {
      debugPrint('Failed to load place names: $error');
    }
    return _cached ?? const {};
  }
}
