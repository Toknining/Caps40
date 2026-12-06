import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_ai/firebase_ai.dart';
import 'package:flutter/foundation.dart';

import 'auth_service.dart';
import 'campus_places.dart';

/// AI Response Generation for the AskUC chatbot.
///
/// Answers with Gemini through Firebase AI Logic (the free Gemini Developer
/// API). The API key stays in the Firebase project, not in the app.
///
/// Every answer is grounded on AskUC's own data: the FAQs admins manage, the
/// latest announcements, and the places on the campus map. Gemini is told to
/// answer only from that, and to say when it does not know instead of
/// guessing.
class AskUCAssistant {
  /// The Gemini model used. Change this if Google retires it.
  static const model = 'gemini-3.1-flash-lite';

  /// How long the FAQs and announcements are reused before being read again,
  /// so admin changes reach an open chat without a read on every message.
  static const _contextTtl = Duration(minutes: 5);

  /// Messages remembered for follow-up questions (a question and its answer
  /// count as two).
  static const _maxHistory = 12;


  final _history = <Content>[];
  String? _context;
  DateTime? _contextLoadedAt;

  /// The answer to [question], with [place] set to the campus place's exact
  /// name when the student asked where a place is or how to get there.
  /// Null when Gemini can't be reached (no internet, AI Logic not enabled in
  /// the Firebase console, or the free quota is used up), so the chat can
  /// fall back to its rule-based answers.
  Future<({String text, String? place})?> reply(String question) async {
    try {
      final gemini = FirebaseAI.googleAI().generativeModel(
        model: model,
        systemInstruction: Content.system(await _instructions()),
        generationConfig: GenerationConfig(
          temperature: 0.3,
          // Room for a full list of enrollment steps in Cebuano or Tagalog,
          // which take more tokens than English. Short answers use far less.
          maxOutputTokens: 1000,
        ),
      );
      final chat = gemini.startChat(history: _history.toList());
      final response = await chat.sendMessage(Content.text(question));
      final raw = response.text ?? '';
      final place = _placeTag
          .firstMatch(raw)
          ?.group(1)
          ?.replaceAll(RegExp(r'[*_`]'), '')
          .trim();
      final answer = _plainText(raw.replaceAll(_placeTag, ''));
      if (answer.isEmpty) {
        return null;
      }

      _history
        ..clear()
        ..addAll(chat.history);
      if (_history.length > _maxHistory) {
        _history.removeRange(0, _history.length - _maxHistory);
      }
      return (
        text: answer,
        place: place == null || place.isEmpty ? null : place,
      );
    } catch (error) {
      debugPrint('AskUC AI unavailable: $error');
      return null;
    }
  }

  Future<String> _instructions() async {
    final loadedAt = _contextLoadedAt;
    if (_context == null ||
        loadedAt == null ||
        DateTime.now().difference(loadedAt) > _contextTtl) {
      final parts = await Future.wait([_loadFaqs(), _loadAnnouncements()]);
      _context = parts.join('\n\n');
      _contextLoadedAt = DateTime.now();
    }

    return '''
You are AskUC Assistant, the campus helper inside the AskUC app for UC students.

Rules:
- Only answer questions about the university and campus life: locations, offices, facilities, announcements, school services and procedures. For anything else (homework, coding, general trivia), politely say in one sentence that you only help with campus questions.
- Use only the AskUC information below. If the answer is not there, say you don't have that information yet and suggest asking the right office or checking Announcements. Never make up office hours, fees, phone numbers, names, dates or room locations.
- For "where is" or "how do I get to" questions, give the building and floor from the campus places list in one or two sentences. Don't tell the student to open the map and don't ask where they are: the app asks that next and generates the route. Then add a last line exactly like "PLACE: <name>", with the place's exact name from the list. Only places in that list are on the map; if it isn't there, say so and leave out the PLACE line.
- Enrollment depends on the student type: new student (first time at UC), transferee (coming from another school), shiftee (changing program within UC), cross-enrollee (taking subjects at UC from another school, or at another school from UC), or guest (not enrolling: a visitor, parent or applicant asking for information). When the student asks how to enroll, or about enrollment steps or requirements, and their type is not given under ABOUT THIS USER and they have not said it in this message or earlier in the conversation, don't list the steps for every type: ask in one short sentence which one they are, naming the five types. Once you know their type, give only that type's steps and requirements, in order, naming the office for each step. If the information below doesn't cover their type, say so and suggest the College Registrar. Enrollment questions that don't depend on the type (where an office is, the enrollment schedule, where to pay) are answered directly without asking.
- Reply in the language the student uses: English, Tagalog, or Cebuano (Bisaya). Mixed languages are fine.
- Keep replies short for a phone screen: 1 to 4 sentences, or a short list using "•". Plain text only: no Markdown, asterisks or headings.

${await _aboutUser()}

$_context

${await _loadPlaces()}''';
  }

  /// Who the chatbot is talking to, from the type they chose when
  /// registering, or a guest. Accounts without a type get nothing, so the
  /// chatbot asks.
  static Future<String> _aboutUser() async {
    final type = await AuthService.currentUserType();
    return switch (type) {
      null => 'ABOUT THIS USER: not known.',
      UserType.guest =>
        'ABOUT THIS USER: ${type.description}, using AskUC without an '
            'account. For enrollment questions, ask which type they would '
            'enroll as (new student, transferee, shiftee or cross-enrollee).',
      _ =>
        'ABOUT THIS USER: ${type.description}. Answer enrollment questions '
            "for this type without asking; if they say they're a different "
            'type, follow what they say.',
    };
  }

  static Future<String> _loadFaqs() async {
    try {
      final snapshot = await FirebaseFirestore.instance.collection('faqs').get();
      final faqs = [
        for (final doc in snapshot.docs)
          if (doc.data() case {
            'question': final String question,
            'answer': final String answer,
          } when answer.trim().isNotEmpty)
            'Q: ${question.trim()}\nA: ${answer.trim()}',
      ];
      return 'FAQS (written by the AskUC admins; prefer these answers):\n'
          '${faqs.isEmpty ? 'None yet.' : faqs.join('\n\n')}';
    } catch (error) {
      debugPrint('AskUC AI could not load FAQs: $error');
      return 'FAQS: unavailable right now.';
    }
  }

  static Future<String> _loadAnnouncements() async {
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('announcements')
          .orderBy('createdAt', descending: true)
          .limit(5)
          .get();
      final announcements = [
        for (final doc in snapshot.docs) _describeAnnouncement(doc.data()),
      ];
      return 'LATEST ANNOUNCEMENTS (newest first):\n'
          '${announcements.isEmpty ? 'None yet.' : announcements.join('\n')}';
    } catch (error) {
      debugPrint('AskUC AI could not load announcements: $error');
      return 'LATEST ANNOUNCEMENTS: unavailable right now.';
    }
  }

  /// The map's places, under the names admins gave them (the old name
  /// listed as another name), so Gemini's PLACE line matches the map.
  static Future<String> _loadPlaces() async {
    // Corridor points aren't places a student would ask about, and
    // CampusPlaces leaves them out.
    final places = (await CampusPlaces.current()).places;
    if (places.isEmpty) {
      return 'CAMPUS PLACES ON THE MAP: unavailable right now.';
    }
    return 'CAMPUS PLACES ON THE MAP:\n'
        '${places.map(_describePlace).join('\n')}';
  }

  static String _describeAnnouncement(Map<String, dynamic> data) {
    final createdAt = data['createdAt'];
    final date = createdAt is Timestamp
        ? createdAt.toDate().toIso8601String().substring(0, 10)
        : 'undated';
    return '- ${data['title'] ?? 'Announcement'} ($date): '
        '${data['message'] ?? ''}';
  }

  static String _describePlace(CampusPlace place) {
    final aliases = place.aliases.join(', ');
    final alsoCalled = aliases.isEmpty ? '' : '; also called $aliases';
    return '- ${place.name}: ${place.building}, floor ${place.floor} '
        '(${place.kind}$alsoCalled)';
  }


  /// The `PLACE: <name>` line Gemini ends a where-is answer with.
  static final _placeTag = RegExp(
    r'^\W*PLACE\W*:\s*(.+?)\s*$',
    multiLine: true,
    caseSensitive: false,
  );

  /// Chat bubbles show plain text, so drop any Markdown Gemini adds anyway.
  static String _plainText(String text) => text
      .replaceAll(RegExp(r'\*\*|__|`'), '')
      .replaceAll(RegExp(r'^#+\s*', multiLine: true), '')
      .replaceAll(RegExp(r'^\s*[*-]\s+', multiLine: true), '• ')
      .trim();
}
