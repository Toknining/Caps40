import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart' show rootBundle;

/// Tilted floor-plan map for AskUC.
///
/// The whole idea in one sentence: the floor plan images are tilted by a 2D
/// matrix, and every node is pushed through the SAME matrix, so dots and routes
/// land on the right rooms without any coordinate maths of your own.
///
/// Nothing here is 3D. No camera, no mesh, no WebView. Just images, a matrix,
/// and a painter.
///
/// Drag to pan, pinch to zoom, twist with two fingers to turn the floors.
/// Zooming out stops once the whole map is in view. A [CampusMapController]
/// moves the view from code, e.g. to glide to where a pathway starts.
///
/// Drop this file in lib/widgets/ and see the usage note at the bottom.

// ---------------------------------------------------------------- data

class MapNode {
  final String id;
  final String name;
  final String building;
  final int floor;
  // Pixel coords in the ORIGINAL, untilted floor plan image; after
  // CampusGraph.alignFloors, coords on the plan every floor shares.
  final double x;
  final double y;
  final String kind;

  const MapNode({
    required this.id,
    required this.name,
    required this.floor,
    required this.x,
    required this.y,
    this.building = '',
    this.kind = 'office',
  });

  factory MapNode.fromJson(Map<String, dynamic> j) => MapNode(
    id: j['id'] as String,
    name: (j['name'] ?? j['id']) as String,
    building: (j['building'] ?? '') as String,
    floor: (j['floor'] as num).toInt(),
    x: (j['x'] as num).toDouble(),
    y: (j['y'] as num).toDouble(),
    kind: (j['kind'] ?? 'office') as String,
  );

  bool get isTransit =>
      kind == 'hall' || kind == 'stairs' || kind == 'elevator';

  /// This place under another [name]; everything else stays.
  MapNode renamed(String name) => MapNode(
    id: id,
    name: name,
    building: building,
    floor: floor,
    x: x,
    y: y,
    kind: kind,
  );

  /// This place as a plain corridor point: not drawn, listed or tappable,
  /// but routes still pass through it.
  MapNode asCorridor() => MapNode(
    id: id,
    name: name,
    building: building,
    floor: floor,
    x: x,
    y: y,
    kind: 'hall',
  );
}

class MapEdge {
  final String from;
  final String to;
  const MapEdge({required this.from, required this.to});

  factory MapEdge.fromJson(Map<String, dynamic> j) =>
      MapEdge(from: j['from'] as String, to: j['to'] as String);
}

/// One floor plan image. [width] and [height] are the image's real pixel size —
/// the same numbers the node editor showed when you loaded it.
class FloorPlan {
  final int floor;
  final String asset;
  final double width;
  final double height;

  /// Where the image sits on the plan every floor shares: image pixel (x, y)
  /// lands at [offset] + (x, y) × [scale]. [CampusGraph.alignFloors] sets
  /// these, so floors drawn at different sizes still line up.
  final double scale;
  final Offset offset;

  const FloorPlan({
    required this.floor,
    required this.asset,
    required this.width,
    required this.height,
    this.scale = 1,
    this.offset = Offset.zero,
  });

  /// Image pixel [p] on the shared plan.
  Offset place(Offset p) => offset + p * scale;
}

/// The walls drawn on one floor's plan image, read from its dark pixels, so
/// the route line can check that a straight stretch stays off them.
class FloorWalls {
  final FloorPlan plan;
  final int width;
  final int height;

  /// One byte per image pixel: 1 where a wall is drawn.
  final Uint8List _wall;

  FloorWalls._(this.plan, this.width, this.height, this._wall);

  /// Builds the walls from RGBA pixels.
  factory FloorWalls.fromRgba(
    FloorPlan plan,
    int width,
    int height,
    Uint8List rgba,
  ) => FloorWalls._(plan, width, height, _wallsIn(rgba));

  /// One byte per pixel of [rgba]: 1 for a solid, dark pixel. The grey of a
  /// wall's shadow counts too; the pale fill of a room doesn't.
  static Uint8List _wallsIn(Uint8List rgba) {
    final wall = Uint8List(rgba.length ~/ 4);
    for (var i = 0; i < wall.length; i++) {
      final o = i * 4;
      final r = rgba[o], g = rgba[o + 1], b = rgba[o + 2], a = rgba[o + 3];
      if (a >= 128 && math.max(r, math.max(g, b)) < _darkest) wall[i] = 1;
    }
    return wall;
  }

  /// Brighter than this isn't a wall.
  static const _darkest = 200;

  static final _cache = <String, Future<FloorWalls?>>{};

  /// The walls on [plan]'s image, read once per image. null when the image
  /// can't be read, and then the route is drawn exactly as walked.
  static Future<FloorWalls?> load(FloorPlan plan) {
    final key = '${plan.asset}@${plan.scale},${plan.offset}';
    return _cache[key] ??= () async {
      try {
        final data = await rootBundle.load(plan.asset);
        final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
        final image = (await codec.getNextFrame()).image;
        final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        final (width, height) = (image.width, image.height);
        image.dispose();
        if (rgba == null) return null;
        // Millions of pixels: read them off the main thread so the map
        // doesn't stutter while it opens.
        final wall = await compute(_wallsIn, rgba.buffer.asUint8List());
        return FloorWalls._(plan, width, height, wall);
      } catch (_) {
        return null;
      }
    }();
  }

  bool _isWall(double x, double y) {
    final px = x.round(), py = y.round();
    if (px < 0 || py < 0 || px >= width || py >= height) return false;
    return _wall[py * width + px] == 1;
  }

  /// Whether the straight line from [a] to [b], points on the shared plan,
  /// keeps [clearance] image pixels off every wall. The last few pixels at
  /// each end aren't checked: a door sits in its wall.
  bool clear(Offset a, Offset b, {double clearance = 6, double ends = 6}) {
    // From the shared plan back to this image's pixels, scaled to the
    // decoded image in case it was drawn at a different size.
    final sx = width / plan.width, sy = height / plan.height;
    Offset pixel(Offset p) {
      final q = (p - plan.offset) / plan.scale;
      return Offset(q.dx * sx, q.dy * sy);
    }

    final p = pixel(a), q = pixel(b);
    final length = (q - p).distance;
    if (length <= 2 * ends) return true;
    final along = (q - p) / length;
    final side = Offset(-along.dy, along.dx);
    for (var t = ends; t <= length - ends; t += 1) {
      final c = p + along * t;
      for (var s = -clearance; s <= clearance; s += 1) {
        final x = c + side * s;
        if (_isWall(x.dx, x.dy)) return false;
      }
    }
    return true;
  }
}

/// The corners to draw for [walk], one stretch of a route on one floor.
///
/// Corridor points were placed by hand, so drawing the line through every one
/// of them zigzags. This skips corridor points wherever a straight line can
/// replace them: no skipped point is more than [drift] plan pixels off the
/// line, and [clear] says the line doesn't touch a wall. Rooms, doors, stairs
/// and both ends are always kept, and the route itself doesn't change.
List<MapNode> tidyRoute(
  List<MapNode> walk, {
  required bool Function(MapNode a, MapNode b) clear,
  double drift = 20,
}) {
  if (walk.length < 3) return walk;
  final kept = [walk.first];
  var i = 0;
  while (i < walk.length - 1) {
    var next = i + 1;
    for (var j = walk.length - 1; j > i + 1; j--) {
      if (_canSkip(walk, i, j, drift) && clear(walk[i], walk[j])) {
        next = j;
        break;
      }
    }
    kept.add(walk[next]);
    i = next;
  }
  return kept;
}

/// Whether the corridor points between [i] and [j] can all be left out.
bool _canSkip(List<MapNode> walk, int i, int j, double drift) {
  if (walk[j].floor != walk[i].floor) return false;
  final a = Offset(walk[i].x, walk[i].y), b = Offset(walk[j].x, walk[j].y);
  for (var k = i + 1; k < j; k++) {
    final n = walk[k];
    if (n.kind != 'hall' || n.floor != walk[i].floor) return false;
    if (_offLine(Offset(n.x, n.y), a, b) > drift) return false;
  }
  return true;
}

/// How far [p] is from the segment [a]-[b].
double _offLine(Offset p, Offset a, Offset b) {
  final ab = b - a;
  final len2 = ab.dx * ab.dx + ab.dy * ab.dy;
  if (len2 == 0) return (p - a).distance;
  final t = (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / len2).clamp(0.0, 1.0);
  return (p - (a + ab * t)).distance;
}

class CampusGraph {
  final List<MapNode> nodes;
  final List<MapEdge> edges;
  const CampusGraph({required this.nodes, required this.edges});

  static Future<CampusGraph> loadAsset(String path) async {
    final raw = await rootBundle.loadString(path);
    final j = jsonDecode(raw) as Map<String, dynamic>;
    return CampusGraph(
      nodes: (j['nodes'] as List)
          .map((e) => MapNode.fromJson(e as Map<String, dynamic>))
          .toList(),
      edges: (j['edges'] as List? ?? [])
          .map((e) => MapEdge.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  MapNode? byId(String id) {
    for (final n in nodes) {
      if (n.id == id) return n;
    }
    return null;
  }

  /// This graph with the places in [names] (id → new name) renamed, as an
  /// admin did on the Place Information panel. The same graph when nothing
  /// changes.
  CampusGraph withNames(Map<String, String> names) {
    if (!nodes.any((n) => (names[n.id] ?? n.name) != n.name)) return this;
    return CampusGraph(
      nodes: [
        for (final n in nodes)
          if (names[n.id] case final name? when name != n.name)
            n.renamed(name)
          else
            n,
      ],
      edges: edges,
    );
  }

  /// This graph with the places in [ids] turned into corridor points, as an
  /// admin removed them on the Place Information panel because they don't
  /// exist. The same graph when there are none.
  CampusGraph withHidden(Set<String> ids) {
    if (!nodes.any((n) => n.kind != 'hall' && ids.contains(n.id))) return this;
    return CampusGraph(
      nodes: [
        for (final n in nodes)
          if (n.kind != 'hall' && ids.contains(n.id)) n.asCorridor() else n,
      ],
      edges: edges,
    );
  }

  /// Lines every floor up with the others, so stacked floors match,
  /// switching floors keeps the same spot, and walks compare fairly across
  /// floors, even when the plan images were drawn at different sizes.
  ///
  /// The stairs and elevator links between floors are the anchors: each
  /// floor gets the scale and shift that best lays its stairs over the same
  /// stairs on a floor already lined up. The floor drawn at the middle size
  /// stays as it is, so one plan drawn much bigger or smaller than the rest
  /// doesn't resize the whole map; the nodes and [plans] of the others move
  /// onto it.
  ({CampusGraph graph, List<FloorPlan> plans}) alignFloors(
    List<FloorPlan> plans,
  ) {
    final byId = {for (final n in nodes) n.id: n};
    final stairs = <(MapNode, MapNode)>[];
    final linksOn = <int, int>{};
    for (final e in edges) {
      final a = byId[e.from], b = byId[e.to];
      if (a == null || b == null || a.floor == b.floor) continue;
      stairs.add((a, b));
      linksOn[a.floor] = (linksOn[a.floor] ?? 0) + 1;
      linksOn[b.floor] = (linksOn[b.floor] ?? 0) + 1;
    }
    if (stairs.isEmpty) return (graph: this, plans: plans);

    final floors = linksOn.keys.toList()..sort();
    // Fitting starts from the floor with the most stairs links (the lowest
    // on a tie).
    final anchor = floors.reduce(
      (best, f) => linksOn[f]! > linksOn[best]! ? f : best,
    );
    final fits = <int, (double, Offset)>{anchor: (1, Offset.zero)};
    Offset placed(MapNode n) {
      final (scale, offset) = fits[n.floor]!;
      return offset + Offset(n.x, n.y) * scale;
    }

    // Spread out from the anchor, fitting each floor to floors already done.
    for (var grew = true; grew;) {
      grew = false;
      for (final floor in floors) {
        if (fits.containsKey(floor)) continue;
        final matches = <(Offset, Offset)>[
          for (final (a, b) in stairs)
            if (a.floor == floor && fits.containsKey(b.floor))
              (Offset(a.x, a.y), placed(b))
            else if (b.floor == floor && fits.containsKey(a.floor))
              (Offset(b.x, b.y), placed(a)),
        ];
        if (matches.isEmpty) continue;
        fits[floor] = _bestFit(matches);
        grew = true;
      }
    }

    // Then the whole map moves so the floor drawn at the middle size keeps
    // its own pixels (the lower floor when two share the middle).
    final bySize = fits.keys.toList()
      ..sort((a, b) => fits[a]!.$1.compareTo(fits[b]!.$1));
    final keep = math.min(
      bySize[(bySize.length - 1) ~/ 2],
      bySize[bySize.length ~/ 2],
    );
    final (keepScale, keepOffset) = fits[keep]!;
    fits.updateAll(
      (_, fit) => (fit.$1 / keepScale, (fit.$2 - keepOffset) / keepScale),
    );

    MapNode move(MapNode n) {
      if (!fits.containsKey(n.floor)) return n;
      final p = placed(n);
      return MapNode(
        id: n.id,
        name: n.name,
        building: n.building,
        floor: n.floor,
        x: p.dx,
        y: p.dy,
        kind: n.kind,
      );
    }

    return (
      graph: CampusGraph(nodes: [for (final n in nodes) move(n)], edges: edges),
      plans: [
        for (final p in plans)
          if (fits[p.floor] case (final scale, final offset))
            FloorPlan(
              floor: p.floor,
              asset: p.asset,
              width: p.width,
              height: p.height,
              scale: scale,
              offset: offset,
            )
          else
            p,
      ],
    );
  }
}

/// The scale and shift that best lay each first point of [matches] over its
/// second point, by least squares.
(double, Offset) _bestFit(List<(Offset, Offset)> matches) {
  var from = Offset.zero, to = Offset.zero;
  for (final (p, q) in matches) {
    from += p;
    to += q;
  }
  from /= matches.length.toDouble();
  to /= matches.length.toDouble();
  var cross = 0.0, spread = 0.0;
  for (final (p, q) in matches) {
    final dp = p - from, dq = q - to;
    cross += dp.dx * dq.dx + dp.dy * dq.dy;
    spread += dp.dx * dp.dx + dp.dy * dp.dy;
  }
  // A single match, or matches all on one spot, can only fix the shift.
  final scale = spread > 0 && cross > 0 ? cross / spread : 1.0;
  return (scale, to - from * scale);
}

/// What the map calls [floor], e.g. "5F". In the campus graph the Main
/// Building's ground floor is floor 0, "1F", and its mezzanine is floor 1,
/// "MZ".
String floorLabel(int floor) => switch (floor) {
  0 => '1F',
  1 => 'MZ',
  _ => '${floor}F',
};

/// [floorLabel] spelled out, e.g. "Floor 5" or "Mezzanine".
String floorName(int floor) => switch (floor) {
  0 => 'Floor 1',
  1 => 'Mezzanine',
  _ => 'Floor $floor',
};

/// A change of floor along a route: leave by the stairs or lift at [from] and
/// carry on walking from [to]. Floors the route only passes through inside
/// the stairwell are skipped.
typedef FloorChange = ({MapNode from, MapNode to});

/// Every change of floor along [route], in walking order.
List<FloorChange> floorChanges(List<MapNode> route) {
  final changes = <FloorChange>[];
  var i = 0;
  while (i < route.length - 1) {
    if (route[i + 1].floor == route[i].floor) {
      i++;
      continue;
    }
    var j = i + 1;
    while (j < route.length - 1 && route[j + 1].floor != route[j].floor) {
      j++;
    }
    changes.add((from: route[i], to: route[j]));
    i = j;
  }
  return changes;
}

// ---------------------------------------------------------------- controller

/// Moves a [TiltedCampusMap] from code. Hand the same controller to the map,
/// then call it from buttons, e.g. to glide to the starting point.
class CampusMapController {
  _TiltedCampusMapState? _state;

  /// Glides so [nodeId] sits in the middle of the map. [zoom] is in screen
  /// pixels per plan pixel; it stays between the whole-map view and the
  /// closest zoom. Leave it out to keep the current zoom.
  ///
  /// [heading], an angle on the floor plan in radians (atan2 of a walking
  /// direction), also turns the map so that direction points up the screen,
  /// like a sat-nav in heading-up mode.
  /// [upright] instead turns the map back to its starting angle.
  void centerOn(
    String nodeId, {
    double? zoom,
    double? heading,
    bool upright = false,
  }) => _state?._centerOn(nodeId, zoom, heading, upright);

  /// Simulates following [path] without GPS, keeping the arrow on its points.
  void followRoute(List<MapNode> path, {double? zoom, double? heading}) =>
      _state?._followRoute(path, zoom, heading);

  /// Glides back out to the whole map.
  void showAll() => _state?._showAll();

  /// Turns the floors back to their starting angle.
  void resetRotation() => _state?._resetRotation();

  /// Current zoom, in screen pixels per plan pixel.
  double get zoom => _state?._view?.zoom ?? 1;

  /// Current turn of the floors, in radians.
  double get rotation => _state?._view?.azimuth ?? 0;

  /// Where [nodeId] is drawn, measured from the map's top-left corner.
  Offset? positionOf(String nodeId) => _state?._positionOf(nodeId);
}

// ---------------------------------------------------------------- widget

class TiltedCampusMap extends StatefulWidget {
  final CampusGraph graph;
  final List<FloorPlan> plans;

  /// Node ids in walking order, from your routing backend.
  final List<String> routeIds;

  /// Stairs and elevator stops that are closed, marked with a red cross.
  final Set<String> closedIds;

  final String? originId;
  final String? destinationId;
  final String? walkerId;
  final double? walkerHeading;

  /// The one floor to show. null shows every floor stacked, with the route
  /// running through them.
  final int? focusedFloor;

  /// 1.0 is flat, 0.5 is steeply tilted. 0.577 (tan 30°) together with a 45°
  /// [rotation] is true isometric.
  final double squash;

  /// Starting turn in radians, applied before the squash. -pi/4 (45°) is true
  /// isometric. Values near 0, like -0.10, keep the room names printed on the
  /// plan image easier to read. Users can twist away from it;
  /// [CampusMapController.resetRotation] turns the floors back.
  final double rotation;

  /// Vertical gap between stacked floors, in plan pixels. About half a floor's
  /// tilted height, so the stacked floors overlap but each stays readable.
  final double floorGap;

  final ValueChanged<MapNode>? onNodeTap;
  final CampusMapController? controller;

  const TiltedCampusMap({
    super.key,
    required this.graph,
    required this.plans,
    this.routeIds = const [],
    this.closedIds = const {},
    this.originId,
    this.destinationId,
    this.walkerId,
    this.walkerHeading,
    this.focusedFloor,
    this.squash = 0.577,
    this.rotation = -math.pi / 4,
    this.floorGap = 400,
    this.onNodeTap,
    this.controller,
  });

  @override
  State<TiltedCampusMap> createState() => _TiltedCampusMapState();
}

/// What the map is looking at. [camera] is the point on the top floor's plan
/// drawn in the middle of the map.
@immutable
class _View {
  final Offset camera;
  final double zoom;
  final double azimuth;
  const _View(this.camera, this.zoom, this.azimuth);
}

class _TiltedCampusMapState extends State<TiltedCampusMap>
    with TickerProviderStateMixin {
  static const _maxZoom = 4.0;

  /// Room left around the whole map when zoomed all the way out.
  static const _fitPadding = 12.0;

  /// How far past the outermost nodes the building reaches, in plan pixels:
  /// half a room plus its wall.
  static const _outlineMargin = 48.0;

  /// How far past its edges the map can be dragged.
  static const _edgeSlack = 24.0;

  /// Twist, in radians, before two fingers start turning the map, so an
  /// ordinary pinch doesn't turn it by accident.
  static const _twistSlop = 0.15;

  late final _glide =
      AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 650),
        )
        ..addListener(_onGlide)
        ..addStatusListener(_onGlideStatus);
  late final _fling = AnimationController.unbounded(vsync: this)
    ..addListener(_onFling);

  Size? _viewport;
  _View? _view;
  int _topFloor = 0;

  /// Plan points that outline what there is to see on the shown floors: every
  /// node, plus the corners of any plan with no nodes yet. Fitting to these
  /// instead of the image rectangles keeps a plan's empty corners from
  /// shrinking the map.
  List<(Offset, int)> _outline = const [];

  _View? _glideFrom;
  _View? _glideTo;
  bool _following = false;
  List<MapNode>? _walkPath;
  Offset? _walkerPosition;
  double? _walkHeading;
  double? _walkerAngle;

  /// What the running glide was asked for, before [_clamp]; kept so the
  /// target can be clamped again when the shown floor changes mid-glide.
  _View? _glideWanted;

  _View? _flingFrom;
  Offset _flingDirection = Offset.zero;

  _View? _gestureStart;
  Offset _anchor = Offset.zero;
  double? _twistOffset;
  bool _multiTouch = false;

  /// Each floor's walls, once its plan image has been read.
  Map<int, FloorWalls> _walls = const {};

  /// The route as drawn: [TiltedCampusMap.routeIds] with the corridor points
  /// a straight line can skip left out.
  List<String> _line = const [];

  @override
  void initState() {
    super.initState();
    widget.controller?._state = this;
    _line = widget.routeIds;
    _loadWalls();
  }

  Future<void> _loadWalls() async {
    final plans = widget.plans;
    final found = <int, FloorWalls>{};
    for (final p in plans) {
      final walls = await FloorWalls.load(p);
      if (walls != null) found[p.floor] = walls;
    }
    if (!mounted || widget.plans != plans) return;
    setState(() {
      _walls = found;
      _line = _tidy();
    });
  }

  /// The drawn route: each same-floor stretch tidied on its own floor's walls.
  List<String> _tidy() {
    final byId = {for (final n in widget.graph.nodes) n.id: n};
    final route = [for (final id in widget.routeIds) ?byId[id]];
    if (_walls.isEmpty || route.length < 3) return widget.routeIds;
    bool clear(MapNode a, MapNode b) =>
        _walls[a.floor]?.clear(Offset(a.x, a.y), Offset(b.x, b.y)) ?? false;
    final line = <String>[];
    var start = 0;
    for (var i = 1; i <= route.length; i++) {
      if (i < route.length && route[i].floor == route[start].floor) continue;
      for (final n in tidyRoute(route.sublist(start, i), clear: clear)) {
        line.add(n.id);
      }
      start = i;
    }
    return line;
  }

  @override
  void didUpdateWidget(TiltedCampusMap old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      if (old.controller?._state == this) old.controller?._state = null;
      widget.controller?._state = this;
    }
    if (old.plans != widget.plans) {
      _walls = const {};
      _loadWalls();
    }
    if (old.routeIds != widget.routeIds ||
        old.graph != widget.graph ||
        old.plans != widget.plans) {
      _line = _tidy();
    }
    if (old.plans != widget.plans ||
        old.graph != widget.graph ||
        old.squash != widget.squash ||
        old.floorGap != widget.floorGap) {
      _viewport = null; // measure again on the next build
    } else if (old.focusedFloor != widget.focusedFloor && _view != null) {
      _traceOutline();
      _followFloor(old.focusedFloor, widget.focusedFloor);
    }
  }

  /// Keeps the view sensible when the shown floor changes: the same spot on
  /// the new floor, or every floor in view when all of them are shown.
  void _followFloor(int? from, int? to) {
    if (_following) return;
    if (_glide.isAnimating) {
      // The parent just asked for a glide, e.g. to a place on the new
      // floor; aim it again now that the new floor's outline is known.
      final wanted = _glideWanted;
      if (wanted != null) _glideTo = _clamp(wanted);
      return;
    }
    final v = _view!;
    if (from == null || to == null) {
      _glideToView(_wholeMap(v.azimuth));
      return;
    }
    final camera = v.camera + _untilt(_lift(to) - _lift(from), v.azimuth);
    _view = _clamp(_View(camera, v.zoom, v.azimuth));
  }

  @override
  void dispose() {
    if (widget.controller?._state == this) widget.controller?._state = null;
    _glide.dispose();
    _fling.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------ the maths

  Offset get _center => _viewport!.center(Offset.zero);

  /// Turn by [azimuth], then squash vertically: the tilt every plan and node
  /// goes through.
  Offset _tilt(Offset p, double azimuth) {
    final c = math.cos(azimuth), s = math.sin(azimuth);
    return Offset(p.dx * c - p.dy * s, (p.dx * s + p.dy * c) * widget.squash);
  }

  Offset _untilt(Offset q, double azimuth) {
    final c = math.cos(azimuth), s = math.sin(azimuth);
    final y = q.dy / widget.squash;
    return Offset(q.dx * c + y * s, -q.dx * s + y * c);
  }

  /// Lower floors are drawn further down, like an exploded drawing.
  Offset _lift(int floor) => Offset(0, (_topFloor - floor) * widget.floorGap);

  Offset _toScreen(_View v, Offset plan, int floor) =>
      _center + (_tilt(plan - v.camera, v.azimuth) + _lift(floor)) * v.zoom;

  /// The top-floor plan point under [screen].
  Offset _toPlane(_View v, Offset screen) =>
      v.camera + _untilt((screen - _center) / v.zoom, v.azimuth);

  /// The box on screen that holds the whole map.
  Rect _contentOnScreen(_View v) {
    var left = double.infinity, top = double.infinity;
    var right = double.negativeInfinity, bottom = double.negativeInfinity;
    for (final (plan, floor) in _outline) {
      final s = _toScreen(v, plan, floor);
      left = math.min(left, s.dx);
      top = math.min(top, s.dy);
      right = math.max(right, s.dx);
      bottom = math.max(bottom, s.dy);
    }
    return Rect.fromLTRB(
      left,
      top,
      right,
      bottom,
    ).inflate(_outlineMargin * v.zoom);
  }

  /// The zoom at which the whole map just fits, turned to [azimuth]. Zooming
  /// out stops here.
  double _minZoomAt(double azimuth) {
    final box = _contentOnScreen(_View(Offset.zero, 1, azimuth));
    final room = _viewport!;
    final fit = math.min(
      math.max(room.width - 2 * _fitPadding, 1) / box.width,
      math.max(room.height - 2 * _fitPadding, 1) / box.height,
    );
    return math.min(fit, _maxZoom);
  }

  /// The whole map in view and centred.
  _View _wholeMap(double azimuth) {
    final box = _contentOnScreen(_View(Offset.zero, 1, azimuth));
    return _View(
      _untilt(box.center - _center, azimuth),
      _minZoomAt(azimuth),
      azimuth,
    );
  }

  /// Keeps the zoom in range and the map in view. When the map is bigger than
  /// the viewport the viewport stays over it; when smaller it stays inside.
  _View _clamp(_View v) {
    final zoom = v.zoom.clamp(_minZoomAt(v.azimuth), _maxZoom);
    final out = _View(v.camera, zoom, v.azimuth);
    final box = _contentOnScreen(out);
    final room = _viewport!;
    double nudge(double start, double length, double space) {
      final lo = math.min(0.0, space - length) - _edgeSlack;
      final hi = math.max(0.0, space - length) + _edgeSlack;
      return start < lo ? lo - start : (start > hi ? hi - start : 0.0);
    }

    final shift = Offset(
      nudge(box.left, box.width, room.width),
      nudge(box.top, box.height, room.height),
    );
    if (shift == Offset.zero) return out;
    return _View(
      out.camera - _untilt(shift / zoom, out.azimuth),
      zoom,
      out.azimuth,
    );
  }

  /// Signed turn from [from] to [to], the short way round.
  static double _turn(double from, double to) {
    final d = (to - from) % (2 * math.pi);
    return d > math.pi ? d - 2 * math.pi : d;
  }

  void _measure(Size size) {
    _viewport = size;
    _topFloor = widget.plans.map((p) => p.floor).reduce(math.max);
    _traceOutline();
    final v = _view;
    _view = v == null ? _wholeMap(widget.rotation) : _clamp(v);
  }

  void _traceOutline() {
    List<(Offset, int)> trace(bool Function(int floor) shown) {
      final mapped = {for (final n in widget.graph.nodes) n.floor};
      return [
        for (final n in widget.graph.nodes)
          if (shown(n.floor)) (Offset(n.x, n.y), n.floor),
        for (final p in widget.plans)
          if (shown(p.floor) && !mapped.contains(p.floor))
            for (final corner in [
              Offset.zero,
              Offset(p.width, 0),
              Offset(0, p.height),
              Offset(p.width, p.height),
            ])
              (p.place(corner), p.floor),
      ];
    }

    final focused = widget.focusedFloor;
    final outline = trace((floor) => focused == null || floor == focused);
    // A focused floor with nothing on it falls back to the whole building.
    _outline = outline.isNotEmpty ? outline : trace((_) => true);
  }

  // ------------------------------------------------------------ motion

  void _stopMotion() {
    _glide.stop();
    _fling.stop();
    _following = false;
    _walkPath = null;
    _walkerPosition = null;
    _walkHeading = null;
    _walkerAngle = null;
  }

  void _glideToView(_View target) {
    final from = _view;
    if (from == null) return;
    _stopMotion();
    _glideFrom = from;
    _glideWanted = target;
    _glideTo = _clamp(target);
    _walkPath = null;
    final turn = _turn(from.azimuth, _glideTo!.azimuth).abs();
    _glide.duration = Duration(
      milliseconds: 650 + (650 * turn / math.pi).round(),
    );
    _glide.forward(from: 0);
  }

  void _onGlide() {
    final a = _glideFrom, b = _glideTo;
    if (a == null || b == null) return;
    final t = Curves.easeInOutCubic.transform(_glide.value);
    final logZoom =
        math.log(a.zoom) + (math.log(b.zoom) - math.log(a.zoom)) * t;
    final walkPath = _walkPath;
    if (_following && walkPath != null && walkPath.length > 1) {
      final azimuth = a.azimuth + _turn(a.azimuth, b.azimuth) * t;
      final sample = _sampleWalk(walkPath, t);
      final lift = Offset(0, (_topFloor - sample.floor) * widget.floorGap);
      final camera = sample.point + _untilt(lift, azimuth);
      setState(() {
        _view = _clamp(_View(camera, math.exp(logZoom), azimuth));
        _walkerPosition = _toScreenAtFloor(_view!, sample.point, sample.floor);
        _walkerAngle = _routeScreenAngle(
          _view!,
          walkPath,
          sample.leg,
          sample.progress,
          _walkHeading,
        );
      });
      return;
    }
    setState(() {
      _view = _View(
        Offset.lerp(a.camera, b.camera, t)!,
        math.exp(logZoom),
        a.azimuth + _turn(a.azimuth, b.azimuth) * t,
      );
    });
  }

  void _onGlideStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed || !_following) return;
    _following = false;
    _walkPath = null;
    _walkerPosition = null;
    _walkHeading = null;
    _walkerAngle = null;
  }

  void _followRoute(List<MapNode> path, double? zoom, double? heading) {
    final view = _view;
    if (path.length < 2 || view == null) return;
    final from = path.first;
    final to = path.last;

    _stopMotion();
    final azimuth = heading == null ? view.azimuth : -math.pi / 2 - heading;
    final targetZoom = zoom ?? view.zoom;
    final targetCamera = Offset(to.x, to.y) + _untilt(_lift(to.floor), azimuth);
    _glideFrom = view;
    _glideWanted = _View(targetCamera, targetZoom, azimuth);
    _glideTo = _clamp(_glideWanted!);
    _walkPath = List.unmodifiable(path);
    _walkHeading = heading;
    _following = true;
    _walkerPosition = _toScreenAtFloor(
      view,
      Offset(from.x, from.y),
      from.floor.toDouble(),
    );
    _walkerAngle = _routeScreenAngle(view, _walkPath!, 0, 0, heading);

    final screenDistance = _walkLength(_walkPath!) * view.zoom;
    final turn = _turn(view.azimuth, _glideTo!.azimuth).abs();
    _glide.duration = Duration(
      milliseconds: (700 + math.max(screenDistance * 0.9, turn * 500))
          .round()
          .clamp(700, 2000),
    );
    setState(() {});
    _glide.forward(from: 0);
  }

  void _onFling() {
    final from = _flingFrom;
    if (from == null || _view == null) return;
    final moved = _flingDirection * _fling.value;
    final camera = from.camera - _untilt(moved / from.zoom, from.azimuth);
    setState(() => _view = _clamp(_View(camera, from.zoom, from.azimuth)));
  }

  void _centerOn(String nodeId, double? zoom, double? heading, bool upright) {
    final v = _view;
    final n = widget.graph.byId(nodeId);
    if (v == null || n == null) return;
    // Turning by the azimuth adds it to a direction's angle; screen up is
    // -pi/2, and the squash afterwards doesn't change what points straight up.
    final azimuth = upright
        ? widget.rotation
        : heading == null
        ? v.azimuth
        : -math.pi / 2 - heading;
    // The camera point that puts this node in the middle of the map.
    final camera = Offset(n.x, n.y) + _untilt(_lift(n.floor), azimuth);
    _glideToView(_View(camera, zoom ?? v.zoom, azimuth));
  }

  void _showAll() {
    final v = _view;
    if (v != null) _glideToView(_wholeMap(v.azimuth));
  }

  void _resetRotation() {
    final v = _view;
    if (v != null) _glideToView(_View(v.camera, v.zoom, widget.rotation));
  }

  Offset? _positionOf(String nodeId) {
    final v = _view;
    final n = widget.graph.byId(nodeId);
    if (v == null || n == null) return null;
    return _toScreen(v, Offset(n.x, n.y), n.floor);
  }

  Offset _toScreenAtFloor(_View v, Offset plan, double floor) =>
      _center +
      (_tilt(plan - v.camera, v.azimuth) +
              Offset(0, (_topFloor - floor) * widget.floorGap)) *
          v.zoom;

  double _walkLength(List<MapNode> path) {
    var length = 0.0;
    for (var i = 0; i < path.length - 1; i++) {
      final a = path[i], b = path[i + 1];
      length +=
          (Offset(b.x, b.y) - Offset(a.x, a.y)).distance +
          (b.floor - a.floor).abs() * widget.floorGap;
    }
    return length;
  }

  ({Offset point, double floor, int leg, double progress}) _sampleWalk(
    List<MapNode> path,
    double progress,
  ) {
    final total = _walkLength(path);
    if (total == 0) {
      final last = path.last;
      return (
        point: Offset(last.x, last.y),
        floor: last.floor.toDouble(),
        leg: path.length - 2,
        progress: 1,
      );
    }

    var remaining = total * progress;
    for (var i = 0; i < path.length - 1; i++) {
      final a = path[i], b = path[i + 1];
      final segmentLength =
          (Offset(b.x, b.y) - Offset(a.x, a.y)).distance +
          (b.floor - a.floor).abs() * widget.floorGap;
      if (remaining <= segmentLength || i == path.length - 2) {
        final t = segmentLength == 0
            ? 1.0
            : (remaining / segmentLength).clamp(0.0, 1.0);
        return (
          point: Offset.lerp(Offset(a.x, a.y), Offset(b.x, b.y), t)!,
          floor: a.floor + (b.floor - a.floor) * t,
          leg: i,
          progress: t,
        );
      }
      remaining -= segmentLength;
    }
    throw StateError('A route with at least two places must have a segment.');
  }

  double _routeScreenAngle(
    _View view,
    List<MapNode> path,
    int leg,
    double progress,
    double? fallbackHeading,
  ) {
    double segmentAngle(int index) {
      final from = path[index], to = path[index + 1];
      final direction =
          _toScreenAtFloor(view, Offset(to.x, to.y), to.floor.toDouble()) -
          _toScreenAtFloor(view, Offset(from.x, from.y), from.floor.toDouble());
      if (direction.distance > 1) {
        return math.atan2(direction.dy, direction.dx);
      }
      return _screenHeading(view, fallbackHeading ?? 0);
    }

    var angle = segmentAngle(leg);
    if (leg > 0 && progress < 0.2) {
      final previous = segmentAngle(leg - 1);
      final blend = Curves.easeInOutCubic.transform(0.5 + progress / 0.4);
      angle = previous + _turn(previous, angle) * blend;
    } else if (leg < path.length - 2 && progress > 0.8) {
      final next = segmentAngle(leg + 1);
      final blend = Curves.easeInOutCubic.transform((progress - 0.8) / 0.4);
      angle += _turn(angle, next) * blend;
    }
    return angle;
  }

  double _screenHeading(_View view, double heading) {
    final facing = _tilt(
      Offset(math.cos(heading), math.sin(heading)),
      view.azimuth,
    );
    return math.atan2(facing.dy, facing.dx);
  }

  // ------------------------------------------------------------ gestures

  void _onScaleStart(ScaleStartDetails d) {
    _stopMotion();
    final v = _view;
    if (v == null) return;
    _gestureStart = v;
    _anchor = _toPlane(v, d.localFocalPoint);
    _twistOffset = null;
    if (d.pointerCount > 1) _multiTouch = true;
  }

  void _onScaleUpdate(ScaleUpdateDetails d) {
    final start = _gestureStart;
    if (start == null) return;
    var turn = 0.0;
    if (d.pointerCount > 1) {
      _multiTouch = true;
      if (_twistOffset == null && d.rotation.abs() > _twistSlop) {
        _twistOffset = d.rotation.sign * _twistSlop;
      }
      final offset = _twistOffset;
      if (offset != null) turn = d.rotation - offset;
    }
    final azimuth = start.azimuth + turn;
    final zoom = (start.zoom * d.scale).clamp(_minZoomAt(azimuth), _maxZoom);
    // Keep the plan point that was under the fingers under the fingers.
    final camera =
        _anchor - _untilt((d.localFocalPoint - _center) / zoom, azimuth);
    setState(() => _view = _clamp(_View(camera, zoom, azimuth)));
  }

  void _onScaleEnd(ScaleEndDetails d) {
    _gestureStart = null;
    if (d.pointerCount > 0) return; // fingers still down; a new start follows
    final pinched = _multiTouch;
    _multiTouch = false;
    final v = _view;
    final velocity = d.velocity.pixelsPerSecond;
    final speed = velocity.distance;
    if (pinched || v == null || speed < 60) return;
    // A quick one-finger swipe keeps the map gliding for a moment.
    _flingFrom = v;
    _flingDirection = velocity / speed;
    _fling.animateWith(
      FrictionSimulation(
        0.02,
        0,
        speed,
        tolerance: const Tolerance(velocity: 10),
      ),
    );
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    // Mouse wheel and trackpad scroll zoom, handy on desktop and web.
    GestureBinding.instance.pointerSignalResolver.register(event, (e) {
      final scroll = e as PointerScrollEvent;
      final v = _view;
      if (v == null) return;
      _stopMotion();
      final anchor = _toPlane(v, scroll.localPosition);
      final zoom = (v.zoom * math.exp(-scroll.scrollDelta.dy / 300)).clamp(
        _minZoomAt(v.azimuth),
        _maxZoom,
      );
      final camera =
          anchor - _untilt((scroll.localPosition - _center) / zoom, v.azimuth);
      setState(() => _view = _clamp(_View(camera, zoom, v.azimuth)));
    });
  }

  bool _onShownFloor(MapNode n) =>
      widget.focusedFloor == null || n.floor == widget.focusedFloor;

  void _onTapUp(TapUpDetails d) {
    final onTap = widget.onNodeTap;
    final v = _view;
    if (onTap == null || v == null) return;
    MapNode? best;
    var bestDist = 26.0;
    for (final n in widget.graph.nodes) {
      if (!_onShownFloor(n)) continue;
      if (n.kind == 'hall') continue; // corridor points aren't places
      final dist =
          (_toScreen(v, Offset(n.x, n.y), n.floor) - d.localPosition).distance;
      if (dist < bestDist) {
        bestDist = dist;
        best = n;
      }
    }
    if (best != null) onTap(best);
  }

  // ------------------------------------------------------------ drawing

  /// Draws a plan image straight onto the map: image pixel (x, y) lands where
  /// [_toScreen] puts its place on the shared plan.
  Matrix4 _planMatrix(_View v, FloorPlan plan) {
    final c = math.cos(v.azimuth), s = math.sin(v.azimuth);
    final k = widget.squash, z = v.zoom * plan.scale;
    final origin = _toScreen(v, plan.offset, plan.floor);
    return Matrix4(
      z * c,
      z * k * s,
      0,
      0, //
      -z * s,
      z * k * c,
      0,
      0,
      0,
      0,
      1,
      0,
      origin.dx,
      origin.dy,
      0,
      1,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.plans.isEmpty) {
      return const Center(child: Text('No floor plans loaded'));
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        if (!size.isFinite || size.isEmpty) return const SizedBox.expand();
        if (size != _viewport) _measure(size);
        return _buildMap(_view!);
      },
    );
  }

  Widget _buildMap(_View v) {
    final focused = widget.focusedFloor;
    // Lower floors first, so each floor is drawn over the one below it.
    final shown = [
      for (final p in widget.plans)
        if (focused == null || p.floor == focused) p,
    ]..sort((a, b) => a.floor.compareTo(b.floor));

    // Every floor at once is an overview: the stacked floors and the route,
    // each floor tagged just left of its building.
    final overview = focused == null && widget.plans.length > 1;
    final tags = <int, Offset>{};
    if (overview) {
      for (final (plan, floor) in _outline) {
        final s = _toScreen(v, plan, floor);
        final left = tags[floor];
        if (left == null || s.dx < left.dx) tags[floor] = s;
      }
      tags.updateAll((_, s) => s - Offset(_outlineMargin * v.zoom, 0));
    }
    final walkerNode = widget.walkerId == null
        ? null
        : widget.graph.byId(widget.walkerId!);
    final walkerPosition =
        _walkerPosition ??
        (walkerNode == null
            ? null
            : _toScreen(
                v,
                Offset(walkerNode.x, walkerNode.y),
                walkerNode.floor,
              ));
    final walkerAngle =
        _walkerAngle ??
        (widget.walkerHeading == null
            ? -math.pi / 2
            : _screenHeading(v, widget.walkerHeading!));

    return Listener(
      onPointerSignal: _onPointerSignal,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onScaleStart: _onScaleStart,
        onScaleUpdate: _onScaleUpdate,
        onScaleEnd: _onScaleEnd,
        // The overview shows no places to tap.
        onTapUp: overview ? null : _onTapUp,
        child: Stack(
          children: [
            for (final p in shown)
              Positioned(
                left: 0,
                top: 0,
                child: Transform(
                  transform: _planMatrix(v, p),
                  // No sheet behind the image: plans are transparent PNGs that
                  // carry their own walls and shadows.
                  child: SizedBox(
                    width: p.width,
                    height: p.height,
                    child: Image.asset(
                      p.asset,
                      width: p.width,
                      height: p.height,
                      fit: BoxFit.fill,
                      filterQuality: FilterQuality.medium,
                      gaplessPlayback: true,
                      errorBuilder: (_, _, _) => ColoredBox(
                        color: const Color(0xFFEDF1EB),
                        child: Center(
                          child: Text(
                            'Missing asset:\n${p.asset}',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xFF9B2C2C),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _OverlayPainter(
                    graph: widget.graph,
                    project: (n) => _toScreen(v, Offset(n.x, n.y), n.floor),
                    view: v,
                    zoom: v.zoom,
                    routeIds: widget.routeIds,
                    lineIds: _line,
                    closedIds: widget.closedIds,
                    originId: widget.originId,
                    destinationId: widget.destinationId,
                    walkerPosition: walkerPosition,
                    walkerAngle: walkerAngle,
                    focusedFloor: focused,
                    overview: overview,
                    floorTags: tags,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- painter

const Map<String, Color> _kindColor = {
  'office': Color(0xFF1B5E3F),
  'lab': Color(0xFF35667E),
  'classroom': Color(0xFF5C6BC0),
  'facility': Color(0xFF8A5A2B),
  'lobby': Color(0xFF56685D),
  'entrance': Color(0xFF2E7D32),
  'hall': Color(0xFF9AA79C),
  'stairs': Color(0xFFC2185B),
  'elevator': Color(0xFF7B1FA2),
  'restroom': Color(0xFF00838F),
  'open': Color(0xFF7C8B7F),
};
const _routeBlue = Color(0xFF0866E8);
const _flagRed = Color(0xFFE5484D);
const _ink = Color(0xFF14251C);
const _markerSize = 30.0;

/// Labels and marker icons are laid out once and reused on every frame.
final _paintCache = <String, TextPainter>{};

TextPainter _label(String text, {required bool bold}) =>
    _paintCache.putIfAbsent(
      'label:$bold:$text',
      () => TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            color: _ink,
            fontSize: 10.5,
            fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
        maxLines: 2,
        ellipsis: '…',
      )..layout(maxWidth: 110),
    );

/// White bold text for the floor badges and tags.
TextPainter _badgeText(String text, Color color) => _paintCache.putIfAbsent(
  'badge:${color.toARGB32()}:$text',
  () => TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w800),
    ),
    textDirection: TextDirection.ltr,
  )..layout(),
);

TextPainter _icon(
  IconData icon,
  Color color, {
  bool halo = false,
  double size = _markerSize,
}) => _paintCache.putIfAbsent(
  'icon:${icon.codePoint}:${color.toARGB32()}:$halo:$size',
  () => TextPainter(
    text: TextSpan(
      text: String.fromCharCode(icon.codePoint),
      style: TextStyle(
        fontFamily: icon.fontFamily,
        package: icon.fontPackage,
        fontSize: size,
        height: 1,
        color: halo ? null : color,
        foreground: halo
            ? (Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 4
                ..strokeJoin = StrokeJoin.round
                ..color = Colors.white)
            : null,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout(),
);

/// A pin or flag drawn at a node: [tip] is where on the icon, as a fraction
/// of its size, touches the node.
typedef _Marker = ({MapNode node, IconData icon, Color color, Offset tip});

class _OverlayPainter extends CustomPainter {
  final CampusGraph graph;
  final Offset Function(MapNode) project;

  /// Changes whenever the map moves, so the overlay repaints with it.
  final Object view;
  final double zoom;
  final List<String> routeIds;

  /// The corners the route's line is drawn through: [routeIds] with the
  /// corridor points a straight, wall-free line can skip left out.
  final List<String> lineIds;
  final Set<String> closedIds;
  final String? originId;
  final String? destinationId;
  final Offset? walkerPosition;
  final double walkerAngle;
  final int? focusedFloor;

  /// Every floor stacked: only the route and its places are drawn.
  final bool overview;

  /// Where each floor's name goes in the overview: the right end of its tag.
  final Map<int, Offset> floorTags;

  _OverlayPainter({
    required this.graph,
    required this.project,
    required this.view,
    required this.zoom,
    required this.routeIds,
    required this.lineIds,
    this.closedIds = const {},
    this.originId,
    this.destinationId,
    this.walkerPosition,
    required this.walkerAngle,
    this.focusedFloor,
    this.overview = false,
    this.floorTags = const {},
  });

  bool _visible(MapNode n) => focusedFloor == null || n.floor == focusedFloor;

  ({Offset position, double angle}) _snapWalkerToLine(
    Offset position,
    List<(Offset, Offset, bool)> legs,
  ) {
    if (legs.isEmpty) return (position: position, angle: walkerAngle);

    var closest = position;
    var closestDistance = double.infinity;
    var closestLeg = 0;
    var closestProgress = 0.0;
    for (var i = 0; i < legs.length; i++) {
      final (a, b, _) = legs[i];
      final direction = b - a;
      final lengthSquared = direction.distanceSquared;
      final progress = lengthSquared == 0
          ? 0.0
          : ((position - a).dx * direction.dx +
                    (position - a).dy * direction.dy) /
                lengthSquared;
      final t = progress.clamp(0.0, 1.0);
      final point = a + direction * t;
      final distance = (point - position).distanceSquared;
      if (distance < closestDistance) {
        closest = point;
        closestDistance = distance;
        closestLeg = i;
        closestProgress = t;
      }
    }

    double angleOf(int index) {
      final (a, b, _) = legs[index];
      final direction = b - a;
      return direction.distanceSquared == 0
          ? walkerAngle
          : math.atan2(direction.dy, direction.dx);
    }

    var angle = angleOf(closestLeg);
    if (closestLeg > 0 && closestProgress < 0.18) {
      final previous = angleOf(closestLeg - 1);
      final blend = Curves.easeInOutCubic.transform(
        0.5 + closestProgress / 0.36,
      );
      angle = previous + _TiltedCampusMapState._turn(previous, angle) * blend;
    } else if (closestLeg < legs.length - 1 && closestProgress > 0.82) {
      final next = angleOf(closestLeg + 1);
      final blend = Curves.easeInOutCubic.transform(
        (closestProgress - 0.82) / 0.36,
      );
      angle += _TiltedCampusMapState._turn(angle, next) * blend;
    }
    return (position: closest, angle: angle);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final byId = {for (final n in graph.nodes) n.id: n};
    final at = {for (final n in graph.nodes) n.id: project(n)};
    final area = (Offset.zero & size).inflate(60);
    // Dots shrink a little when zoomed far out, so small rooms stay readable.
    final dot = 4.0 + 2.0 * ((zoom - 0.3) / 0.5).clamp(0.0, 1.0);

    Paint stroke(Color color, double width) => Paint()
      ..color = color
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    // Corridor points and the links between them aren't drawn: the floor
    // plan already shows the corridors, and a route draws its own line.

    // route: every halo first, then the line, so joints stay clean
    final route = routeIds.map((id) => byId[id]).whereType<MapNode>().toList();
    final line = lineIds.map((id) => byId[id]).whereType<MapNode>().toList();
    final legs = <(Offset, Offset, bool)>[];
    for (var i = 0; i < line.length - 1; i++) {
      final a = line[i], b = line[i + 1];
      final hop = a.floor != b.floor;
      // On one floor, a stairs hop shows as a badge instead of a line.
      if (focusedFloor != null && (hop || a.floor != focusedFloor)) continue;
      legs.add((at[a.id]!, at[b.id]!, hop));
    }
    final halo = stroke(Colors.white, 10);
    for (final (a, b, _) in legs) {
      canvas.drawLine(a, b, halo);
    }
    final blue = stroke(_routeBlue, 6);
    for (final (a, b, floorChange) in legs) {
      if (floorChange) {
        _dashed(canvas, a, b, blue, 10, 7); // the stair or lift hop
      } else {
        canvas.drawLine(a, b, blue);
      }
    }

    final onRoute = routeIds.toSet();
    final labels = <(MapNode, Offset, int)>[]; // node, where, rank (0 first)

    // nodes
    for (final n in graph.nodes) {
      if (!_visible(n)) continue;
      final p = at[n.id]!;
      if (!area.contains(p)) continue;
      if (n.id == originId || n.id == destinationId) continue; // markers
      final lit = onRoute.contains(n.id);
      if (overview && !lit) continue;

      if (n.isTransit) {
        if (n.kind == 'hall') continue; // corridor points stay hidden
        if (lit) {
          // Stairs and lifts on the route show in its blue.
          canvas.drawCircle(p, 7, Paint()..color = Colors.white);
          canvas.drawCircle(p, 4.5, Paint()..color = _routeBlue);
          continue;
        }
        if (closedIds.contains(n.id)) {
          _drawClosed(canvas, p); // closed stairs or lift
          continue;
        }
        canvas.drawCircle(p, 4.5, Paint()..color = const Color(0x889AA79C));
        continue;
      }

      if (closedIds.contains(n.id)) {
        _drawClosed(canvas, p); // a closed door keeps its name
        labels.add((n, p, 2));
        continue;
      }
      final r = lit ? dot + 1 : dot;
      canvas.drawCircle(p, r + 2.5, Paint()..color = Colors.white);
      canvas.drawCircle(
        p,
        r,
        Paint()..color = lit ? _routeBlue : (_kindColor[n.kind] ?? _ink),
      );
      labels.add((n, p, lit ? 1 : 2));
    }

    // Markers claim their space first, so no label covers them.
    final markers = <_Marker>[
      if (byId[originId] case final n? when _visible(n))
        (
          node: n,
          icon: Icons.location_on,
          color: _routeBlue,
          tip: const Offset(0.5, 0.92),
        ),
      if (byId[destinationId] case final n? when _visible(n))
        (
          node: n,
          icon: Icons.flag,
          color: _flagRed,
          tip: const Offset(0.25, 0.875),
        ),
    ];
    final taken = <Rect>[];
    for (final m in markers) {
      final topLeft = at[m.node.id]! - m.tip * _markerSize;
      taken.add(topLeft & const Size(_markerSize, _markerSize));
      labels.add((m.node, at[m.node.id]!, 0));
    }

    // On one floor, a badge at the stairs or lift where the route leaves it:
    // which way to go and the floor where the walk carries on.
    final badges = <(Rect, bool, String)>[];
    if (focusedFloor != null) {
      for (final change in floorChanges(route)) {
        if (change.from.floor != focusedFloor) continue;
        final p = at[change.from.id]!;
        final floor = floorLabel(change.to.floor);
        final box = Rect.fromLTWH(
          p.dx + 8,
          p.dy - 28,
          6 + 13 + 2 + _badgeText(floor, Colors.white).width + 8,
          20,
        );
        badges.add((box, change.to.floor > change.from.floor, floor));
        taken.add(box);
      }
    }

    // Labels go in order of importance and skip any spot already used, so
    // zooming in shows more names instead of a pile of overlapping ones.
    labels.sort((a, b) => a.$3.compareTo(b.$3));
    for (final (n, p, rank) in labels) {
      final tp = _label(n.name, bold: rank < 2);
      final box = Rect.fromLTWH(
        p.dx - tp.width / 2 - 4,
        p.dy + 9,
        tp.width + 8,
        tp.height + 4,
      );
      if (taken.any(box.overlaps)) continue;
      taken.add(box);
      canvas.drawRRect(
        RRect.fromRectAndRadius(box, const Radius.circular(5)),
        Paint()..color = const Color(0xE6FFFFFF),
      );
      tp.paint(canvas, Offset(box.left + 4, box.top + 2));
    }

    for (final (box, up, floor) in badges) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(box.inflate(1.5), const Radius.circular(11.5)),
        Paint()..color = Colors.white,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(box, const Radius.circular(10)),
        Paint()..color = _routeBlue,
      );
      final arrow = _icon(
        up ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
        Colors.white,
        size: 13,
      );
      arrow.paint(canvas, Offset(box.left + 6, box.center.dy - 6.5));
      final text = _badgeText(floor, Colors.white);
      text.paint(
        canvas,
        Offset(box.left + 6 + 13 + 2, box.center.dy - text.height / 2),
      );
    }

    for (final m in markers) {
      final p = at[m.node.id]!;
      canvas.drawCircle(p, 5.5, Paint()..color = Colors.white);
      canvas.drawCircle(p, 3.5, Paint()..color = m.color);
      final topLeft = p - m.tip * _markerSize;
      _icon(m.icon, m.color, halo: true).paint(canvas, topLeft);
      _icon(m.icon, m.color).paint(canvas, topLeft);
    }

    if (walkerPosition case final walker?) {
      final onLine = _snapWalkerToLine(walker, legs);
      final p = onLine.position;
      final arrow = Path()
        ..moveTo(0, -18)
        ..lineTo(11, 14)
        ..lineTo(0, 8)
        ..lineTo(-11, 14)
        ..close();
      canvas.save();
      canvas.translate(p.dx, p.dy);
      canvas.rotate(onLine.angle + math.pi / 2);
      canvas.scale(0.82);
      canvas.drawShadow(arrow, const Color(0x66000000), 2, true);
      canvas.drawPath(
        arrow,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.5
          ..strokeJoin = StrokeJoin.round,
      );
      canvas.drawPath(arrow, Paint()..color = _routeBlue);
      canvas.restore();
    }

    // The overview names each floor beside its building.
    for (final MapEntry(key: floor, value: anchor) in floorTags.entries) {
      final text = _badgeText(floorLabel(floor), _routeBlue);
      final box = Rect.fromLTWH(
        // Beside the building, but never off the map's left edge.
        math.max(8, anchor.dx - text.width - 16),
        anchor.dy - 11,
        text.width + 16,
        22,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(box, const Radius.circular(11)),
        Paint()..color = Colors.white,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(box, const Radius.circular(11)),
        stroke(_routeBlue, 1.2),
      );
      text.paint(canvas, Offset(box.left + 8, box.center.dy - text.height / 2));
    }
  }

  /// Something closed (stairs, a lift or a door): a red dot with a white
  /// cross.
  void _drawClosed(Canvas canvas, Offset p) {
    canvas.drawCircle(p, 7.5, Paint()..color = Colors.white);
    canvas.drawCircle(p, 6, Paint()..color = _flagRed);
    final cross = Paint()
      ..color = Colors.white
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    canvas.drawLine(
      p + const Offset(-2.6, -2.6),
      p + const Offset(2.6, 2.6),
      cross,
    );
    canvas.drawLine(
      p + const Offset(-2.6, 2.6),
      p + const Offset(2.6, -2.6),
      cross,
    );
  }

  void _dashed(
    Canvas canvas,
    Offset a,
    Offset b,
    Paint paint,
    double dash,
    double gap,
  ) {
    final total = (b - a).distance;
    if (total == 0) return;
    final dir = (b - a) / total;
    var t = 0.0;
    while (t < total) {
      final end = math.min(t + dash, total);
      canvas.drawLine(a + dir * t, a + dir * end, paint);
      t = end + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _OverlayPainter old) =>
      old.view != view ||
      old.graph != graph ||
      old.routeIds != routeIds ||
      old.lineIds != lineIds ||
      old.closedIds != closedIds ||
      old.originId != originId ||
      old.destinationId != destinationId ||
      old.walkerPosition != walkerPosition ||
      old.walkerAngle != walkerAngle ||
      old.focusedFloor != focusedFloor ||
      old.overview != overview;
}

// ---------------------------------------------------------------- usage
//
// 1. pubspec.yaml:
//
//    flutter:
//      assets:
//        - assets/floorplans/
//        - assets/campus_graph.json
//
// 2. Load once, then hand it to the widget:
//
//    final graph = await CampusGraph.loadAsset('assets/campus_graph.json');
//    final map = CampusMapController();
//
//    TiltedCampusMap(
//      graph: graph,
//      controller: map,
//      plans: const [
//        FloorPlan(floor: 4, asset: 'assets/floorplans/floor_4.png', width: 1216, height: 864),
//        FloorPlan(floor: 5, asset: 'assets/floorplans/floor_5.png', width: 1216, height: 864),
//      ],
//      routeIds: const ['main_gate', 'mb_lobby', 'mb_stairs_1', 'mb_stairs_2', 'registrar'],
//      originId: 'main_gate',
//      destinationId: 'registrar',
//      onNodeTap: (n) => debugPrint('tapped ${n.name}'),
//    );
//
//    map.centerOn('main_gate', zoom: 1.3); // glide to where the walk starts
//
// 3. width and height must be the image's real pixel size — the node editor
//    prints it when you load a plan. Wrong numbers put every dot in the wrong
//    place, and it is the first thing to check if the overlay looks shifted.
//
// 4. Export the graph UNCALIBRATED (scale 1) so x and y stay in image pixels,
//    which is what this widget expects. Calibrate only if you want the backend
//    reporting metres, and in that case divide by scale_m_per_px when loading.
