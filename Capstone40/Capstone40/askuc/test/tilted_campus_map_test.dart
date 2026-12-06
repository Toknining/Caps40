import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:askuc/widgets/tilted_campus_map.dart';

const _plans = [
  FloorPlan(
    floor: 0,
    asset: 'assets/floorplans/Main_1_Floor_transparent.png',
    width: 1152,
    height: 896,
  ),
  FloorPlan(
    floor: 1,
    asset: 'assets/floorplans/Mezzanine_Floor_transparent.png',
    width: 1216,
    height: 864,
  ),
  FloorPlan(
    floor: 2,
    asset: 'assets/floorplans/Main_2_Floor_transparent.png',
    width: 1184,
    height: 896,
  ),
  FloorPlan(
    floor: 3,
    asset: 'assets/floorplans/Main_3_Floor_transparent.png',
    width: 1184,
    height: 896,
  ),
  FloorPlan(
    floor: 4,
    asset: 'assets/floorplans/Main_4ft_Floor_transparent.png',
    width: 2560,
    height: 1903,
  ),
  FloorPlan(
    floor: 5,
    asset: 'assets/floorplans/Main_5ft_Floor_CSS.png',
    width: 1216,
    height: 864,
  ),
  FloorPlan(
    floor: 6,
    asset: 'assets/floorplans/Main_6F_Floor.png',
    width: 1216,
    height: 864,
  ),
  FloorPlan(
    floor: 7,
    asset: 'assets/floorplans/Main_7ft_Floor.png',
    width: 1184,
    height: 896,
  ),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CampusGraph raw;
  late CampusGraph graph;
  late List<FloorPlan> plans;

  setUpAll(() async {
    raw = await CampusGraph.loadAsset('assets/campus_graph.json');
    // The floors lined up by their stairs, as the app loads them.
    (graph: graph, plans: plans) = raw.alignFloors(_plans);
  });

  /// Pumps the map showing [floor] (every floor when null). Pumping again
  /// with the same [controller] updates the same map.
  Future<CampusMapController> pumpMap(
    WidgetTester tester, {
    int? floor = 5,
    CampusMapController? controller,
    List<String> routeIds = const [],
    String? walkerId,
  }) async {
    final map = controller ?? CampusMapController();
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 360,
            height: 320,
            child: TiltedCampusMap(
              graph: graph,
              controller: map,
              plans: plans,
              focusedFloor: floor,
              routeIds: routeIds,
              walkerId: walkerId,
            ),
          ),
        ),
      ),
    );
    return map;
  }

  /// Two fingers on either side of the map's centre, at [from] and [to]
  /// pixels apart and turned [turn] radians by the end.
  Future<void> twoFingers(
    WidgetTester tester, {
    required double from,
    required double to,
    double turn = 0,
  }) async {
    final c = tester.getCenter(find.byType(TiltedCampusMap));
    Offset at(double spread, double angle) =>
        Offset(math.cos(angle), math.sin(angle)) * spread / 2;

    final a = await tester.startGesture(c - at(from, 0), pointer: 1);
    final b = await tester.startGesture(c + at(from, 0), pointer: 2);
    for (var i = 1; i <= 12; i++) {
      final t = i / 12;
      final spread = from + (to - from) * t;
      await a.moveTo(c - at(spread, turn * t));
      await b.moveTo(c + at(spread, turn * t));
      await tester.pump();
    }
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
  }

  void expectAllInView(
    WidgetTester tester,
    CampusMapController map,
    Iterable<MapNode> nodes,
  ) {
    final size = tester.getSize(find.byType(TiltedCampusMap));
    for (final n in nodes) {
      final p = map.positionOf(n.id)!;
      expect(p.dx, inInclusiveRange(0, size.width), reason: n.name);
      expect(p.dy, inInclusiveRange(0, size.height), reason: n.name);
    }
  }

  MapNode named(String name) => graph.nodes.firstWhere((n) => n.name == name);

  testWidgets('zooming out stops with the whole floor in view', (tester) async {
    final map = await pumpMap(tester);

    await twoFingers(tester, from: 300, to: 20);
    final limit = map.zoom;
    expectAllInView(tester, map, graph.nodes.where((n) => n.floor == 5));

    await twoFingers(tester, from: 300, to: 20);
    expect(map.zoom, closeTo(limit, 1e-9));

    await twoFingers(tester, from: 40, to: 300);
    expect(map.zoom, greaterThan(limit * 3));
  });

  testWidgets('every floor at once zooms out to the whole building', (
    tester,
  ) async {
    final map = await pumpMap(tester, floor: null);

    await twoFingers(tester, from: 300, to: 20);
    expectAllInView(tester, map, graph.nodes);
  });

  testWidgets('switching floors keeps the same spot in view', (tester) async {
    final map = await pumpMap(tester);
    map.centerOn(named('5F Stairs 6 Near Gate 4').id, zoom: 1.3);
    await tester.pumpAndSettle();

    await pumpMap(tester, floor: 6, controller: map);
    await tester.pumpAndSettle();
    // The same stairs, one floor up, drawn a few plan pixels apart.
    final middle = tester
        .getSize(find.byType(TiltedCampusMap))
        .center(Offset.zero);
    final stairs = map.positionOf(named('6F Stairs 6 Near Gate 4').id)!;
    expect((stairs - middle).distance, lessThan(10));
  });

  testWidgets('two fingers turn the map; the controller turns it back', (
    tester,
  ) async {
    final map = await pumpMap(tester);
    final before = map.rotation;

    await twoFingers(tester, from: 200, to: 200, turn: 0.6);
    // The map turns with the fingers, minus the first bit of twist, which is
    // ignored so ordinary pinches don't turn it.
    expect(map.rotation - before, inInclusiveRange(0.2, 0.45));

    map.resetRotation();
    await tester.pumpAndSettle();
    final off = (map.rotation - before) % (2 * math.pi);
    expect(math.min(off, 2 * math.pi - off), lessThan(1e-6));
  });

  testWidgets('a heading turns the map so that way points up', (
    tester,
  ) async {
    final map = await pumpMap(tester);
    final before = map.rotation;
    final from = named('5F Stairs 6 Near Gate 4');
    final to = graph.nodes.firstWhere(
      (n) => n.floor == from.floor && (n.x - from.x).abs() > 100,
    );
    map.centerOn(
      from.id,
      zoom: 1,
      heading: math.atan2(to.y - from.y, to.x - from.x),
    );
    await tester.pumpAndSettle();

    final middle = tester
        .getSize(find.byType(TiltedCampusMap))
        .center(Offset.zero);
    final a = map.positionOf(from.id)!, b = map.positionOf(to.id)!;
    expect((a - middle).distance, lessThan(1));
    expect((b.dx - a.dx).abs(), lessThan(1e-6));
    expect(b.dy, lessThan(a.dy));

    map.centerOn(from.id, upright: true);
    await tester.pumpAndSettle();
    final off = (map.rotation - before) % (2 * math.pi);
    expect(math.min(off, 2 * math.pi - off), lessThan(1e-6));
  });

  testWidgets('turning in place keeps the spot in the middle all the way', (
    tester,
  ) async {
    final map = await pumpMap(tester);
    final stairs = named('5F Stairs 6 Near Gate 4');
    map.centerOn(stairs.id, zoom: 1.3);
    await tester.pumpAndSettle();
    final middle = tester
        .getSize(find.byType(TiltedCampusMap))
        .center(Offset.zero);

    // A half turn, like a U-turn in the directions.
    map.centerOn(stairs.id, heading: math.pi / 2 - map.rotation);
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 80));
      final at = map.positionOf(stairs.id)!;
      expect((at - middle).distance, lessThan(1), reason: 'frame $i');
    }
    await tester.pumpAndSettle();
  });

  /// The shortest walk on [floor] between two of its nodes far apart, by
  /// counting links.
  List<String> walkOn(int floor) {
    final on = {
      for (final n in graph.nodes)
        if (n.floor == floor) n.id: n,
    };
    final links = <String, List<String>>{};
    for (final e in graph.edges) {
      if (on.containsKey(e.from) && on.containsKey(e.to)) {
        links.putIfAbsent(e.from, () => []).add(e.to);
        links.putIfAbsent(e.to, () => []).add(e.from);
      }
    }
    final start = links.keys.first;
    final back = <String, String?>{start: null};
    final queue = [start];
    for (var i = 0; i < queue.length; i++) {
      for (final next in links[queue[i]]!) {
        if (back.containsKey(next)) continue;
        back[next] = queue[i];
        queue.add(next);
      }
    }
    final path = <String>[];
    for (String? at = queue.last; at != null; at = back[at]) {
      path.insert(0, at);
    }
    return path;
  }

  testWidgets('the arrow walks along the route and the map follows it', (
    tester,
  ) async {
    final route = walkOn(5);
    expect(route.length, greaterThan(6));
    final first = route[1], next = route[route.length - 2];

    final map = await pumpMap(tester, routeIds: route, walkerId: first);
    map.centerOn(first, zoom: 1.3);
    await tester.pumpAndSettle();
    final size = tester.getSize(find.byType(TiltedCampusMap));
    expect(map.walkerPosition, isNotNull);
    expect((map.walkerPosition! - map.positionOf(first)!).distance, lessThan(2));

    /// How far [p] is from the route as drawn on screen right now.
    double offRoute(Offset p) {
      var best = double.infinity;
      for (var i = 0; i + 1 < route.length; i++) {
        final a = map.positionOf(route[i])!, b = map.positionOf(route[i + 1])!;
        final ab = b - a;
        final len2 = ab.dx * ab.dx + ab.dy * ab.dy;
        final t = len2 == 0
            ? 0.0
            : (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / len2).clamp(0.0, 1.0);
        best = math.min(best, (p - (a + ab * t)).distance);
      }
      return best;
    }

    // Next step: the map glides there and the arrow walks.
    map.centerOn(next, zoom: 1.3);
    await pumpMap(tester, controller: map, routeIds: route, walkerId: next);
    var moving = 0;
    Offset? last;
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 70));
      final at = map.walkerPosition!;
      // It walks along the route line (the drawn line cuts a few corridor
      // corners, so allow a little), and the map keeps it in view.
      expect(offRoute(at), lessThan(25), reason: 'frame $i');
      expect((Offset.zero & size).contains(at), isTrue, reason: 'frame $i');
      if (last != null && (at - last).distance > 0.5) moving++;
      last = at;
    }
    expect(moving, greaterThan(3)); // it really moves, not jumps
    await tester.pumpAndSettle();
    expect((map.walkerPosition! - map.positionOf(next)!).distance, lessThan(25));

    // No arrow outside step mode.
    await pumpMap(tester, controller: map, routeIds: route);
    expect(map.walkerPosition, isNull);
  });

  testWidgets('a pinch without a twist keeps the angle', (tester) async {
    final map = await pumpMap(tester);
    final before = map.rotation;

    await twoFingers(tester, from: 100, to: 260, turn: 0.1);
    expect(map.rotation, before);
  });

  test('floorChanges skips floors passed inside the stairwell', () {
    MapNode at(String id, int floor, [String kind = 'hall']) =>
        MapNode(id: id, name: id, floor: floor, x: 0, y: 0, kind: kind);
    final route = [
      at('room', 5, 'classroom'),
      at('s5', 5, 'stairs'),
      at('s6', 6, 'stairs'),
      at('s7', 7, 'stairs'),
      at('hall', 7),
      at('lab', 7, 'lab'),
    ];

    final changes = floorChanges(route);
    expect(changes, hasLength(1));
    expect(changes.single.from.id, 's5');
    expect(changes.single.to.id, 's7');
  });

  test('alignFloors lines a floor up by its stairs', () {
    // Floor 2's plan was drawn twice as big and shifted by (10, 20).
    MapNode at(String id, int floor, double x, double y) =>
        MapNode(id: id, name: id, floor: floor, x: x, y: y, kind: 'stairs');
    final campus = CampusGraph(
      nodes: [
        at('a1', 1, 0, 0), at('b1', 1, 100, 0), at('c1', 1, 0, 100), //
        at('a2', 2, 10, 20), at('b2', 2, 210, 20), at('c2', 2, 10, 220),
      ],
      edges: const [
        MapEdge(from: 'a1', to: 'a2'),
        MapEdge(from: 'b1', to: 'b2'),
        MapEdge(from: 'c1', to: 'c2'),
      ],
    );
    const floorPlans = [
      FloorPlan(floor: 1, asset: 'one.png', width: 100, height: 100),
      FloorPlan(floor: 2, asset: 'two.png', width: 200, height: 200),
    ];

    final (graph: lined, plans: placed) = campus.alignFloors(floorPlans);

    for (final (one, two) in [('a1', 'a2'), ('b1', 'b2'), ('c1', 'c2')]) {
      final p = lined.byId(one)!, q = lined.byId(two)!;
      expect(q.x, closeTo(p.x, 1e-9));
      expect(q.y, closeTo(p.y, 1e-9));
    }
    expect(placed.first.scale, 1); // floor 1 stays put on a tie
    expect(placed.last.scale, closeTo(0.5, 1e-9));
    expect(placed.last.place(const Offset(210, 20)).dx, closeTo(100, 1e-9));
  });

  test('every real floor lines up with the floors next to it', () {
    final byId = {for (final n in graph.nodes) n.id: n};
    final apart = <String>[];
    for (final e in graph.edges) {
      final a = byId[e.from]!, b = byId[e.to]!;
      if (a.floor == b.floor) continue;
      // Each floor's nodes were placed by hand, so the same stairs land a
      // little apart; a floor out of line would be hundreds of px off. The
      // ground floor (floor 0) is drawn skewed a few degrees against the
      // Mezzanine above it, so its stairs land up to about 75 px off.
      final d = (Offset(a.x, a.y) - Offset(b.x, b.y)).distance;
      final allowed = math.min(a.floor, b.floor) == 0 ? 80 : 50;
      if (d > allowed) apart.add('${a.name} -> ${b.name}: ${d.round()} px');
    }

    expect(apart, isEmpty);
    FloorPlan plan(int floor) => plans.firstWhere((p) => p.floor == floor);
    // A floor drawn at the middle size stays put, though 4F has the most
    // stairs, so the map keeps the size most plans were drawn at.
    expect(plans.where((p) => p.scale == 1 && p.offset == Offset.zero), [
      isNotNull,
    ]);
    for (final floor in [2, 3, 5, 6]) {
      expect(plan(floor).scale, closeTo(1, 0.1), reason: '${floor}F');
    }
    // 4F's plan image was drawn about 2.3 times as big as the others.
    expect(plan(4).scale / plan(5).scale, closeTo(0.44, 0.01));
  });

  group('tidyRoute', () {
    MapNode hall(String id, double x, double y) =>
        MapNode(id: id, name: id, floor: 0, x: x, y: y, kind: 'hall');
    List<String> ids(List<MapNode> nodes) => [for (final n in nodes) n.id];
    bool open(MapNode a, MapNode b) => true;

    test('straightens a wobbly corridor into one line', () {
      final walk = [
        hall('a', 0, 0),
        hall('b', 30, 6),
        hall('c', 60, -5),
        hall('d', 90, 4),
        hall('e', 120, 0),
      ];
      expect(ids(tidyRoute(walk, clear: open)), ['a', 'e']);
    });

    test('keeps a real corner', () {
      final walk = [
        hall('a', 0, 0),
        hall('b', 30, 0),
        hall('corner', 60, 0),
        hall('d', 60, 30),
        hall('e', 60, 60),
      ];
      expect(ids(tidyRoute(walk, clear: open)), ['a', 'corner', 'e']);
    });

    test('never cuts through a wall', () {
      final walk = [hall('a', 0, 0), hall('b', 30, 6), hall('c', 60, 0)];
      expect(ids(tidyRoute(walk, clear: (a, b) => false)), ['a', 'b', 'c']);
    });

    test('never leaves out a room, door or stairs', () {
      final walk = [
        hall('a', 0, 0),
        const MapNode(id: 'door', name: 'Door', floor: 0, x: 30, y: 2),
        hall('e', 60, 0),
      ];
      expect(ids(tidyRoute(walk, clear: open)), ['a', 'door', 'e']);
    });
  });

  test('FloorWalls sees a wall drawn across the way', () {
    // A 60 x 60 white image with a dark wall down the middle, x 29 to 31.
    const size = 60;
    final rgba = Uint8List(size * size * 4);
    for (var i = 0; i < size * size; i++) {
      final dark = (i % size - 30).abs() <= 1;
      rgba.setAll(i * 4, dark ? [40, 40, 40, 255] : [255, 255, 255, 255]);
    }
    const plan = FloorPlan(floor: 0, asset: 'x.png', width: 60, height: 60);
    final walls = FloorWalls.fromRgba(plan, size, size, rgba);

    expect(walls.clear(const Offset(5, 10), const Offset(55, 10)), isFalse);
    expect(walls.clear(const Offset(5, 10), const Offset(5, 50)), isTrue);
    // Too close beside the wall counts as touching it.
    expect(walls.clear(const Offset(26, 5), const Offset(26, 55)), isFalse);
  });
}
