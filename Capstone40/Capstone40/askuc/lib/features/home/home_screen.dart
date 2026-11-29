import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../app/routes.dart';
import '../announcements/announcements_screen.dart';
import '../../widgets/askuc_bot_icon.dart';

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
  @override
  void initState() {
    super.initState();
    AnnouncementStore.initialize();
  }

  @override
  Widget build(BuildContext context) {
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

        actions: [
          StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: FirebaseFirestore.instance
                .collection('announcements')
                .orderBy('createdAt', descending: true)
                .snapshots(),
            builder: (context, snapshot) {
              final docs =
                  snapshot.data?.docs ??
                  const <QueryDocumentSnapshot<Map<String, dynamic>>>[];

              return ValueListenableBuilder<Set<String>>(
                valueListenable: AnnouncementStore.readIdsNotifier,
                builder: (context, readIds, _) {
                  final unreadCount = docs
                      .map((doc) => doc.id)
                      .where((id) => !readIds.contains(id))
                      .length;

                  return Stack(
                    clipBehavior: Clip.none,
                    children: [
                      IconButton(
                        icon: const Icon(
                          Icons.notifications_outlined,
                          color: Color(0xFF20262D),
                        ),
                        onPressed: () {
                          Navigator.pushNamed(context, AppRoutes.announcements);
                        },
                      ),
                      if (unreadCount > 0)
                        Positioned(
                          right: 8,
                          top: 8,
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            constraints: const BoxConstraints(
                              minWidth: 18,
                              minHeight: 18,
                            ),
                            decoration: const BoxDecoration(
                              color: Color(0xFFEF4444),
                              shape: BoxShape.circle,
                            ),
                            child: Center(
                              child: Text(
                                unreadCount > 99
                                    ? '99+'
                                    : unreadCount.toString(),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              );
            },
          ),
          const SizedBox(width: 8),
        ],
      ),

      // ============================================================
      // HOME CONTENT
      // ============================================================
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 5, 16, 100),

          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,

            children: [
              const Text(
                'Hello, Student 👋',

                style: TextStyle(
                  color: Color(0xFF20262D),

                  fontSize: 20,

                  fontWeight: FontWeight.w600,
                ),
              ),

              const SizedBox(height: 3),

              const Text(
                'Welcome back to AskUC',

                style: TextStyle(color: Color(0xFF8A969E), fontSize: 10),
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
