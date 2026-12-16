import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/routes.dart';
import '../../services/auth_service.dart';
import '../../widgets/responsive_content.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();

  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _obscurePassword = true;
  bool _isSubmitting = false;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();

    super.dispose();
  }

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() {
      _isSubmitting = true;
    });

    try {
      await AuthService.loginStudent(
        identifier: _emailController.text,
        password: _passwordController.text,
      );

      if (!mounted) return;

      Navigator.pushNamedAndRemoveUntil(
        context,
        AppRoutes.main,
        (route) => false,
      );
    } on FirebaseAuthException catch (e) {
      String message =
          'Login failed. Please check your email or student ID and password.';

      if (e.code == 'student-not-found') {
        message = 'No student account found for this student ID.';
      } else if (e.code == 'student-email-missing') {
        message = 'This student profile is missing an email.';
      } else if (e.code == 'wrong-password' || e.code == 'invalid-credential') {
        message = 'Incorrect email/student ID or password.';
      } else if (e.code == 'user-not-found') {
        message = 'No account found for this email.';
      } else if (e.code == 'invalid-email') {
        message = 'Please enter a valid email or student ID.';
      } else if (e.code == 'too-many-requests') {
        message = 'Too many attempts. Please wait a moment and try again.';
      } else if (e.code == 'user-disabled') {
        message = 'This account has been disabled.';
      } else if (e.code == 'student-removed') {
        message = 'This account has been removed. Please contact the admin.';
      } else if (e.code == 'network-request-failed') {
        message = 'No internet connection. Check your Wi-Fi or mobile data and try again.';
      } else if (e.code == 'operation-not-allowed') {
        message =
            'Email/password login is disabled in Firebase. Enable Email/Password in Firebase Console > Authentication > Sign-in method.';
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message)),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Login error: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  /// Opens the app without an account, for visitors, parents, applicants
  /// and new students who don't have a student ID yet.
  Future<void> _continueAsGuest() async {
    setState(() {
      _isSubmitting = true;
    });

    try {
      await AuthService.continueAsGuest();

      if (!mounted) return;

      Navigator.pushNamedAndRemoveUntil(
        context,
        AppRoutes.main,
        (route) => false,
      );
    } on FirebaseAuthException catch (e) {
      String message = 'Could not continue as a guest. Please try again.';

      if (e.code == 'operation-not-allowed' ||
          e.code == 'admin-restricted-operation') {
        message =
            'Guest access is disabled in Firebase. Enable Anonymous in Firebase Console > Authentication > Sign-in method.';
      } else if (e.code == 'network-request-failed') {
        message = 'No internet connection. Check your Wi-Fi or mobile data and try again.';
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message)),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Guest login error: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  Future<void> _forgotPassword() async {
    final identifier = _emailController.text.trim();

    if (identifier.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter your email or student ID first.'),
        ),
      );
      return;
    }

    try {
      final email = await AuthService.resolveLoginEmail(identifier);
      await AuthService.resetPasswordForEmail(email);

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AuthService.isEmailIdentifier(identifier)
                ? 'Password reset email sent. Check your inbox.'
                : 'Password reset email sent to the email linked to this student ID.',
          ),
        ),
      );
    } on FirebaseAuthException catch (e) {
      String message = 'Unable to send password reset email.';

      if (e.code == 'student-not-found') {
        message = 'No student account found for this student ID.';
      } else if (e.code == 'student-email-missing') {
        message = 'This student profile is missing an email.';
      } else if (e.code == 'user-not-found') {
        message = 'No account is registered for this email.';
      } else if (e.code == 'invalid-email') {
        message = 'Please enter a valid email address.';
      } else if (e.code == 'network-request-failed') {
        message = 'No internet connection. Check your Wi-Fi or mobile data and try again.';
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message)),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Password reset error: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF9FAFC),

      body: SafeArea(
        child: ResponsiveContent(
          maxWidth: 480,
          child: Form(
          key: _formKey,

          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 21, vertical: 8),

            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,

              children: [
                // ==================================================
                // ASKUC LOGO
                // ==================================================
                const SizedBox(height: 58),

                Center(
                  child: Text(
                    'AskUC',
                    style: TextStyle(
                      color: Colors.blue.shade700,
                      fontSize: 30,
                      fontStyle: FontStyle.normal,
                      fontWeight: FontWeight.w500,
                      letterSpacing: -1,
                    ),
                  ),
                ),

                const SizedBox(height: 20),

                // ==================================================
                // WELCOME BACK
                // ==================================================
                const Center(
                  child: Text(
                    'Welcome Back',
                    style: TextStyle(
                      color: Color(0xFF111827),
                      fontSize: 21,
                      fontStyle: FontStyle.normal,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),

                const SizedBox(height: 5),

                // ==================================================
                // SUBTITLE
                // ==================================================
                const Center(
                  child: Text(
                    'Login to your student account',
                    style: TextStyle(
                      color: Color(0xFF8A969E),
                      fontSize: 12,
                      fontStyle: FontStyle.normal,
                    ),
                  ),
                ),

                const SizedBox(height: 45),

                // ==================================================
                // EMAIL OR STUDENT ID
                // ==================================================
                _fieldLabel('Email or Student ID'),

                const SizedBox(height: 7),

                TextFormField(
                  controller: _emailController,

                  // Plain text keyboard so both "name@uc.edu.ph" and a
                  // student ID are easy to type.
                  keyboardType: TextInputType.text,
                  textInputAction: TextInputAction.next,
                  autocorrect: false,
                  enableSuggestions: false,
                  autofillHints: const [
                    AutofillHints.email,
                    AutofillHints.username,
                  ],

                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF34454F),
                  ),

                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Please enter your email or student ID';
                    }

                    final trimmed = value.trim();
                    if (trimmed.contains('@')) {
                      return null;
                    }

                    if (trimmed.length < 3) {
                      return 'Please enter a valid email or student ID';
                    }

                    return null;
                  },

                  decoration: _inputDecoration(
                    hintText: 'Enter your email or student ID',
                    prefixIcon: const Icon(
                      Icons.person_outline,
                      size: 19,
                      color: Color(0xFF9AA6AE),
                    ),
                  ),
                ),

                const SizedBox(height: 12),

                // ==================================================
                // PASSWORD
                // ==================================================
                _fieldLabel('Password'),

                const SizedBox(height: 7),

                TextFormField(
                  controller: _passwordController,

                  obscureText: _obscurePassword,

                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF34454F),
                  ),

                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return 'Please enter your password';
                    }

                    return null;
                  },

                  decoration: _inputDecoration(
                    hintText: 'Enter your password',

                    prefixIcon: const Icon(
                      Icons.lock_outline,
                      size: 19,
                      color: Color(0xFF9AA6AE),
                    ),

                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscurePassword
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,

                        size: 19,

                        color: const Color(0xFF9AA6AE),
                      ),

                      onPressed: () {
                        setState(() {
                          _obscurePassword = !_obscurePassword;
                        });
                      },
                    ),
                  ),
                ),

                // ==================================================
                // FORGOT PASSWORD
                // ==================================================
                Align(
                  alignment: Alignment.centerRight,

                  child: TextButton(
                    onPressed: _forgotPassword,

                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.only(
                        top: 5,
                        bottom: 0,
                        left: 5,
                        right: 0,
                      ),

                      minimumSize: Size.zero,

                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),

                    child: const Text(
                      'Forgot Password?',
                      style: TextStyle(
                        color: Color(0xFF0866E8),
                        fontSize: 11,
                        fontStyle: FontStyle.normal,
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 12),

                // ==================================================
                // LOGIN BUTTON
                // ==================================================
                SizedBox(
                  width: double.infinity,
                  height: 46,

                  child: ElevatedButton(
                    onPressed: _isSubmitting ? null : _login,

                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0866E8),

                      foregroundColor: Colors.white,

                      elevation: 0,

                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),

                    child: _isSubmitting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                            ),
                          )
                        : const Text(
                            'LOGIN',
                            style: TextStyle(
                              fontSize: 12,
                              fontStyle: FontStyle.normal,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                  ),
                ),

                const SizedBox(height: 20),

                // ==================================================
                // REGISTER
                // ==================================================
                Center(
                  child: RichText(
                    text: TextSpan(
                      style: const TextStyle(
                        color: Color(0xFF8A969E),
                        fontSize: 11,
                        fontStyle: FontStyle.normal,
                      ),

                      children: [
                        const TextSpan(text: "Don't have an account? "),

                        WidgetSpan(
                          alignment: PlaceholderAlignment.middle,

                          child: GestureDetector(
                            onTap: () {
                              Navigator.pushNamed(context, AppRoutes.register);
                            },

                            child: const Text(
                              'Register',
                              style: TextStyle(
                                color: Color(0xFF0866E8),
                                fontSize: 11,
                                fontStyle: FontStyle.normal,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 22),

                // ==================================================
                // CONTINUE AS GUEST
                // ==================================================
                Row(
                  children: [
                    const Expanded(child: Divider(color: Color(0xFFDDE7EC))),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Text(
                        'or',
                        style: TextStyle(
                          color: Colors.blueGrey.shade300,
                          fontSize: 11,
                        ),
                      ),
                    ),
                    const Expanded(child: Divider(color: Color(0xFFDDE7EC))),
                  ],
                ),

                const SizedBox(height: 14),

                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: OutlinedButton.icon(
                    onPressed: _isSubmitting ? null : _continueAsGuest,
                    icon: const Icon(Icons.person_search_outlined, size: 18),
                    label: const Text(
                      'CONTINUE AS GUEST',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF0866E8),
                      backgroundColor: Colors.white,
                      side: const BorderSide(color: Color(0xFFD1E0E7)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 8),

                const Center(
                  child: Text(
                    'For visitors, parents and new students without a student ID',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Color(0xFF8A969E),
                      fontSize: 10,
                    ),
                  ),
                ),

                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
        ),
      ),
    );
  }

  // ================================================================
  // FIELD LABEL
  // ================================================================

  Widget _fieldLabel(String text) {
    return Text(
      text,
      style: const TextStyle(
        color: Color(0xFF34454F),
        fontSize: 11,
        fontStyle: FontStyle.normal,
        fontWeight: FontWeight.w600,
      ),
    );
  }

  // ================================================================
  // INPUT DECORATION
  // ================================================================

  InputDecoration _inputDecoration({
    required String hintText,
    Widget? prefixIcon,
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      hintText: hintText,

      prefixIcon: prefixIcon,

      hintStyle: const TextStyle(
        color: Color(0xFFAFBBC2),
        fontSize: 11,
        fontStyle: FontStyle.normal,
      ),

      suffixIcon: suffixIcon,

      filled: true,

      fillColor: Colors.white,

      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),

      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),

        borderSide: const BorderSide(color: Color(0xFFD1E0E7), width: 1),
      ),

      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),

        borderSide: const BorderSide(color: Color(0xFF0866E8), width: 1.2),
      ),

      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),

        borderSide: const BorderSide(color: Colors.redAccent, width: 1),
      ),

      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),

        borderSide: const BorderSide(color: Colors.redAccent, width: 1.2),
      ),
    );
  }
}
