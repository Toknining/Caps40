import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

/// Rooms and offices an admin removed from the map on the admin panel's
/// Place Information panel because they don't exist (Firestore
/// `hiddenPlaces/{placeId}`). The map, the place lists and the chatbot leave
/// them out; routes still pass through the spot, like a corridor point.
class HiddenPlaces {
  static final _collection = FirebaseFirestore.instance.collection(
    'hiddenPlaces',
  );

  /// How long [load] reuses the list before reading it again.
  static const _ttl = Duration(minutes: 1);

  static Set<String>? _cached;
  static DateTime? _cachedAt;

  static Set<String> _read(QuerySnapshot<Map<String, dynamic>> s) => {
    for (final doc in s.docs) doc.id,
  };

  /// The removed places' ids as they change, for the map. Until they load,
  /// or if they can't, every place shows.
  static Stream<Set<String>> watch() => _collection
      .snapshots()
      .map(_read)
      .handleError((Object error) {
        debugPrint('Failed to load removed places: $error');
      });

  /// The removed places' ids, for the chatbot; none if they can't be read.
  static Future<Set<String>> load() async {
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
      debugPrint('Failed to load removed places: $error');
    }
    return _cached ?? const {};
  }
}
