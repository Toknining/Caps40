import 'package:material_ui/material_ui.dart';

/// Horizontally centers and caps page content on tablets and larger screens.
class ResponsiveContent extends StatelessWidget {
  static const breakpoint = 600.0;

  final Widget child;
  final double maxWidth;
  final bool shrinkWrapHeight;

  const ResponsiveContent({
    super.key,
    required this.child,
    this.maxWidth = 1200,
    this.shrinkWrapHeight = false,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.maxWidth < breakpoint) return child;
      final width = constraints.maxWidth < maxWidth
          ? constraints.maxWidth
          : maxWidth;
      return Align(
        alignment: Alignment.topCenter,
        heightFactor: shrinkWrapHeight ? 1 : null,
        child: SizedBox(width: width, child: child),
      );
    },
  );
}
