import 'package:askuc/services/campus_places.dart';
import 'package:flutter_test/flutter_test.dart';

/// The chatbot finds the place a message is about, for "Where is ...?" and
/// for the student's answer to "Where are you right now?".
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late CampusPlaces places;

  setUpAll(() async => places = await CampusPlaces.instance);

  String? found(String message) => places.find(message)?.name;

  test('loads the places on the map, not the corridor points', () {
    expect(places.places.length, greaterThan(500));
    expect(places.places.where((p) => p.kind == 'hall'), isEmpty);
  });

  test('finds a place by its full name in a question', () {
    expect(found('Where is the CICS Dean Office?'), 'CICS Dean Office');
    expect(found('where is the cashier'), 'Cashier');
    expect(found('saan ang Cashier?'), 'Cashier');
  });

  test('finds a room by its number alone', () {
    expect(found('where is 544'), 'CICS Cisco Lab 544');
    expect(found('Room 236'), 'Room 236');
  });

  test("finds the student's starting point", () {
    expect(found("I'm at gate 2"), 'GATE 2');
    expect(found('GATE 3'), 'GATE 3');
    expect(found('near the main library'), contains('Main Library'));
  });

  test('finds nothing for a message about no place', () {
    expect(found('hello'), isNull);
    expect(found('what time is it'), isNull);
  });

  test('knows the parking entrance has no walkway', () {
    final parking = places.named('GATE 1 (PARKING ENTRANCE)')!;
    expect(parking.linked, isFalse);
    expect(places.named('GATE 2')!.linked, isTrue);
  });
}
