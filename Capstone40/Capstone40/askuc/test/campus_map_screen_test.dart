import 'package:flutter/foundation.dart' show Uint8List;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:askuc/features/navigation/campus_map_screen.dart';
import 'package:askuc/features/navigation/pathway_tree.dart';
import 'package:askuc/features/navigation/place_info.dart';
import 'package:askuc/features/navigation/route_directions.dart';
import 'package:askuc/features/navigation/route_request.dart';
import 'package:askuc/widgets/tilted_campus_map.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CampusGraph graph;
  late FloorPathways pathways;
  late PlaceInfoBook placeInfo;

  /// The app's pathways with the [closed] stairs and elevator stops.
  FloorPathways pathwaysWith(Set<String> closed) => FloorPathways.build(
    [for (final n in graph.nodes) (id: n.id, floor: n.floor, x: n.x, y: n.y)],
    [for (final e in graph.edges) (e.from, e.to)],
    floorChangeCost: 150,
    closed: closed,
  );

  setUpAll(() async {
    graph = await CampusGraph.loadAsset('assets/campus_graph.json');
    pathways = pathwaysWith(const {});
    placeInfo = await PlaceInfoBook.loadAsset(
      'assets/place_info/place_info.json',
    );
  });

  MapNode named(String name) => graph.nodes.firstWhere((n) => n.name == name);

  TiltedCampusMap mapIn(WidgetTester tester) =>
      tester.widget<TiltedCampusMap>(find.byType(TiltedCampusMap));

  /// Pumps the screen; pumping again with other [closed] stops or doors
  /// updates the same screen, the way the Map tab does when an admin closes
  /// one. [reasons] are what the admin wrote, by id.
  Future<List<String>> pumpScreen(
    WidgetTester tester, {
    Set<String> closed = const {},
    Map<String, String> reasons = const {},
    Future<List<Uint8List>> Function(MapNode place)? loadUploadedPhotos,
    ValueNotifier<RouteRequest?>? routeRequests,
    CampusGraph? shownGraph,
    Size viewport = const Size(393, 852),
  }) async {
    tester.view.physicalSize = Size(viewport.width * 2, viewport.height * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final shown = <String>[];

    await tester.pumpWidget(
      MaterialApp(
        home: CampusMapScreen(
          graph: shownGraph ?? graph,
          plans: const [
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
          ],
          pathways: closed.isEmpty ? pathways : pathwaysWith(closed),
          closedIds: closed,
          closureReasons: reasons,
          placeInfo: placeInfo,
          loadUploadedPhotos: loadUploadedPhotos,
          routeRequests: routeRequests,
          onRouteShown: (from, to) => shown.add('${from.name} -> ${to.name}'),
        ),
      ),
    );
    return shown;
  }

  /// Opens a field's list, searches it, and picks [place].
  Future<void> choose(
    WidgetTester tester,
    String field,
    String search,
    String place,
  ) async {
    await tester.tap(
      find.ancestor(of: find.text(field), matching: find.byType(InkWell)).first,
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), search);
    await tester.pump();
    await tester.tap(find.text(place));
    await tester.pumpAndSettle();
  }

  group('CampusMapScreen', () {
    testWidgets('large screens place the map beside route controls', (
      tester,
    ) async {
      await pumpScreen(tester, viewport: const Size(1440, 900));
      await tester.pumpAndSettle();

      final map = tester.getRect(find.byType(TiltedCampusMap));
      final controls = tester.getRect(find.text('Starting Point'));
      expect(map.right, lessThan(controls.left));
      expect(map.height, greaterThan(400));
    });

    testWidgets('landscape tablets place the map beside route controls', (
      tester,
    ) async {
      await pumpScreen(tester, viewport: const Size(680, 600));
      await tester.pumpAndSettle();

      final map = tester.getRect(find.byType(TiltedCampusMap));
      final controls = tester.getRect(find.text('Starting Point'));
      expect(map.right, lessThan(controls.left));
      expect(map.height, greaterThan(400));
    });

    testWidgets('portrait tablets stack route controls below the map', (
      tester,
    ) async {
      await pumpScreen(tester, viewport: const Size(800, 1100));
      await tester.pumpAndSettle();

      final map = tester.getRect(find.byType(TiltedCampusMap));
      final controls = tester.getRect(find.text('Starting Point'));
      expect(map.bottom, lessThan(controls.top));
    });

    testWidgets('phone layout keeps the map above route controls', (
      tester,
    ) async {
      await pumpScreen(tester);
      await tester.pumpAndSettle();

      final map = tester.getRect(find.byType(TiltedCampusMap));
      final controls = tester.getRect(find.text('Starting Point'));
      expect(map.bottom, lessThan(controls.top));
    });

    testWidgets('large-screen place picker is centered on screen', (
      tester,
    ) async {
      await pumpScreen(tester, viewport: const Size(1440, 900));
      await tester.pumpAndSettle();

      await tester.tap(
        find
            .ancestor(
              of: find.text('Select starting point'),
              matching: find.byType(InkWell),
            )
            .first,
      );
      await tester.pumpAndSettle();

      expect(find.byType(Dialog), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      final dialog = tester.getRect(find.byType(Dialog));
      expect(dialog.center.dx, closeTo(720, 1));
      expect(dialog.center.dy, closeTo(450, 1));
    });

    test('renaming places only changes their names', () {
      final dean = named('CICS Dean Office');
      final renamed = graph.withNames({dean.id: 'CCS Dean Office'});

      expect(renamed.byId(dean.id)!.name, 'CCS Dean Office');
      expect(renamed.byId(dean.id)!.x, dean.x);
      expect(renamed.edges, same(graph.edges));
      expect(renamed.nodes.length, graph.nodes.length);
      expect(graph.withNames(const {}), same(graph));
      expect(graph.withNames({dean.id: 'CICS Dean Office'}), same(graph));
    });

    testWidgets('a place an admin renames takes its new name on the open map', (
      tester,
    ) async {
      final dean = named('CICS Dean Office');
      final room = named('CICS Cisco Lab 544');
      final requests = ValueNotifier<RouteRequest?>(null);
      addTearDown(requests.dispose);
      await pumpScreen(tester, routeRequests: requests);
      requests.value = RouteRequest(fromId: dean.id, toId: room.id);
      await tester.pumpAndSettle();
      final route = mapIn(tester).routeIds;
      expect(find.text('CICS Dean Office'), findsOneWidget);

      await pumpScreen(
        tester,
        routeRequests: requests,
        shownGraph: graph.withNames({dean.id: 'CCS Dean Office'}),
      );
      await tester.pumpAndSettle();

      expect(find.text('CCS Dean Office'), findsOneWidget); // the field
      expect(find.text('CICS Dean Office'), findsNothing);
      expect(mapIn(tester).routeIds, route); // same pathway

      // The place lists find it by the new name too.
      await tester.tap(find.text('CCS Dean Office'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'CCS Dean');
      await tester.pump();
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('CCS Dean Office'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('Generate route shows the pathway and glides to the start', (
      tester,
    ) async {
      final shown = await pumpScreen(tester);
      expect(mapIn(tester).focusedFloor, 5); // starts on the lowest floor

      await tester.tap(find.text('GENERATE ROUTE'));
      await tester.pump();
      expect(find.text('Please choose a starting point.'), findsOneWidget);
      expect(find.text('Please choose a destination.'), findsOneWidget);

      await choose(tester, 'Select starting point', 'dean', 'CICS Dean Office');
      expect(find.text('Please choose a starting point.'), findsNothing);
      await choose(tester, 'Select destination', '544', 'CICS Cisco Lab 544');
      await tester.tap(find.text('GENERATE ROUTE'));
      await tester.pumpAndSettle();

      final dean = named('CICS Dean Office');
      final room = named('CICS Cisco Lab 544');
      var map = tester.widget<TiltedCampusMap>(find.byType(TiltedCampusMap));
      expect(map.routeIds, pathways.route(dean.id, room.id));
      expect(map.originId, dean.id);
      expect(map.destinationId, room.id);
      expect(shown, ['CICS Dean Office -> CICS Cisco Lab 544']);

      // The map glided to the starting point, now in the middle of the map.
      final middle = tester
          .getSize(find.byType(TiltedCampusMap))
          .center(Offset.zero);
      final start = map.controller!.positionOf(dean.id)!;
      expect((start - middle).distance, lessThan(1));

      // Picking a new destination clears the old pathway until it is
      // generated again.
      await choose(
        tester,
        'CICS Cisco Lab 544',
        '530',
        'CICS Computer lab 530',
      );
      map = tester.widget<TiltedCampusMap>(find.byType(TiltedCampusMap));
      expect(map.routeIds, isEmpty);
      expect(map.destinationId, named('CICS Computer lab 530').id);
    });

    testWidgets('the chatbot asking for a route generates it on the map', (
      tester,
    ) async {
      final dean = named('CICS Dean Office');
      final room = named('CICS Cisco Lab 544');
      final requests = ValueNotifier<RouteRequest?>(null);
      addTearDown(requests.dispose);
      final shown = await pumpScreen(tester, routeRequests: requests);

      requests.value = RouteRequest(fromId: dean.id, toId: room.id);
      await tester.pumpAndSettle();

      final map = mapIn(tester);
      expect(map.routeIds, pathways.route(dean.id, room.id));
      expect(map.originId, dean.id);
      expect(map.destinationId, room.id);
      expect(find.text('CICS Dean Office'), findsOneWidget); // the field
      expect(shown, ['CICS Dean Office -> CICS Cisco Lab 544']);
      expect(requests.value, isNull); // taken
    });

    testWidgets('a route asked for before the map opened is shown too', (
      tester,
    ) async {
      final dean = named('CICS Dean Office');
      final room = named('CICS Cisco Lab 544');
      final requests = ValueNotifier<RouteRequest?>(
        RouteRequest(fromId: dean.id, toId: room.id),
      );
      addTearDown(requests.dispose);
      await pumpScreen(tester, routeRequests: requests);
      await tester.pumpAndSettle();

      expect(mapIn(tester).routeIds, pathways.route(dean.id, room.id));
      expect(requests.value, isNull);
    });

    testWidgets('"Choose on the map" fills in only the destination', (
      tester,
    ) async {
      final room = named('CICS Cisco Lab 544');
      final requests = ValueNotifier<RouteRequest?>(null);
      addTearDown(requests.dispose);
      await pumpScreen(tester, routeRequests: requests);

      requests.value = RouteRequest(toId: room.id);
      await tester.pumpAndSettle();

      final map = mapIn(tester);
      expect(map.routeIds, isEmpty);
      expect(map.originId, isNull);
      expect(map.destinationId, room.id);
      expect(find.text('Select starting point'), findsOneWidget);
    });

    testWidgets('Clear takes the pathway off and empties both fields', (
      tester,
    ) async {
      await pumpScreen(tester);
      expect(find.text('CLEAR'), findsNothing); // nothing to clear yet

      await choose(tester, 'Select starting point', 'dean', 'CICS Dean Office');
      await choose(tester, 'Select destination', '544', 'CICS Cisco Lab 544');
      await tester.tap(find.text('GENERATE ROUTE'));
      await tester.pumpAndSettle();
      expect(mapIn(tester).routeIds, isNotEmpty);

      await tester.tap(find.text('CLEAR'));
      await tester.pumpAndSettle();

      final map = mapIn(tester);
      expect(map.routeIds, isEmpty);
      expect(map.originId, isNull);
      expect(map.destinationId, isNull);
      expect(find.text('Select starting point'), findsOneWidget);
      expect(find.text('Select destination'), findsOneWidget);
      expect(find.text('CLEAR'), findsNothing);
    });

    testWidgets('a route to another floor says which stairs to take', (
      tester,
    ) async {
      await pumpScreen(tester);
      await choose(tester, 'Select starting point', 'dean', 'CICS Dean Office');
      await choose(tester, 'Select destination', '734', 'Physics Lab 734');
      await tester.tap(find.text('GENERATE ROUTE'));
      await tester.pumpAndSettle();

      final dean = named('CICS Dean Office');
      final lab = named('Physics Lab 734');
      final route = [
        for (final id in pathways.route(dean.id, lab.id)) graph.byId(id)!,
      ];
      final change = floorChanges(route).first;
      expect(mapIn(tester).focusedFloor, 5);

      // The hint names the stairs and the floor where the walk carries on;
      // tapping it shows that floor where the route arrives.
      final hint = find.textContaining('to ${change.to.floor}F');
      expect(hint, findsOneWidget);
      await tester.tap(hint);
      await tester.pumpAndSettle();

      final map = mapIn(tester);
      expect(map.focusedFloor, change.to.floor);
      final size = tester.getSize(find.byType(TiltedCampusMap));
      final arrival = map.controller!.positionOf(change.to.id)!;
      expect((Offset.zero & size).deflate(20).contains(arrival), isTrue);
    });

    testWidgets('step-by-step directions walk the route one step at a time', (
      tester,
    ) async {
      await pumpScreen(tester);
      await choose(tester, 'Select starting point', 'dean', 'CICS Dean Office');
      await choose(tester, 'Select destination', '734', 'Physics Lab 734');
      await tester.tap(find.text('GENERATE ROUTE'));
      await tester.pumpAndSettle();

      final route = [for (final id in mapIn(tester).routeIds) graph.byId(id)!];
      final steps = routeDirections(route, graph.nodes);
      expect(find.text('Directions'), findsOneWidget);
      expect(find.textContaining('${steps.length} steps'), findsOneWidget);

      // START shows the first step in the fields' place.
      await tester.tap(find.text('START'));
      await tester.pumpAndSettle();
      expect(find.text('STEP 1 OF ${steps.length}'), findsOneWidget);
      expect(find.text(steps.first.text), findsOneWidget);
      expect(find.text('GENERATE ROUTE'), findsNothing);
      expect(mapIn(tester).walkerId, steps.first.focusId);
      expect(mapIn(tester).walkerHeading, steps.first.heading);

      // NEXT moves on, and the map follows to that step's floor.
      for (var i = 1; i < steps.length; i++) {
        await tester.tap(find.text('NEXT'));
        await tester.pumpAndSettle();
        expect(find.text('STEP ${i + 1} OF ${steps.length}'), findsOneWidget);
        expect(find.text(steps[i].text), findsOneWidget);
        expect(mapIn(tester).focusedFloor, steps[i].floor);
        expect(mapIn(tester).walkerId, steps[i].focusId);
        expect(mapIn(tester).walkerHeading, steps[i].heading);
      }
      expect(steps.last.floor, 7);

      // BACK goes back a step.
      await tester.tap(find.text('BACK'));
      await tester.pumpAndSettle();
      expect(
        find.text('STEP ${steps.length - 1} OF ${steps.length}'),
        findsOneWidget,
      );

      // The list jumps to any step.
      await tester.tap(find.byTooltip('All steps'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1. ${steps.first.text}'));
      await tester.pumpAndSettle();
      expect(find.text('STEP 1 OF ${steps.length}'), findsOneWidget);

      // DONE on the last step leaves step mode with the route still shown.
      for (var i = 1; i < steps.length; i++) {
        await tester.tap(find.text('NEXT'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('DONE'));
      await tester.pump();
      expect(find.text('You have arrived at Physics Lab 734.'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('GENERATE ROUTE'), findsOneWidget);
      expect(mapIn(tester).routeIds, isNotEmpty);
    });

    testWidgets('a pathway on show moves off stairs that close', (
      tester,
    ) async {
      await pumpScreen(tester);
      await choose(tester, 'Select starting point', 'dean', 'CICS Dean Office');
      await choose(tester, 'Select destination', '734', 'Physics Lab 734');
      await tester.tap(find.text('GENERATE ROUTE'));
      await tester.pumpAndSettle();

      final dean = named('CICS Dean Office');
      final lab = named('Physics Lab 734');
      final before = [for (final id in mapIn(tester).routeIds) graph.byId(id)!];
      // Close the stops the pathway rides between, as an admin would.
      final closed = {
        for (final change in floorChanges(before)) ...[
          change.from.id,
          change.to.id,
        ],
      };
      final shown = await pumpScreen(tester, closed: closed);
      await tester.pumpAndSettle();

      final after = mapIn(tester).routeIds;
      expect(after, pathwaysWith(closed).route(dean.id, lab.id));
      expect(after, isNotEmpty);
      expect(after, isNot(before.map((n) => n.id).toList()));
      expect(mapIn(tester).closedIds, closed);
      // The first closed stop the old pathway reached is named.
      expect(
        find.text(
          '${floorChanges(before).first.from.name} on your pathway closed. '
          'Showing another pathway.',
        ),
        findsOneWidget,
      );
      expect(shown, isEmpty); // a redone pathway isn't a new search
    });

    testWidgets('a closed door on the way is walked around', (tester) async {
      final door = named('4F Library Door Entrance');
      await pumpScreen(
        tester,
        closed: {door.id},
        reasons: {door.id: "Use the library's 3F entrance"},
      );
      await choose(tester, 'Select starting point', '422', 'Room 422');
      await choose(tester, 'Select destination', 'main lib', 'Main Library');
      await tester.tap(find.text('GENERATE ROUTE'));
      await tester.pumpAndSettle();

      // Down to the library's 3F entrance and up its own stairs instead.
      final route = mapIn(tester).routeIds;
      expect(route, isNotEmpty);
      expect(route, isNot(contains(door.id)));
      expect(find.textContaining('to 3F'), findsOneWidget);
    });

    testWidgets('closed doors say why a place is out of reach', (tester) async {
      final door = named('4F Library Door Entrance');
      final stairs1 = named('4F Library Stairs 1');
      final stairs2 = named('4F Library Stairs 2');
      await pumpScreen(
        tester,
        closed: {door.id, stairs1.id, stairs2.id},
        reasons: {
          door.id: "Use the library's 3F entrance",
          stairs1.id: 'The library is closed today',
          stairs2.id: 'The library is closed today',
        },
      );
      await choose(tester, 'Select starting point', '422', 'Room 422');
      await choose(tester, 'Select destination', 'main lib', 'Main Library');
      await tester.tap(find.text('GENERATE ROUTE'));
      await tester.pump();

      expect(
        find.text(
          'No open pathway right now: 4F Library Door Entrance, 4F Library '
          'Stairs 1 and 4F Library Stairs 2 are closed. Use the '
          "library's 3F entrance. The library is closed today.",
        ),
        findsOneWidget,
      );
      expect(mapIn(tester).routeIds, isEmpty);
    });

    testWidgets('closed places are listed but cannot be picked', (
      tester,
    ) async {
      final door = named('4F Library Door Entrance');
      await pumpScreen(
        tester,
        closed: {door.id},
        reasons: {door.id: "Use the library's 3F entrance"},
      );
      await tester.tap(
        find
            .ancestor(
              of: find.text('Select destination'),
              matching: find.byType(InkWell),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'door');
      await tester.pump();

      expect(
        find.text("Closed · Use the library's 3F entrance"),
        findsOneWidget,
      );
      await tester.tap(find.text('4F Library Door Entrance'));
      await tester.pumpAndSettle();
      // Nothing was picked: the list is still open, with no destination.
      expect(find.text('4F Library Door Entrance'), findsOneWidget);
      expect(mapIn(tester).destinationId, isNull);
    });

    testWidgets('Enter in the search picks the first match', (tester) async {
      await pumpScreen(tester);
      await tester.tap(
        find
            .ancestor(
              of: find.text('Select destination'),
              matching: find.byType(InkWell),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'CICS Dean');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      expect(find.byType(BottomSheet), findsNothing);
      expect(mapIn(tester).destinationId, named('CICS Dean Office').id);
    });

    testWidgets('Enter in the search skips closed places', (tester) async {
      final door = named('4F Library Door Entrance');
      await pumpScreen(tester, closed: {door.id});
      await tester.tap(
        find
            .ancestor(
              of: find.text('Select destination'),
              matching: find.byType(InkWell),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '4F Library Door');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      // The only match is closed, so nothing is picked and the list stays.
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(mapIn(tester).destinationId, isNull);
    });

    testWidgets('places are listed floor by floor, top floor first', (
      tester,
    ) async {
      await pumpScreen(tester);
      await tester.tap(
        find
            .ancestor(
              of: find.text('Select starting point'),
              matching: find.byType(InkWell),
            )
            .first,
      );
      await tester.pumpAndSettle();

      // At first only the floors show, 7F at the top.
      expect(
        tester.getTopLeft(find.text('Floor 7')).dy,
        lessThan(tester.getTopLeft(find.text('Floor 6')).dy),
      );
      expect(find.text('Physics Lab 734'), findsNothing);

      // Opening 7F lists its places under headings.
      await tester.tap(find.text('Floor 7'));
      await tester.pumpAndSettle();
      expect(find.text('CLASSROOMS'), findsOneWidget);
      final lab = find.text('Physics Lab 734');
      await tester.scrollUntilVisible(
        lab,
        100,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(lab);
      await tester.pumpAndSettle();

      expect(mapIn(tester).originId, named('Physics Lab 734').id);
    });

    testWidgets('picking the parking entrance says what it is instead', (
      tester,
    ) async {
      await pumpScreen(tester);
      await choose(
        tester,
        'Select starting point',
        'parking',
        'GATE 1 (PARKING ENTRANCE)',
      );

      expect(
        find.text('GATE 1 (PARKING ENTRANCE) is a parking entrance.'),
        findsOneWidget,
      );
      // Nothing was picked.
      expect(find.text('Select starting point'), findsOneWidget);
      expect(mapIn(tester).originId, isNull);
    });

    testWidgets('every floor button fits on a small phone with big text', (
      tester,
    ) async {
      // A short phone with the system font turned up, which scrolls the
      // screen and gives the map its smallest height.
      tester.view.physicalSize = const Size(360 * 2, 500 * 2);
      tester.view.devicePixelRatio = 2;
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      const sheets = {
        0: 'Main_1_Floor_transparent.png',
        1: 'Mezzanine_Floor_transparent.png',
        2: 'Main_2_Floor_transparent.png',
        3: 'Main_3_Floor_transparent.png',
        4: 'Main_4ft_Floor_transparent.png',
        5: 'Main_5ft_Floor_CSS.png',
        6: 'Main_6F_Floor.png',
        7: 'Main_7ft_Floor.png',
      };
      await tester.pumpWidget(
        MaterialApp(
          home: CampusMapScreen(
            graph: graph,
            plans: [
              for (final e in sheets.entries)
                FloorPlan(
                  floor: e.key,
                  asset: 'assets/floorplans/${e.value}',
                  width: 1216,
                  height: 864,
                ),
            ],
            pathways: pathways,
            closedIds: const {},
            placeInfo: placeInfo,
          ),
        ),
      );
      await tester.pump();

      final map = tester.getRect(find.byType(TiltedCampusMap));
      for (final label in ['All', '7F', 'MZ', '1F']) {
        final pill = tester.getRect(find.text(label));
        expect(map.contains(pill.topLeft), isTrue, reason: label);
        expect(map.contains(pill.bottomRight), isTrue, reason: label);
      }

      await tester.tap(find.text('1F'));
      await tester.pump();
      expect(mapIn(tester).focusedFloor, 0);
    });

    testWidgets('tapping an office shows its picture and office hours', (
      tester,
    ) async {
      final dean = named('CICS Dean Office');
      await pumpScreen(tester);
      mapIn(tester).controller!.centerOn(dean.id, zoom: 1.3);
      await tester.pumpAndSettle();

      await tester.tapAt(tester.getCenter(find.byType(TiltedCampusMap)));
      await tester.pumpAndSettle();

      expect(find.text('Main Building · Floor 5'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Image &&
              w.image is AssetImage &&
              (w.image as AssetImage).assetName.endsWith(
                'cics_dean_office.jpg',
              ),
        ),
        findsOneWidget,
      );
      expect(
        find.text('8:00 AM – 12:00 PM\n1:00 PM – 5:00 PM'),
        findsOneWidget,
      );
      expect(find.text('12:00 PM – 1:00 PM'), findsOneWidget);
      expect(find.text('Set as destination'), findsOneWidget);
    });

    test("an admin's edit replaces the details but keeps the picture", () {
      final dean = named('CICS Dean Office');
      final edited = placeInfo.withEdits({
        dean.id: const PlaceInfo(
          hours: ['9:00 AM – 3:00 PM'],
          note: 'Open half day today.',
        ),
      });

      final info = edited.of(dean)!;
      expect(info.image, 'cics_dean_office.jpg');
      expect(info.hours, ['9:00 AM – 3:00 PM']);
      expect(info.lunchBreak, ''); // cleared in the admin, so hidden
      expect(info.note, 'Open half day today.');
      // Places the admin didn't touch keep the app's own details.
      expect(placeInfo.of(dean)!.hours, hasLength(2));
    });

    testWidgets('several uploaded pictures are swiped through', (tester) async {
      final dean = named('CICS Dean Office');
      final first = Uint8List.fromList([1, 2, 3]);
      final second = Uint8List.fromList([4, 5, 6]);
      await pumpScreen(
        tester,
        loadUploadedPhotos: (place) async => [first, second],
      );
      mapIn(tester).controller!.centerOn(dean.id, zoom: 1.3);
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getCenter(find.byType(TiltedCampusMap)));
      await tester.pumpAndSettle();

      expect(find.text('1 / 2'), findsOneWidget);
      await tester.drag(find.byType(PageView), const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Image &&
              w.image is MemoryImage &&
              (w.image as MemoryImage).bytes == second,
        ),
        findsOneWidget,
      );
    });

    testWidgets("an admin's uploaded picture shows instead of the app's", (
      tester,
    ) async {
      final dean = named('CICS Dean Office');
      final uploaded = Uint8List.fromList([1, 2, 3]);
      final asked = <String>[];
      await pumpScreen(
        tester,
        loadUploadedPhotos: (place) async {
          asked.add(place.name);
          return [uploaded];
        },
      );
      mapIn(tester).controller!.centerOn(dean.id, zoom: 1.3);
      await tester.pumpAndSettle();

      await tester.tapAt(tester.getCenter(find.byType(TiltedCampusMap)));
      await tester.pumpAndSettle();

      expect(asked, ['CICS Dean Office']);
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Image &&
              w.image is MemoryImage &&
              (w.image as MemoryImage).bytes == uploaded,
        ),
        findsOneWidget,
      );
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Image &&
              w.image is AssetImage &&
              (w.image as AssetImage).assetName.endsWith(
                'cics_dean_office.jpg',
              ),
        ),
        findsNothing,
      );
    });

    testWidgets('tapping a closed place on the map says why instead', (
      tester,
    ) async {
      final door = named('4F Library Door Entrance');
      await pumpScreen(
        tester,
        closed: {door.id},
        reasons: {door.id: "Use the library's 3F entrance"},
      );
      // Show 4F by picking a place there, then bring the door to the middle.
      await choose(tester, 'Select starting point', '422', 'Room 422');
      mapIn(tester).controller!.centerOn(door.id, zoom: 1.3);
      await tester.pumpAndSettle();

      await tester.tapAt(tester.getCenter(find.byType(TiltedCampusMap)));
      await tester.pump();

      expect(
        find.text(
          "4F Library Door Entrance is closed. Use the library's 3F entrance.",
        ),
        findsOneWidget,
      );
      expect(find.text('Set as starting point'), findsNothing);
    });
  });
}
