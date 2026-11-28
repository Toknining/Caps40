import 'dart:math' as math;

/// A walkable connection between two campus nodes. Direction does not matter.
class PathwayEdge {
  const PathwayEdge(this.from, this.to, this.weight);

  final String from;
  final String to;

  /// Walking cost between the two nodes, e.g. their distance on the floor plan.
  final double weight;
}

/// A weighted campus graph that finds the shortest route for each node pair.
class PathwayTree {
  PathwayTree._(this._ids, this._index, this._neighbors);

  /// Builds an undirected graph over [nodeIds] and [edges].
  factory PathwayTree.build(
    Iterable<String> nodeIds,
    Iterable<PathwayEdge> edges,
  ) {
    final ids = List<String>.unmodifiable(nodeIds);
    final index = <String, int>{};
    for (var i = 0; i < ids.length; i++) {
      if (index.containsKey(ids[i])) {
        throw ArgumentError('Duplicate node id "${ids[i]}"');
      }
      index[ids[i]] = i;
    }

    final neighbors = List.generate(ids.length, (_) => <(int, double)>[]);
    for (final edge in edges) {
      final a = index[edge.from];
      final b = index[edge.to];
      if (a == null || b == null) {
        throw ArgumentError(
          'Edge ${edge.from} -> ${edge.to} has a missing node',
        );
      }
      if (!edge.weight.isFinite || edge.weight < 0) {
        throw ArgumentError.value(
          edge.weight,
          'edge.weight',
          'Must be finite and non-negative',
        );
      }
      neighbors[a].add((b, edge.weight));
      neighbors[b].add((a, edge.weight));
    }

    return PathwayTree._(ids, index, neighbors);
  }

  final List<String> _ids;
  final Map<String, int> _index;
  final List<List<(int, double)>> _neighbors;

  /// Node ids from [fromId] to [toId] in walking order, both ends included.
  ///
  /// Empty if either id is unknown or the two nodes are not connected.
  /// [canVisit] can restrict which intermediate nodes a route may use.
  List<String> route(
    String fromId,
    String toId, {
    bool Function(String id)? canVisit,
  }) {
    final start = _index[fromId];
    final end = _index[toId];
    if (start == null || end == null) return const [];

    final distances = List.filled(_ids.length, double.infinity);
    final previous = List.filled(_ids.length, -1);
    final queue = <(double, int)>[];

    bool less((double, int) a, (double, int) b) =>
        a.$1 < b.$1 || (a.$1 == b.$1 && a.$2 < b.$2);

    void enqueue((double, int) entry) {
      queue.add(entry);
      var index = queue.length - 1;
      while (index > 0) {
        final parent = (index - 1) ~/ 2;
        if (!less(queue[index], queue[parent])) break;
        final current = queue[index];
        queue[index] = queue[parent];
        queue[parent] = current;
        index = parent;
      }
    }

    (double, int)? dequeue() {
      if (queue.isEmpty) return null;
      final first = queue.first;
      final last = queue.removeLast();
      if (queue.isNotEmpty) {
        queue[0] = last;
        var index = 0;
        while (true) {
          final left = index * 2 + 1;
          if (left >= queue.length) break;
          final right = left + 1;
          final child = right < queue.length && less(queue[right], queue[left])
              ? right
              : left;
          if (!less(queue[child], queue[index])) break;
          final current = queue[index];
          queue[index] = queue[child];
          queue[child] = current;
          index = child;
        }
      }
      return first;
    }

    distances[start] = 0;
    enqueue((0, start));
    while (queue.isNotEmpty) {
      final (distance, at) = dequeue()!;
      if (distance != distances[at]) continue;
      if (at == end) break;

      for (final (neighbor, weight) in _neighbors[at]) {
        final id = _ids[neighbor];
        if (canVisit != null && !canVisit(id)) continue;
        final candidate = distance + weight;
        if (candidate >= distances[neighbor]) continue;
        distances[neighbor] = candidate;
        previous[neighbor] = at;
        enqueue((candidate, neighbor));
      }
    }

    if (!distances[end].isFinite) return const [];
    final route = <String>[];
    for (var at = end; at != -1; at = previous[at]) {
      route.add(_ids[at]);
    }
    return route.reversed.toList();
  }
}

/// A campus node as [FloorPathways] needs it: its floor and where it is on
/// that floor's plan.
typedef PathwayNode = ({String id, int floor, double x, double y});

/// The shortest connected pathway through a building with several floors.
///
/// Routes use walking distance along corridors and a configurable cost for
/// each floor change. Trips on one floor stay there when possible, and trips
/// between floors stay within those floors when possible.
class FloorPathways {
  FloorPathways._(
    this._nodes,
    this._pathways,
    this._floorCost,
    this._links,
    this._closed,
  );

  /// Builds a weighted graph from [nodes] and undirected [links]. Links
  /// between floors are stairs and elevators; each floor change costs
  /// [floorChangeCost], in the same units as plan distance.
  ///
  /// Stairs and elevator stops in [closed] are out of service: no ride starts,
  /// ends or passes there, so walks take other stairs. They stay walkable on
  /// their floor. Anything else in [closed], such as a door, can't be walked
  /// through.
  factory FloorPathways.build(
    Iterable<PathwayNode> nodes,
    Iterable<(String, String)> links, {
    required double floorChangeCost,
    Set<String> closed = const {},
  }) {
    if (!floorChangeCost.isFinite || floorChangeCost < 0) {
      throw ArgumentError.value(
        floorChangeCost,
        'floorChangeCost',
        'Must be finite and non-negative',
      );
    }

    final byId = <String, PathwayNode>{};
    for (final n in nodes) {
      if (byId.containsKey(n.id)) {
        throw ArgumentError('Duplicate node id "${n.id}"');
      }
      byId[n.id] = n;
    }

    final allLinks = links.toList();
    final stops = <String>{};
    for (final (from, to) in allLinks) {
      final a = byId[from], b = byId[to];
      if (a == null || b == null) {
        throw ArgumentError('Link $from -> $to has a missing node');
      }
      if (a.floor != b.floor) stops.addAll([from, to]);
    }
    bool shut(String id) => closed.contains(id) && !stops.contains(id);

    final edges = <PathwayEdge>[];
    for (final (from, to) in allLinks) {
      final a = byId[from]!, b = byId[to]!;
      if (a.floor == b.floor) {
        if (shut(from) || shut(to)) continue;
        edges.add(PathwayEdge(from, to, _distance(a, b)));
      } else if (!closed.contains(from) && !closed.contains(to)) {
        edges.add(PathwayEdge(from, to, floorChangeCost));
      }
    }

    return FloorPathways._(
      byId,
      PathwayTree.build(byId.keys, edges),
      floorChangeCost,
      allLinks,
      Set.unmodifiable(closed),
    );
  }

  final Map<String, PathwayNode> _nodes;
  final PathwayTree _pathways;
  final double _floorCost;
  final List<(String, String)> _links;
  final Set<String> _closed;

  /// The same pathways with nothing closed, built only when needed.
  late final FloorPathways _allOpen = FloorPathways.build(
    _nodes.values,
    _links,
    floorChangeCost: _floorCost,
  );

  /// The closed stops and doors in the way from [fromId] to [toId]: those the
  /// walk would pass if everything were open, in walking order, then those
  /// on the next walk if only they were closed, and so on until no way is
  /// left. Empty if nothing closed is in the way or the places were never
  /// connected.
  List<String> closedOnTheWay(String fromId, String toId) {
    if (_closed.isEmpty) return const [];
    final inTheWay = <String>[];
    for (var pathways = _allOpen; ;) {
      final more = [
        for (final id in pathways.route(fromId, toId))
          if (_closed.contains(id) && !inTheWay.contains(id)) id,
      ];
      if (more.isEmpty) return inTheWay;
      inTheWay.addAll(more);
      pathways = FloorPathways.build(
        _nodes.values,
        _links,
        floorChangeCost: _floorCost,
        closed: inTheWay.toSet(),
      );
    }
  }

  /// Node ids from [fromId] to [toId] in walking order, both ends included.
  ///
  /// Empty if either id is unknown or nothing joins the two nodes.
  List<String> route(String fromId, String toId) {
    final from = _nodes[fromId], to = _nodes[toId];
    if (from == null || to == null) return const [];

    if (from.floor == to.floor) {
      final onFloor = _pathways.route(
        fromId,
        toId,
        canVisit: (id) => _nodes[id]!.floor == from.floor,
      );
      if (onFloor.isNotEmpty) return onFloor;
    }

    final low = math.min(from.floor, to.floor);
    final high = math.max(from.floor, to.floor);
    final withinFloors = _pathways.route(
      fromId,
      toId,
      canVisit: (id) {
        final floor = _nodes[id]!.floor;
        return floor >= low && floor <= high;
      },
    );
    if (withinFloors.isNotEmpty) return withinFloors;
    return _pathways.route(fromId, toId);
  }
}

double _distance(PathwayNode a, PathwayNode b) {
  final dx = a.x - b.x, dy = a.y - b.y;
  return math.sqrt(dx * dx + dy * dy);
}
