import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/routes.dart';
import '../../services/askuc_assistant.dart';
import '../../services/auth_service.dart';
import '../../services/campus_places.dart';
import '../../widgets/tilted_campus_map.dart' show floorName;
import '../navigation/route_request.dart';
import '../../widgets/askuc_bot_icon.dart';
import '../../widgets/responsive_content.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key}) : onClose = null, onNavigate = null;

  // Shows the chat as a floating window instead of a full page. Closing it
  // calls [onClose] instead of popping the route, and a recommendation
  // button calls [onNavigate] instead of opening the screen on top.
  const ChatScreen.floating({
    super.key,
    required this.onClose,
    this.onNavigate,
  });

  final VoidCallback? onClose;
  final ValueChanged<ChatDestination>? onNavigate;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _messageController = TextEditingController();

  final ScrollController _scrollController = ScrollController();

  late final FocusNode _messageFocus = FocusNode(onKeyEvent: _onMessageKey);

  final List<_ChatMessage> _messages = [
    _ChatMessage(
      text:
          "I'm AskUC Assistant. "
          "How can I help you today?",
      isUser: false,
      time: '',
    ),
  ];

  double _dragDistance = 0;

  bool _isTyping = false;
  final _assistant = AskUCAssistant();
  Future<List<String>>? _blockedWordsFuture;
  DateTime? _blockedWordsCachedAt;

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose();
    _messageFocus.dispose();

    super.dispose();
  }

  // ================================================================
  // KEYBOARD: Enter sends, Shift+Enter starts a new line
  // ================================================================

  // A phone keyboard's send button already sends through onSubmitted. On a
  // PC keyboard, Enter in a box of several lines would only start a new
  // line, so it is caught here and sends the message instead.
  KeyEventResult _onMessageKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    final isEnter =
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter;
    if (!isEnter || HardwareKeyboard.instance.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    // Enter that confirms a word being composed (some language keyboards
    // do this) belongs to the keyboard, not to sending.
    if (_messageController.value.composing.isValid) {
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent) {
      unawaited(_sendFromKeyboard());
    }
    // Held-down repeats and the key's release are kept too, so they can't
    // add stray new lines.
    return KeyEventResult.handled;
  }

  // The box is turned off while the reply is on its way, which takes the
  // cursor out of it. It goes back afterwards, so the next question can be
  // typed without clicking the box again.
  Future<void> _sendFromKeyboard() async {
    await _sendMessage();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _isTyping) {
        return;
      }
      // Not when sending opened another screen on top, such as the map.
      if (ModalRoute.of(context)?.isCurrent == false) {
        return;
      }
      _messageFocus.requestFocus();
    });
  }

  // ================================================================
  // SEND MESSAGE
  // ================================================================

  Future<void> _sendMessage() async {
    final message = _messageController.text.trim();

    if (message.isEmpty || _isTyping) {
      return;
    }

    setState(() => _isTyping = true);

    try {
      final blockedWord = await _findBlockedWord(message);
      if (!mounted) {
        return;
      }

      if (blockedWord != null) {
        setState(() {
          _isTyping = false;
          _messageController.clear();
          _messages.add(
            _ChatMessage(
              text:
                  'I can’t help with a message containing a blocked word or phrase. '
                  'Please rephrase your question.',
              isUser: false,
              time: _currentTime(),
            ),
          );
        });
        _scrollToBottom();
        return;
      }
    } catch (error) {
      debugPrint('Failed to check blocked words: $error');
      if (!mounted) {
        return;
      }

      setState(() => _isTyping = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Unable to check the word filter. Your message was not sent.',
          ),
        ),
      );
      return;
    }

    setState(() {
      _messages.add(
        _ChatMessage(text: message, isUser: true, time: _currentTime()),
      );

      _messageController.clear();
    });

    final goingTo = _askingStartFor;

    // An answer to "Where are you right now?" (e.g. "GATE 2") isn't a
    // question, so it stays out of the admin's Inquiry Monitoring.
    if (goingTo == null || _isNewQuestion(message)) {
      unawaited(_recordChatbotQuery(message));
    }

    _scrollToBottom();

    // --------------------------------------------------------------
    // DESTINATION FLOW: the chatbot asked where the student is. A place
    // in the reply is the starting point, and the route is generated.
    // A new question instead goes on to a normal answer.
    // --------------------------------------------------------------

    if (goingTo != null && !_isNewQuestion(message)) {
      final from = (await CampusPlaces.current()).find(message);
      if (!mounted) {
        return;
      }
      if (from != null && from.linked) {
        _routeFromChat(from, goingTo);
      } else {
        final choices = await _startChoices(goingTo);
        if (!mounted) {
          return;
        }
        setState(() {
          _isTyping = false;
          _messages.add(
            _ChatMessage(
              text: switch (_askLanguage) {
                'Cebuano' =>
                  'Wala nako makit-an kana sa mapa. I-type ang duol nga '
                      'room, opisina o gate, o pili sa ubos.',
                'Tagalog' =>
                  'Hindi ko iyan makita sa mapa. I-type ang malapit na '
                      'room, opisina o gate, o pumili sa ibaba.',
                _ =>
                  "I couldn't find that place on the map. Type a room, "
                      'office or gate near you, or pick one below.',
              },
              isUser: false,
              time: _currentTime(),
              choices: choices,
            ),
          );
        });
        _scrollToBottom();
      }
      return;
    }
    _askingStartFor = null;

    // --------------------------------------------------------------
    // RESPONSE: Gemini first. If it can't be reached, the closest FAQ,
    // then the rule-based reply.
    // --------------------------------------------------------------

    final language = _recognizeLanguage(message);
    final reply = await _assistant.reply(message);
    final destination = await _destinationIn(message, reply?.place);
    final answer =
        reply?.text ??
        (destination != null
            ? _whereIs(destination, language)
            : await _findKnowledgeBaseAnswer(message) ??
                  _getDemoResponse(message));
    if (!mounted) {
      return;
    }

    if (destination != null) {
      _askLanguage = language; // the chips below speak it too
    }
    final choices = destination == null
        ? const <_ChatChoice>[]
        : await _startChoices(destination);
    if (!mounted) {
      return;
    }

    setState(() {
      _isTyping = false;

      _messages.add(
        _ChatMessage(
          text: answer,
          isUser: false,
          time: _currentTime(),
          // Asking where the student is replaces the Open Campus Map button.
          recommendation: destination != null
              ? null
              : _recommendationForIntent(_recognizeIntent(message), language),
        ),
      );

      if (destination != null) {
        _askingStartFor = destination;
        _askLanguage = language;
        _messages.add(
          _ChatMessage(
            text: switch (language) {
              'Cebuano' =>
                'Asa ka karon? I-type ang duol nga room, opisina o gate, o '
                    'pili sa ubos, ug himoon nako ang ruta paingon sa '
                    '${destination.name}.',
              'Tagalog' =>
                'Nasaan ka ngayon? I-type ang malapit na room, opisina o '
                    'gate, o pumili sa ibaba, at gagawin ko ang ruta papunta '
                    'sa ${destination.name}.',
              _ =>
                "Where are you right now? Type a room, office or gate near "
                    "you, or pick one below, and I'll generate the route to "
                    '${destination.name}.',
            },
            isUser: false,
            time: _currentTime(),
            choices: choices,
          ),
        );
      }
    });

    _scrollToBottom();
  }

  // ================================================================
  // DESTINATION FLOW
  // ================================================================

  /// The place the chatbot asked "Where are you right now?" for; the
  /// student's next reply is taken as their starting point.
  CampusPlace? _askingStartFor;

  /// The language the question was asked in, for the follow-ups.
  String _askLanguage = 'English';

  /// Words that ask where a place is or how to get there.
  static final _directionWords = RegExp(
    r"\b(where|where's|wheres|saan|nasaan|asa|asang|asaa|location|locate|"
    r'find|directions?|route|papunta|pumunta|paingon|adto|pag-adto|'
    r'how (do|can) i (get|go)|how to (get|go)|way to|get to|go to)\b',
    caseSensitive: false,
  );

  /// While waiting for the starting point, a question ("where is the
  /// cashier?") is a new question, not an answer.
  bool _isNewQuestion(String message) =>
      message.contains('?') || _directionWords.hasMatch(message);

  /// The place [message] asks the way to: the one Gemini named, or, when
  /// Gemini couldn't answer, a place named in a where-is question. Only a
  /// place a walkway reaches can have a route.
  Future<CampusPlace?> _destinationIn(String message, String? named) async {
    final places = await CampusPlaces.current();
    final place = named != null
        ? places.named(named)
        : _directionWords.hasMatch(message)
        ? places.find(message)
        : null;
    return place != null && place.linked ? place : null;
  }

  /// "Cashier is in Main Building, Floor 1.", for when Gemini can't answer.
  String _whereIs(CampusPlace place, String language) {
    final where = [
      if (place.building.trim().isNotEmpty) place.building.trim(),
      floorName(place.floor),
    ].join(', ');
    return switch (language) {
      'Cebuano' => 'Ang ${place.name} anaa sa $where.',
      'Tagalog' => 'Ang ${place.name} ay nasa $where.',
      _ => '${place.name} is in $where.',
    };
  }

  /// Starting points to tap: the gates students come in by, and choosing on
  /// the map.
  Future<List<_ChatChoice>> _startChoices(CampusPlace destination) async {
    final places = await CampusPlaces.current();
    final gates = [
      for (final name in ['GATE 2', 'GATE 3', 'GATE 4'])
        if (places.named(name) case final gate?
            when gate.linked && gate.id != destination.id)
          gate,
    ];
    return [
      for (final gate in gates)
        _ChatChoice(
          label: gate.name,
          onTap: () => _sendQuickQuestion(gate.name),
        ),
      _ChatChoice(
        label: switch (_askLanguage) {
          'Cebuano' => 'Pili sa mapa',
          'Tagalog' => 'Pumili sa mapa',
          _ => 'Choose on the map',
        },
        icon: Icons.map_outlined,
        onTap: () {
          _askingStartFor = null;
          _openRoute(RouteRequest(toId: destination.id));
        },
      ),
    ];
  }

  /// Answers "Where are you right now?" with [from]: generates the route
  /// to [to] and shows it on the map.
  void _routeFromChat(CampusPlace from, CampusPlace to) {
    final same = from.id == to.id;
    final route = RouteRequest(fromId: from.id, toId: to.id);
    setState(() {
      _isTyping = false;
      _askingStartFor = same ? to : null;
      _messages.add(
        _ChatMessage(
          text: same
              ? switch (_askLanguage) {
                  'Cebuano' =>
                    'Naa na ka sa ${to.name}. Asa ka karon kung lahi?',
                  'Tagalog' =>
                    'Nandiyan ka na sa ${to.name}. Saan ka ngayon kung iba?',
                  _ =>
                    "You're already at ${to.name}. Where are you, if "
                        "somewhere else?",
                }
              : switch (_askLanguage) {
                  'Cebuano' =>
                    'Gihimo nako ang optimized connected pathway gikan sa '
                        '${from.name} paingon sa ${to.name}.',
                  'Tagalog' =>
                    'Ginawa ko ang optimized connected pathway mula sa '
                        '${from.name} papunta sa ${to.name}.',
                  _ =>
                    'Here is the optimized connected pathway from '
                        '${from.name} to ${to.name}.',
                },
          isUser: false,
          time: _currentTime(),
          recommendation: same
              ? null
              : _ChatRecommendation(
                  destination: ChatDestination.campusMap,
                  label: switch (_askLanguage) {
                    'Cebuano' => 'Tan-awa ang ruta',
                    'Tagalog' => 'Tingnan ang ruta',
                    _ => 'View route',
                  },
                  route: route,
                ),
        ),
      );
    });
    _scrollToBottom();
    if (!same) _openRoute(route);
  }

  /// Opens the map with [route] filled in; with a starting point, the map
  /// generates the route straight away.
  void _openRoute(RouteRequest route) {
    routeRequests.value = route;
    _openRecommendation(ChatDestination.campusMap);
  }

  Future<List<String>> _loadBlockedWords() async {
    final snapshot = await FirebaseFirestore.instance
        .collection('blockedWords')
        .get();
    return snapshot.docs
        .map((document) => document.data()['word'])
        .whereType<String>()
        .map((word) => word.trim().toLowerCase())
        .where((word) => word.isNotEmpty)
        .toList();
  }

  Future<String?> _findBlockedWord(String message) async {
    try {
      final cacheIsStale =
          _blockedWordsCachedAt == null ||
          DateTime.now().difference(_blockedWordsCachedAt!) >
              const Duration(seconds: 30);
      if (_blockedWordsFuture == null || cacheIsStale) {
        _blockedWordsFuture = _loadBlockedWords();
        _blockedWordsCachedAt = DateTime.now();
      }
      final words = await _blockedWordsFuture!;
      final messageTokens = _textTokens(message);

      for (final word in words) {
        final wordTokens = _textTokens(word);
        if (_containsTokenSequence(messageTokens, wordTokens)) {
          return word;
        }
      }
      return null;
    } catch (_) {
      _blockedWordsFuture = null;
      _blockedWordsCachedAt = null;
      rethrow;
    }
  }

  List<String> _textTokens(String text) => text
      .toLowerCase()
      .split(RegExp(r'[^\w\u00c0-\u024f]+'))
      .where((token) => token.isNotEmpty)
      .toList();

  bool _containsTokenSequence(List<String> text, List<String> phrase) {
    if (phrase.isEmpty || phrase.length > text.length) {
      return false;
    }

    for (var start = 0; start <= text.length - phrase.length; start++) {
      var matches = true;
      for (var offset = 0; offset < phrase.length; offset++) {
        if (text[start + offset] != phrase[offset]) {
          matches = false;
          break;
        }
      }
      if (matches) {
        return true;
      }
    }
    return false;
  }

  /// Saves [question] for the admin's Inquiry Monitoring page, which lists
  /// what students ask and turns repeated questions into FAQs. Capped at 500
  /// characters to keep each record small.
  Future<void> _recordChatbotQuery(String question) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      return;
    }

    final text = question.trim();
    try {
      final userType = await AuthService.currentUserType();
      await FirebaseFirestore.instance.collection('chatbotQueries').add({
        'userId': user.uid,
        // A guest has no profile, so Inquiry Monitoring labels them by this.
        'guest': user.isAnonymous,
        'userType': ?userType?.key,
        'question': text.length > 500 ? text.substring(0, 500) : text,
        'language': _recognizeLanguage(question),
        'intent': _recognizeIntent(question),
        'recommendationRule': _recognizeIntent(question),
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (error) {
      debugPrint('Failed to record chatbot query: $error');
    }
  }

  Future<String?> _findKnowledgeBaseAnswer(String question) async {
    final questionTerms = _knowledgeBaseTerms(question);
    if (questionTerms.isEmpty) {
      return null;
    }

    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('faqs')
          .get();
      String? bestAnswer;
      var bestScore = 0.0;

      for (final document in snapshot.docs) {
        final data = document.data();
        final faqQuestion = data['question'];
        final faqAnswer = data['answer'];
        if (faqQuestion is! String ||
            faqAnswer is! String ||
            faqAnswer.trim().isEmpty) {
          continue;
        }

        final faqTerms = _knowledgeBaseTerms(faqQuestion);
        if (faqTerms.isEmpty) {
          continue;
        }

        final matchingTerms = questionTerms.intersection(faqTerms).length;
        final score = matchingTerms / questionTerms.length;
        if (score >= 0.5 && score > bestScore) {
          bestScore = score;
          bestAnswer = faqAnswer.trim();
        }
      }

      return bestAnswer;
    } catch (error) {
      debugPrint('Failed to search chatbot knowledge base: $error');
      return null;
    }
  }

  Set<String> _knowledgeBaseTerms(String text) {
    const stopWords = {
      'a',
      'an',
      'and',
      'are',
      'can',
      'do',
      'does',
      'for',
      'how',
      'i',
      'is',
      'it',
      'me',
      'of',
      'on',
      'please',
      'the',
      'to',
      'what',
      'where',
      'which',
      'who',
      'why',
      'you',
      'ako',
      'ang',
      'ba',
      'kanus',
      'kinsa',
      'mga',
      'mo',
      'ng',
      'nga',
      'ngano',
      'nimo',
      'nasa',
      'nasaan',
      'ano',
      'anong',
      'asa',
      'pila',
      'po',
      'para',
      'sa',
      'saan',
      'siya',
      'unsa',
      'ug',
    };

    return text
        .toLowerCase()
        .split(RegExp(r'[^a-z0-9]+'))
        .where((term) => term.length > 2 && !stopWords.contains(term))
        .toSet();
  }

  String _recognizeIntent(String question) {
    final text = question.toLowerCase();

    if (_containsAny(text, ['library', 'librarya', 'aklatan'])) {
      return 'library_location';
    }

    if (_containsAny(text, [
      'hours',
      'open',
      'oras',
      'orasa',
      'bukas ba',
      'abri',
      'abli',
    ])) {
      return 'opening_hours';
    }

    if (_containsAny(text, ['office', 'opisina', 'tanggapan'])) {
      return 'office_contact';
    }

    if (_containsAny(text, ['announcement', 'anunsyo', 'pahibalo', 'balita'])) {
      return 'announcements';
    }

    if (_containsAny(text, [
      'faq',
      'pangutana',
      'kasagarang pangutana',
      'frequently asked',
      'tanong',
      'katanungan',
    ])) {
      return 'faq';
    }

    return 'general';
  }

  bool _containsAny(String text, List<String> terms) =>
      terms.any((term) => text.contains(term));

  String _recognizeLanguage(String question) {
    final tokens = _textTokens(question).toSet();
    const cebuanoCues = {
      'asa',
      'unsa',
      'abri',
      'abli',
      'pahibalo',
      'kasagarang',
      'kanus',
      'kinsa',
      'pila',
      'ngano',
      'librarya',
    };
    const tagalogCues = {
      'saan',
      'nasaan',
      'aklatan',
      'oras',
      'anong',
      'ano',
      'tanggapan',
      'anunsyo',
      'bakit',
      'paano',
      'magkano',
    };
    final cebuanoScore = tokens.intersection(cebuanoCues).length;
    final tagalogScore = tokens.intersection(tagalogCues).length;

    if (cebuanoScore > tagalogScore && cebuanoScore > 0) {
      return 'Cebuano';
    }
    if (tagalogScore > 0) {
      return 'Tagalog';
    }
    return 'English';
  }

  // ================================================================
  // RULE-BASED RECOMMENDATION
  // ================================================================

  // Picks the screen to suggest under a reply from the question's intent,
  // labelled in the question's language. Intents with nowhere useful to
  // go get no button.
  _ChatRecommendation? _recommendationForIntent(
    String intent,
    String language,
  ) {
    switch (intent) {
      case 'library_location':
      case 'office_contact':
        return _ChatRecommendation(
          destination: ChatDestination.campusMap,
          label: switch (language) {
            'Cebuano' => 'Ablihi ang Campus Map',
            'Tagalog' => 'Buksan ang Campus Map',
            _ => 'Open Campus Map',
          },
        );
      case 'opening_hours':
      case 'announcements':
        return _ChatRecommendation(
          destination: ChatDestination.announcements,
          label: switch (language) {
            'Cebuano' => 'Ablihi ang Announcements',
            'Tagalog' => 'Buksan ang Announcements',
            _ => 'Open Announcements',
          },
        );
      default:
        return null;
    }
  }

  void _openRecommendation(ChatDestination destination) {
    final onNavigate = widget.onNavigate;
    if (onNavigate != null) {
      onNavigate(destination);
      return;
    }

    // The full-page chat opens the screen on top of itself, so Back returns
    // to the conversation.
    Navigator.pushNamed(
      context,
      destination == ChatDestination.campusMap
          ? AppRoutes.map
          : AppRoutes.announcements,
    );
  }

  // ================================================================
  // DEMO AI RESPONSE
  // ================================================================

  String _getDemoResponse(String question) {
    final intent = _recognizeIntent(question);
    final language = _recognizeLanguage(question);

    if (language == 'Cebuano') {
      switch (intent) {
        case 'library_location':
          return 'Ang Library duol sa Main Building, sa ground floor atbang sa central courtyard.';
        case 'opening_hours':
          return 'Abli ang Library:\n\n'
              'Lunes–Biyernes: 7:30 AM–9:00 PM\n'
              'Sabado: 8:00 AM–5:00 PM';
        case 'office_contact':
          return 'Kontaka ang angay nga opisina sa unibersidad alang sa tabang ug impormasyon.';
        case 'announcements':
          return 'Ablihi ang Announcements aron makita ang pinakabag-ong mga pahibalo sa campus.';
        default:
          return 'Makatabang ang AskUC sa impormasyon sa campus, mga lokasyon, pahibalo, ug kasagarang pangutana. Unsa pa imong gustong mahibal-an?';
      }
    }

    if (language == 'Tagalog') {
      switch (intent) {
        case 'library_location':
          return 'Malapit ang Library sa Main Building, sa ground floor, katapat ng central courtyard.';
        case 'opening_hours':
          return 'Bukas ang Library:\n\n'
              'Lunes–Biyernes: 7:30 AM–9:00 PM\n'
              'Sabado: 8:00 AM–5:00 PM';
        case 'office_contact':
          return 'Makipag-ugnayan sa naaangkop na tanggapan ng unibersidad para sa tulong at impormasyon.';
        case 'announcements':
          return 'Buksan ang Announcements para makita ang pinakabagong mga anunsyo sa campus.';
        default:
          return 'Makakatulong ang AskUC sa impormasyon tungkol sa campus, mga lokasyon, anunsyo, at mga karaniwang tanong. Ano pa ang gusto mong malaman?';
      }
    }

    if (intent == 'library_location') {
      return 'The library is located near the '
          'Main Building. You can find it on '
          'the ground floor, facing the central '
          'courtyard.';
    }

    if (intent == 'opening_hours') {
      return 'The library is open from:\n\n'
          'Monday – Friday: 7:30 AM – 9:00 PM\n'
          'Saturday: 8:00 AM – 5:00 PM';
    }

    if (intent == 'office_contact') {
      return 'You can contact the appropriate '
          'university office for assistance. '
          'AskUC can also help you find the '
          'information you need.';
    }

    if (intent == 'announcements') {
      return 'You can check the Notifications '
          'section to view the latest campus '
          'announcements.';
    }

    if (intent == 'faq') {
      return 'AskUC can help answer common '
          'questions about campus services, '
          'locations, offices, and university '
          'information.';
    }

    return 'I can help you with campus '
        'information, locations, announcements, '
        'and frequently asked questions. '
        'What would you like to know?';
  }

  // ================================================================
  // QUICK QUESTION
  // ================================================================

  void _sendQuickQuestion(String question) {
    if (_isTyping) {
      return;
    }

    _messageController.text = question;

    _sendMessage();
  }

  // ================================================================
  // CURRENT TIME
  // ================================================================

  String _currentTime() {
    final now = DateTime.now();

    final hour = now.hour > 12
        ? now.hour - 12
        : now.hour == 0
        ? 12
        : now.hour;

    final minute = now.minute.toString().padLeft(2, '0');

    final period = now.hour >= 12 ? 'PM' : 'AM';

    return '$hour:$minute $period';
  }

  // ================================================================
  // SCROLL
  // ================================================================

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) {
        return;
      }

      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,

        duration: const Duration(milliseconds: 300),

        curve: Curves.easeOut,
      );
    });
  }

  // ================================================================
  // SWIPE DOWN
  // ================================================================

  void _onVerticalDragUpdate(DragUpdateDetails details) {
    if (details.delta.dy > 0) {
      _dragDistance += details.delta.dy;
    }
  }

  void _onVerticalDragEnd(DragEndDetails details) {
    if (_dragDistance > 120) {
      _exitChat();
    }

    _dragDistance = 0;
  }

  // ================================================================
  // EXIT CHAT
  // ================================================================

  bool get _isFloating => widget.onClose != null;

  void _exitChat() {
    if (_isFloating) {
      widget.onClose!();
      return;
    }

    Navigator.pop(context);
  }

  // ================================================================
  // BUILD
  // ================================================================

  @override
  Widget build(BuildContext context) {
    final chat = GestureDetector(
      onVerticalDragUpdate: _onVerticalDragUpdate,

      onVerticalDragEnd: _onVerticalDragEnd,

      child: Column(
        children: [
          // ====================================================
          // SWIPE INDICATOR
          // ====================================================
          if (!_isFloating) _swipeIndicator(),

          // ====================================================
          // HEADER
          // ====================================================
          _chatHeader(),

          // ====================================================
          // MESSAGES
          // ====================================================
          Expanded(
            child: ListView.builder(
              controller: _scrollController,

              padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),

              itemCount: _messages.length + (_isTyping ? 1 : 0),

              itemBuilder: (context, index) {
                if (_isTyping && index == _messages.length) {
                  return _typingIndicator();
                }

                return _messageBubble(_messages[index]);
              },
            ),
          ),

          // ====================================================
          // QUICK ACTIONS
          // ====================================================
          _quickActions(),

          // ====================================================
          // INPUT
          // ====================================================
          _messageInput(),
        ],
      ),
    );

    if (_isFloating) {
      return Material(
        color: const Color(0xFFF8FAFC),

        elevation: 16,

        shadowColor: const Color(0xFF0F172A).withValues(alpha: 0.4),

        borderRadius: BorderRadius.circular(24),

        clipBehavior: Clip.antiAlias,

        child: chat,
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),

      body: SafeArea(child: ResponsiveContent(maxWidth: 1100, child: chat)),
    );
  }

  // ================================================================
  // SWIPE INDICATOR
  // ================================================================

  Widget _swipeIndicator() {
    return Padding(
      padding: const EdgeInsets.only(top: 7),

      child: Column(
        children: [
          Container(
            width: 58,
            height: 5,

            decoration: BoxDecoration(
              color: const Color(0xFF9EA9B2),

              borderRadius: BorderRadius.circular(10),
            ),
          ),

          const SizedBox(height: 5),

          const Row(
            mainAxisAlignment: MainAxisAlignment.center,

            children: [
              Icon(
                Icons.keyboard_arrow_down,
                color: Color(0xFF0866E8),
                size: 18,
              ),

              SizedBox(width: 4),

              Text(
                'Swipe down to exit',
                style: TextStyle(color: Color(0xFF66747E), fontSize: 10),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ================================================================
  // HEADER
  // ================================================================

  Widget _chatHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),

      child: Row(
        children: [
          // --------------------------------------------------------
          // AI ICON
          // --------------------------------------------------------
          Container(
            width: 55,
            height: 55,

            decoration: BoxDecoration(
              color: const Color(0xFFEAF3FC),

              borderRadius: BorderRadius.circular(17),
            ),

            child: const Center(child: AskucBotIcon(size: 34)),
          ),

          const SizedBox(width: 13),

          // --------------------------------------------------------
          // TITLE
          // --------------------------------------------------------
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,

              children: [
                Text(
                  'AskUC Assistant',
                  style: TextStyle(
                    color: Color(0xFF20262D),
                    fontSize: 19,
                    fontWeight: FontWeight.w600,
                  ),
                ),

                SizedBox(height: 3),

                Text(
                  'Your smart campus assistant',
                  style: TextStyle(color: Color(0xFF8A969E), fontSize: 11),
                ),
              ],
            ),
          ),

          // --------------------------------------------------------
          // CLOSE
          // --------------------------------------------------------
          _headerButton(icon: Icons.close, onTap: _exitChat),
        ],
      ),
    );
  }

  // ================================================================
  // CLOSE BUTTON
  // ================================================================

  Widget _headerButton({required IconData icon, required VoidCallback onTap}) {
    return Material(
      color: Colors.white,

      shape: const CircleBorder(),

      child: InkWell(
        customBorder: const CircleBorder(),

        onTap: onTap,

        child: const SizedBox(
          width: 45,
          height: 45,

          child: Icon(Icons.close, color: Color(0xFF0866E8), size: 22),
        ),
      ),
    );
  }

  // ================================================================
  // MESSAGE BUBBLE
  // ================================================================

  Widget _messageBubble(_ChatMessage message) {
    if (message.isUser) {
      return _userMessage(message);
    }

    return _assistantMessage(message);
  }

  // ================================================================
  // ASSISTANT MESSAGE
  // ================================================================

  Widget _assistantMessage(_ChatMessage message) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),

      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          Container(
            width: 38,
            height: 38,

            decoration: const BoxDecoration(
              color: Color(0xFFEAF3FC),
              shape: BoxShape.circle,
            ),

            child: const Center(child: AskucBotIcon(size: 22)),
          ),

          const SizedBox(width: 10),

          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,

              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 15,
                    vertical: 12,
                  ),

                  decoration: BoxDecoration(
                    color: Colors.white,

                    borderRadius: BorderRadius.circular(17),

                    border: Border.all(color: const Color(0xFFDDE7EC)),
                  ),

                  child: Text(
                    message.text,

                    style: const TextStyle(
                      color: Color(0xFF20262D),
                      fontSize: 13,
                      height: 1.55,
                    ),
                  ),
                ),

                if (message.recommendation != null) ...[
                  const SizedBox(height: 2),

                  _recommendationButton(message.recommendation!),
                ],

                if (message.choices.isNotEmpty) ...[
                  const SizedBox(height: 6),

                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final choice in message.choices)
                        ActionChip(
                          avatar: Icon(
                            choice.icon,
                            size: 16,
                            color: const Color(0xFF0866E8),
                          ),
                          label: Text(choice.label),
                          labelStyle: const TextStyle(
                            color: Color(0xFF0866E8),
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                          backgroundColor: const Color(0xFFEAF3FC),
                          side: const BorderSide(color: Color(0xFFD4E3F2)),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20),
                          ),
                          // Only the question still waiting takes an answer.
                          onPressed:
                              identical(message, _messages.last) && !_isTyping
                              ? choice.onTap
                              : null,
                        ),
                    ],
                  ),
                ],

                const SizedBox(height: 5),

                Padding(
                  padding: const EdgeInsets.only(left: 3),

                  child: Text(
                    message.time,

                    style: const TextStyle(
                      color: Color(0xFF8A969E),
                      fontSize: 9,
                    ),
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
  // RECOMMENDATION BUTTON
  // ================================================================

  Widget _recommendationButton(_ChatRecommendation recommendation) {
    return OutlinedButton(
      onPressed: () => switch (recommendation.route) {
        final route? => _openRoute(route),
        null => _openRecommendation(recommendation.destination),
      },

      style: OutlinedButton.styleFrom(
        backgroundColor: const Color(0xFFEAF3FC),

        side: const BorderSide(color: Color(0xFFD4E3F2)),

        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),

        padding: const EdgeInsets.only(left: 12, right: 8),

        minimumSize: const Size(0, 36),
      ),

      child: Row(
        mainAxisSize: MainAxisSize.min,

        children: [
          Icon(recommendation.icon, size: 16, color: const Color(0xFF0866E8)),

          const SizedBox(width: 6),

          Flexible(
            child: Text(
              recommendation.label,

              overflow: TextOverflow.ellipsis,

              style: const TextStyle(
                color: Color(0xFF0866E8),
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),

          const SizedBox(width: 2),

          const Icon(
            Icons.chevron_right_rounded,
            size: 18,
            color: Color(0xFF0866E8),
          ),
        ],
      ),
    );
  }

  // ================================================================
  // USER MESSAGE
  // ================================================================

  Widget _userMessage(_ChatMessage message) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,

        children: [
          Container(
            constraints: const BoxConstraints(maxWidth: 300),

            padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 12),

            decoration: const BoxDecoration(
              color: Color(0xFF0866E8),

              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(17),
                topRight: Radius.circular(17),
                bottomLeft: Radius.circular(17),
                bottomRight: Radius.circular(5),
              ),
            ),

            child: Text(
              message.text,

              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                height: 1.4,
              ),
            ),
          ),

          const SizedBox(height: 5),

          Row(
            mainAxisAlignment: MainAxisAlignment.end,

            children: [
              Text(
                message.time,

                style: const TextStyle(color: Color(0xFF8A969E), fontSize: 9),
              ),

              const SizedBox(width: 5),

              const Icon(Icons.done_all, color: Color(0xFF0866E8), size: 15),
            ],
          ),
        ],
      ),
    );
  }

  // ================================================================
  // TYPING INDICATOR
  // ================================================================

  Widget _typingIndicator() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),

      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,

            decoration: const BoxDecoration(
              color: Color(0xFFEAF3FC),
              shape: BoxShape.circle,
            ),

            child: const Center(child: AskucBotIcon(size: 22)),
          ),

          const SizedBox(width: 10),

          Container(
            padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 13),

            decoration: BoxDecoration(
              color: Colors.white,

              borderRadius: BorderRadius.circular(17),

              border: Border.all(color: const Color(0xFFDDE7EC)),
            ),

            child: const Text(
              'AskUC is typing...',
              style: TextStyle(color: Color(0xFF8A969E), fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }

  // ================================================================
  // QUICK ACTIONS
  // ================================================================

  Widget _quickActions() {
    return SizedBox(
      height: 48,

      child: ListView(
        scrollDirection: Axis.horizontal,

        padding: const EdgeInsets.symmetric(horizontal: 16),

        children: [
          _quickButton(
            icon: Icons.menu_book_outlined,

            label: 'Library Hours',

            onTap: () {
              _sendQuickQuestion('What are the library opening hours?');
            },
          ),

          const SizedBox(width: 8),

          _quickButton(
            icon: Icons.business_outlined,

            label: 'Contact Office',

            onTap: () {
              _sendQuickQuestion('How can I contact a university office?');
            },
          ),
        ],
      ),
    );
  }

  // ================================================================
  // QUICK BUTTON
  // ================================================================

  Widget _quickButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return OutlinedButton.icon(
      onPressed: onTap,

      icon: Icon(icon, size: 18, color: const Color(0xFF0866E8)),

      label: Text(
        label,

        style: const TextStyle(
          color: Color(0xFF0866E8),
          fontSize: 10,
          fontWeight: FontWeight.w500,
        ),
      ),

      style: OutlinedButton.styleFrom(
        backgroundColor: Colors.white,

        side: const BorderSide(color: Color(0xFFD4E3F2)),

        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),

        padding: const EdgeInsets.symmetric(horizontal: 14),
      ),
    );
  }

  // ================================================================
  // MESSAGE INPUT
  // ================================================================

  Widget _messageInput() {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),

      decoration: const BoxDecoration(
        color: Colors.white,

        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(25),
          topRight: Radius.circular(25),
        ),
      ),

      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,

        children: [
          Expanded(
            child: TextField(
              controller: _messageController,

              focusNode: _messageFocus,

              enabled: !_isTyping,

              minLines: 1,
              maxLines: 4,

              textInputAction: TextInputAction.send,

              onSubmitted: (_) {
                _sendMessage();
              },

              style: const TextStyle(color: Color(0xFF20262D), fontSize: 12),

              decoration: InputDecoration(
                hintText: 'Type your question...',

                hintStyle: const TextStyle(
                  color: Color(0xFF9AA6AE),
                  fontSize: 12,
                ),

                filled: true,

                fillColor: Colors.white,

                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),

                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),

                  borderSide: const BorderSide(color: Color(0xFFDDE7EC)),
                ),

                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),

                  borderSide: const BorderSide(color: Color(0xFF0866E8)),
                ),
              ),
            ),
          ),

          const SizedBox(width: 9),

          // --------------------------------------------------------
          // SEND
          // --------------------------------------------------------
          Material(
            color: const Color(0xFF0866E8),

            shape: const CircleBorder(),

            child: InkWell(
              customBorder: const CircleBorder(),

              onTap: _isTyping ? null : _sendMessage,

              child: const SizedBox(
                width: 48,
                height: 48,

                child: Icon(Icons.send_outlined, color: Colors.white, size: 22),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ==================================================================
// CHAT MESSAGE MODEL
// ==================================================================

class _ChatMessage {
  final String text;
  final bool isUser;
  final String time;

  // Shown as a button under an assistant reply.
  final _ChatRecommendation? recommendation;

  // Answers to tap, shown as chips under an assistant reply.
  final List<_ChatChoice> choices;

  _ChatMessage({
    required this.text,
    required this.isUser,
    required this.time,
    this.recommendation,
    this.choices = const [],
  });
}

/// A ready answer under a reply, e.g. "GATE 2" for "Where are you right
/// now?".
class _ChatChoice {
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  const _ChatChoice({
    required this.label,
    required this.onTap,
    this.icon = Icons.place_outlined,
  });
}

// ==================================================================
// CHAT RECOMMENDATION MODEL
// ==================================================================

/// Screens a recommendation button under a reply can open.
enum ChatDestination { campusMap, announcements }

class _ChatRecommendation {
  final ChatDestination destination;
  final String label;

  /// The pathway to show again when the button opens the map.
  final RouteRequest? route;

  const _ChatRecommendation({
    required this.destination,
    required this.label,
    this.route,
  });

  IconData get icon => destination == ChatDestination.campusMap
      ? Icons.map_outlined
      : Icons.campaign_outlined;
}
