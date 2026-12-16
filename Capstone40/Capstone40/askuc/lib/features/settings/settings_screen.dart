import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/routes.dart';
import '../../services/auth_service.dart';
import '../../widgets/responsive_content.dart';
import '../profile/profile_image_picker.dart';
import '../profile/profile_screen.dart';
import '../auth/change_password_screen.dart';
import '../feedback/feedback_screen.dart';
import 'notification_sound_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  Future<Map<String, String>> _loadProfileForUser(User? user) async {
    if (user == null) {
      return await AuthService.getCurrentStudentProfile();
    }

    return await AuthService.getCurrentStudentProfile();
  }

  // ================================================================
  // LOGOUT DIALOG
  // ================================================================

  void _showLogoutDialog(BuildContext context) {
    final guest = AuthService.isGuest;
    showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.35),
      builder: (dialogContext) {
        return Dialog(
          backgroundColor: Colors.white,
          elevation: 0,
          constraints: const BoxConstraints(maxWidth: 480),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF0F0),
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: const Icon(
                    Icons.logout_outlined,
                    color: Color(0xFFE53935),
                    size: 25,
                  ),
                ),

                const SizedBox(height: 14),

                Text(
                  guest ? 'Exit Guest Mode' : 'Log Out',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xFF20262D),
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),

                const SizedBox(height: 7),

                Text(
                  guest
                      ? 'Go back to the login screen? You can log in, register '
                            'or continue as a guest again.'
                      : 'Are you sure you want to log out of your AskUC account?',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xFF8A969E),
                    fontSize: 11,
                    height: 1.4,
                  ),
                ),

                const SizedBox(height: 20),

                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          Navigator.pop(dialogContext);
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF34454F),
                          backgroundColor: Colors.white,
                          side: const BorderSide(color: Color(0xFFDDE7EC)),
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(11),
                          ),
                        ),
                        child: const Text(
                          'Cancel',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(width: 10),

                    Expanded(
                      child: ElevatedButton(
                        onPressed: () async {
                          Navigator.pop(dialogContext);

                          await FirebaseAuth.instance.signOut();

                          if (!context.mounted) return;

                          Navigator.pushNamedAndRemoveUntil(
                            context,
                            AppRoutes.login,
                            (route) => false,
                          );
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0866E8),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(11),
                          ),
                        ),
                        child: Text(
                          guest ? 'Exit' : 'Log Out',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),

      body: ResponsiveContent(
        maxWidth: 1000,
        child: SafeArea(
          child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 25),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ====================================================
              // HEADER
              // ====================================================
              const Text(
                'Settings',
                style: TextStyle(
                  color: Color(0xFF20262D),
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                ),
              ),

              const SizedBox(height: 4),

              const Text(
                'Manage your AskUC account and preferences',
                style: TextStyle(color: Color(0xFF8A969E), fontSize: 10),
              ),

              const SizedBox(height: 20),

              // ====================================================
              // STUDENT ACCOUNT
              // ====================================================
              StreamBuilder<User?>(
                stream: FirebaseAuth.instance.authStateChanges(),
                builder: (context, authSnapshot) {
                  final user = authSnapshot.data;

                  return FutureBuilder<Map<String, String>>(
                    future: _loadProfileForUser(user),
                    builder: (context, snapshot) {
                      final profile =
                          snapshot.data ??
                          {
                            'firstName': 'Student',
                            'lastName': 'User',
                            'studentId': 'N/A',
                            'email': 'Loading...',
                          };

                      return _accountCard(
                        guest: user?.isAnonymous ?? false,
                        firstName: profile['firstName'] ?? 'Student',
                        lastName: profile['lastName'] ?? 'User',
                        studentId: profile['studentId'] ?? 'N/A',
                        email: profile['email'] ?? 'Not available',
                        photoUrl: profile['photoUrl'] ?? '',
                        userType: profile['userType'] ?? '',
                      );
                    },
                  );
                },
              ),

              const SizedBox(height: 20),

              // ====================================================
              // ACCOUNT
              // ====================================================
              const Text(
                'Account',
                style: TextStyle(
                  color: Color(0xFF8A969E),
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),

              const SizedBox(height: 10),

              // ====================================================
              // PROFILE
              // ====================================================
              // A guest has no profile or password; they can make an
              // account instead.
              if (AuthService.isGuest)
                _settingsGroup(
                  children: [
                    _settingsCard(
                      icon: Icons.person_add_alt_outlined,
                      title: 'Create an account',
                      subtitle:
                          'Register to save your profile and get answers for '
                          'your student type',
                      onTap: () {
                        Navigator.pushNamed(context, AppRoutes.register);
                      },
                    ),
                  ],
                )
              else
                _settingsGroup(
                  children: [
                    _settingsCard(
                      icon: Icons.person_outline,
                      title: 'Profile',
                      subtitle: 'View and update your profile',
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => const ProfileScreen(),
                          ),
                        );
                      },
                    ),
                    _settingsCard(
                      icon: Icons.lock_outline,
                      title: 'Password',
                      subtitle: 'Change your account password',
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => const ChangePasswordScreen(),
                          ),
                        );
                      },
                    ),
                  ],
                ),

              const SizedBox(height: 20),

              // ====================================================
              // PREFERENCES
              // ====================================================
              const Text(
                'Preferences',
                style: TextStyle(
                  color: Color(0xFF8A969E),
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),

              const SizedBox(height: 10),

              // ====================================================
              // NOTIFICATIONS
              // ====================================================
              _settingsGroup(
                children: [
                  _settingsCard(
                    icon: Icons.notifications_outlined,
                    title: 'Notifications and Sound',
                    subtitle: 'Announcement alerts, sound and vibration',
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const NotificationSoundScreen(),
                        ),
                      );
                    },
                  ),
                  _settingsCard(
                    icon: Icons.rate_review_outlined,
                    title: 'Feedback & Rating',
                    subtitle: 'Rate AskUC and share your feedback anonymously',
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const FeedbackScreen(),
                        ),
                      );
                    },
                  ),
                  _settingsCard(
                    icon: Icons.info_outline,
                    title: 'About AskUC',
                    subtitle: 'Learn more about the application',
                    onTap: () {
                      _showAboutDialog(context);
                    },
                  ),
                ],
              ),

              const SizedBox(height: 24),

              // ====================================================
              // LOG OUT
              // ====================================================
              _logoutCard(context),
            ],
          ),
        ),
      ),
      ),
    );
  }

  // ================================================================
  // STUDENT ACCOUNT CARD
  // ================================================================

  Widget _accountCard({
    required bool guest,
    required String firstName,
    required String lastName,
    required String studentId,
    required String email,
    required String photoUrl,
    required String userType,
  }) {
    final fullName = '$firstName $lastName'.trim();
    final details = guest
        ? 'Guest mode'
        : [
            if (userType.isNotEmpty) userType,
            studentId == 'N/A' ? 'No student ID yet' : 'Student ID: $studentId',
          ].join(' · ');

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: const Color(0xFFDDE7EC)),
      ),
      child: Row(
        children: [
          // A guest has no profile to keep a picture in.
          if (guest)
            Container(
              width: 52,
              height: 52,
              decoration: const BoxDecoration(
                color: Color(0xFFEAF3FC),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.person_outline,
                color: Color(0xFF0866E8),
                size: 26,
              ),
            )
          else
            ProfileImagePicker(
              photoUrl: photoUrl,
              onUpdated: () {
                setState(() {});
              },
            ),

          const SizedBox(width: 13),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  fullName.isNotEmpty ? fullName : 'Student User',
                  style: const TextStyle(
                    color: Color(0xFF20262D),
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),

                const SizedBox(height: 2),

                Text(
                  email,
                  style: const TextStyle(
                    color: Color(0xFF8A969E),
                    fontSize: 10,
                  ),
                ),

                const SizedBox(height: 2),

                Text(
                  details,
                  style: const TextStyle(
                    color: Color(0xFF8A969E),
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ================================================================
  // SETTINGS CARD
  // ================================================================

  Widget _settingsGroup({required List<Widget> children}) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: Column(mainAxisSize: MainAxisSize.min, children: children),
    );
  }

  Widget _settingsCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(icon, color: const Color(0xFFA3A3A3), size: 20),
            const SizedBox(width: 16),

            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: Color(0xFF20262D),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),

                  const SizedBox(height: 3),

                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: Color(0xFF8A969E),
                      fontSize: 9,
                    ),
                  ),
                ],
              ),
            ),

            const Icon(Icons.chevron_right, color: Color(0xFFA3A3A3), size: 20),
          ],
        ),
      ),
    );
  }

  // ================================================================
  // LOGOUT CARD
  // ================================================================

  Widget _logoutCard(BuildContext context) {
    return InkWell(
      onTap: () {
        _showLogoutDialog(context);
      },
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFDDE7EC)),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: const Color(0xFFFFF0F0),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.logout_outlined,
                color: Color(0xFFE53935),
                size: 19,
              ),
            ),

            const SizedBox(width: 12),

            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    AuthService.isGuest ? 'Exit Guest Mode' : 'Log Out',
                    style: const TextStyle(
                      color: Color(0xFF20262D),
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),

                  const SizedBox(height: 2),

                  Text(
                    AuthService.isGuest
                        ? 'Go back to the login screen'
                        : 'Sign out of your AskUC account',
                    style: const TextStyle(
                      color: Color(0xFF8A969E),
                      fontSize: 9,
                    ),
                  ),
                ],
              ),
            ),

            const Icon(Icons.chevron_right, color: Color(0xFF8A969E), size: 19),
          ],
        ),
      ),
    );
  }

  // ================================================================
  // ABOUT DIALOG
  // ================================================================

  void _showAboutDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          title: const Text(
            'About AskUC',
            style: TextStyle(
              color: Color(0xFF20262D),
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          content: const Text(
            'AskUC is a smart campus assistant designed '
            'to help students access university information, '
            'announcements, and campus navigation.',
            style: TextStyle(
              color: Color(0xFF8A969E),
              fontSize: 12,
              height: 1.5,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext);
              },
              child: const Text(
                'Close',
                style: TextStyle(color: Color(0xFF0866E8), fontSize: 11),
              ),
            ),
          ],
        );
      },
    );
  }
}
