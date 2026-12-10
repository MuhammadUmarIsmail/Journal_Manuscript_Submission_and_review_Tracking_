import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_config.dart';
import '../authentication/login.dart';
import '../common/profile.dart';
import '../notification/notificationscreen.dart';
import 'AuthorManuscriptDetailsScreen.dart';
import 'AuthorManuscriptsScreen.dart';
import 'AuthorPublicationsScreen.dart';
import 'AuthorSubmitManuscriptScreen.dart';

class AuthorDashboardScreen extends StatefulWidget {
  final String? token;
  final Map<String, dynamic>? user;
  final VoidCallback? onLogout;

  const AuthorDashboardScreen({
    super.key,
    this.token,
    this.user,
    this.onLogout,
  });

  @override
  State<AuthorDashboardScreen> createState() => _AuthorDashboardScreenState();
}

class _AuthorDashboardScreenState extends State<AuthorDashboardScreen> {
  static const Color _primary = Color(0xFF2563EB);
  static const Color _background = Color(0xFFF4F7FB);
  static const Color _white = Color(0xFFFFFFFF);
  static const Color _text = Color(0xFF172033);
  static const Color _muted = Color(0xFF7B8798);
  static const Color _border = Color(0xFFE8EDF4);
  static const Color _green = Color(0xFF16A34A);
  static const Color _orange = Color(0xFFEA8A16);
  static const Color _red = Color(0xFFDC2626);

  String _token = '';
  Map<String, dynamic> _user = {};

  List _manuscripts = [];
  List _availablePublications = [];
  int _unreadCount = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _initAndFetch();
  }

  Map<String, dynamic> _safeDecode(String body) {
    if (body.isEmpty) return {};
    try {
      final decoded = jsonDecode(body);
      return decoded is Map<String, dynamic> ? decoded : {};
    } catch (_) {
      return {};
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: _red,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _initAndFetch() async {
    final prefs = await SharedPreferences.getInstance();
    _token = (widget.token != null && widget.token!.isNotEmpty)
        ? widget.token!
        : (prefs.getString('token') ?? '');

    if (widget.user != null && widget.user!.isNotEmpty) {
      _user = Map<String, dynamic>.from(widget.user!);
    } else {
      final rawUser = prefs.getString('user');
      if (rawUser != null && rawUser.isNotEmpty) {
        _user = _safeDecode(rawUser);
      }
    }

    await _fetchDashboardData();
  }

  Future<void> _fetchDashboardData({bool isRefresh = false}) async {
    if (!mounted) return;
    if (!isRefresh) setState(() => _loading = true);

    final headers = {
      'Authorization': 'Bearer $_token',
      'Content-Type': 'application/json',
    };

    try {
      final results = await Future.wait([
        http.get(
          Uri.parse('${ApiConfig.baseUrl}/manuscripts/my'),
          headers: headers,
        ),
        http.get(
          Uri.parse('${ApiConfig.baseUrl}/notifications'),
          headers: headers,
        ),
        http.get(
          Uri.parse('${ApiConfig.baseUrl}/publications'),
          headers: headers,
        ),
      ]);

      if (!mounted) return;

      // 1. MANUSCRIPTS
      if (results[0].statusCode == 200) {
        final decoded = jsonDecode(results[0].body);
        List rawList = [];
        if (decoded is List) {
          rawList = decoded;
        } else if (decoded is Map) {
          rawList =
              (decoded['manuscripts'] as List?) ??
              (decoded['data'] as List?) ??
              [];
        }
        _manuscripts = rawList
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
      } else {
        final err = _safeDecode(results[0].body);
        _showError(
          err['message']?.toString() ?? 'Could not load your manuscripts',
        );
      }

      // 2. NOTIFICATIONS
      if (results[1].statusCode == 200) {
        final data = _safeDecode(results[1].body);
        final list = (data['notifications'] as List?) ?? [];
        final unreadFallback = list
            .where((item) => (item as Map)['IsRead'] != true)
            .length;
        _unreadCount =
            int.tryParse(
              (data['unreadCount'] ?? data['unread'] ?? unreadFallback)
                  .toString(),
            ) ??
            0;
      }

      // 3. AVAILABLE PUBLICATIONS
      if (results[2].statusCode == 200) {
        final data = _safeDecode(results[2].body);
        final rawPubs = (data['publications'] as List?) ?? [];
        _availablePublications = rawPubs
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
      } else {
        final err = _safeDecode(results[2].body);
        _showError(
          err['message']?.toString() ?? 'Could not load available publications',
        );
      }

      if (!mounted) return;
      setState(() => _loading = false);
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
      _showError('Unable to load dashboard');
    }
  }

  Future<void> _handleLogout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('token');
    await prefs.remove('user');
    if (!mounted) return;
    if (widget.onLogout != null) {
      widget.onLogout!();
    } else {
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (route) => false,
      );
    }
  }

  Future<void> _openScreen(Widget screen) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    await _fetchDashboardData(isRefresh: true);
  }

  Color _getStatusColor(String status) {
    switch (status) {
      case 'Accepted':
      case 'Published':
        return _green;
      case 'RevisionRequired':
        return _orange;
      case 'Rejected':
        return _red;
      case 'UnderReview':
        return _primary;
      default:
        return _muted;
    }
  }

  String _formatStatus(String status) {
    return status.replaceAllMapped(
      RegExp(r'([a-z])([A-Z])'),
      (m) => '${m[1]} ${m[2]}',
    );
  }

  String _formatDate(dynamic date) {
    if (date == null) return 'Date unavailable';
    final parsed = DateTime.tryParse(date.toString());
    if (parsed == null) return 'Date unavailable';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[parsed.month - 1]} ${parsed.day}, ${parsed.year}';
  }

  String _formatShortDate(dynamic date) {
    if (date == null) return '';
    final parsed = DateTime.tryParse(date.toString());
    if (parsed == null) return date.toString();
    return '${parsed.month}/${parsed.day}/${parsed.year}';
  }

  @override
  Widget build(BuildContext context) {
    final fullName = (_user['FullName'] ?? _user['fullName'] ?? 'Author')
        .toString();

    final totalManuscripts = _manuscripts.length;
    final underReview = _manuscripts
        .where((item) => item['CurrentStatus'] == 'UnderReview')
        .length;
    final revisionRequired = _manuscripts
        .where((item) => item['CurrentStatus'] == 'RevisionRequired')
        .length;
    final accepted = _manuscripts
        .where(
          (item) =>
              item['CurrentStatus'] == 'Accepted' ||
              item['CurrentStatus'] == 'Published',
        )
        .length;

    final recentManuscripts = [..._manuscripts]
      ..sort((a, b) {
        final da =
            DateTime.tryParse((a['SubmittedDate'] ?? '').toString()) ??
            DateTime.fromMillisecondsSinceEpoch(0);
        final db =
            DateTime.tryParse((b['SubmittedDate'] ?? '').toString()) ??
            DateTime.fromMillisecondsSinceEpoch(0);
        return db.compareTo(da);
      });
    final topRecent = recentManuscripts.take(4).toList();

    final availableJournals = _availablePublications
        .where((p) => p['Type'] == 'Journal')
        .toList();
    final availableConferences = _availablePublications
        .where((p) => p['Type'] == 'Conference')
        .toList();

    if (_loading) {
      return const Scaffold(
        backgroundColor: _background,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: _primary),
              SizedBox(height: 12),
              Text(
                'Loading dashboard...',
                style: TextStyle(color: _muted, fontSize: 13),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: _background,
      body: SafeArea(
        child: RefreshIndicator(
          color: _primary,
          onRefresh: () => _fetchDashboardData(isRefresh: true),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 35),
            children: [
              // Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'JournalManuscriptTracker',
                          style: TextStyle(
                            color: _primary,
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Welcome back,',
                          style: TextStyle(fontSize: 14, color: _muted),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          fullName,
                          style: const TextStyle(
                            fontSize: 25,
                            fontWeight: FontWeight.w800,
                            color: _text,
                          ),
                        ),
                      ],
                    ),
                  ),
                  InkWell(
                    onTap: () => _openScreen(
                      ProfileScreen(
                        token: _token,
                        user: _user,
                        onLogout: _handleLogout,
                      ),
                    ),
                    borderRadius: BorderRadius.circular(24),
                    child: Container(
                      width: 48,
                      height: 48,
                      decoration: const BoxDecoration(
                        color: Color(0xFFDBEAFE),
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        fullName.isNotEmpty ? fullName[0].toUpperCase() : 'A',
                        style: const TextStyle(
                          color: _primary,
                          fontSize: 21,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),

              // Quick Action: Available Publications
              InkWell(
                onTap: () =>
                    _openScreen(AuthorPublicationsScreen(token: _token)),
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: _white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Available Publications',
                        style: TextStyle(
                          color: Color(0xFF1E293B),
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      SizedBox(height: 5),
                      Text(
                        'Browse journals and conferences',
                        style: TextStyle(
                          color: Color(0xFF64748B),
                          fontSize: 12,
                          height: 1.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Notification Card
              InkWell(
                onTap: () => _openScreen(NotificationsScreen(token: _token)),
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: _white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: _border),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: const Color(0xFFDBEAFE),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        alignment: Alignment.center,
                        child: const Text(
                          'N',
                          style: TextStyle(
                            color: _primary,
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Notifications',
                              style: TextStyle(
                                color: _text,
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'You have $_unreadCount unread notifications',
                              style: const TextStyle(
                                color: _muted,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Text(
                        '›',
                        style: TextStyle(fontSize: 28, color: _muted),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 25),

              // Statistics
              const Text(
                'Your Overview',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: _text,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _statCard(
                      title: 'Total Submissions',
                      value: totalManuscripts,
                      color: _primary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _statCard(
                      title: 'Under Review',
                      value: underReview,
                      color: _orange,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _statCard(
                      title: 'Revision Required',
                      value: revisionRequired,
                      color: const Color(0xFF9333EA),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _statCard(
                      title: 'Accepted',
                      value: accepted,
                      color: _green,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 25),

              // Available Publications Section
              const Text(
                'Available Publications',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: _text,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Explore journals and conferences accepting submissions.',
                style: TextStyle(color: Color(0xFF8490A3), fontSize: 13),
              ),
              const SizedBox(height: 18),

              // Journals
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    '📘 Journals',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF243247),
                    ),
                  ),
                  Text(
                    '${availableJournals.length} available',
                    style: const TextStyle(
                      fontSize: 12,
                      color: _primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (availableJournals.isEmpty)
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Text(
                    'No available journals at the moment.',
                    style: TextStyle(color: Color(0xFF8490A3), fontSize: 13),
                  ),
                )
              else
                ...availableJournals.map(
                  (pub) => _availablePublicationCard(pub, isConference: false),
                ),

              const SizedBox(height: 20),

              // Conferences
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    '🎓 Conferences',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF243247),
                    ),
                  ),
                  Text(
                    '${availableConferences.length} available',
                    style: const TextStyle(
                      fontSize: 12,
                      color: _primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (availableConferences.isEmpty)
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Text(
                    'No available conferences at the moment.',
                    style: TextStyle(color: Color(0xFF8490A3), fontSize: 13),
                  ),
                )
              else
                ...availableConferences.map(
                  (pub) => _availablePublicationCard(pub, isConference: true),
                ),

              const SizedBox(height: 22),

              // Quick Access
              const Text(
                'Quick Access',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: _text,
                ),
              ),
              const SizedBox(height: 14),
              _quickAccessCard(
                iconText: 'M',
                title: 'My Manuscripts',
                subtitle: 'View and track all your submissions',
                onTap: () =>
                    _openScreen(AuthorManuscriptsScreen(token: _token)),
              ),
              _quickAccessCard(
                iconText: '+',
                title: 'Submit Manuscript',
                subtitle: 'Submit your research paper',
                onTap: () =>
                    _openScreen(AuthorSubmitManuscriptScreen(token: _token)),
              ),
              const SizedBox(height: 14),

              // Recent Manuscripts
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Recent Manuscripts',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: _text,
                    ),
                  ),
                  Text(
                    '$totalManuscripts total',
                    style: const TextStyle(color: _muted, fontSize: 12),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (topRecent.isEmpty)
                Container(
                  padding: const EdgeInsets.all(25),
                  decoration: BoxDecoration(
                    color: _white,
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(color: _border),
                  ),
                  child: const Column(
                    children: [
                      Text(
                        'No manuscripts yet',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: _text,
                        ),
                      ),
                      SizedBox(height: 7),
                      Text(
                        'Your submitted manuscripts will appear here.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: _muted, fontSize: 12),
                      ),
                    ],
                  ),
                )
              else
                ...topRecent.map((item) => _manuscriptCard(item)),

              const SizedBox(height: 22),
              const Text(
                'JournalManuscriptTracker · Journal & Conference Management',
                textAlign: TextAlign.center,
                style: TextStyle(color: _muted, fontSize: 10),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statCard({
    required String title,
    required int value,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _white,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 28,
            height: 4,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(5),
            ),
          ),
          const SizedBox(height: 13),
          Text(
            '$value',
            style: const TextStyle(
              fontSize: 27,
              fontWeight: FontWeight.w800,
              color: _text,
            ),
          ),
          const SizedBox(height: 5),
          Text(title, style: const TextStyle(fontSize: 12, color: _muted)),
        ],
      ),
    );
  }

  Widget _availablePublicationCard(
    Map<String, dynamic> pub, {
    required bool isConference,
  }) {
    final issn = (pub['ISSN_or_Code'] ?? '').toString();
    final deadline = pub['ConferenceDeadline'];

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE1E7EF)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            (pub['Title'] ?? '').toString(),
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: Color(0xFF243247),
            ),
          ),
          if ((pub['ResearchDomain'] ?? '').toString().isNotEmpty) ...[
            const SizedBox(height: 7),
            Text(
              pub['ResearchDomain'].toString(),
              style: const TextStyle(color: Color(0xFF68758A), fontSize: 12),
            ),
          ],
          if (!isConference && issn.isNotEmpty) ...[
            const SizedBox(height: 7),
            Text(
              'ISSN: $issn',
              style: const TextStyle(color: Color(0xFF68758A), fontSize: 12),
            ),
          ],
          if (isConference && deadline != null) ...[
            const SizedBox(height: 8),
            Text(
              'Deadline: ${_formatShortDate(deadline)}',
              style: const TextStyle(
                color: Color(0xFFB45309),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 13),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () => _openScreen(
                AuthorSubmitManuscriptScreen(
                  token: _token,
                  publication: pub,
                  publicationId: int.tryParse(pub['PublicationID'].toString()),
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: _primary,
                foregroundColor: _white,
                padding: const EdgeInsets.symmetric(vertical: 11),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9),
                ),
                elevation: 0,
              ),
              child: const Text(
                'Submit Manuscript',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _quickAccessCard({
    required String iconText,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(15),
        child: Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: _white,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: _border),
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: const Color(0xFFDBEAFE),
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,
                child: Text(
                  iconText,
                  style: const TextStyle(
                    color: _primary,
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 14,
                        color: _text,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: const TextStyle(color: _muted, fontSize: 11),
                    ),
                  ],
                ),
              ),
              const Text('›', style: TextStyle(fontSize: 28, color: _muted)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _manuscriptCard(Map<String, dynamic> item) {
    final status = (item['CurrentStatus'] ?? '').toString();
    final statusColor = _getStatusColor(status);
    final pub = item['Publication'] is Map
        ? Map<String, dynamic>.from(item['Publication'] as Map)
        : null;
    final pubTitle =
        (pub?['Title'] ?? item['PublicationTitle'] ?? 'Unknown Publication')
            .toString();
    final msId = int.tryParse(item['ManuscriptID'].toString()) ?? 0;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: () {
          if (msId <= 0) return;
          _openScreen(
            AuthorManuscriptDetailsScreen(manuscriptId: msId, token: _token),
          );
        },
        borderRadius: BorderRadius.circular(15),
        child: Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: _white,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: _border),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    alignment: Alignment.center,
                    child: const Text(
                      'M',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        color: _primary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (item['Title'] ?? '').toString(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: _text,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          pubTitle,
                          style: const TextStyle(color: _muted, fontSize: 11),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          'Submitted: ${_formatDate(item['SubmittedDate'])}',
                          style: const TextStyle(color: _muted, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Container(
                margin: const EdgeInsets.only(top: 14),
                padding: const EdgeInsets.only(top: 12),
                decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: _border)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Version ${item['CurrentVersion'] ?? 1}',
                      style: const TextStyle(color: _muted, fontSize: 12),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        _formatStatus(status),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: statusColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
