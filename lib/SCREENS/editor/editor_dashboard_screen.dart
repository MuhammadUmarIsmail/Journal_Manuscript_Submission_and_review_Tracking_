import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_config.dart';
import '../authentication/login.dart';
import '../common/profile.dart';
import '../notification/notificationscreen.dart';
import 'editor_manuscript_details_screen.dart';
import 'editor_manuscripts_screen.dart';
import 'editor_publications_screen.dart';
import 'editor_reviews_screen.dart';

class EditorDashboardScreen extends StatefulWidget {
  final String? token;
  final Map<String, dynamic>? user;
  final VoidCallback? onLogout;

  const EditorDashboardScreen({
    super.key,
    this.token,
    this.user,
    this.onLogout,
  });

  @override
  State<EditorDashboardScreen> createState() => _EditorDashboardScreenState();
}

class _EditorDashboardScreenState extends State<EditorDashboardScreen> {
  String _token = '';
  Map<String, dynamic> _user = {};
  List _publications = [];
  List _manuscripts = [];
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _initAndFetch();
  }

  Future<void> _initAndFetch() async {
    final prefs = await SharedPreferences.getInstance();
    _token = (widget.token != null && widget.token!.isNotEmpty)
        ? widget.token!
        : (prefs.getString('token') ?? '');

    if (widget.user != null) {
      _user = Map<String, dynamic>.from(widget.user!);
    } else {
      final rawUser = prefs.getString('user');
      if (rawUser != null && rawUser.isNotEmpty) {
        try {
          _user = Map<String, dynamic>.from(jsonDecode(rawUser));
        } catch (_) {}
      }
    }

    await _fetchDashboardData();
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

  Future<void> _fetchDashboardData() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final headers = {
        'Authorization': 'Bearer $_token',
        'Content-Type': 'application/json',
      };

      final responses = await Future.wait([
        http.get(
          Uri.parse('${ApiConfig.baseUrl}/editor/publications'),
          headers: headers,
        ),
        http.get(
          Uri.parse('${ApiConfig.baseUrl}/editor/manuscripts'),
          headers: headers,
        ),
      ]);

      final pubRes = responses[0];
      final msRes = responses[1];

      final pubData = _safeDecode(pubRes.body);
      final msData = _safeDecode(msRes.body);

      if (pubRes.statusCode == 200 && msRes.statusCode == 200) {
        final rawPubs =
            (pubData['publications'] as List?) ??
            (pubData['data'] as List?) ??
            [];
        final rawMs =
            (msData['manuscripts'] as List?) ?? (msData['data'] as List?) ?? [];

        if (!mounted) return;
        setState(() {
          _publications = rawPubs
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
          _manuscripts = rawMs
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
          _isLoading = false;
        });
      } else {
        if (!mounted) return;
        setState(() {
          _errorMessage =
              msData['message']?.toString() ??
              pubData['message']?.toString() ??
              'Unable to load editor dashboard.';
          _isLoading = false;
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Network error: Unable to connect to server.';
        _isLoading = false;
      });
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

  int get _underReviewCount => _manuscripts
      .where((m) => (m['CurrentStatus'] ?? '') == 'UnderReview')
      .length;

  int get _revisionRequiredCount => _manuscripts
      .where((m) => (m['CurrentStatus'] ?? '') == 'RevisionRequired')
      .length;

  int get _awaitingAssignmentCount {
    return _manuscripts.where((item) {
      final status = (item['CurrentStatus'] ?? '').toString();
      if (status != 'Submitted' && status != 'RevisionRequired') {
        return false;
      }
      final currentVersion =
          int.tryParse((item['CurrentVersion'] ?? 1).toString()) ?? 1;
      final assignments = (item['ReviewAssignments'] as List?) ?? [];
      final currentAssignments = assignments.where((a) {
        if (a is! Map) return false;
        final v = int.tryParse((a['VersionNumber'] ?? 1).toString()) ?? 1;
        return v == currentVersion;
      }).toList();

      return currentAssignments.isEmpty;
    }).length;
  }

  int get _decisionPendingCount {
    return _manuscripts.where((item) {
      if ((item['CurrentStatus'] ?? '') != 'UnderReview') return false;
      final currentVersion =
          int.tryParse((item['CurrentVersion'] ?? 1).toString()) ?? 1;
      final assignments = (item['ReviewAssignments'] as List?) ?? [];
      final currentAssignments = assignments.where((a) {
        if (a is! Map) return false;
        final v = int.tryParse((a['VersionNumber'] ?? 1).toString()) ?? 1;
        return v == currentVersion && a['AssignmentStatus'] != 'Rejected';
      }).toList();

      if (currentAssignments.isEmpty || currentAssignments.length > 2) {
        return false;
      }

      return currentAssignments.every((a) {
        final m = a as Map;
        final reviews = (m['Reviews'] as List?) ?? [];
        return m['AssignmentStatus'] == 'Completed' && reviews.length == 1;
      });
    }).length;
  }

  List get _recentManuscripts {
    final sorted = [..._manuscripts];
    sorted.sort((a, b) {
      final da =
          DateTime.tryParse((a['SubmittedDate'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0);
      final db =
          DateTime.tryParse((b['SubmittedDate'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0);
      return db.compareTo(da);
    });
    return sorted.take(5).toList();
  }

  Color _statusBg(String status) {
    switch (status) {
      case 'Submitted':
        return const Color(0xFFFEF3C7);
      case 'UnderReview':
        return const Color(0xFFDBEAFE);
      case 'RevisionRequired':
        return const Color(0xFFFCE7F3);
      case 'Accepted':
      case 'Published':
        return const Color(0xFFDCFCE7);
      case 'DeskRejected':
      case 'Rejected':
        return const Color(0xFFFEE2E2);
      default:
        return const Color(0xFFE2E8F0);
    }
  }

  Color _statusFg(String status) {
    switch (status) {
      case 'Submitted':
        return const Color(0xFFB45309);
      case 'UnderReview':
        return const Color(0xFF1D4ED8);
      case 'RevisionRequired':
        return const Color(0xFFBE185D);
      case 'Accepted':
      case 'Published':
        return const Color(0xFF15803D);
      case 'DeskRejected':
      case 'Rejected':
        return const Color(0xFFB91C1C);
      default:
        return const Color(0xFF475569);
    }
  }

  String _formatStatus(String status) {
    const labels = {
      'Submitted': 'Submitted',
      'UnderReview': 'Under Review',
      'RevisionRequired': 'Revision Required',
      'Accepted': 'Accepted',
      'Rejected': 'Rejected',
      'Published': 'Published',
      'DeskRejected': 'Desk Rejected',
    };
    return labels[status] ?? status;
  }

  String _formatDate(dynamic raw) {
    if (raw == null) return 'Date unavailable';
    final dt = DateTime.tryParse(raw.toString());
    if (dt == null) return raw.toString();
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
    return '${months[dt.month - 1]} ${dt.day}, ${dt.year}';
  }

  String _authorName(Map<String, dynamic> m) {
    if (m['MainAuthor'] is Map && m['MainAuthor']['FullName'] != null) {
      return m['MainAuthor']['FullName'].toString();
    }
    if ((m['AuthorName'] ?? '').toString().isNotEmpty) {
      return m['AuthorName'].toString();
    }
    return 'Unknown';
  }

  String _pubTitle(Map<String, dynamic> m) {
    if (m['Publication'] is Map && m['Publication']['Title'] != null) {
      return m['Publication']['Title'].toString();
    }
    if ((m['PublicationTitle'] ?? '').toString().isNotEmpty) {
      return m['PublicationTitle'].toString();
    }
    return 'Publication';
  }

  Future<void> _openDetails(dynamic id) async {
    final manuscriptId = int.tryParse(id.toString()) ?? 0;
    if (manuscriptId <= 0) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => EditorManuscriptDetailsScreen(
          manuscriptId: manuscriptId,
          token: _token,
        ),
      ),
    );
    _fetchDashboardData();
  }

  @override
  Widget build(BuildContext context) {
    final fullName = (_user['FullName'] ?? _user['fullName'] ?? 'Editor')
        .toString();

    return Scaffold(
      backgroundColor: const Color(0xFFF4F7FB),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F172A),
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text(
          'JournalManuscriptTracker',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
        ),
        actions: [
          IconButton(
            tooltip: 'Notifications',
            icon: const Icon(Icons.notifications_outlined),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => NotificationsScreen(token: _token),
                ),
              );
            },
          ),
          IconButton(
            tooltip: 'Profile',
            icon: const Icon(Icons.account_circle_outlined),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ProfileScreen(
                    token: _token,
                    user: _user,
                    onLogout: _handleLogout,
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _fetchDashboardData,
        color: const Color(0xFF2563EB),
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _errorMessage != null
            ? ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  const SizedBox(height: 60),
                  Icon(
                    Icons.cloud_off_rounded,
                    size: 52,
                    color: Colors.red.shade400,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _errorMessage!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 15,
                      color: Color(0xFF334155),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Center(
                    child: ElevatedButton.icon(
                      onPressed: _fetchDashboardData,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Retry'),
                    ),
                  ),
                ],
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                children: [
                  // Header Card
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF0F172A), Color(0xFF1E3A8A)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Editor Workspace',
                                style: TextStyle(
                                  color: Color(0xFF93C5FD),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Welcome, $fullName',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 4),
                              const Text(
                                'Manage publications and manuscript reviews.',
                                style: TextStyle(
                                  color: Color(0xFFCBD5E1),
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        CircleAvatar(
                          radius: 24,
                          backgroundColor: const Color(0xFF2563EB),
                          child: Text(
                            fullName.isNotEmpty
                                ? fullName[0].toUpperCase()
                                : 'E',
                            style: const TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Dashboard Overview
                  const Text(
                    'Dashboard Overview',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF243247),
                    ),
                  ),
                  const SizedBox(height: 12),
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 1.75,
                    children: [
                      _buildStatCard(
                        label: 'Publications',
                        value: '${_publications.length}',
                        valueColor: const Color(0xFF172B4D),
                      ),
                      _buildStatCard(
                        label: 'Total Manuscripts',
                        value: '${_manuscripts.length}',
                        valueColor: const Color(0xFF172B4D),
                      ),
                      _buildStatCard(
                        label: 'Awaiting Assignment',
                        value: '$_awaitingAssignmentCount',
                        valueColor: const Color(0xFFD97706),
                      ),
                      _buildStatCard(
                        label: 'Under Review',
                        value: '$_underReviewCount',
                        valueColor: const Color(0xFF2563EB),
                      ),
                      _buildStatCard(
                        label: 'Decision Pending',
                        value: '$_decisionPendingCount',
                        valueColor: const Color(0xFF16A34A),
                      ),
                      _buildStatCard(
                        label: 'Revision Required',
                        value: '$_revisionRequiredCount',
                        valueColor: const Color(0xFFDB2777),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  // Quick Actions
                  const Text(
                    'Quick Actions',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF243247),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _buildQuickAction(
                    icon: Icons.menu_book_rounded,
                    title: 'Assigned Publications',
                    subtitle: 'View your assigned journals and conferences',
                    onTap: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              EditorPublicationsScreen(token: _token),
                        ),
                      );
                      _fetchDashboardData();
                    },
                  ),
                  _buildQuickAction(
                    icon: Icons.description_outlined,
                    title: 'Manage Manuscripts',
                    subtitle: 'Review submissions and assign reviewers',
                    onTap: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              EditorManuscriptsScreen(token: _token),
                        ),
                      );
                      _fetchDashboardData();
                    },
                  ),
                  _buildQuickAction(
                    icon: Icons.rate_review_outlined,
                    title: 'Peer Reviews & Decisions',
                    subtitle: 'Inspect reviewer reports and finalize decisions',
                    onTap: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => EditorReviewsScreen(token: _token),
                        ),
                      );
                      _fetchDashboardData();
                    },
                  ),
                  const SizedBox(height: 16),

                  // Recent Manuscripts
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Recent Manuscripts',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF243247),
                        ),
                      ),
                      TextButton(
                        onPressed: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  EditorManuscriptsScreen(token: _token),
                            ),
                          );
                          _fetchDashboardData();
                        },
                        child: const Text(
                          'View All',
                          style: TextStyle(
                            color: Color(0xFF2563EB),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (_recentManuscripts.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: const Column(
                        children: [
                          Text(
                            'No manuscripts yet',
                            style: TextStyle(
                              color: Color(0xFF243247),
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          SizedBox(height: 6),
                          Text(
                            'Manuscripts submitted to your publications will appear here.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Color(0xFF8490A3),
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    ..._recentManuscripts.map((item) {
                      final status = (item['CurrentStatus'] ?? 'Submitted')
                          .toString();
                      return Card(
                        elevation: 0,
                        margin: const EdgeInsets.only(bottom: 12),
                        color: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(13),
                          side: const BorderSide(color: Color(0xFFE2E8F0)),
                        ),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(13),
                          onTap: () => _openDetails(item['ManuscriptID']),
                          child: Padding(
                            padding: const EdgeInsets.all(15),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  (item['Title'] ?? 'Untitled').toString(),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0xFF243247),
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    height: 1.35,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  _pubTitle(item),
                                  style: const TextStyle(
                                    color: Color(0xFF2563EB),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Author: ${_authorName(item)}',
                                  style: const TextStyle(
                                    color: Color(0xFF64748B),
                                    fontSize: 11.5,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: _statusBg(status),
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: Text(
                                        _formatStatus(status),
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w800,
                                          color: _statusFg(status),
                                        ),
                                      ),
                                    ),
                                    Text(
                                      _formatDate(item['SubmittedDate']),
                                      style: const TextStyle(
                                        color: Color(0xFF8490A3),
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }),

                  const SizedBox(height: 14),

                  // My Assigned Publications Summary
                  const Text(
                    'My Assigned Publications',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF243247),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (_publications.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: const Text(
                        'No publications have been assigned to you yet.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Color(0xFF8490A3),
                          fontSize: 12,
                        ),
                      ),
                    )
                  else
                    ..._publications.take(3).map((pub) {
                      final countMap = pub['_count'] is Map
                          ? pub['_count'] as Map
                          : {};
                      final count = countMap['Manuscripts'] ?? 0;

                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              (pub['Title'] ?? '').toString(),
                              style: const TextStyle(
                                color: Color(0xFF243247),
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              '${pub['Type'] ?? ''} • ${pub['ResearchDomain'] ?? ''}',
                              style: const TextStyle(
                                color: Color(0xFF64748B),
                                fontSize: 11.5,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '$count Manuscripts',
                              style: const TextStyle(
                                color: Color(0xFF2563EB),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                ],
              ),
      ),
    );
  }

  Widget _buildStatCard({
    required String label,
    required String value,
    required Color valueColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: const Color(0xFFE8EDF4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            value,
            style: TextStyle(
              color: valueColor,
              fontSize: 24,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: const TextStyle(
              color: Color(0xFF64748B),
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickAction({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(13),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 43,
                height: 43,
                decoration: BoxDecoration(
                  color: const Color(0xFFEAF1FF),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, color: const Color(0xFF2563EB), size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: Color(0xFF243247),
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: Color(0xFF64748B),
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: Color(0xFF2563EB),
                size: 26,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
