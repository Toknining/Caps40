import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:askuc/features/navigation/pathway_tree.dart';
import 'package:askuc/features/navigation/route_directions.dart';
import 'package:askuc/widgets/tilted_campus_map.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CampusGraph graph;
  late FloorPathways pathways;

  setUpAll(() async {
    // Lined up the way the app shows it, so distances match on every floor.
    graph = (await CampusGraph.loadAsset('assets/campus_graph.json'))
        .alignFloors(const [
          FloorPlan(floor: 0, asset: '', width: 1152, height: 896),
          FloorPlan(floor: 1, asset: '', width: 1216, height: 864),
          FloorPlan(floor: 2, asset: '', width: 1184, height: 896),
          FloorPlan(floor: 3, asset: '', width: 1184, height: 896),
          FloorPlan(floor: 4, asset: '', width: 2560, height: 1903),
          FloorPlan(floor: 5, asset: '', width: 1216, height: 864),
          FloorPlan(floor: 6, asset: '', width: 1216, height: 864),
          FloorPlan(floor: 7, asset: '', width: 1184, height: 896),
        ])
        .graph;
    pathways = FloorPathways.build(
      [for (final n in graph.nodes) (id: n.id, floor: n.floor, x: n.x, y: n.y)],
      [for (final e in graph.edges) (e.from, e.to)],
      floorChangeCost: 150,
    );
  });

  MapNode named(String name) => graph.nodes.firstWhere((n) => n.name == name);

  List<RouteStep> directions(String from, String to) {
    final ids = pathways.route(named(from).id, named(to).id);
    expect(ids, isNotEmpty, reason: 'no route from $from to $to');
    final route = [for (final id in ids) graph.byId(id)!];
    final steps = routeDirections(route, graph.nodes);
    // ignore: avoid_print
    print('\n$from -> $to\n${[for (final (i, s) in steps.indexed) '  ${i + 1}. [${s.kind.name}] ${s.text}'].join('\n')}');
    return steps;
  }

  void checkShape(List<RouteStep> steps, String from, String to) {
    expect(steps.first.kind, StepKind.start);
    expect(steps.first.text, contains(from));
    expect(steps.last.kind, StepKind.arrive);
    expect(steps.last.text, contains(to));
    // The start and destination are never used as landmarks along the way.
    for (final step in steps.sublist(1, steps.length - 1)) {
      expect(step.text, isNot(contains(to)));
    }
    for (final step in steps) {
      expect(step.text.trim(), isNotEmpty);
      expect(graph.byId(step.focusId), isNotNull);
      // Every step can turn the map heading-up.
      expect(step.heading, isNotNull);
    }
    // After a turn the next stretch faces the way the turn said: plan y grows
    // downwards, so a right turn adds to the angle and a left turn takes away.
    for (var i = 0; i + 1 < steps.length; i++) {
      final a = steps[i], b = steps[i + 1];
      if (a.kind != StepKind.left && a.kind != StepKind.right) continue;
      if (!{StepKind.straight, StepKind.left, StepKind.right}.contains(b.kind)) {
        continue;
      }
      var d = (b.heading! - a.heading!) % (2 * math.pi);
      if (d > math.pi) d -= 2 * math.pi;
      expect(
        d.sign,
        a.kind == StepKind.right ? 1 : -1,
        reason: '"${a.text}" then "${b.text}"',
      );
    }
  }

  test('a walk on one floor', () {
    final steps = directions('Cashier', 'College Registrar 1');
    checkShape(steps, 'Cashier', 'College Registrar 1');
    expect(steps.where((s) => s.kind == StepKind.up), isEmpty);
  });

  test('a walk up several floors says which stairs and where to', () {
    final steps = directions('Cashier', 'CICS Dean Office');
    checkShape(steps, 'Cashier', 'CICS Dean Office');
    final ups = steps.where((s) => s.kind == StepKind.up).toList();
    expect(ups, isNotEmpty);
    expect(ups.last.text, contains('5F'));
    expect(steps.last.floor, 5);
  });

  test('a walk down', () {
    final steps = directions('Guidance Office 567', 'Cashier');
    checkShape(steps, 'Guidance Office 567', 'Cashier');
    expect(steps.where((s) => s.kind == StepKind.down), isNotEmpty);
  });

  test('every step of many routes reads sensibly', () {
    final names = [
      'Scholarship Programs Office',
      'Accounting Office',
      'Presidents Office',
      'HRM Office Dean\'s 724',
      'Medical/Dental Clinic',
      'Commerce Dean\'s Office 331',
    ];
    for (final from in names) {
      for (final to in names) {
        if (from == to) continue;
        final ids = pathways.route(named(from).id, named(to).id);
        if (ids.isEmpty) continue;
        final route = [for (final id in ids) graph.byId(id)!];
        final steps = routeDirections(route, graph.nodes);
        checkShape(steps, from, to);
        // Turns and floor changes match the route.
        expect(
          steps.where((s) => s.kind == StepKind.up || s.kind == StepKind.down),
          hasLength(floorChanges(route).length),
        );
      }
    }
  });
}
