import 'package:material_ui/material_ui.dart';

/// The AskUC chatbot's face: a smiling robot in a speech bubble. The image is
/// a white shape on a clear background, so it takes on any [color].
class AskucBotIcon extends StatelessWidget {
  const AskucBotIcon({
    super.key,
    this.size = 24,
    this.color = const Color(0xFF0866E8),
  });

  static const asset = 'assets/images/askuc_bot.png';

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      asset,
      width: size,
      height: size,
      color: color,
      filterQuality: FilterQuality.medium,
      semanticLabel: 'AskUC assistant',
      // Never leave a hole where the icon goes.
      errorBuilder: (_, _, _) =>
          Icon(Icons.smart_toy_outlined, size: size, color: color),
    );
  }
}
