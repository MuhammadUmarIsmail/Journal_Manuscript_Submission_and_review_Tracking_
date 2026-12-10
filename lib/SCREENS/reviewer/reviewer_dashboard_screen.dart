import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_config.dart';
import '../authentication/login.dart';
import '../common/profile.dart';
import '../notification/notificationscreen.dart';
import 'reviewer_assignment_details_screen.dart';
import 'reviewer_assignments_screen.dart';
import 'reviewer_review_history_screen.dart';

class ReviewerDashboardScreen extends StatefulWidget {
  final String? token;
  final Map<String, dynamic>? user;
  final VoidCallback? onLogout;

  const ReviewerDashboardScreen({
    super.key,
    this.token,
    this.user,
    this.onLogout,
  });

  @override
  State<ReviewerDashboardScreen> createState() =>
      _ReviewerDashboardScreenState();
}

class _ReviewerDashboardScreenState extends State<ReviewerDashboardScreen> {
  String _token = '';
  Map<String, dynamic> _user = {};
  List _assignments = [];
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
      final response = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/reviewer/assignments'),
        headers: {
          'Authorization': 'Bearer $_token',
          'Content-Type': 'application/json',
        },
      );

      final data = _safeDecode(response.body);
      if (response.statusCode == 200) {
        final rawList = (data['assignments'] as List?) ?? [];
        if (!mounted) return;
        setState(() {
          _assignments = rawList
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
          _isLoading = false;
        });
      } else {
        if (!mounted) return;
        setState(() {
          _errorMessage =
              data['message']?.toString() ??
              'Unable to load reviewer dashboard.';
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

  String _assignmentStatus(Map<String, dynamic> item) {
    return (item['AssignmentStatus'] ?? item['Status'] ?? 'Pending').toString();
  }

  int get _totalAssignments => _assignments.length;

  int get _pendingAssignments =>
      _assignments.where((a) => _assignmentStatus(a) == 'Pending').length;

  int get _acceptedAssignments =>
      _assignments.where((a) => _assignmentStatus(a) == 'Accepted').length;

  int get _completedAssignments =>
      _assignments.where((a) => _assignmentStatus(a) == 'Completed').length;

  int get _rejectedAssignments => _assignments
      .where(
        (a) =>
            _assignmentStatus(a) == 'Rejected' ||
            _assignmentStatus(a) == 'Declined',
      )
      .length;

  List get _recentAssignments {
    final sorted = [..._assignments];
    sorted.sort((a, b) {
      final da =
          DateTime.tryParse((a['AssignedDate'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0);
      final db =
          DateTime.tryParse((b['AssignedDate'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0);
      return db.compareTo(da);
    });
    return sorted.take(5).toList();
  }

  Color _statusBg(String status) {
    switch (status) {
      case 'Pending':
        return const Color(0xFFFEF3C7);
      case 'Accepted':
        return const Color(0xFFDBEAFE);
      case 'Completed':
        return const Color(0xFFDCFCE7);
      case 'Rejected':
      case 'Declined':
        return const Color(0xFFFEE2E2);
      default:
        return const Color(0xFFE2E8F0);
    }
  }

  Color _statusFg(String status) {
    switch (status) {
      case 'Pending':
        return const Color(0xFFB45309);
      case 'Accepted':
        return const Color(0xFF1D4ED8);
      case 'Completed':
        return const Color(0xFF15803D);
      case 'Rejected':
      case 'Declined':
        return const Color(0xFFB91C1C);
      default:
        return const Color(0xFF475569);
    }
  }

  String _formatDate(dynamic raw) {
    if (raw == null) return 'No due date';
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

  Future<void> _openAssignment(Map<String, dynamic> item) async {
    final assignmentId = int.tryParse(item['AssignmentID'].toString()) ?? 0;
    if (assignmentId <= 0) return;

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ReviewerAssignmentDetailsScreen(
          assignmentId: assignmentId,
          token: _token,
        ),
      ),
    );
    _fetchDashboardData();
  }

  Future<void> _openAssignments() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ReviewerAssignmentsScreen(token: _token),
      ),
    );
    _fetchDashboardData();
  }

  Future<void> _openReviewHistory() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ReviewerReviewHistoryScreen(token: _token),
      ),
    );
    _fetchDashboardData();
  }

  @override
  Widget build(BuildContext context) {
    final fullName = (_user['FullName'] ?? _user['fullName'] ?? 'Reviewer')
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
            ? const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(color: Color(0xFF2563EB)),
                    SizedBox(height: 12),
                    Text(
                      'Loading Reviewer Dashboard...',
                      style: TextStyle(color: Color(0xFF64748B), fontSize: 13),
                    ),
                  ],
                ),
              )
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
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 35),
                children: [
                  // HEADER
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'JournalManuscriptTracker',
                              style: TextStyle(
                                color: Color(0xFF2563EB),
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Welcome, $fullName',
                              style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF172B4D),
                              ),
                            ),
                            const SizedBox(height: 5),
                            const Text(
                              'Manage assignments and submit manuscript reviews.',
                              style: TextStyle(
                                fontSize: 12,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      InkWell(
                        borderRadius: BorderRadius.circular(24),
                        onTap: () {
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
                        child: CircleAvatar(
                          radius: 24,
                          backgroundColor: const Color(0xFF2563EB),
                          child: Text(
                            fullName.isNotEmpty
                                ? fullName[0].toUpperCase()
                                : 'R',
                            style: const TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),

                  // STATISTICS
                  const Text(
                    'Dashboard Overview',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF243247),
                    ),
                  ),
                  const SizedBox(height: 13),
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 1.7,
                    children: [
                      _statCard(
                        value: '$_totalAssignments',
                        label: 'Total Assignments',
                        color: const Color(0xFF172B4D),
                      ),
                      _statCard(
                        value: '$_pendingAssignments',
                        label: 'Pending',
                        color: const Color(0xFFD97706),
                      ),
                      _statCard(
                        value: '$_acceptedAssignments',
                        label: 'Accepted',
                        color: const Color(0xFF2563EB),
                      ),
                      _statCard(
                        value: '$_completedAssignments',
                        label: 'Completed Reviews',
                        color: const Color(0xFF16A34A),
                      ),
                      _statCard(
                        value: '$_rejectedAssignments',
                        label: 'Rejected',
                        color: const Color(0xFFDC2626),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  // QUICK ACTIONS
                  const Text(
                    'Quick Actions',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF243247),
                    ),
                  ),
                  const SizedBox(height: 13),
                  _quickActionCard(
                    icon: Icons.library_books_rounded,
                    title: 'My Assignments',
                    subtitle: 'View and manage your assigned manuscripts',
                    onTap: _openAssignments,
                  ),
                  _quickActionCard(
                    icon: Icons.history_edu_rounded,
                    title: 'Review History',
                    subtitle:
                        'View your previously submitted manuscript reviews',
                    onTap: _openReviewHistory,
                  ),
                  const SizedBox(height: 12),

                  // RECENT ASSIGNMENTS
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Recent Assignments',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF243247),
                        ),
                      ),
                      TextButton(
                        onPressed: _openAssignments,
                        child: const Text(
                          'View All',
                          style: TextStyle(
                            color: Color(0xFF2563EB),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (_recentAssignments.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: const Column(
                        children: [
                          Text(
                            'No assignments yet',
                            style: TextStyle(
                              color: Color(0xFF243247),
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          SizedBox(height: 7),
                          Text(
                            'Manuscript review invitations will appear here.',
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
                    ..._recentAssignments.map((item) {
                      final status = _assignmentStatus(item);
                      final manuscript = item['Manuscript'] is Map
                          ? item['Manuscript'] as Map
                          : {};
                      final title =
                          (manuscript['Title'] ??
                                  item['Title'] ??
                                  'Manuscript Assignment')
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
                          onTap: () => _openAssignment(item),
                          child: Padding(
                            padding: const EdgeInsets.all(15),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0xFF243247),
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    height: 1.35,
                                  ),
                                ),
                                const SizedBox(height: 7),
                                Text(
                                  'Version ${item['VersionNumber'] ?? 1}',
                                  style: const TextStyle(
                                    color: Color(0xFF64748B),
                                    fontSize: 11,
                                  ),
                                ),
                                const SizedBox(height: 13),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: _statusBg(status),
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: Text(
                                        status,
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                          color: _statusFg(status),
                                        ),
                                      ),
                                    ),
                                    Text(
                                      'Due: ${_formatDate(item['DueDate'])}',
                                      style: const TextStyle(
                                        color: Color(0xFF8490A3),
                                        fontSize: 10.5,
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

                  const SizedBox(height: 16),
                  const Text(
                    'JournalManuscriptTracker · Reviewer Workspace',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Color(0xFF94A3B8), fontSize: 10.5),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _statCard({
    required String value,
    required String label,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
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
              color: color,
              fontSize: 25,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 5),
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

  Widget _quickActionCard({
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
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: Color(0xFF64748B),
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: Color(0xFF2563EB),
                size: 27,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
