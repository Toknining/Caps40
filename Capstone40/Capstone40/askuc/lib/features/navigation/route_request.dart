import 'package:flutter/foundation.dart';

/// A pathway the chatbot asked the map to show: from where the student said
/// they are to where they're going. With no [fromId], the map only fills in
/// the destination and the student picks the starting point.
@immutable
class RouteRequest {
  final String? fromId;
  final String toId;
  const RouteRequest({required this.toId, this.fromId});
}

/// Set by the chatbot; the campus map takes the request, shows the
/// optimized connected pathway, and sets this back to null.
final routeRequests = ValueNotifier<RouteRequest?>(null);
