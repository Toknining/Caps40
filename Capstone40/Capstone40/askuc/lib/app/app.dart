import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:material_ui/material_ui.dart';

import 'routes.dart';
import 'theme.dart';

import '../features/auth/login_screen.dart';
import '../features/auth/register_screen.dart';
import '../features/main/main_screen.dart';
import '../features/home/home_screen.dart';
import '../features/chatbot/chat_screen.dart';
import '../features/navigation/map_screen.dart';
import '../features/announcements/announcements_screen.dart';
import '../features/faqs/faqs_screen.dart';
import '../features/settings/settings_screen.dart';

class AskUCApp extends StatelessWidget {
  const AskUCApp({super.key, this.initialRoute = AppRoutes.login});

  final String initialRoute;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AskUC',

      debugShowCheckedModeBanner: false,

      theme: AskUCTheme.lightTheme,

      scrollBehavior: const _MouseDragScrollBehavior(),

      initialRoute: initialRoute,

      routes: {
        AppRoutes.login: (_) => const LoginScreen(),
        AppRoutes.register: (_) => const RegisterScreen(),
        AppRoutes.main: (_) => const MainScreen(),
        AppRoutes.home: (_) => const HomeScreen(),
        AppRoutes.chat: (_) => const ChatScreen(),
        AppRoutes.map: (_) => const MapScreen(),
        AppRoutes.announcements: (_) => const AnnouncementsScreen(),
        AppRoutes.faqs: (_) => const FaqsScreen(),
        AppRoutes.settings: (_) => const SettingsScreen(),
      },
    );
  }
}

/// Lets a mouse drag lists, carousels and pages the way a finger does on a
/// phone. Flutter scrolls them with only the mouse wheel by default, which
/// leaves a mouse-only screen, such as a PC at an expo booth, unable to
/// swipe through them.
class _MouseDragScrollBehavior extends MaterialScrollBehavior {
  const _MouseDragScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
    ...super.dragDevices,
    PointerDeviceKind.mouse,
  };
}
