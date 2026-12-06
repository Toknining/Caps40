import 'dart:math' as math;
import 'dart:ui' show Offset;

import '../../widgets/tilted_campus_map.dart';

/// Written, step-by-step directions for a route, for people who don't know
/// the building yet: "Walk straight past the Cashier, then turn right at the
/// Registrar", "Take Stairs 3 up to 5F", "CICS Dean Office is on your left".
///
/// Directions name landmarks (the rooms and offices along the way) instead
/// of distances, since that's how people find their way indoors. Left and
/// right are worked out from the route's own turns on the floor plan, so
/// they don't depend on which way the map is turned on screen.

/// What a step asks the walker to do; decides its icon.
enum StepKind { start, straight, left, right, up, down, arrive }

class RouteStep {
  final StepKind kind;
  final String text;

  /// The floor the step happens on, shown while the step is on screen.
  final int floor;

  /// The place the map glides to for this step.
  final String focusId;

  /// Which way the walker faces during this step, as an angle on the floor
  /// plan in radians (atan2 of the walk's direction; plan y grows downwards).
  /// The map turns so this direction points up the screen. null keeps the
  /// map's current turn.
  final double? heading;

  const RouteStep({
    required this.kind,
    required this.text,
    required this.floor,
    required this.focusId,
    this.heading,
  });

  RouteStep _facing(double? heading) => RouteStep(
    kind: kind,
    text: text,
    floor: floor,
    focusId: focusId,
    heading: heading,
  );
}

/// The plan angle of walking from [a] to [b]; null when they're one spot.
double? _headingOf(MapNode a, MapNode b) {
  final d = _at(b) - _at(a);
  return d.distance == 0 ? null : math.atan2(d.dy, d.dx);
}

/// Steps without a walk of their own (the start, taking the stairs, the
/// arrival) face the way the next walk goes, or the last one at the end.
List<RouteStep> _fillHeadings(List<RouteStep> steps) {
  final out = List.of(steps);
  double? next;
  for (var i = out.length - 1; i >= 0; i--) {
    if (out[i].heading == null) {
      out[i] = out[i]._facing(next);
    } else {
      next = out[i].heading;
    }
  }
  double? last;
  for (var i = 0; i < out.length; i++) {
    if (out[i].heading == null) {
      out[i] = out[i]._facing(last);
    } else {
      last = out[i].heading;
    }
  }
  return out;
}

// Distances are in plan pixels. Rooms sit about 27 from the hallway point
// they open onto, and hallway points about 25 apart.

/// How far off a straight line a corridor point may be and still count as
/// part of it; smooths the zigzags of hand-placed corridor points.
const _smoothing = 18.0;

/// Smaller changes of direction than this are walking straight on.
const _turnDegrees = 35.0;

/// A room this close to the walk counts as passed along the way.
const _passingDistance = 45.0;

/// A room this close to a corner can name the turn ("turn right at ...").
const _cornerDistance = 50.0;

/// A last or first hop this short is stepping into or out of a room or the
/// stairs, not a stretch of hallway.
const _doorHop = 60.0;

/// [route]'s directions, in walking order. [places] are the named places
/// that can serve as landmarks (corridor points are ignored).
List<RouteStep> routeDirections(List<MapNode> route, Iterable<MapNode> places) {
  if (route.length < 2) return const [];
  final start = route.first;
  final destination = route.last;
  final landmarks = [
    for (final p in places)
      if (p.kind != 'hall' && p.id != start.id && p.id != destination.id) p,
  ];

  // The route floor by floor. A run that is only stairs or a lift is the
  // inside of a stairwell, passed through without walking anywhere.
  final runs = <List<MapNode>>[];
  for (final node in route) {
    if (runs.isEmpty || runs.last.last.floor != node.floor) {
      runs.add([node]);
    } else {
      runs.last.add(node);
    }
  }
  final walks = [
    for (var i = 0; i < runs.length; i++)
      if (i == 0 || i == runs.length - 1 || runs[i].any((n) => !_isTransit(n)))
        runs[i],
  ];

  final steps = <RouteStep>[
    RouteStep(
      kind: StepKind.start,
      text: 'Start at ${start.name} (${floorName(start.floor)}).',
      floor: start.floor,
      focusId: start.id,
    ),
  ];
  for (var w = 0; w < walks.length; w++) {
    if (w > 0) {
      steps.add(_floorChangeStep(walks[w - 1].last, walks[w].first));
    }
    steps.addAll(
      _walkSteps(walks[w], landmarks, endsAtDestination: w == walks.length - 1),
    );
  }
  return _fillHeadings(steps);
}

bool _isTransit(MapNode n) => n.kind == 'stairs' || n.kind == 'elevator';

Offset _at(MapNode n) => Offset(n.x, n.y);

/// "Stairs 3 Near Gate 2" for "5F Stairs 3 Near Gate 2".
String _withoutFloor(String name) =>
    name.replaceFirst(RegExp(r'^(\d+F|MZ)\s+', caseSensitive: false), '');

RouteStep _floorChangeStep(MapNode from, MapNode to) {
  final up = to.floor > from.floor;
  final floors = (to.floor - from.floor).abs();
  final where = '${floorLabel(to.floor)} (${floorName(to.floor)})';
  final via = _withoutFloor(from.name);
  final how =
      from.kind == 'elevator' && !via.toLowerCase().contains('elevator')
      ? 'Take the elevator ($via)'
      : 'Take $via';
  final count = floors == 1 ? '' : ' $floors floors';
  return RouteStep(
    kind: up ? StepKind.up : StepKind.down,
    text: '$how ${up ? 'up' : 'down'}$count to $where.',
    floor: to.floor,
    focusId: to.id,
  );
}

enum _Turn { straight, left, right }

/// Which way the walk turns at [b], coming from [a] and going on to [c].
/// Plan y grows downwards, so a clockwise turn is to the right.
_Turn _turnAt(MapNode a, MapNode b, MapNode c) {
  final d1 = _at(b) - _at(a), d2 = _at(c) - _at(b);
  if (d1.distance == 0 || d2.distance == 0) return _Turn.straight;
  final cross = d1.dx * d2.dy - d1.dy * d2.dx;
  final dot = d1.dx * d2.dx + d1.dy * d2.dy;
  final degrees = math.atan2(cross, dot) * 180 / math.pi;
  if (degrees.abs() < _turnDegrees) return _Turn.straight;
  return degrees > 0 ? _Turn.right : _Turn.left;
}

/// The steps for walking one floor's part of the route.
List<RouteStep> _walkSteps(
  List<MapNode> run,
  List<MapNode> landmarks, {
  required bool endsAtDestination,
}) {
  final floor = run.first.floor;
  final pts = _simplify(run);
  final n = pts.length;
  if (n < 2) return const [];
  final onFloor = [
    for (final l in landmarks)
      if (l.floor == floor) l,
  ];
  final used = <String>{for (final p in run) p.id};

  // The last hop into the destination or the stairs, when it's short, is a
  // turn off the hallway: said as which side it's on, not as a turn.
  final lastHop = n >= 3 && (_at(pts[n - 1]) - _at(pts[n - 2])).distance < _doorHop;
  final end = lastHop ? n - 2 : n - 1;
  final endSide = lastHop ? _turnAt(pts[n - 3], pts[n - 2], pts[n - 1]) : _Turn.straight;

  // Likewise, the first short hop out of a room or the stairs.
  final firstHop = n >= 3 &&
      run.first.kind != 'hall' &&
      (_at(pts[1]) - _at(pts[0])).distance < _doorHop;

  // Corners where the walk really turns, between the start and [end].
  final corners = <int>[
    for (var i = 1; i < end; i++)
      if (_turnAt(pts[i - 1], pts[i], pts[i + 1]) != _Turn.straight) i,
  ];

  final steps = <RouteStep>[];
  var from = 0;
  for (final to in [...corners, end]) {
    final turn = to == end ? null : _turnAt(pts[to - 1], pts[to], pts[to + 1]);
    final atCorner = turn == null
        ? null
        : _nearest(onFloor, _at(pts[to]), _cornerDistance, used);
    if (atCorner != null) used.add(atCorner.id);
    final passed = _passedAlong(pts.sublist(from, to + 1), onFloor, used);
    used.addAll(passed.map((p) => p.id));

    final hop = from == 0 && firstHop && to == 1;
    final String move;
    if (hop) {
      move = switch (run.first.kind) {
        'stairs' => 'Leave the stairs',
        'elevator' => 'Step out of the elevator',
        _ => 'Go out to the hallway',
      };
    } else {
      move = passed.isEmpty
          ? 'Walk straight'
          : 'Walk straight past ${_list(passed.map((p) => p.name).toList())}';
    }

    final String text;
    if (turn != null) {
      final side = turn == _Turn.left ? 'left' : 'right';
      text = atCorner == null
          ? '$move, then turn $side.'
          : '$move, then turn $side at ${atCorner.name}.';
    } else if (endsAtDestination) {
      text = '$move.';
    } else {
      // On to the stairs or lift that leave this floor.
      final stairs = _withoutFloor(pts.last.name);
      text = hop
          ? '$move. $stairs is ${_sideWord(endSide)}.'
          : '$move to $stairs${_sideText(endSide)}.';
    }
    steps.add(
      RouteStep(
        kind: switch (turn) {
          _Turn.left => StepKind.left,
          _Turn.right => StepKind.right,
          _ => StepKind.straight,
        },
        text: text,
        floor: floor,
        focusId: pts[to].id,
        // The stretch this step walks, before any turn at its end.
        heading: _headingOf(pts[to - 1], pts[to]),
      ),
    );
    from = to;
  }

  // A walk of only the hop out of the start and straight into the
  // destination says just the arrival.
  if (endsAtDestination) {
    final destination = pts.last;
    // A last stretch with nothing to pass says only "Walk straight."; the
    // arrival says it instead.
    final keepWalking =
        steps.length > 1 && steps.last.text == 'Walk straight.';
    final walked = keepWalking ? steps.removeLast().heading : null;
    final side = _sideWord(endSide);
    steps.add(
      RouteStep(
        kind: StepKind.arrive,
        text: keepWalking
            ? 'Keep walking straight. ${destination.name} will be $side.'
            : '${destination.name} is $side. You have arrived.',
        floor: floor,
        focusId: destination.id,
        heading: walked,
      ),
    );
  }
  return steps;
}

String _sideWord(_Turn side) => switch (side) {
  _Turn.left => 'on your left',
  _Turn.right => 'on your right',
  _Turn.straight => 'straight ahead',
};

String _sideText(_Turn side) => switch (side) {
  _Turn.left => ', on your left',
  _Turn.right => ', on your right',
  _Turn.straight => '',
};

/// "A", "A and B".
String _list(List<String> names) =>
    names.length == 1 ? names.single : '${names[0]} and ${names[1]}';

/// [run] with the corridor points that lie on a straight stretch left out,
/// so only real corners remain. The ends, and every place that isn't a
/// corridor point, are always kept.
List<MapNode> _simplify(List<MapNode> run) {
  if (run.length < 3) return run;
  final keep = List<bool>.filled(run.length, false);
  keep[0] = keep[run.length - 1] = true;
  for (var i = 0; i < run.length; i++) {
    if (run[i].kind != 'hall') keep[i] = true;
  }
  // The hallway points just outside a room or the stairs at either end, so
  // stepping out or in is measured from the doorway, not a kink nearby.
  if (run.first.kind != 'hall') keep[1] = true;
  if (run.last.kind != 'hall') keep[run.length - 2] = true;

  // Ramer-Douglas-Peucker between each pair of points that must stay.
  void split(int a, int b) {
    var far = -1;
    var farthest = _smoothing;
    for (var i = a + 1; i < b; i++) {
      final d = _offLine(_at(run[i]), _at(run[a]), _at(run[b]));
      if (d > farthest) {
        far = i;
        farthest = d;
      }
    }
    if (far < 0) return;
    keep[far] = true;
    split(a, far);
    split(far, b);
  }

  final fixed = [
    for (var i = 0; i < run.length; i++)
      if (keep[i]) i,
  ];
  for (var k = 0; k < fixed.length - 1; k++) {
    split(fixed[k], fixed[k + 1]);
  }
  return [
    for (var i = 0; i < run.length; i++)
      if (keep[i]) run[i],
  ];
}

/// How far [p] is from the segment [a]-[b], and how far along it [p] lies.
({double distance, double along}) _toSegment(Offset p, Offset a, Offset b) {
  final ab = b - a;
  final len2 = ab.dx * ab.dx + ab.dy * ab.dy;
  if (len2 == 0) return (distance: (p - a).distance, along: 0);
  final t = (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / len2).clamp(0.0, 1.0);
  return (distance: (p - (a + ab * t)).distance, along: t * math.sqrt(len2));
}

double _offLine(Offset p, Offset a, Offset b) => _toSegment(p, a, b).distance;

/// How useful a place is as a landmark: offices and the like stand out,
/// rooms with only a number less so, stairs least.
int _rank(MapNode n) => switch (n.kind) {
  'office' || 'facility' || 'lab' || 'entrance' => 0,
  'restroom' || 'elevator' => 1,
  'classroom' => 2,
  _ => 3,
};

/// The place nearest [p], within [within], that isn't in [used]; the more
/// noticeable kinds first.
MapNode? _nearest(
  List<MapNode> places,
  Offset p,
  double within,
  Set<String> used,
) {
  MapNode? best;
  var bestScore = double.infinity;
  for (final place in places) {
    if (used.contains(place.id)) continue;
    final d = (_at(place) - p).distance;
    if (d > within) continue;
    final score = _rank(place) * 1000 + d;
    if (score < bestScore) {
      bestScore = score;
      best = place;
    }
  }
  return best;
}

/// Up to two places passed while walking [path], in the order they're
/// passed, the more noticeable kinds chosen first.
List<MapNode> _passedAlong(
  List<MapNode> path,
  List<MapNode> places,
  Set<String> used,
) {
  if (path.length < 2) return const [];
  final found = <({MapNode place, double along, int rank, double distance})>[];
  for (final place in places) {
    if (used.contains(place.id)) continue;
    var best = (distance: double.infinity, along: 0.0);
    var walked = 0.0;
    for (var i = 0; i < path.length - 1; i++) {
      final a = _at(path[i]), b = _at(path[i + 1]);
      final s = _toSegment(_at(place), a, b);
      if (s.distance < best.distance) {
        best = (distance: s.distance, along: walked + s.along);
      }
      walked += (b - a).distance;
    }
    if (best.distance > _passingDistance) continue;
    // Not one right at the start: that's where the walker already is.
    if (best.along < 10) continue;
    found.add((
      place: place,
      along: best.along,
      rank: _rank(place),
      distance: best.distance,
    ));
  }
  found.sort(
    (a, b) => a.rank != b.rank
        ? a.rank.compareTo(b.rank)
        : a.distance.compareTo(b.distance),
  );
  final chosen = found.take(2).toList()
    ..sort((a, b) => a.along.compareTo(b.along));
  return [for (final c in chosen) c.place];
}
