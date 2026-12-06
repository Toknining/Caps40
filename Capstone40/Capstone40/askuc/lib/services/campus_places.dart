import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'hidden_places.dart';
import 'place_names.dart';

/// A place on the campus map the chatbot can name: what campus_graph.json
/// says about it, including the other names students use for it.
@immutable
class CampusPlace {
  final String id;
  final String name;
  final String building;
  final int floor;
  final String kind;
  final List<String> aliases;

  /// Whether a walkway reaches it. GATE 1 (PARKING ENTRANCE), for cars,
  /// has none, so there's no pathway to or from it.
  final bool linked;

  const CampusPlace({
    required this.id,
    required this.name,
    this.building = '',
    this.floor = 0,
    this.kind = 'office',
    this.aliases = const [],
    this.linked = true,
  });

  /// This place under a new [name]; the old one becomes another name for
  /// it, so students who still say it find the place.
  CampusPlace renamed(String name) => CampusPlace(
    id: id,
    name: name,
    building: building,
    floor: floor,
    kind: kind,
    aliases: [this.name, ...aliases.where((a) => a != name)],
    linked: linked,
  );

  factory CampusPlace.fromJson(
    Map<String, dynamic> j, {
    bool linked = true,
  }) => CampusPlace(
    linked: linked,
    id: j['id'] as String,
    name: (j['name'] ?? j['id']) as String,
    building: (j['building'] ?? '') as String,
    floor: (j['floor'] as num?)?.toInt() ?? 0,
    kind: (j['kind'] ?? 'office') as String,
    aliases: [
      for (final a in (j['aliases'] as List? ?? const []))
        if (a is String && a.trim().isNotEmpty) a.trim(),
    ],
  );
}

/// Finds the campus place a chat message is about, e.g. "where is the
/// cashier?" or "I'm at Gate 2", by its name or another name for it.
class CampusPlaces {
  final List<CampusPlace> places;
  const CampusPlaces(this.places);

  /// The places students can start from or go to; corridor points are left
  /// out. Loads once and is shared.
  static final Future<CampusPlaces> instance = _load();

  /// [instance] with the names admins gave places (see [PlaceNames]) and
  /// without the places they removed (see [HiddenPlaces]).
  static Future<CampusPlaces> current() async {
    final loaded = await Future.wait([
      instance,
      PlaceNames.load(),
      HiddenPlaces.load(),
    ]);
    return (loaded[0] as CampusPlaces)
        .withNames(loaded[1] as Map<String, String>)
        .without(loaded[2] as Set<String>);
  }

  /// These places without the ones in [ids].
  CampusPlaces without(Set<String> ids) {
    if (ids.isEmpty) return this;
    return CampusPlaces([
      for (final place in places)
        if (!ids.contains(place.id)) place,
    ]);
  }

  /// These places with the ones in [names] (id → new name) renamed.
  CampusPlaces withNames(Map<String, String> names) {
    if (names.isEmpty) return this;
    return CampusPlaces([
      for (final place in places)
        if (names[place.id] case final name? when name != place.name)
          place.renamed(name)
        else
          place,
    ]);
  }

  static Future<CampusPlaces> _load() async {
    try {
      final j =
          jsonDecode(await rootBundle.loadString('assets/campus_graph.json'))
              as Map<String, dynamic>;
      final linked = {
        for (final e in (j['edges'] as List? ?? const []).cast<Map>())
          ...[e['from'], e['to']],
      };
      return CampusPlaces([
        for (final n in (j['nodes'] as List).cast<Map<String, dynamic>>())
          if (n['kind'] != 'hall')
            CampusPlace.fromJson(n, linked: linked.contains(n['id'])),
      ]);
    } catch (error) {
      debugPrint('Chat could not load campus places: $error');
      return const CampusPlaces([]);
    }
  }

  /// Words that don't tell places apart.
  static const _filler = {
    'the', 'a', 'an', 'of', 'and', 'near', 'room', 'rm', 'floor', 'at', 'in',
    'sa', 'ang', 'ng', 'mga', 'nga',
  };

  static String _normal(String text) => text
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim();

  /// "2f", "mzf" and the like say which floor, not which place.
  static bool _isFloorTag(String token) =>
      RegExp(r'^(\d+f|mzf?|mz)$').hasMatch(token);

  static List<String> _keyWords(String label) => [
    for (final t in _normal(label).split(' '))
      if (t.isNotEmpty && !_filler.contains(t) && !_isFloorTag(t)) t,
  ];

  /// Offices and rooms are what students usually mean; stairs and comfort
  /// rooms only when they say so.
  static int _kindRank(String kind) => switch (kind) {
    'office' || 'facility' || 'lab' || 'classroom' || 'entrance' => 2,
    'restroom' => 1,
    _ => 0,
  };

  /// The place [text] names, or null. A place's whole name (or another name
  /// for it) in the text wins, the longest first; otherwise the place whose
  /// name has the most of its words in the text, at least half of them.
  /// A room number alone, like "544", also finds its room.
  CampusPlace? find(String text) {
    final said = ' ${_normal(text)} ';
    final words = said.trim().split(' ').toSet();

    CampusPlace? best;
    var bestScore = 0.0;
    for (final place in places) {
      for (final label in [place.name, ...place.aliases]) {
        final normal = _normal(label);
        if (normal.isEmpty) continue;

        double score;
        if (said.contains(' $normal ')) {
          score = 1000 + normal.length.toDouble();
        } else {
          final keys = _keyWords(label);
          if (keys.isEmpty) continue;
          final hits = keys.where(words.contains).toList();
          // One word of a long name isn't enough to go on, unless it is a
          // room number like "544".
          final number = hits.any((t) => RegExp(r'^\d{3,}$').hasMatch(t));
          if (hits.isEmpty || (!number && hits.length * 2 < keys.length)) {
            continue;
          }
          score = 100 * hits.length + 50 * hits.length / keys.length;
          if (number) score += 200;
        }
        score += _kindRank(place.kind);
        if (score > bestScore) {
          bestScore = score;
          best = place;
        }
      }
    }
    return best;
  }

  /// The place called exactly [name], ignoring case, or else the closest
  /// match for it.
  CampusPlace? named(String name) {
    final wanted = _normal(name);
    for (final place in places) {
      if (_normal(place.name) == wanted) return place;
    }
    return find(name);
  }

  CampusPlace? byId(String id) {
    for (final place in places) {
      if (place.id == id) return place;
    }
    return null;
  }
}
