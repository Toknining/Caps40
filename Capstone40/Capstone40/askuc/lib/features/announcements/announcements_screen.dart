import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../../widgets/responsive_content.dart';

typedef AnnouncementSelected =
    void Function(
      String id,
      String title,
      String message,
      DateTime createdAt,
      AnnouncementType type,
    );

/// What an announcement is about. AskUC is for enrollment and getting around
/// campus, so announcements are about one of those, or about the app itself.
enum AnnouncementType {
  enrollment('Enrollment', Icons.school_outlined, Color(0xFF2E7D32)),
  campus('Campus', Icons.place_outlined, Color(0xFFD9730D)),
  system('System', Icons.settings_outlined, Color(0xFF5F6B73));

  const AnnouncementType(this.label, this.icon, this.color);

  final String label;
  final IconData icon;
  final Color color;

  /// The type saved as [value] in Firestore. Announcements posted before
  /// there were types count as enrollment ones, the app's main subject.
  static AnnouncementType from(Object? value) {
    for (final type in values) {
      if (type.name == value) return type;
    }
    return enrollment;
  }
}

/// A small coloured tag naming an announcement's type.
class AnnouncementTypeTag extends StatelessWidget {
  const AnnouncementTypeTag(this.type, {super.key});

  final AnnouncementType type;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: type.color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(type.icon, size: 11, color: type.color),
          const SizedBox(width: 3),
          Text(
            type.label,
            style: TextStyle(
              color: type.color,
              fontSize: 10,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class AnnouncementStore {
  static final ValueNotifier<Set<String>> readIdsNotifier =
      ValueNotifier<Set<String>>(<String>{});
  static StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
  _profileSubscription;
  static String? _activeUserId;
  static String? _initializingUserId;
  static Future<void>? _initialization;

  static void _setReadIds(Iterable<dynamic> values) {
    final ids = values
        .map((value) => value.toString().trim())
        .where((id) => id.isNotEmpty)
        .toSet();
    readIdsNotifier.value = ids;
  }

  static Future<void> initialize() async {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      await _profileSubscription?.cancel();
      _profileSubscription = null;
      _activeUserId = null;
      _initializingUserId = null;
      _initialization = null;
      _setReadIds(const <String>[]);
      return;
    }

    if (_activeUserId == user.uid) {
      return;
    }

    // A guest has no profile to keep read announcements in; they're only
    // remembered while the app is open.
    if (user.isAnonymous) {
      await _profileSubscription?.cancel();
      _profileSubscription = null;
      _activeUserId = user.uid;
      _setReadIds(const <String>[]);
      return;
    }

    if (_initializingUserId == user.uid && _initialization != null) {
      await _initialization;
      return;
    }

    final initialization = _initializeForUser(user.uid);
    _initializingUserId = user.uid;
    _initialization = initialization;

    try {
      await initialization;
    } finally {
      if (_initializingUserId == user.uid) {
        _initializingUserId = null;
        _initialization = null;
      }
    }
  }

  static Future<void> _initializeForUser(String userId) async {
    await _profileSubscription?.cancel();
    _profileSubscription = null;
    _activeUserId = null;

    final profileRef = FirebaseFirestore.instance
        .collection('students')
        .doc(userId);
    final profileSnapshot = await profileRef.get();

    if (FirebaseAuth.instance.currentUser?.uid != userId) {
      return;
    }

    _setReadIds(
      profileSnapshot.data()?['readAnnouncementIds'] as List? ?? const [],
    );
    _activeUserId = userId;

    _profileSubscription = profileRef.snapshots().listen((snapshot) {
      if (_activeUserId != userId) {
        return;
      }

      _setReadIds(snapshot.data()?['readAnnouncementIds'] as List? ?? const []);
    });
  }

  static Future<Set<String>> getReadIds() async {
    await initialize();
    return readIdsNotifier.value;
  }

  static Future<void> markRead(String announcementId) async {
    final id = announcementId.trim();
    if (id.isEmpty) {
      return;
    }

    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.isAnonymous) {
      _setReadIds(<String>{...readIdsNotifier.value, id});
      return;
    }

    _setReadIds(<String>{...readIdsNotifier.value, id});

    try {
      await FirebaseFirestore.instance.collection('students').doc(user.uid).set(
        {
          'readAnnouncementIds': FieldValue.arrayUnion([id]),
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
    } catch (_) {
      if (FirebaseAuth.instance.currentUser?.uid == user.uid) {
        _setReadIds(readIdsNotifier.value.where((readId) => readId != id));
      }
      rethrow;
    }

    _setReadIds(<String>{...readIdsNotifier.value, id});
  }

  static Future<void> markAllRead(List<String> ids) async {
    final validIds = ids.where((id) => id.trim().isNotEmpty).toSet();
    if (validIds.isEmpty) {
      return;
    }

    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.isAnonymous) {
      _setReadIds(<String>{...readIdsNotifier.value, ...validIds});
      return;
    }

    await FirebaseFirestore.instance.collection('students').doc(user.uid).set({
      'readAnnouncementIds': FieldValue.arrayUnion(validIds.toList()),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    _setReadIds(<String>{...readIdsNotifier.value, ...validIds});
  }

  static Future<void> clearReadIds() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user != null && !user.isAnonymous) {
      await FirebaseFirestore.instance
          .collection('students')
          .doc(user.uid)
          .set({
            'readAnnouncementIds': const <String>[],
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
    }

    _setReadIds(const <String>[]);
  }

  static Future<int> getUnreadCount(List<String> ids) async {
    final readIds = await getReadIds();
    return ids.where((id) => !readIds.contains(id)).length;
  }
}

class AnnouncementMapper {
  static Map<String, dynamic> fromMap(Map<String, dynamic> data) {
    final createdAt = data['createdAt'] is Timestamp
        ? (data['createdAt'] as Timestamp).toDate()
        : DateTime.now();

    return {
      'title': (data['title'] ?? 'Announcement').toString(),
      'message': (data['message'] ?? '').toString(),
      'type': AnnouncementType.from(data['type']),
      'createdAt': createdAt,
      'time': formatTime(createdAt),
      'unread': true,
    };
  }

  static String formatTime(DateTime dateTime) {
    final now = DateTime.now();

    if (dateTime.year == now.year &&
        dateTime.month == now.month &&
        dateTime.day == now.day) {
      final hour = dateTime.hour % 12 == 0 ? 12 : dateTime.hour % 12;
      final minute = dateTime.minute.toString().padLeft(2, '0');
      final period = dateTime.hour < 12 ? 'AM' : 'PM';
      return '$hour:$minute $period';
    }

    const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return weekdays[dateTime.weekday - 1];
  }
}

class AnnouncementPreviewRow extends StatelessWidget {
  const AnnouncementPreviewRow({
    super.key,
    required this.title,
    required this.message,
    required this.time,
    this.type,
    this.unread = false,
    this.onTap,
  });

  final String title;
  final String message;
  final String time;

  /// Shown as a coloured icon before the title; none for placeholder rows.
  final AnnouncementType? type;
  final bool unread;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: unread ? const Color(0xFFF0F6FF) : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 16),
          child: Row(
            children: [
              if (type case final type?) ...[
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: type.color.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(type.icon, size: 18, color: type.color),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(child: _text()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _text() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: const Color(0xFF202124),
                  fontSize: 14,
                  fontWeight: unread ? FontWeight.w500 : FontWeight.w400,
                ),
              ),
            ),
            if (time.isNotEmpty) ...[
              const SizedBox(width: 12),
              Text(
                time,
                style: const TextStyle(color: Color(0xFF777777), fontSize: 10),
              ),
            ],
            if (unread) ...[
              const SizedBox(width: 8),
              Container(
                width: 6,
                height: 6,
                decoration: const BoxDecoration(
                  color: Color(0xFF0866E8),
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 5),
        Text(
          message,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Color(0xFF777777), fontSize: 12),
        ),
      ],
    );
  }
}

class AnnouncementsScreen extends StatefulWidget {
  const AnnouncementsScreen({super.key, this.onAnnouncementSelected});

  final AnnouncementSelected? onAnnouncementSelected;

  @override
  State<AnnouncementsScreen> createState() => _AnnouncementsScreenState();
}

class _AnnouncementsScreenState extends State<AnnouncementsScreen> {
  /// The type the list is narrowed to; null shows every announcement.
  AnnouncementType? _filter;

  Stream<QuerySnapshot<Map<String, dynamic>>> get _announcementsStream =>
      FirebaseFirestore.instance
          .collection('announcements')
          .orderBy('createdAt', descending: true)
          .snapshots();

  @override
  void initState() {
    super.initState();
    AnnouncementStore.initialize();
  }

  List<Map<String, dynamic>> _mapDocsToNotifications(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
    Set<String> readIds,
  ) {
    return docs.map((doc) {
      final item = AnnouncementMapper.fromMap(doc.data());
      item['id'] = doc.id;
      item['unread'] = !readIds.contains(doc.id);
      return item;
    }).toList();
  }

  Future<void> _markAllAsRead() async {
    final snapshot = await FirebaseFirestore.instance
        .collection('announcements')
        .get();

    final readIds = AnnouncementStore.readIdsNotifier.value;
    final unreadIds = snapshot.docs
        .map((doc) => doc.id)
        .where((id) => !readIds.contains(id))
        .toList();

    await AnnouncementStore.markAllRead(unreadIds);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        automaticallyImplyLeading: false,
        title: const Text(
          'Announcements',
          style: TextStyle(
            color: Color(0xFF20262D),
            fontSize: 20,
            fontWeight: FontWeight.w600,
          ),
        ),
        centerTitle: false,
        actions: [
          TextButton(
            onPressed: _markAllAsRead,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.only(top: 3, left: 8, right: 12),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text(
              'Mark all',
              style: TextStyle(
                color: Color(0xFF0866E8),
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
      body: ResponsiveContent(
        maxWidth: 1200,
        child: SafeArea(
          child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _filters(),
              const SizedBox(height: 10),
              Expanded(
                child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                  stream: _announcementsStream,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }

                    if (snapshot.hasError) {
                      return Center(
                        child: Text(
                          'Failed to load announcements: ${snapshot.error}',
                        ),
                      );
                    }

                    final docs =
                        snapshot.data?.docs ??
                        const <QueryDocumentSnapshot<Map<String, dynamic>>>[];

                    if (docs.isEmpty) {
                      return _emptyAnnouncementsState();
                    }

                    return ValueListenableBuilder<Set<String>>(
                      valueListenable: AnnouncementStore.readIdsNotifier,
                      builder: (context, readIds, _) {
                        final notifications = [
                          for (final n in _mapDocsToNotifications(
                            docs,
                            readIds,
                          ))
                            if (_filter == null || n['type'] == _filter) n,
                        ];
                        if (notifications.isEmpty) {
                          return _emptyAnnouncementsState();
                        }

                        return ListView.separated(
                          padding: EdgeInsets.zero,
                          itemCount: notifications.length,
                          separatorBuilder: (context, index) =>
                              const SizedBox(height: 6),
                          itemBuilder: (context, index) {
                            final notification = notifications[index];

                            final id =
                                notification['id']?.toString() ?? '$index';

                            return AnnouncementPreviewRow(
                              title: notification['title'],
                              message: notification['message'],
                              time: notification['time'],
                              type: notification['type'],
                              unread: notification['unread'] ?? false,
                              onTap: () => AnnouncementDetailScreen.open(
                                context,
                                id: id,
                                title: notification['title'],
                                message: notification['message'],
                                createdAt: notification['createdAt'],
                                type: notification['type'],
                                onSelected: widget.onAnnouncementSelected,
                              ),
                            );
                          },
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }

  /// All, Enrollment, Campus, System: narrows the list to one type.
  Widget _filters() {
    Widget chip(String label, AnnouncementType? type) {
      final selected = _filter == type;
      final color = type?.color ?? const Color(0xFF0866E8);
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          label: Text(label),
          avatar: type == null
              ? null
              : Icon(
                  type.icon,
                  size: 15,
                  color: selected ? Colors.white : type.color,
                ),
          selected: selected,
          showCheckmark: false,
          onSelected: (_) => setState(() => _filter = type),
          selectedColor: color,
          backgroundColor: Colors.white,
          side: BorderSide(color: selected ? color : const Color(0xFFE3EBF2)),
          labelStyle: TextStyle(
            color: selected ? Colors.white : const Color(0xFF20262D),
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
          visualDensity: VisualDensity.compact,
        ),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          chip('All', null),
          for (final type in AnnouncementType.values) chip(type.label, type),
        ],
      ),
    );
  }

  Widget _emptyAnnouncementsState() {
    return Center(
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFE3EBF2)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                color: const Color(0xFFEAF3FF),
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Icon(
                Icons.announcement_outlined,
                color: Color(0xFF0866E8),
                size: 26,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              _filter == null
                  ? 'No announcements yet'
                  : 'No ${_filter!.label.toLowerCase()} announcements yet',
              style: const TextStyle(
                color: Color(0xFF20262D),
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'New campus updates will appear here.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Color(0xFF8A969E), fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}

// ==================================================================
// ANNOUNCEMENT DETAIL
// ==================================================================

class AnnouncementDetailScreen extends StatelessWidget {
  const AnnouncementDetailScreen({
    super.key,
    required this.title,
    required this.message,
    required this.createdAt,
    this.type = AnnouncementType.enrollment,
    this.onExit,
  });

  final String title;
  final String message;
  final DateTime createdAt;
  final AnnouncementType type;
  final VoidCallback? onExit;

  // Opens the full announcement. Reading it only marks it as read; it stays
  // in the announcements list so it can be opened again later.
  static Future<void> open(
    BuildContext context, {
    required String id,
    required String title,
    required String message,
    required DateTime createdAt,
    required AnnouncementType type,
    AnnouncementSelected? onSelected,
  }) {
    if (!AnnouncementStore.readIdsNotifier.value.contains(id)) {
      unawaited(
        AnnouncementStore.markRead(id).catchError((Object error) {
          debugPrint('Failed to mark announcement $id as read: $error');
        }),
      );
    }

    if (onSelected != null) {
      onSelected(id, title, message, createdAt, type);
      return Future<void>.value();
    }

    return Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AnnouncementDetailScreen(
          title: title,
          message: message,
          createdAt: createdAt,
          type: type,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final localizations = MaterialLocalizations.of(context);
    final postedAt =
        '${localizations.formatFullDate(createdAt)} · '
        '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(createdAt))}';

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        automaticallyImplyLeading: false,
        leading: IconButton(
          onPressed: onExit ?? () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back_rounded, color: Color(0xFF20262D)),
          tooltip: 'Back',
        ),
        title: const Text(
          'Announcement',
          style: TextStyle(
            color: Color(0xFF20262D),
            fontSize: 20,
            fontWeight: FontWeight.w600,
          ),
        ),
        centerTitle: false,
      ),
      body: ResponsiveContent(
        maxWidth: 1000,
        child: SafeArea(
          child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnnouncementTypeTag(type),
              const SizedBox(height: 10),
              Text(
                title,
                style: const TextStyle(
                  color: Color(0xFF20262D),
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                postedAt,
                style: const TextStyle(
                  color: Color(0xFF94A3B8),
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 20),
              const Divider(height: 1, color: Color(0xFFE8ECEF)),
              const SizedBox(height: 20),
              SelectableText(
                message.isEmpty ? 'No details were provided.' : message,
                style: const TextStyle(
                  color: Color(0xFF334155),
                  fontSize: 13,
                  height: 1.6,
                ),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}
