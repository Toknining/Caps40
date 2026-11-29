import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../../widgets/tilted_campus_map.dart';

/// Where the place pictures live; [PlaceInfo.image] is a file name in here.
const placeImageFolder = 'assets/place_info/images';

/// How many pictures an admin can upload for one place.
const maxPlacePictures = 5;

/// The Firestore placeImages documents that can hold [placeId]'s uploaded
/// pictures, in order. Each picture is its own document, since one can be
/// most of the 1 MB a document holds. The first is the place's own id, so
/// pictures uploaded before there could be several still show first.
List<String> placePictureIds(String placeId) => [
  placeId,
  for (var i = 2; i <= maxPlacePictures; i++) '${placeId}__$i',
];

/// What the map tells about a place when it is tapped: a picture and its
/// office hours. Every field is optional; what is left empty isn't shown.
class PlaceInfo {
  /// A file name in [placeImageFolder], e.g. "cics_dean_office.jpg".
  final String image;

  /// Each opening, as written, e.g. "8:00 AM – 12:00 PM".
  final List<String> hours;

  /// e.g. "12:00 PM – 1:00 PM".
  final String lunchBreak;

  /// e.g. "Monday to Friday".
  final String days;
  final String contact;

  /// Anything else, e.g. "Please observe office hours."
  final String note;

  const PlaceInfo({
    this.image = '',
    this.hours = const [],
    this.lunchBreak = '',
    this.days = '',
    this.contact = '',
    this.note = '',
  });

  factory PlaceInfo.fromJson(Map<String, dynamic> j) {
    String text(String key) => (j[key] as String? ?? '').trim();
    return PlaceInfo(
      image: text('image'),
      hours: [
        for (final h in j['hours'] as List? ?? const [])
          if ('$h'.trim().isNotEmpty) '$h'.trim(),
      ],
      lunchBreak: text('lunch_break'),
      days: text('days'),
      contact: text('contact'),
      note: text('note'),
    );
  }

  /// The picture's asset path, or null without one.
  String? get imageAsset => image.isEmpty ? null : '$placeImageFolder/$image';

  /// Whether there is anything to show besides the picture.
  bool get hasDetails =>
      hours.isNotEmpty ||
      lunchBreak.isNotEmpty ||
      days.isNotEmpty ||
      contact.isNotEmpty ||
      note.isNotEmpty;
}

/// Every place's [PlaceInfo], found by the place's id, or by its name when
/// the id doesn't match (e.g. after the place was re-made in the editor).
///
/// Details an admin changed (Firestore `placeInfo/{id}`, see [withEdits])
/// replace the bundled ones; the picture always comes from the app.
class PlaceInfoBook {
  final Map<String, PlaceInfo> _byId;
  final Map<String, PlaceInfo> _byName;
  final Map<String, PlaceInfo> _edits;

  const PlaceInfoBook.empty()
    : _byId = const {},
      _byName = const {},
      _edits = const {};

  PlaceInfoBook._(this._byId, this._byName, [this._edits = const {}]);

  /// This book with the details an admin changed, by place id.
  PlaceInfoBook withEdits(Map<String, PlaceInfo> edits) =>
      PlaceInfoBook._(_byId, _byName, edits);

  /// Reads place_info.json: `{"places": [{"id", "name", "image", "hours",
  /// ...}]}`. A missing or broken file gives an empty book, so the map still
  /// opens.
  static Future<PlaceInfoBook> loadAsset(String path) async {
    try {
      final j = jsonDecode(await rootBundle.loadString(path));
      final byId = <String, PlaceInfo>{}, byName = <String, PlaceInfo>{};
      for (final p in (j['places'] as List? ?? const [])) {
        final entry = p as Map<String, dynamic>;
        final info = PlaceInfo.fromJson(entry);
        final id = (entry['id'] as String? ?? '').trim();
        final name = (entry['name'] as String? ?? '').trim().toLowerCase();
        if (id.isNotEmpty) byId[id] = info;
        if (name.isNotEmpty) byName[name] = info;
      }
      return PlaceInfoBook._(byId, byName);
    } catch (error) {
      debugPrint('Failed to load place info: $error');
      return const PlaceInfoBook.empty();
    }
  }

  PlaceInfo? of(MapNode place) {
    final bundled = _byId[place.id] ?? _byName[place.name.trim().toLowerCase()];
    final edit = _edits[place.id];
    if (edit == null) return bundled;
    return PlaceInfo(
      image: bundled?.image ?? '',
      hours: edit.hours,
      lunchBreak: edit.lunchBreak,
      days: edit.days,
      contact: edit.contact,
      note: edit.note,
    );
  }
}
