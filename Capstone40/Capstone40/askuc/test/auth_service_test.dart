import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:askuc/features/announcements/announcements_screen.dart';
import 'package:askuc/services/auth_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AuthService', () {
    test('buildStudentProfile returns the expected Firestore document', () {
      final profile = AuthService.buildStudentProfile(
        firstName: 'Jane',
        lastName: 'Doe',
        studentId: '20240123',
        email: 'jane.doe@school.edu',
      );

      expect(profile['firstName'], 'Jane');
      expect(profile['lastName'], 'Doe');
      expect(profile['studentId'], '20240123');
      expect(profile['email'], 'jane.doe@school.edu');
      expect(profile['role'], 'student');
      expect(profile['createdAt'], isA<DateTime>());
      expect(profile['updatedAt'], isA<DateTime>());
    });

    test('student profile keeps a valid email and student ID', () {
      final profile = AuthService.buildStudentProfile(
        firstName: 'Jane',
        lastName: 'Doe',
        studentId: '20240123',
        email: 'jane.doe@school.edu',
      );

      expect(profile['email'], 'jane.doe@school.edu');
      expect(profile['studentId'], '20240123');
    });

    test('student profile can store a photo URL', () {
      final profile = AuthService.buildStudentProfile(
        firstName: 'Jane',
        lastName: 'Doe',
        studentId: '20240123',
        email: 'jane.doe@school.edu',
        photoUrl: 'https://example.com/avatar.jpg',
      );

      expect(profile['photoUrl'], 'https://example.com/avatar.jpg');
    });

    test('login identifiers are normalized for student ID or email input', () {
      expect(AuthService.normalizeLoginIdentifier(' 20240123 '), '20240123');
      expect(AuthService.normalizeLoginIdentifier(' Jane.Doe@School.edu '),
          'jane.doe@school.edu');
    });

    test('announcement data is mapped correctly from Firestore', () {
      final announcement = AnnouncementMapper.fromMap({
        'title': 'Campus Update',
        'message': 'Classes moved to Building B.',
        'createdAt': Timestamp.fromDate(DateTime(2026, 9, 21, 8, 30)),
      });

      expect(announcement['title'], 'Campus Update');
      expect(announcement['message'], 'Classes moved to Building B.');
      expect(announcement['time'], isA<String>());
    });

    test('an announcement keeps its type; an old one counts as enrollment', () {
      AnnouncementType typeOf(Object? saved) =>
          AnnouncementMapper.fromMap({'type': saved})['type'];

      expect(typeOf('enrollment'), AnnouncementType.enrollment);
      expect(typeOf('campus'), AnnouncementType.campus);
      expect(typeOf('system'), AnnouncementType.system);
      expect(typeOf(null), AnnouncementType.enrollment);
      expect(typeOf('something else'), AnnouncementType.enrollment);
    });
  });
}
