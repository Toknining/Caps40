import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:askuc/widgets/responsive_content.dart';

void main() {
  testWidgets('centers and caps content on a large screen', (tester) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ResponsiveContent(
            maxWidth: 720,
            child: SizedBox(
              key: ValueKey('content'),
              width: double.infinity,
              height: 100,
            ),
          ),
        ),
      ),
    );

    expect(tester.getSize(find.byKey(const ValueKey('content'))).width, 720);
    expect(tester.getCenter(find.byKey(const ValueKey('content'))).dx, 800);
    expect(tester.getTopLeft(find.byKey(const ValueKey('content'))).dy, 0);
  });

  testWidgets('uses the large-screen layout on tablet-width screens', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(768, 1024);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ResponsiveContent(
            maxWidth: 720,
            child: SizedBox(
              key: ValueKey('content'),
              width: double.infinity,
              height: 100,
            ),
          ),
        ),
      ),
    );

    expect(tester.getSize(find.byKey(const ValueKey('content'))).width, 720);
    expect(tester.getCenter(find.byKey(const ValueKey('content'))).dx, 384);
  });

  testWidgets('leaves phone-width content unchanged', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ResponsiveContent(
            maxWidth: 720,
            child: SizedBox(
              key: ValueKey('content'),
              width: double.infinity,
              height: 100,
            ),
          ),
        ),
      ),
    );

    expect(tester.getSize(find.byKey(const ValueKey('content'))).width, 390);
  });

  testWidgets('shrink-wraps a responsive bottom bar vertically', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: const SizedBox.expand(key: ValueKey('body')),
          bottomNavigationBar: Stack(
            key: const ValueKey('bottom-bar'),
            children: [
              const ResponsiveContent(
                maxWidth: 1200,
                shrinkWrapHeight: true,
                child: SizedBox(
                  key: ValueKey('navigation'),
                  height: 72,
                  width: double.infinity,
                ),
              ),
              const Positioned.fill(child: SizedBox.shrink()),
            ],
          ),
        ),
      ),
    );

    expect(tester.getSize(find.byKey(const ValueKey('bottom-bar'))).height, 72);
    expect(tester.getSize(find.byKey(const ValueKey('body'))).height, 828);
  });
}
