import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;

/// Who is using AskUC, chosen when registering, so the chatbot can answer
/// enrollment questions for that kind of student. Saved in the profile's
/// `userType` as [key].
enum UserType {
  continuing('continuing', 'Continuing student', studentIdRequired: true),
  newStudent('new', 'New student (freshman)'),
  transferee('transferee', 'Transferee'),
  shiftee('shiftee', 'Shiftee', studentIdRequired: true),
  crossEnrollee('cross_enrollee', 'Cross-enrollee'),
  guest('guest', 'Guest / visitor');

  const UserType(this.key, this.label, {this.studentIdRequired = false});

  final String key;
  final String label;

  /// Whether this kind of student already has a UC student ID.
  final bool studentIdRequired;

  /// What the chatbot is told about this user.
  String get description => switch (this) {
    continuing => 'a continuing (old) UC student enrolling again',
    newStudent => 'a new student (freshman) enrolling at UC for the first time',
    transferee => 'a transferee coming from another school',
    shiftee => 'a shiftee changing program within UC',
    crossEnrollee =>
      'a cross-enrollee taking subjects at UC from another school, or at '
          'another school from UC',
    guest => 'a guest (a visitor, parent or applicant) who is not enrolled',
  };

  static UserType? fromKey(Object? key) {
    for (final type in values) {
      if (type.key == key) return type;
    }
    return null;
  }
}

class AuthService {
  static const String studentsCollection = 'students';

  /// Whether the app is being used as a guest, without an account
  /// (Firebase anonymous sign-in).
  static bool get isGuest =>
      FirebaseAuth.instance.currentUser?.isAnonymous ?? false;

  /// Signs in as a guest, without an account, and records the visit for the
  /// admin dashboard. A guest already signed in on this device stays the
  /// same guest.
  static Future<void> continueAsGuest() async {
    if (kIsWeb) {
      await FirebaseAuth.instance.setPersistence(Persistence.NONE);
    }

    if (isGuest) {
      return;
    }

    final credential = await FirebaseAuth.instance.signInAnonymously();
    final uid = credential.user?.uid;
    if (uid == null) {
      return;
    }

    try {
      await FirebaseFirestore.instance.collection('guests').doc(uid).set({
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (error) {
      // Only the dashboard's guest count misses this visit.
      debugPrint('Could not record the guest visit: $error');
    }
  }

  static String? _typeUid;
  static UserType? _type;

  /// The signed-in user's [UserType]: [UserType.guest] for a guest, the type
  /// chosen at registration for an account, or null when the account has
  /// none (registered before user types existed) or nobody is signed in.
  static Future<UserType?> currentUserType() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return null;
    if (user.isAnonymous) return UserType.guest;
    if (_typeUid == user.uid) return _type;

    try {
      final profile = await FirebaseFirestore.instance
          .collection(studentsCollection)
          .doc(user.uid)
          .get();
      _type = UserType.fromKey(profile.data()?['userType']);
      _typeUid = user.uid;
    } catch (error) {
      debugPrint('Could not load the user type: $error');
      return null;
    }
    return _type;
  }

  static String normalizeLoginIdentifier(String value) {
    final trimmed = value.trim();
    if (trimmed.contains('@')) {
      return trimmed.toLowerCase();
    }
    return trimmed.replaceAll(RegExp(r'\s+'), '');
  }

  static bool isEmailIdentifier(String value) => value.trim().contains('@');

  /// Turns what the student typed (an email or a student ID) into the email
  /// their Firebase login uses. A student ID is looked up in their profile.
  static Future<String> resolveLoginEmail(String identifier) async {
    final normalized = normalizeLoginIdentifier(identifier);
    if (normalized.contains('@')) {
      return normalized;
    }

    final students = await FirebaseFirestore.instance
        .collection(studentsCollection)
        .where('studentId', isEqualTo: normalized)
        .limit(1)
        .get();

    if (students.docs.isEmpty) {
      throw FirebaseAuthException(
        code: 'student-not-found',
        message: 'No student account found for this ID.',
      );
    }

    final profile = students.docs.first.data();
    final profileEmail = (profile['email'] ?? '').toString().trim().toLowerCase();

    if (profileEmail.isEmpty) {
      throw FirebaseAuthException(
        code: 'student-email-missing',
        message: 'This student profile does not have an email address.',
      );
    }

    return profileEmail;
  }

  /// Signs in with an email or a student ID ([identifier]) and a password.
  static Future<UserCredential> loginStudent({
    required String identifier,
    required String password,
  }) async {
    // setPersistence() is web-only; it throws UnimplementedError on Android/iOS.
    if (kIsWeb) {
      await FirebaseAuth.instance.setPersistence(Persistence.NONE);
    }

    final email = await resolveLoginEmail(identifier);
    final userCredential = await FirebaseAuth.instance.signInWithEmailAndPassword(
      email: email,
      password: password,
    );
    await _requireStudentProfile(userCredential.user);

    return userCredential;
  }

  // Deleting a student in the admin panel removes their profile, but only a
  // server can delete their Firebase login, so a login with no profile is
  // treated as a removed account.
  static Future<void> _requireStudentProfile(User? user) async {
    if (user == null) {
      return;
    }

    final students = FirebaseFirestore.instance.collection(studentsCollection);
    final profile = await students.doc(user.uid).get();
    if (profile.exists) {
      return;
    }

    // Older profiles may not use the UID as their document ID.
    final email = (user.email ?? '').trim().toLowerCase();
    if (email.isNotEmpty) {
      final byEmail = await students
          .where('email', isEqualTo: email)
          .limit(1)
          .get();
      if (byEmail.docs.isNotEmpty) {
        return;
      }
    }

    await FirebaseAuth.instance.signOut();
    throw FirebaseAuthException(
      code: 'student-removed',
      message: 'This student account has been removed.',
    );
  }

  static Map<String, dynamic> buildStudentProfile({
    required String firstName,
    required String lastName,
    required String studentId,
    required String email,
    UserType? userType,
    String? photoUrl,
  }) {
    final now = DateTime.now();

    return {
      'firstName': firstName.trim(),
      'lastName': lastName.trim(),
      'studentId': studentId.trim(),
      'email': email.trim().toLowerCase(),
      'photoUrl': (photoUrl ?? '').trim(),
      if (userType != null) 'userType': userType.key,
      'role': 'student',
      'createdAt': now,
      'updatedAt': now,
    };
  }

  static Future<void> resetPasswordForEmail(String email) async {
    final trimmedEmail = email.trim().toLowerCase();
    await FirebaseAuth.instance.sendPasswordResetEmail(email: trimmedEmail);
  }

  static Future<UserCredential> registerStudent({
    required String firstName,
    required String lastName,
    required String studentId,
    required String email,
    required String password,
    required UserType userType,
  }) async {
    final trimmedEmail = email.trim().toLowerCase();

    if (kIsWeb) {
      await FirebaseAuth.instance.setPersistence(Persistence.NONE);
    }

    final userCredential = await FirebaseAuth.instance
        .createUserWithEmailAndPassword(
          email: trimmedEmail,
          password: password,
        );

    final uid = userCredential.user?.uid;
    if (uid == null) {
      throw Exception('User account was created without a UID.');
    }

    final studentData = buildStudentProfile(
      firstName: firstName,
      lastName: lastName,
      studentId: studentId,
      email: trimmedEmail,
      userType: userType,
    );

    await FirebaseFirestore.instance
        .collection(studentsCollection)
        .doc(uid)
        .set(studentData, SetOptions(merge: true));
    _typeUid = uid;
    _type = userType;

    return userCredential;
  }

  static Future<Map<String, String>> getCurrentStudentProfile() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      return {
        'firstName': 'Student',
        'lastName': 'User',
        'studentId': 'N/A',
        'email': 'Not signed in',
        'photoUrl': '',
        'userType': '',
      };
    }

    if (user.isAnonymous) {
      return {
        'firstName': 'Guest',
        'lastName': '',
        'studentId': 'N/A',
        'email': 'Using AskUC without an account',
        'photoUrl': '',
        'userType': UserType.guest.label,
      };
    }

    try {
      final doc = await FirebaseFirestore.instance
          .collection(studentsCollection)
          .doc(user.uid)
          .get();

      final data = doc.data() ?? {};
      final firstName = (data['firstName'] ?? '').toString().trim();
      final lastName = (data['lastName'] ?? '').toString().trim();
      final studentId = (data['studentId'] ?? '').toString().trim();
      final email = (data['email'] ?? user.email ?? '').toString().trim();
      final photoUrl = (data['photoUrl'] ?? '').toString().trim();
      final userType = UserType.fromKey(data['userType'])?.label ?? '';

      if (doc.exists) {
        return {
          'firstName': firstName.isNotEmpty ? firstName : 'Student',
          'lastName': lastName.isNotEmpty ? lastName : 'User',
          'studentId': studentId.isNotEmpty ? studentId : 'N/A',
          'email': email.isNotEmpty ? email : 'Not available',
          'photoUrl': photoUrl,
          'userType': userType,
        };
      }

      final byEmailQuery = await FirebaseFirestore.instance
          .collection(studentsCollection)
          .where('email', isEqualTo: email)
          .limit(1)
          .get();

      if (byEmailQuery.docs.isNotEmpty) {
        final record = byEmailQuery.docs.first.data();
        final matchedFirstName = (record['firstName'] ?? '').toString().trim();
        final matchedLastName = (record['lastName'] ?? '').toString().trim();
        final matchedStudentId = (record['studentId'] ?? '').toString().trim();
        final matchedEmail = (record['email'] ?? email).toString().trim();
        final matchedPhotoUrl = (record['photoUrl'] ?? '').toString().trim();

        return {
          'firstName': matchedFirstName.isNotEmpty ? matchedFirstName : 'Student',
          'lastName': matchedLastName.isNotEmpty ? matchedLastName : 'User',
          'studentId': matchedStudentId.isNotEmpty ? matchedStudentId : 'N/A',
          'email': matchedEmail.isNotEmpty ? matchedEmail : 'Not available',
          'photoUrl': matchedPhotoUrl,
          'userType': UserType.fromKey(record['userType'])?.label ?? '',
        };
      }

      return {
        'firstName': firstName.isNotEmpty ? firstName : 'Student',
        'lastName': lastName.isNotEmpty ? lastName : 'User',
        'studentId': studentId.isNotEmpty ? studentId : 'N/A',
        'email': email.isNotEmpty ? email : 'Not available',
        'photoUrl': photoUrl,
      };
    } catch (_) {
      return {
        'firstName': 'Student',
        'lastName': 'User',
        'studentId': 'N/A',
        'email': 'Not available',
        'photoUrl': '',
      };
    }
  }

  static Future<void> updateStudentPhotoUrl(String photoUrl) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw FirebaseAuthException(
        code: 'not-signed-in',
        message: 'A student must be signed in to update the profile image.',
      );
    }

    await FirebaseFirestore.instance
        .collection(studentsCollection)
        .doc(user.uid)
        .set(
          {
            'photoUrl': photoUrl.trim(),
            'updatedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );
  }
}
