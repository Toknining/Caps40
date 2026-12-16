import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/routes.dart';
import '../announcements/announcements_screen.dart';
import '../../services/auth_service.dart';
import '../../widgets/askuc_bot_icon.dart';
import '../../widgets/responsive_content.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    this.onAnnouncementSelected,
    this.onAssistantSelected,
    this.onMapSelected,
    this.onFAQsSelected,
    this.onAnnouncementsSelected,
  });

  final AnnouncementSelected? onAnnouncementSelected;
  final VoidCallback? onAssistantSelected;
  final VoidCallback? onMapSelected;
  final VoidCallback? onFAQsSelected;
  final VoidCallback? onAnnouncementsSelected;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  // The student's profile, for the first name in the greeting. It is read
  // once: signing in again opens a new home screen. A guest has none.
  Future<Map<String, String>>? _profile;

  @override
  void initState() {
    super.initState();
    AnnouncementStore.initialize();
    if (!AuthService.isGuest) {
      _profile = AuthService.getCurrentStudentProfile();
    }
  }

  // "Hello there" for a guest. For a student, a plain "Hello" while their
  // profile loads, then "Hello, <first name>". A profile with no first
  // name gives "Student", as the greeting said before.
  String _greeting({required bool guest, String? firstName}) {
    if (guest) {
      return 'Hello there 👋';
    }
    if (firstName == null || firstName.isEmpty) {
      return 'Hello 👋';
    }
    return 'Hello, $firstName 👋';
  }

  @override
  Widget build(BuildContext context) {
    // A guest is a visitor, not a student, and is likely here for the first
    // time, so they get neither "Student" nor "Welcome back".
    final guest = AuthService.isGuest;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),

      // ============================================================
      // APP BAR
      // ============================================================
      appBar: AppBar(
        backgroundColor: const Color(0xFFF8FAFC),

        elevation: 0,

        titleSpacing: 16,

        title: const Text(
          'AskUC',

          style: TextStyle(
            color: Color(0xFF20262D),

            fontSize: 20,

            fontWeight: FontWeight.w600,
          ),
        ),
      ),

      // ============================================================
      // HOME CONTENT
      // ============================================================
      body: ResponsiveContent(
        maxWidth: 1280,
        child: SafeArea(
          child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 5, 16, 100),

          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,

            children: [
              FutureBuilder<Map<String, String>>(
                future: _profile,

                builder: (context, snapshot) {
                  return Text(
                    _greeting(
                      guest: guest,
                      firstName: snapshot.data?['firstName'],
                    ),

                    style: const TextStyle(
                      color: Color(0xFF20262D),

                      fontSize: 20,

                      fontWeight: FontWeight.w600,
                    ),
                  );
                },
              ),

              const SizedBox(height: 3),

              Text(
                guest ? 'Welcome to AskUC' : 'Welcome back to AskUC',

                style: const TextStyle(color: Color(0xFF8A969E), fontSize: 10),
              ),

              const SizedBox(height: 18),

              // ====================================================
              // ASKUC CARD
              // ====================================================
              _needHelpCard(),

              const SizedBox(height: 22),

              // ====================================================
              // QUICK ACTIONS
              // ====================================================
              const Text(
                'Quick Actions',

                style: TextStyle(
                  color: Color(0xFF20262D),

                  fontSize: 15,

                  fontWeight: FontWeight.w600,
                ),
              ),

              const SizedBox(height: 10),

              Row(
                children: [
                  Expanded(
                    child: _quickActionCard(
                      context,

                      icon: Icons.chat_bubble,
                      iconWidget: const AskucBotIcon(size: 26),

                      title: 'AI Assistant',

                      subtitle: 'Ask a question',

                      onTap:
                          widget.onAssistantSelected ??
                          () => Navigator.pushNamed(context, AppRoutes.chat),
                    ),
                  ),

                  const SizedBox(width: 10),

                  Expanded(
                    child: _quickActionCard(
                      context,

                      icon: Icons.map,

                      title: 'Campus Map',

                      subtitle: 'Find a location',

                      onTap:
                          widget.onMapSelected ??
                          () => Navigator.pushNamed(context, AppRoutes.map),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 10),

              Row(
                children: [
                  Expanded(
                    child: _quickActionCard(
                      context,

                      icon: Icons.help,

                      title: 'FAQs',

                      subtitle: 'Common questions',

                      onTap:
                          widget.onFAQsSelected ??
                          () => Navigator.pushNamed(context, AppRoutes.faqs),
                    ),
                  ),

                  const SizedBox(width: 10),

                  Expanded(
                    child: _quickActionCard(
                      context,

                      icon: Icons.campaign,

                      title: 'Announcements',

                      subtitle: 'Latest updates',

                      onTap:
                          widget.onAnnouncementsSelected ??
                          () => Navigator.pushNamed(
                            context,
                            AppRoutes.announcements,
                          ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 25),

              // ====================================================
              // ANNOUNCEMENTS
              // ====================================================
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Latest Announcement',

                      style: TextStyle(
                        color: Color(0xFF20262D),

                        fontSize: 15,

                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),

                  TextButton(
                    onPressed: () {
                      Navigator.pushNamed(context, AppRoutes.announcements);
                    },
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text(
                      'See All',
                      style: TextStyle(
                        color: Color(0xFF0866E8),
                        fontSize: 10,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 6),

              _latestAnnouncement(),
            ],
          ),
        ),
      ),
      ),
    );
  }

  // ================================================================
  // NEED HELP CARD
  // ================================================================

  Widget _needHelpCard() {
    return Container(
      width: double.infinity,

      padding: const EdgeInsets.all(14),

      decoration: BoxDecoration(
        color: const Color(0xFF0866E8),

        borderRadius: BorderRadius.circular(18),
      ),

      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,

            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.16),

              borderRadius: BorderRadius.circular(13),
            ),

            child: const Center(
              child: AskucBotIcon(size: 32, color: Colors.white),
            ),
          ),

          const SizedBox(width: 12),

          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,

              children: [
                Text(
                  'Need Help?',

                  style: TextStyle(
                    color: Colors.white,

                    fontSize: 13,

                    fontWeight: FontWeight.w600,
                  ),
                ),

                SizedBox(height: 3),

                Text(
                  'Ask AskUC about campus information.',

                  style: TextStyle(color: Colors.white70, fontSize: 9),
                ),
              ],
            ),
          ),

          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),

            decoration: BoxDecoration(
              color: Colors.white,

              borderRadius: BorderRadius.circular(9),
            ),

            child: const Text(
              'Ask',

              style: TextStyle(
                color: Color(0xFF0866E8),

                fontSize: 10,

                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ================================================================
  // QUICK ACTION
  // ================================================================

  Widget _quickActionCard(
    BuildContext context, {
    required IconData icon,
    Widget? iconWidget,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,

      borderRadius: BorderRadius.circular(14),

      child: Container(
        height: 111,

        padding: const EdgeInsets.all(13),

        decoration: BoxDecoration(
          color: Colors.white,

          borderRadius: BorderRadius.circular(14),

          border: Border.all(color: const Color(0xFFDDE7EC)),
        ),

        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,

          children: [
            Container(
              width: 39,
              height: 39,

              decoration: BoxDecoration(
                color: const Color(0xFFEAF3FC),

                borderRadius: BorderRadius.circular(10),
              ),

              child: Center(
                child:
                    iconWidget ??
                    Icon(icon, color: const Color(0xFF0866E8), size: 20),
              ),
            ),

            const Spacer(),

            Text(
              title,

              style: const TextStyle(
                color: Color(0xFF20262D),

                fontSize: 11,

                fontWeight: FontWeight.w600,
              ),
            ),

            const SizedBox(height: 2),

            Text(
              subtitle,

              style: const TextStyle(color: Color(0xFF8A969E), fontSize: 8),
            ),
          ],
        ),
      ),
    );
  }

  // ================================================================
  // ANNOUNCEMENT
  // ================================================================

  Widget _latestAnnouncement() {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('announcements')
          .orderBy('createdAt', descending: true)
          .limit(3)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const AnnouncementPreviewRow(
            title: 'Loading latest update...',
            message: 'Checking the newest campus announcements.',
            time: 'Now',
          );
        }

        if (snapshot.hasError ||
            !snapshot.hasData ||
            snapshot.data!.docs.isEmpty) {
          return const AnnouncementPreviewRow(
            title: 'No announcements yet',
            message: 'New campus updates will appear here.',
            time: '',
          );
        }

        final items = snapshot.data!.docs;

        return ValueListenableBuilder<Set<String>>(
          valueListenable: AnnouncementStore.readIdsNotifier,
          builder: (context, readIds, _) => Column(
            children: [
              for (var index = 0; index < items.length; index++) ...[
                if (index > 0) const SizedBox(height: 6),
                _announcementRowFromDoc(items[index], readIds),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _announcementRowFromDoc(
    QueryDocumentSnapshot<Map<String, dynamic>> item,
    Set<String> readIds,
  ) {
    final data = item.data();
    final createdAt = data['createdAt'] is Timestamp
        ? (data['createdAt'] as Timestamp).toDate()
        : DateTime.now();

    final title = (data['title'] ?? 'Announcement').toString();
    final message = (data['message'] ?? '').toString();
    final type = AnnouncementType.from(data['type']);

    return AnnouncementPreviewRow(
      title: title,
      message: message,
      time: AnnouncementMapper.formatTime(createdAt),
      type: type,
      unread: !readIds.contains(item.id),
      onTap: () => AnnouncementDetailScreen.open(
        context,
        id: item.id,
        title: title,
        message: message,
        createdAt: createdAt,
        type: type,
        onSelected: widget.onAnnouncementSelected,
      ),
    );
  }
}
