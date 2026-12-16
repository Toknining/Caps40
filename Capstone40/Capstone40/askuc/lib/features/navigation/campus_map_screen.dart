import 'dart:math' as math;

import 'package:flutter/foundation.dart' show Uint8List, listEquals;
import 'package:material_ui/material_ui.dart';

import '../../widgets/responsive_content.dart';
import '../../widgets/tilted_campus_map.dart';
import 'pathway_tree.dart';
import 'place_info.dart';
import 'route_directions.dart';
import 'route_request.dart';

/// Campus Map tab: the 2.5D map on top, then the starting point, destination
/// and GENERATE ROUTE, laid out like the first Map tab design.
///
/// Generating a route draws the optimized connected pathway and glides the
/// map to the starting point, the way Google Maps does when directions start.

class _Palette {
  static const bg = Color(0xFFF8FAFC);
  static const title = Color(0xFF20262D);
  static const text = Color(0xFF34454F);
  static const muted = Color(0xFF8A969E);
  static const hint = Color(0xFF9AA6AE);
  static const border = Color(0xFFD1E0E7);
  static const blue = Color(0xFF0866E8);
  static const mapBg = Color(0xFFE0EAF3);
  static const chevron = Color(0xFF657984);
  static const iconBg = Color(0xFFE8F0FE);
}

/// Zoom, in screen pixels per plan pixel, when a route starts: about five
/// rooms across the map.
const _routeZoom = 1.3;
const _sideBySideMapBreakpoint = 600.0;

/// Zoom used to show a place picked in a field, unless already closer.
const _placeZoom = 0.8;

enum _End { start, destination }

class CampusMapScreen extends StatefulWidget {
  final CampusGraph graph;
  final List<FloorPlan> plans;

  /// The pathways over [graph] (Prim's, one tree per floor), built by
  /// whoever loads the graph. New pathways, e.g. after stairs close, redo a
  /// pathway on show.
  final FloorPathways pathways;

  /// Stairs and elevator stops, and doors, an admin closed. [pathways]
  /// already routes around them; the map and the place lists mark them.
  final Set<String> closedIds;

  /// What the admin wrote about each closure, by id, e.g. "Use the library's
  /// 3F entrance". Shown when a closure leaves no way through.
  final Map<String, String> closureReasons;

  /// Pictures and office hours shown when a place is tapped on the map.
  final PlaceInfoBook placeInfo;

  /// The pictures an admin uploaded for a place, in order; fetched when the
  /// place is tapped. Without any, only the app's own picture shows.
  final Future<List<Uint8List>> Function(MapNode place)? loadUploadedPhotos;

  /// Called each time a pathway is shown, e.g. to record the search.
  final void Function(MapNode from, MapNode to)? onRouteShown;

  /// Shows a close button in the app bar when set.
  final VoidCallback? onBack;

  /// Pathways the chatbot asks for. The screen fills in both fields from a
  /// request, generates the route, and sets the request back to null.
  final ValueNotifier<RouteRequest?>? routeRequests;

  const CampusMapScreen({
    super.key,
    required this.graph,
    required this.plans,
    required this.pathways,
    this.closedIds = const {},
    this.closureReasons = const {},
    this.placeInfo = const PlaceInfoBook.empty(),
    this.loadUploadedPhotos,
    this.onRouteShown,
    this.onBack,
    this.routeRequests,
  });

  @override
  State<CampusMapScreen> createState() => _CampusMapScreenState();
}

class _CampusMapScreenState extends State<CampusMapScreen> {
  final _map = CampusMapController();
  MapNode? _start;
  MapNode? _destination;
  List<String> _routeIds = const [];

  /// The step on show in step mode, which walks the route one instruction
  /// at a time; null shows the route as a whole.
  int? _step;

  /// [_routeIds] as written directions, workeds out again only when the
  /// route or the places' names change.
  List<RouteStep> _stepsCache = const [];
  List<String>? _stepsRoute;
  CampusGraph? _stepsGraph;

  List<RouteStep> get _steps {
    if (!identical(_stepsRoute, _routeIds) ||
        !identical(_stepsGraph, widget.graph)) {
      _stepsRoute = _routeIds;
      _stepsGraph = widget.graph;
      _stepsCache = routeDirections(_route, widget.graph.nodes);
    }
    return _stepsCache;
  }

  late final List<int> _floors =
      widget.plans.map((p) => p.floor).toSet().toList()..sort();

  /// The floor on show; null shows every floor stacked. Starts on the lowest.
  late int? _focusedFloor = _floors.firstOrNull;

  /// Set once GENERATE ROUTE is pressed with a field still empty, so the
  /// empty fields say what they need.
  bool _showMissing = false;

  /// Every place a student can start from or go to. Corridor points are left
  /// out; stairs and elevators stay, since students often stand at them.
  late List<MapNode> _places = _placesOf(widget.graph);

  static List<MapNode> _placesOf(CampusGraph graph) =>
      graph.nodes.where((n) => n.kind != 'hall').toList()..sort(
        (a, b) => a.floor == b.floor
            ? a.name.compareTo(b.name)
            : a.floor.compareTo(b.floor),
      );

  /// [place] as it is in the current graph; null when it's gone or an admin
  /// removed it from the map.
  MapNode? _stillAPlace(MapNode? place) {
    if (place == null) return null;
    final now = widget.graph.byId(place.id);
    return now == null || now.kind == 'hall' ? null : now;
  }

  @override
  void initState() {
    super.initState();
    widget.routeRequests?.addListener(_takeRouteRequest);
    // A request made before this screen opened, e.g. from the full-page
    // chat. After the first frame, once the map knows its size.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _takeRouteRequest();
    });
  }

  @override
  void dispose() {
    widget.routeRequests?.removeListener(_takeRouteRequest);
    super.dispose();
  }

  /// Fills in the fields the chatbot asked for and, with a starting point,
  /// generates the route right away.
  void _takeRouteRequest() {
    final requests = widget.routeRequests;
    final request = requests?.value;
    if (requests == null || request == null) return;
    requests.value = null;

    final to = _stillAPlace(widget.graph.byId(request.toId));
    final fromId = request.fromId;
    final from = fromId == null
        ? null
        : _stillAPlace(widget.graph.byId(fromId));
    if (to == null || (fromId != null && from == null)) return;
    for (final place in [?from, to]) {
      final whyNot = _whyNot(place);
      if (whyNot != null) {
        _say(whyNot);
        return;
      }
    }

    setState(() {
      _start = from;
      _destination = to;
      _routeIds = const [];
      _step = null;
      _showMissing = false;
      _focusedFloor = (from ?? to).floor;
    });
    if (from != null) {
      _generateRoute();
    } else {
      _map.centerOn(
        to.id,
        zoom: math.max(_map.zoom, _placeZoom),
        upright: true,
      );
    }
  }

  /// Stairs, an elevator or a door closed or reopened while a pathway is on
  /// show: works the pathway out again, so it never goes through one closed.
  @override
  void didUpdateWidget(CampusMapScreen old) {
    super.didUpdateWidget(old);
    // Step mode may end below; if it does, the map turns back after this
    // frame, as when leaving it by hand.
    final wasStepping = _step != null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && wasStepping && _step == null) _map.resetRotation();
    });
    if (old.routeRequests != widget.routeRequests) {
      old.routeRequests?.removeListener(_takeRouteRequest);
      widget.routeRequests?.addListener(_takeRouteRequest);
    }
    // An admin renamed or removed a place: the lists and the chosen places
    // take the new names, and a removed place is no longer chosen (build()
    // runs right after this).
    if (old.graph != widget.graph) {
      _places = _placesOf(widget.graph);
      final start = _stillAPlace(_start);
      final destination = _stillAPlace(_destination);
      if ((_start != null && start == null) ||
          (_destination != null && destination == null)) {
        _routeIds = const [];
      }
      _step = null;
      _start = start;
      _destination = destination;
    }
    final from = _start;
    final to = _destination;
    if (widget.pathways == old.pathways ||
        _routeIds.isEmpty ||
        from == null ||
        to == null) {
      return;
    }

    final route = widget.pathways.route(from.id, to.id);
    if (listEquals(route, _routeIds)) return;
    final closedOnRoute = _routeIds.where(widget.closedIds.contains).toList();
    _routeIds = route; // build() runs right after this
    _step = null;
    final message = closedOnRoute.isEmpty
        ? 'Stairs, an elevator or a door reopened. Showing an updated '
              'pathway.'
        : route.isEmpty
        ? '${_name(closedOnRoute.first)} on your pathway closed, and no '
              'other pathway is open right now.${_reasons(closedOnRoute)}'
        : '${_name(closedOnRoute.first)} on your pathway closed. Showing '
              'another pathway.';
    // A snackbar can't be shown in the middle of a build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _say(message);
    });
  }

  Future<void> _pick(_End end) async {
    final picker = _PlaceSheet(
      title: end == _End.start
          ? 'Select starting point'
          : 'Select destination',
      places: _places,
      closedIds: widget.closedIds,
      closureReasons: widget.closureReasons,
      selected: end == _End.start ? _start : _destination,
    );
    final place = MediaQuery.sizeOf(context).width >=
            ResponsiveContent.breakpoint
        ? await showDialog<MapNode>(
            context: context,
            builder: (_) => Dialog(
              insetPadding: const EdgeInsets.all(24),
              backgroundColor: Colors.white,
              clipBehavior: Clip.antiAlias,
              child: SizedBox(width: 720, child: picker),
            ),
          )
        : await showModalBottomSheet<MapNode>(
            context: context,
            isScrollControlled: true,
            showDragHandle: true,
            backgroundColor: Colors.white,
            builder: (_) => picker,
          );
    if (place == null || !mounted) return;
    final whyNot = _whyNot(place);
    if (whyNot != null) {
      _say(whyNot);
      return;
    }
    _choose(end, place);
  }

  /// Every node with at least one link. A place without one, such as GATE 1
  /// (PARKING ENTRANCE), which is for cars, is on no walkway.
  late final Set<String> _linked = {
    for (final e in widget.graph.edges) ...[e.from, e.to],
  };

  /// Why [place] can't be a starting point or destination, or null if it
  /// can: it's closed, or no walkway reaches it.
  String? _whyNot(MapNode place) {
    if (widget.closedIds.contains(place.id)) {
      return '${place.name} is closed.${_reasons([place.id])}';
    }
    if (!_linked.contains(place.id)) {
      return place.name.toLowerCase().contains('parking')
          ? '${place.name} is a parking entrance.'
          : "${place.name} isn't on a walkway on the map yet.";
    }
    return null;
  }

  void _choose(_End end, MapNode place) {
    setState(() {
      if (end == _End.start) {
        _start = place;
      } else {
        _destination = place;
      }
      _routeIds = const []; // the drawn pathway no longer matches the fields
      _step = null;
      _focusedFloor = place.floor;
    });
    _map.centerOn(place.id, zoom: math.max(_map.zoom, _placeZoom));
  }

  /// Tapping a place on the map offers it as the start or the destination.
  /// Something closed or on no walkway can't be picked; the tap says why
  /// instead.
  Future<void> _onNodeTap(MapNode place) async {
    final whyNot = _whyNot(place);
    if (whyNot != null) {
      _say(whyNot);
      return;
    }
    final end = await showModalBottomSheet<_End>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      builder: (_) => _PlaceActions(
        place: place,
        info: widget.placeInfo.of(place),
        uploads: widget.loadUploadedPhotos?.call(place),
      ),
    );
    if (end == null || !mounted) return;
    _choose(end, place);
  }

  /// Shows the optimized connected pathway from [_start] to [_destination].
  void _generateRoute() {
    final from = _start;
    final to = _destination;
    if (from == null || to == null) {
      // Said under the empty fields, where a snackbar would cover them.
      setState(() => _showMissing = true);
      return;
    }
    if (from.id == to.id) {
      _say('Your starting point and destination are the same place.');
      return;
    }

    final route = widget.pathways.route(from.id, to.id);
    if (route.isEmpty) {
      // Say which closure is in the way, e.g. a locked door that was the
      // only way in, with what the admin wrote about it.
      final inTheWay = widget.pathways.closedOnTheWay(from.id, to.id);
      _say(
        inTheWay.isNotEmpty
            ? 'No open pathway right now: ${_names(inTheWay)} '
                  '${inTheWay.length == 1 ? 'is' : 'are'} closed.'
                  '${_reasons(inTheWay)}'
            : widget.closedIds.isEmpty
            ? 'No connected pathway between these places yet.'
            : 'No open pathway between these places right now. Some stairs, '
                  'elevators or doors are closed.',
      );
      return;
    }
    setState(() {
      _routeIds = route;
      _step = null;
      _focusedFloor = from.floor;
    });
    widget.onRouteShown?.call(from, to);
    // Like starting directions in Google Maps: glide to where the walk begins.
    _map.centerOn(from.id, zoom: _routeZoom, upright: true);
  }

  /// Takes the pathway off the map and empties both fields.
  void _clearRoute() {
    setState(() {
      _start = null;
      _destination = null;
      _routeIds = const [];
      _step = null;
      _showMissing = false;
    });
  }

  void _recenter() {
    // In step mode, back to where the step on show happens.
    if (_step case final step?) {
      _showStep(step);
      return;
    }
    final from = _start;
    if (from == null) return;
    setState(() => _focusedFloor = from.floor);
    _map.centerOn(from.id, zoom: _routeZoom);
  }

  /// Step mode on step [index]: adjacent steps simulate walking there while
  /// the map follows; choosing a distant step glides directly to it.
  void _showStep(int index) {
    final steps = _steps;
    if (steps.isEmpty) return;
    final previous = _step;
    final step = steps[index.clamp(0, steps.length - 1)];
    setState(() {
      _step = index.clamp(0, steps.length - 1);
      _focusedFloor = step.floor;
    });
    if (previous != null && (previous - index).abs() == 1) {
      final path = _routeSegmentBetween(steps[previous].focusId, step.focusId);
      if (path.length > 1) {
        _map.followRoute(path, zoom: _routeZoom, heading: step.heading);
      } else {
        _map.centerOn(step.focusId, zoom: _routeZoom, heading: step.heading);
      }
    } else {
      // Heading-up: the way this step walks points up the screen, so after a
      // turn the new hallway is straight ahead again.
      _map.centerOn(step.focusId, zoom: _routeZoom, heading: step.heading);
    }
  }

  /// Leaves step mode; the route stays on the map and the map turns back to
  /// its usual angle.
  void _endSteps({bool arrived = false}) {
    final steps = _steps;
    final at = _step;
    setState(() => _step = null);
    if (at != null && at < steps.length) {
      _map.centerOn(steps[at].focusId, upright: true);
    } else {
      _map.resetRotation();
    }
    if (arrived) {
      _say('You have arrived at ${_destination?.name ?? 'your destination'}.');
    }
  }

  /// Every step in a list; tapping one shows it in step mode.
  Future<void> _showAllSteps() async {
    final picked = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (_) => _StepsSheet(
        steps: _steps,
        destination: _destination?.name ?? '',
        current: _step,
      ),
    );
    if (picked == null || !mounted) return;
    _showStep(picked);
  }

  List<MapNode> get _route => [
    for (final id in _routeIds) ?widget.graph.byId(id),
  ];

  List<MapNode> _routeSegmentBetween(String fromId, String toId) {
    final route = _route;
    final fromIndex = route.indexWhere((node) => node.id == fromId);
    final toIndex = route.indexWhere((node) => node.id == toId);
    if (fromIndex < 0 || toIndex < 0) {
      return [?widget.graph.byId(fromId), ?widget.graph.byId(toId)];
    }

    final first = math.min(fromIndex, toIndex);
    final last = math.max(fromIndex, toIndex);
    final segment = route.sublist(first, last + 1);
    return fromIndex <= toIndex ? segment : segment.reversed.toList();
  }

  /// Shows [floor], or every floor when null. On a floor the route crosses,
  /// the map goes to where the route reaches that floor.
  void _showFloor(int? floor) {
    setState(() => _focusedFloor = floor);
    if (floor == null) return;
    final arrival = _route.where((n) => n.floor == floor).firstOrNull;
    if (arrival != null) {
      _map.centerOn(arrival.id, zoom: math.max(_map.zoom, _placeZoom));
    }
  }

  String _name(String id) => widget.graph.byId(id)?.name ?? id;

  /// e.g. "4F Library Door Entrance" or "5F Stairs 1 and 6F Stairs 1".
  String _names(List<String> ids) {
    final names = [for (final id in ids) _name(id)];
    return names.length == 1
        ? names.single
        : '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';
  }

  /// What the admin wrote about [ids], as sentences after a leading space,
  /// e.g. " Use the library's 3F entrance."; '' if they wrote nothing.
  String _reasons(List<String> ids) => [
    for (final reason in {
      for (final id in ids) widget.closureReasons[id]?.trim() ?? '',
    })
      if (reason.isNotEmpty)
        ' $reason${RegExp(r'[.!?]$').hasMatch(reason) ? '' : '.'}',
  ].join();

  void _say(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
      );
  }

  @override
  Widget build(BuildContext context) {
    // Where the route leaves the floor on show, if it does.
    final change = floorChanges(
      _route,
    ).where((c) => c.from.floor == _focusedFloor).firstOrNull;

    final map = _MapCard(
      graph: widget.graph,
      plans: widget.plans,
      controller: _map,
      focusedFloor: _focusedFloor,
      start: _start,
      destination: _destination,
      routeIds: _routeIds,
      // In step mode, the "you are here" arrow walks from step to step.
      walkerId: switch (_step) {
        final i? when _routeIds.isNotEmpty && i < _steps.length =>
          _steps[i].focusId,
        _ => null,
      },
      walkerHeading: switch (_step) {
        final i? when _routeIds.isNotEmpty && i < _steps.length =>
          _steps[i].heading,
        _ => null,
      },
      closedIds: widget.closedIds,
      floors: _floors,
      onFloorChanged: _showFloor,
      onNodeTap: _onNodeTap,
      onRecenter: _routeIds.isEmpty ? null : _recenter,
      hint: change == null
          ? null
          : _FloorHint(
              change: change,
              onTap: () => _showFloor(change.to.floor),
            ),
    );
    final panel = _RoutePanel(
      start: _start,
      destination: _destination,
      showMissing: _showMissing,
      onPickStart: () => _pick(_End.start),
      onPickDestination: () => _pick(_End.destination),
      onGenerate: _generateRoute,
      onClear: _start == null && _destination == null && _routeIds.isEmpty
          ? null
          : _clearRoute,
    );
    final steps = _routeIds.isEmpty ? const <RouteStep>[] : _steps;
    final step = _step;
    // While walking step by step, the step takes the fields' place; the
    // route as a whole adds a directions bar above them.
    final Widget below;
    if (step != null && steps.isNotEmpty) {
      below = _StepCard(
        steps: steps,
        index: step,
        onBack: step == 0 ? null : () => _showStep(step - 1),
        onNext: step == steps.length - 1
            ? () => _endSteps(arrived: true)
            : () => _showStep(step + 1),
        onAllSteps: _showAllSteps,
        onExit: _endSteps,
      );
    } else if (steps.isNotEmpty) {
      below = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _DirectionsBar(
            steps: steps,
            onStart: () => _showStep(0),
            onAllSteps: _showAllSteps,
          ),
          const SizedBox(height: 10),
          panel,
        ],
      );
    } else {
      below = panel;
    }
    const subtitle = Padding(
      padding: EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Text(
        'Find your destination',
        style: TextStyle(color: _Palette.muted, fontSize: 11),
      ),
    );

    return Scaffold(
      backgroundColor: _Palette.bg,
      appBar: AppBar(
        backgroundColor: _Palette.bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        automaticallyImplyLeading: false,
        leading: widget.onBack == null
            ? null
            : IconButton(
                onPressed: widget.onBack,
                icon: const Icon(Icons.close, color: _Palette.title),
                tooltip: 'Back',
              ),
        title: const Text(
          'Campus Map',
          style: TextStyle(
            color: _Palette.title,
            fontSize: 20,
            fontWeight: FontWeight.w600,
          ),
        ),
        centerTitle: false,
      ),
      body: SafeArea(
        top: false, // the app bar already clears the status bar
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= _sideBySideMapBreakpoint &&
                constraints.maxWidth > constraints.maxHeight &&
                constraints.maxHeight >= 400) {
              final contentWidth = math.min(constraints.maxWidth, 1600.0);
              final panelWidth = (contentWidth * 0.3)
                  .clamp(240.0, 460.0)
                  .toDouble();
              return Center(
                child: SizedBox(
                  width: contentWidth,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        subtitle,
                        Expanded(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(child: map),
                              const SizedBox(width: 20),
                              SizedBox(
                                width: panelWidth,
                                child: SingleChildScrollView(child: below),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            // Short screens scroll instead, with the map at a fixed height.
            if (constraints.maxHeight < 520) {
              return SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    subtitle,
                    SizedBox(height: 272, child: map),
                    const SizedBox(height: 14),
                    below,
                  ],
                ),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                subtitle,
                Expanded(child: map),
                const SizedBox(height: 14),
                below,
              ],
            );
          },
        ),
      ),
    );
  }
}

/* ----------------------------------------------------------- map card */

class _MapCard extends StatelessWidget {
  final CampusGraph graph;
  final List<FloorPlan> plans;
  final CampusMapController controller;
  final int? focusedFloor;
  final MapNode? start;
  final MapNode? destination;
  final List<String> routeIds;
  final String? walkerId;
  final double? walkerHeading;
  final Set<String> closedIds;
  final List<int> floors;
  final ValueChanged<int?> onFloorChanged;
  final ValueChanged<MapNode> onNodeTap;

  /// Glides back to the starting point; the button shows only when set.
  final VoidCallback? onRecenter;

  /// Shown in the bottom-left corner, e.g. which stairs to take next.
  final Widget? hint;

  const _MapCard({
    required this.graph,
    required this.plans,
    required this.controller,
    required this.focusedFloor,
    required this.start,
    required this.destination,
    required this.routeIds,
    required this.walkerId,
    required this.walkerHeading,
    required this.closedIds,
    required this.floors,
    required this.onFloorChanged,
    required this.onNodeTap,
    required this.onRecenter,
    this.hint,
  });

  @override
  Widget build(BuildContext context) {
    final recenter = onRecenter;
    final hint = this.hint;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: _Palette.mapBg,
          borderRadius: BorderRadius.circular(18),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            Positioned.fill(
              child: TiltedCampusMap(
                graph: graph,
                plans: plans,
                controller: controller,
                focusedFloor: focusedFloor,
                routeIds: routeIds,
                closedIds: closedIds,
                originId: start?.id,
                destinationId: destination?.id,
                walkerId: walkerId,
                walkerHeading: walkerHeading,

                onNodeTap: onNodeTap,
              ),
            ),
            if (floors.length > 1)
              Positioned(
                right: 10,
                top: 10,
                // Stop above the starting-point button when it's showing.
                bottom: recenter != null ? 60 : 10,
                child: Align(
                  alignment: Alignment.topRight,
                  child: _FloorPicker(
                    floors: floors,
                    value: focusedFloor,
                    onChanged: onFloorChanged,
                  ),
                ),
              ),
            if (recenter != null)
              Positioned(
                right: 10,
                bottom: 10,
                child: Tooltip(
                  message: 'Back to starting point',
                  child: Material(
                    color: Colors.white,
                    shape: const CircleBorder(),
                    elevation: 2,
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: recenter,
                      child: const SizedBox(
                        width: 42,
                        height: 42,
                        child: Icon(
                          Icons.my_location_rounded,
                          color: _Palette.blue,
                          size: 22,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (hint != null)
              Positioned(
                left: 10,
                right: 62, // clear of the starting-point button
                bottom: 10,
                child: Align(alignment: Alignment.bottomLeft, child: hint),
              ),
          ],
        ),
      ),
    );
  }
}

/// Which stairs or lift the route takes off the floor on show. Tapping it
/// shows the floor where the walk carries on.
class _FloorHint extends StatelessWidget {
  final FloorChange change;
  final VoidCallback onTap;
  const _FloorHint({required this.change, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final up = change.to.floor > change.from.floor;
    // "5F Stairs 3 Near Gate 2" reads as "Stairs 3 Near Gate 2" here.
    final via = change.from.name.replaceFirst(RegExp(r'^\d+F\s+'), '');

    return Material(
      color: _Palette.blue,
      borderRadius: BorderRadius.circular(20),
      elevation: 2,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                change.from.kind == 'elevator'
                    ? Icons.elevator_outlined
                    : Icons.stairs_outlined,
                color: Colors.white,
                size: 18,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Take $via ${up ? 'up' : 'down'} to ${floorLabel(change.to.floor)}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              const Icon(
                Icons.chevron_right_rounded,
                color: Colors.white,
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FloorPicker extends StatelessWidget {
  final List<int> floors;
  final int? value;
  final ValueChanged<int?> onChanged;
  const _FloorPicker({
    required this.floors,
    required this.value,
    required this.onChanged,
  });

  static const double _gap = 3;
  static const double _tallest = 28;
  static const double _shortest = 20;

  @override
  Widget build(BuildContext context) {
    final count = floors.length + 1; // the floors plus "All"
    // The pills shrink to fit the map's height on short screens. If they
    // still don't fit at their smallest, the list scrolls instead.
    return LayoutBuilder(
      builder: (context, constraints) {
        final room = constraints.maxHeight - 10; // padding and border
        final fit = (room - _gap * (count - 1)) / count;
        final pillHeight = fit.isFinite
            ? fit.clamp(_shortest, _tallest).toDouble()
            : _tallest;

        Widget pill(String text, bool on, VoidCallback onTap) => Material(
          color: on ? _Palette.blue : Colors.white,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(8),
            child: Container(
              width: 34,
              height: pillHeight,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 3),
              // Big system font sizes would otherwise push the label out.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  text,
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: on ? Colors.white : _Palette.text,
                  ),
                ),
              ),
            ),
          ),
        );

        return Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: _Palette.border),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                pill('All', value == null, () => onChanged(null)),
                for (final f in floors.reversed) ...[
                  const SizedBox(height: _gap),
                  pill(floorLabel(f), value == f, () => onChanged(f)),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/* ----------------------------------------------------------- directions */

IconData _stepIcon(StepKind kind) => switch (kind) {
  StepKind.start => Icons.trip_origin_rounded,
  StepKind.straight => Icons.straight_rounded,
  StepKind.left => Icons.turn_left_rounded,
  StepKind.right => Icons.turn_right_rounded,
  StepKind.up => Icons.arrow_upward_rounded,
  StepKind.down => Icons.arrow_downward_rounded,
  StepKind.arrive => Icons.flag_rounded,
};

/// Above the fields while a route is on show: how many steps it takes, the
/// whole list, and START for step mode.
class _DirectionsBar extends StatelessWidget {
  final List<RouteStep> steps;
  final VoidCallback onStart;
  final VoidCallback onAllSteps;

  const _DirectionsBar({
    required this.steps,
    required this.onStart,
    required this.onAllSteps,
  });

  @override
  Widget build(BuildContext context) {
    final floors = {for (final s in steps) s.floor}.length;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _Palette.border),
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: _Palette.iconBg,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.directions_walk_rounded,
                color: _Palette.blue,
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Directions',
                    style: TextStyle(
                      color: _Palette.title,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '${steps.length} steps'
                    '${floors > 1 ? ' · $floors floors' : ''}',
                    style: const TextStyle(color: _Palette.muted, fontSize: 11),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: onAllSteps,
              style: TextButton.styleFrom(
                foregroundColor: _Palette.blue,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                minimumSize: const Size(0, 36),
              ),
              child: const Text(
                'ALL STEPS',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 4),
            ElevatedButton.icon(
              onPressed: onStart,
              icon: const Icon(Icons.navigation_rounded, size: 16),
              label: const Text(
                'START',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: _Palette.blue,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                minimumSize: const Size(0, 36),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Step mode: one instruction at a time, in the fields' place, with BACK
/// and NEXT. The map follows along to where each step happens.
class _StepCard extends StatelessWidget {
  final List<RouteStep> steps;
  final int index;

  /// Null on the first step.
  final VoidCallback? onBack;
  final VoidCallback onNext;
  final VoidCallback onAllSteps;
  final VoidCallback onExit;

  const _StepCard({
    required this.steps,
    required this.index,
    required this.onBack,
    required this.onNext,
    required this.onAllSteps,
    required this.onExit,
  });

  @override
  Widget build(BuildContext context) {
    final step = steps[index];
    final last = index == steps.length - 1;

    return Material(
      color: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(22),
          topRight: Radius.circular(22),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'STEP ${index + 1} OF ${steps.length}',
                  style: const TextStyle(
                    color: _Palette.muted,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '· ${floorName(step.floor)}',
                  style: const TextStyle(color: _Palette.muted, fontSize: 11),
                ),
                const Spacer(),
                IconButton(
                  onPressed: onAllSteps,
                  tooltip: 'All steps',
                  icon: const Icon(
                    Icons.format_list_numbered_rounded,
                    color: _Palette.chevron,
                  ),
                ),
                IconButton(
                  onPressed: onExit,
                  tooltip: 'Exit step-by-step',
                  icon: const Icon(
                    Icons.close_rounded,
                    color: _Palette.chevron,
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  value: (index + 1) / steps.length,
                  minHeight: 3,
                  color: _Palette.blue,
                  backgroundColor: _Palette.iconBg,
                ),
              ),
            ),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: const BoxDecoration(
                      color: _Palette.blue,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      _stepIcon(step.kind),
                      color: Colors.white,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 44),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          step.text,
                          style: const TextStyle(
                            color: _Palette.title,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: SizedBox(
                height: 45,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: onBack,
                        icon: const Icon(Icons.chevron_left_rounded, size: 20),
                        label: const Text(
                          'BACK',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: _Palette.blue,
                          side: BorderSide(
                            color: onBack == null
                                ? _Palette.border
                                : _Palette.blue,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: onNext,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _Palette.blue,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              last ? 'DONE' : 'NEXT',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              last
                                  ? Icons.check_rounded
                                  : Icons.chevron_right_rounded,
                              size: 20,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Every step of the route, numbered; tapping one shows it in step mode.
class _StepsSheet extends StatelessWidget {
  final List<RouteStep> steps;
  final String destination;

  /// The step on show in step mode, highlighted; null outside step mode.
  final int? current;

  const _StepsSheet({
    required this.steps,
    required this.destination,
    required this.current,
  });

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.75,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Text(
              destination.isEmpty ? 'Directions' : 'Directions to $destination',
              style: const TextStyle(
                color: _Palette.title,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'Tap a step to follow the route from there.',
              style: TextStyle(color: _Palette.muted, fontSize: 11),
            ),
          ),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 24),
              itemCount: steps.length,
              itemBuilder: (context, i) {
                final step = steps[i];
                final on = i == current;
                // A floor heading where the walk reaches a new floor.
                final newFloor = i == 0 || steps[i - 1].floor != step.floor;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (newFloor)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 10, 8, 4),
                        child: Text(
                          floorName(step.floor).toUpperCase(),
                          style: const TextStyle(
                            color: _Palette.muted,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                          ),
                        ),
                      ),
                    Material(
                      color: on ? _Palette.iconBg : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                      child: InkWell(
                        onTap: () => Navigator.pop(context, i),
                        borderRadius: BorderRadius.circular(10),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 8,
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 30,
                                height: 30,
                                decoration: BoxDecoration(
                                  color: on ? _Palette.blue : _Palette.iconBg,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  _stepIcon(step.kind),
                                  color: on ? Colors.white : _Palette.blue,
                                  size: 17,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Text(
                                    '${i + 1}. ${step.text}',
                                    style: TextStyle(
                                      color: _Palette.title,
                                      fontSize: 13,
                                      height: 1.35,
                                      fontWeight: on
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/* ----------------------------------------------------------- route panel */

class _RoutePanel extends StatelessWidget {
  final MapNode? start;
  final MapNode? destination;

  /// Whether empty fields say they need filling.
  final bool showMissing;
  final VoidCallback onPickStart;
  final VoidCallback onPickDestination;
  final VoidCallback onGenerate;

  /// Clears the pathway and both fields; null hides the button, when there's
  /// nothing to clear.
  final VoidCallback? onClear;

  const _RoutePanel({
    required this.start,
    required this.destination,
    required this.showMissing,
    required this.onPickStart,
    required this.onPickDestination,
    required this.onGenerate,
    this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    const label = TextStyle(
      color: _Palette.text,
      fontSize: 11,
      fontWeight: FontWeight.w500,
    );

    return Material(
      color: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(22),
          topRight: Radius.circular(22),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 22, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Starting Point', style: label),
            const SizedBox(height: 7),
            _PlaceField(
              place: start,
              hint: 'Select starting point',
              icon: Icons.location_on,
              error: showMissing && start == null
                  ? 'Please choose a starting point.'
                  : null,
              onTap: onPickStart,
            ),
            const SizedBox(height: 13),
            const Text('Destination', style: label),
            const SizedBox(height: 7),
            _PlaceField(
              place: destination,
              hint: 'Select destination',
              icon: Icons.flag,
              error: showMissing && destination == null
                  ? 'Please choose a destination.'
                  : null,
              onTap: onPickDestination,
            ),
            const SizedBox(height: 15),
            SizedBox(
              height: 45,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // On the left, clear of the chatbot button on the right.
                  if (onClear case final clear?) ...[
                    OutlinedButton.icon(
                      onPressed: clear,
                      icon: const Icon(Icons.close_rounded, size: 17),
                      label: const Text(
                        'CLEAR',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _Palette.blue,
                        side: const BorderSide(color: _Palette.blue),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: ElevatedButton(
                      onPressed: onGenerate,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _Palette.blue,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: const Text(
                        'GENERATE ROUTE',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Looks like a dropdown; opens a searchable list, since a floor has too many
/// places for a plain dropdown menu.
class _PlaceField extends StatelessWidget {
  final MapNode? place;
  final String hint;
  final IconData icon;

  /// Shown in red under the field when set.
  final String? error;
  final VoidCallback onTap;

  const _PlaceField({
    required this.place,
    required this.hint,
    required this.icon,
    required this.onTap,
    this.error,
  });

  @override
  Widget build(BuildContext context) {
    OutlineInputBorder outline(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: color),
    );

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: InputDecorator(
        isEmpty: place == null,
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: const TextStyle(color: _Palette.hint, fontSize: 10),
          prefixIcon: Icon(icon, color: _Palette.blue, size: 19),
          suffixIcon: const Icon(
            Icons.keyboard_arrow_down,
            color: _Palette.chevron,
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 11,
          ),
          errorText: error,
          errorStyle: const TextStyle(fontSize: 10),
          border: outline(_Palette.border),
          enabledBorder: outline(_Palette.border),
          errorBorder: outline(Theme.of(context).colorScheme.error),
        ),
        child: Text(
          place?.name ?? '',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: _Palette.text, fontSize: 11),
        ),
      ),
    );
  }
}

/* ----------------------------------------------------------- sheets */

/// Picks a starting point or destination: a dropdown for each floor, top
/// floor first, listing the floor's places by kind. Searching keeps only the
/// floors with a match, opened.
class _PlaceSheet extends StatefulWidget {
  final String title;
  final List<MapNode> places;

  /// Closed places are listed but can't be picked.
  final Set<String> closedIds;
  final Map<String, String> closureReasons;
  final MapNode? selected;

  const _PlaceSheet({
    required this.title,
    required this.places,
    required this.closedIds,
    required this.closureReasons,
    required this.selected,
  });

  @override
  State<_PlaceSheet> createState() => _PlaceSheetState();
}

class _PlaceSheetState extends State<_PlaceSheet> {
  String _query = '';

  /// The open place listed first: top floor first, then by heading
  /// (Classrooms, Labs, ...) and by name, as the floor dropdowns show them.
  MapNode? _firstOpen(List<MapNode> places) {
    int heading(MapNode n) {
      final i = _sections.indexWhere((s) => s.$2.contains(n.kind));
      return i < 0 ? _sections.length : i; // "Other places" comes last
    }

    final open = [
      for (final n in places)
        if (!widget.closedIds.contains(n.id)) n,
    ];
    open.sort((a, b) {
      final byFloor = b.floor.compareTo(a.floor);
      if (byFloor != 0) return byFloor;
      final byHeading = heading(a).compareTo(heading(b));
      if (byHeading != 0) return byHeading;
      return _byName(a.name, b.name);
    });
    return open.isEmpty ? null : open.first;
  }

  /// The places whose name or building holds [q], already lowercased.
  List<MapNode> _matching(String q) => q.isEmpty
      ? widget.places
      : widget.places
            .where(
              (n) =>
                  n.name.toLowerCase().contains(q) ||
                  n.building.toLowerCase().contains(q),
            )
            .toList();

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final shown = _matching(q);
    final floors = {for (final n in shown) n.floor}.toList()
      ..sort((a, b) => b.compareTo(a)); // top floor first
    final screen = MediaQuery.sizeOf(context).height;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;

    return SizedBox(
      height: math.min(screen * 0.7 + keyboard, screen * 0.92),
      child: Padding(
        padding: EdgeInsets.only(bottom: keyboard),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text(
                widget.title,
                style: const TextStyle(
                  color: _Palette.title,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: TextField(
                onChanged: (v) => setState(() => _query = v),
                textInputAction: TextInputAction.search,
                // Enter picks the first match, so a keyboard alone can
                // search and choose. With no match, the box stays open.
                onSubmitted: (text) {
                  final typed = text.trim().toLowerCase();
                  if (typed.isEmpty) return;
                  final first = _firstOpen(_matching(typed));
                  if (first != null) Navigator.pop(context, first);
                },
                style: const TextStyle(color: _Palette.text, fontSize: 13),
                decoration: InputDecoration(
                  hintText: 'Search a room, office or lab',
                  hintStyle: const TextStyle(
                    color: _Palette.hint,
                    fontSize: 12,
                  ),
                  prefixIcon: const Icon(
                    Icons.search,
                    color: _Palette.chevron,
                    size: 20,
                  ),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: _Palette.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(
                      color: _Palette.blue,
                      width: 1.2,
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: shown.isEmpty
                  ? const _Empty(
                      text: 'Nothing matches that. Try a shorter word.',
                    )
                  : ListView.separated(
                      // A new list for each search, so its results start
                      // at the top rather than where the last list was.
                      key: ValueKey(q),
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                      itemCount: floors.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, i) {
                        final floor = floors[i];
                        return _FloorGroup(
                          // Each search starts with its floors opened.
                          key: ValueKey('$floor/$q'),
                          floor: floor,
                          places: [
                            for (final n in shown)
                              if (n.floor == floor) n,
                          ],
                          searching: q.isNotEmpty,
                          open: q.isNotEmpty || widget.selected?.floor == floor,
                          selectedId: widget.selected?.id,
                          closedIds: widget.closedIds,
                          closureReasons: widget.closureReasons,
                          onPick: (n) => Navigator.pop(context, n),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The headings a floor's places are listed under, in this order.
const _sections = <(String, Set<String>)>[
  ('Classrooms', {'classroom'}),
  ('Labs', {'lab'}),
  ('Offices', {'office'}),
  ('Facilities', {'facility'}),
  ('Restrooms', {'restroom'}),
  ('Entrances', {'entrance'}),
  ('Stairs and elevators', {'stairs', 'elevator'}),
];

/// One floor in a place list: a dropdown of the floor's places, under
/// headings such as Classrooms and Labs.
class _FloorGroup extends StatelessWidget {
  final int floor;
  final List<MapNode> places;

  /// Whether [places] are search matches rather than the whole floor.
  final bool searching;

  /// Whether the dropdown starts opened.
  final bool open;
  final String? selectedId;
  final Set<String> closedIds;
  final Map<String, String> closureReasons;
  final ValueChanged<MapNode> onPick;

  const _FloorGroup({
    super.key,
    required this.floor,
    required this.places,
    required this.searching,
    required this.open,
    required this.selectedId,
    required this.closedIds,
    required this.closureReasons,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) {
    final count = places.length;
    final holdsSelected = places.any((n) => n.id == selectedId);
    bool listed(MapNode n) => _sections.any((s) => s.$2.contains(n.kind));
    final sections = [
      for (final (heading, kinds) in _sections)
        (
          heading,
          [
            for (final n in places)
              if (kinds.contains(n.kind)) n,
          ],
        ),
      (
        'Other places',
        [
          for (final n in places)
            if (!listed(n)) n,
        ],
      ),
    ];

    return Material(
      color: Colors.white,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: holdsSelected ? _Palette.blue : _Palette.border,
        ),
      ),
      child: ExpansionTile(
        initiallyExpanded: open,
        // An opened floor slides up to the top of the list, so its places
        // show even when it was near the bottom.
        onExpansionChanged: (opened) {
          if (!opened) return;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!context.mounted) return;
            Scrollable.ensureVisible(
              context,
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOut,
            );
          });
        },
        shape: const Border(),
        collapsedShape: const Border(),
        tilePadding: const EdgeInsets.fromLTRB(10, 0, 12, 0),
        childrenPadding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        iconColor: _Palette.blue,
        collapsedIconColor: _Palette.chevron,
        leading: Container(
          width: 38,
          height: 38,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _Palette.iconBg,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            floorLabel(floor),
            style: const TextStyle(
              color: _Palette.blue,
              fontSize: 13,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        title: Text(
          floorName(floor),
          style: const TextStyle(
            color: _Palette.title,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          searching
              ? '$count ${count == 1 ? 'match' : 'matches'}'
              : '$count ${count == 1 ? 'place' : 'places'}',
          style: const TextStyle(color: _Palette.muted, fontSize: 11),
        ),
        children: [
          for (final (heading, items) in sections)
            if (items.isNotEmpty) ...[
              _SectionLabel(heading),
              for (final n in items..sort((a, b) => _byName(a.name, b.name)))
                _PlaceRow(
                  place: n,
                  selected: n.id == selectedId,
                  closed: closedIds.contains(n.id),
                  reason: closureReasons[n.id] ?? '',
                  onTap: () => onPick(n),
                ),
            ],
        ],
      ),
    );
  }
}

/// A heading inside a floor's dropdown, e.g. "CLASSROOMS".
class _SectionLabel extends StatelessWidget {
  final String text;
  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 4),
      child: Text(
        text.toUpperCase(),
        style: const TextStyle(
          color: _Palette.muted,
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
        ),
      ),
    );
  }
}

/// A place in a floor's dropdown. A closed one is greyed out with a lock,
/// says why, and can't be picked.
class _PlaceRow extends StatelessWidget {
  final MapNode place;
  final bool selected;
  final bool closed;

  /// What the admin wrote about the closure.
  final String reason;
  final VoidCallback onTap;

  const _PlaceRow({
    required this.place,
    required this.selected,
    required this.closed,
    required this.reason,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final why = reason.trim();
    return InkWell(
      onTap: closed ? null : onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: closed ? _Palette.bg : _Palette.iconBg,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                _iconFor(place),
                color: closed ? _Palette.hint : _Palette.blue,
                size: 17,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    place.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: closed
                          ? _Palette.muted
                          : selected
                          ? _Palette.blue
                          : _Palette.title,
                    ),
                  ),
                  if (closed)
                    Text(
                      why.isEmpty ? 'Closed' : 'Closed · $why',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: _Palette.muted,
                        fontSize: 11,
                      ),
                    ),
                ],
              ),
            ),
            if (selected)
              const Icon(Icons.check_rounded, color: _Palette.blue, size: 20)
            else if (closed)
              const Icon(
                Icons.lock_outline_rounded,
                color: _Palette.chevron,
                size: 18,
              ),
          ],
        ),
      ),
    );
  }
}

/// Orders names the way people count, so "Room 9" comes before "Room 10".
int _byName(String a, String b) {
  final chunk = RegExp(r'\d+|\D+');
  final x = [for (final m in chunk.allMatches(a.toLowerCase())) m[0]!];
  final y = [for (final m in chunk.allMatches(b.toLowerCase())) m[0]!];
  for (var i = 0; i < x.length && i < y.length; i++) {
    final p = int.tryParse(x[i]), q = int.tryParse(y[i]);
    final c = p != null && q != null ? p.compareTo(q) : x[i].compareTo(y[i]);
    if (c != 0) return c;
  }
  return x.length.compareTo(y.length);
}

/// What to do with an open place tapped on the map: its picture and office
/// details when place_info.json has them, then where to start or end.
class _PlaceActions extends StatelessWidget {
  final MapNode place;
  final PlaceInfo? info;

  /// The pictures an admin uploaded, if any; they show instead of the app's.
  final Future<List<Uint8List>>? uploads;
  const _PlaceActions({required this.place, this.info, this.uploads});

  @override
  Widget build(BuildContext context) {
    final info = this.info;
    final image = info?.imageAsset;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _PlacePicture(asset: image, uploads: uploads, name: place.name),
              Text(
                place.name,
                style: const TextStyle(
                  color: _Palette.title,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                _whereIs(place),
                style: const TextStyle(color: _Palette.muted, fontSize: 12),
              ),
              if (info != null && info.hasDetails) ...[
                const SizedBox(height: 12),
                _PlaceDetails(info: info),
              ],
              const SizedBox(height: 12),
              _Row(
                icon: Icons.location_on,
                title: 'Set as starting point',
                subtitle: 'Start the pathway here',
                onTap: () => Navigator.pop(context, _End.start),
              ),
              const SizedBox(height: 8),
              _Row(
                icon: Icons.flag,
                title: 'Set as destination',
                subtitle: 'End the pathway here',
                onTap: () => Navigator.pop(context, _End.destination),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The admin's uploaded pictures for a place when there are any, otherwise
/// the app's own [asset]; nothing when there is neither.
class _PlacePicture extends StatelessWidget {
  final String? asset;
  final Future<List<Uint8List>>? uploads;
  final String name;
  const _PlacePicture({
    required this.asset,
    required this.uploads,
    required this.name,
  });

  @override
  Widget build(BuildContext context) {
    final asset = this.asset;
    return FutureBuilder<List<Uint8List>>(
      future: uploads,
      builder: (context, snapshot) {
        final uploaded = snapshot.data ?? const <Uint8List>[];
        final images = <ImageProvider>[
          for (final bytes in uploaded) MemoryImage(bytes),
          if (uploaded.isEmpty && asset != null) AssetImage(asset),
        ];
        if (images.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _PlacePhotos(images: images, name: name),
        );
      },
    );
  }
}

/// A place's pictures, swiped through side to side when there are several,
/// with a dot for each. Tapping one shows the whole picture, zoomable. A
/// picture that can't be loaded is left blank.
class _PlacePhotos extends StatefulWidget {
  final List<ImageProvider> images;
  final String name;
  const _PlacePhotos({required this.images, required this.name});

  @override
  State<_PlacePhotos> createState() => _PlacePhotosState();
}

class _PlacePhotosState extends State<_PlacePhotos> {
  int _page = 0;

  void _showWhole(int first) {
    final images = widget.images;
    showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(12),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            PageView(
              controller: PageController(initialPage: first),
              children: [
                for (final image in images)
                  InteractiveViewer(
                    maxScale: 4,
                    child: Center(child: Image(image: image)),
                  ),
              ],
            ),
            Positioned(
              top: 4,
              right: 4,
              child: IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close, color: Colors.white),
                tooltip: 'Close',
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final images = widget.images;
    final many = images.length > 1;
    return Semantics(
      label: many
          ? 'Pictures of ${widget.name}, ${_page + 1} of ${images.length}'
          : 'Picture of ${widget.name}',
      button: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          height: 190,
          child: Stack(
            children: [
              PageView.builder(
                itemCount: images.length,
                onPageChanged: (page) => setState(() => _page = page),
                itemBuilder: (context, i) => GestureDetector(
                  onTap: () => _showWhole(i),
                  child: Image(
                    image: images[i],
                    height: 190,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    // A little above the middle, where door signs usually are.
                    alignment: const Alignment(0, -0.25),
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
              ),
              if (many) ...[
                Positioned(
                  top: 8,
                  right: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '${_page + 1} / ${images.length}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 8,
                  child: IgnorePointer(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var i = 0; i < images.length; i++)
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            width: i == _page ? 16 : 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(
                                alpha: i == _page ? 1 : 0.6,
                              ),
                              borderRadius: BorderRadius.circular(3),
                              boxShadow: const [
                                BoxShadow(color: Colors.black26, blurRadius: 3),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Office hours and the rest of a place's details, one line each.
class _PlaceDetails extends StatelessWidget {
  final PlaceInfo info;
  const _PlaceDetails({required this.info});

  @override
  Widget build(BuildContext context) {
    Widget line(IconData icon, String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: _Palette.blue),
          const SizedBox(width: 10),
          SizedBox(
            width: 92,
            child: Text(
              label,
              style: const TextStyle(color: _Palette.muted, fontSize: 12),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                color: _Palette.title,
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: _Palette.bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _Palette.border),
      ),
      child: Column(
        children: [
          if (info.days.isNotEmpty)
            line(Icons.calendar_today_outlined, 'Open', info.days),
          if (info.hours.isNotEmpty)
            line(Icons.schedule, 'Office hours', info.hours.join('\n')),
          if (info.lunchBreak.isNotEmpty)
            line(Icons.restaurant_outlined, 'Lunch break', info.lunchBreak),
          if (info.contact.isNotEmpty)
            line(Icons.call_outlined, 'Contact', info.contact),
          if (info.note.isNotEmpty) line(Icons.info_outline, 'Note', info.note),
        ],
      ),
    );
  }
}

/* ----------------------------------------------------------- lists */

/// e.g. "Main Building · Floor 5" or "Main Building · Mezzanine".
String _whereIs(MapNode n) => '${n.building} · ${floorName(n.floor)}';

IconData _iconFor(MapNode n) => switch (n.kind) {
  'lab' => Icons.science_outlined,
  'classroom' => Icons.chair_alt_outlined,
  'facility' => Icons.local_cafe_outlined,
  'restroom' => Icons.wc_rounded,
  'stairs' => Icons.stairs_outlined,
  'elevator' => Icons.elevator_outlined,
  'entrance' => Icons.door_front_door_outlined,
  _ => Icons.meeting_room_outlined,
};

/// A choice in the sheet that opens when a place on the map is tapped.
class _Row extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  const _Row({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _Palette.border),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: _Palette.iconBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: _Palette.blue, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: _Palette.title,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        color: _Palette.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: _Palette.chevron),
            ],
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  final String text;
  const _Empty({required this.text});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(color: _Palette.muted, height: 1.45),
        ),
      ),
    );
  }
}
