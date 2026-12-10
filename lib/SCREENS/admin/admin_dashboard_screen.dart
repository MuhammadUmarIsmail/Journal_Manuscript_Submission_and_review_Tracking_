import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_config.dart';
import '../../core/app_theme.dart';
import '../authentication/login.dart';
import '../common/profile.dart';
import '../notification/notificationscreen.dart';
import 'admin_publications_screen.dart';
import 'admin_users_screen.dart';
import 'pending_approvals_screen.dart';

class AdminDashboardScreen extends StatefulWidget {
  final String? token;
  final Map<String, dynamic>? user;

  const AdminDashboardScreen({super.key, this.token, this.user});

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  String _token = '';
  Map<String, dynamic> _adminUser = {};

  Map<String, dynamic>? _dashboard;
  bool _loading = true;
  String? _errorMessage;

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

  Future<void> _initAndFetch() async {
    final prefs = await SharedPreferences.getInstance();
    _token = (widget.token != null && widget.token!.isNotEmpty)
        ? widget.token!
        : (prefs.getString('token') ?? '');

    if (widget.user != null && widget.user!.isNotEmpty) {
      _adminUser = Map<String, dynamic>.from(widget.user!);
    } else {
      final rawUser = prefs.getString('user');
      if (rawUser != null && rawUser.isNotEmpty) {
        _adminUser = _safeDecode(rawUser);
      }
    }

    await _fetchDashboard();
  }

  Future<void> _fetchDashboard({bool isRefresh = false}) async {
    if (!mounted) return;
    if (!isRefresh) {
      setState(() {
        _loading = true;
        _errorMessage = null;
      });
    }

    try {
      final response = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/admin/dashboard'),
        headers: {
          'Authorization': 'Bearer $_token',
          'Content-Type': 'application/json',
        },
      );

      final data = _safeDecode(response.body);
      if (!mounted) return;

      if (response.statusCode == 200 && data['dashboard'] is Map) {
        setState(() {
          _dashboard = Map<String, dynamic>.from(data['dashboard'] as Map);
          _loading = false;
          _errorMessage = null;
        });
      } else {
        final msg =
            data['message']?.toString() ?? 'Unable to load admin dashboard.';
        setState(() {
          _loading = false;
          if (_dashboard == null) _errorMessage = msg;
        });
        if (_dashboard != null) _showSnack(msg, isError: true);
      }
    } catch (_) {
      if (!mounted) return;
      const err = 'Network error. Check server connection and try again.';
      setState(() {
        _loading = false;
        if (_dashboard == null) _errorMessage = err;
      });
      if (_dashboard != null) _showSnack(err, isError: true);
    }
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError
            ? const Color(0xFFB91C1C)
            : const Color(0xFF15803D),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('token');
    await prefs.remove('user');
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  Future<void> _openScreen(Widget screen) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    await _fetchDashboard(isRefresh: true);
  }

  @override
  Widget build(BuildContext context) {
    final fullName = (_adminUser['FullName'] ?? _adminUser['fullName'] ?? '')
        .toString();
    final pendingApprovals =
        int.tryParse((_dashboard?['pendingApprovals'] ?? 0).toString()) ?? 0;

    final statCards = _dashboard != null
        ? [
            {
              'label': 'Total Users',
              'value': '${_dashboard!['totalUsers'] ?? 0}',
              'icon': '👥',
              'bg': const Color(0xFFEFF6FF),
            },
            {
              'label': 'Authors',
              'value': '${_dashboard!['totalAuthors'] ?? 0}',
              'icon': '✍️',
              'bg': const Color(0xFFECFEFF),
            },
            {
              'label': 'Editors',
              'value': '${_dashboard!['totalEditors'] ?? 0}',
              'icon': '📝',
              'bg': const Color(0xFFF5F3FF),
            },
            {
              'label': 'Reviewers',
              'value': '${_dashboard!['totalReviewers'] ?? 0}',
              'icon': '🔍',
              'bg': const Color(0xFFECFDF5),
            },
            {
              'label': 'Publications',
              'value': '${_dashboard!['totalPublications'] ?? 0}',
              'icon': '📚',
              'bg': const Color(0xFFFFFBEB),
            },
            {
              'label': 'Manuscripts',
              'value': '${_dashboard!['totalManuscripts'] ?? 0}',
              'icon': '📄',
              'bg': const Color(0xFFFDF2F8),
            },
          ]
        : [];

    final quickActions = [
      {
        'title': 'User Management',
        'description': 'View and manage registered users',
        'icon': '👥',
        'badge': 0,
        'onTap': () => _openScreen(AdminUsersScreen(token: _token)),
      },
      {
        'title': 'Pending Approvals',
        'description': 'Review Editor and Reviewer requests',
        'icon': '✅',
        'badge': pendingApprovals,
        'onTap': () => _openScreen(PendingApprovalsScreen(token: _token)),
      },
      {
        'title': 'Publications',
        'description': 'Create and manage publications',
        'icon': '📚',
        'badge': 0,
        'onTap': () => _openScreen(AdminPublicationsScreen(token: _token)),
      },
    ];

    if (_loading && _dashboard == null) {
      return const Scaffold(
        backgroundColor: AppTheme.background,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: AppTheme.primary),
              SizedBox(height: 12),
              Text(
                'Loading dashboard...',
                style: TextStyle(color: AppTheme.textMuted),
              ),
            ],
          ),
        ),
      );
    }

    if (_errorMessage != null && _dashboard == null) {
      return Scaffold(
        backgroundColor: AppTheme.background,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  size: 48,
                  color: Color(0xFFDC2626),
                ),
                const SizedBox(height: 12),
                Text(
                  _errorMessage!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 14.5,
                    color: AppTheme.textPrimary,
                  ),
                ),
                const SizedBox(height: 16),
                ElevatedButton.icon(
                  onPressed: () => _fetchDashboard(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: RefreshIndicator(
        color: AppTheme.primary,
        onRefresh: () => _fetchDashboard(isRefresh: true),
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            // Dark Navy Header (matching React Native AdminDashboardScreen)
            Container(
              color: AppTheme.navyDark,
              padding: EdgeInsets.fromLTRB(
                22,
                MediaQuery.of(context).padding.top + 18,
                22,
                25,
              ),
              child: Row(
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'JournalManuscriptTracker',
                          style: TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'ADMINISTRATION PANEL',
                          style: TextStyle(
                            color: Color(0xFF93C5FD),
                            fontSize: 11,
                            letterSpacing: 1,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  InkWell(
                    onTap: () =>
                        _openScreen(NotificationsScreen(token: _token)),
                    borderRadius: BorderRadius.circular(13),
                    child: Container(
                      width: 43,
                      height: 43,
                      decoration: BoxDecoration(
                        color: const Color(0xFF243B60),
                        borderRadius: BorderRadius.circular(13),
                      ),
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.notifications_none_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  InkWell(
                    onTap: () => _openScreen(
                      ProfileScreen(
                        token: _token,
                        user: _adminUser,
                        onLogout: _logout,
                      ),
                    ),
                    borderRadius: BorderRadius.circular(13),
                    child: Container(
                      width: 43,
                      height: 43,
                      decoration: BoxDecoration(
                        color: const Color(0xFF243B60),
                        borderRadius: BorderRadius.circular(13),
                      ),
                      alignment: Alignment.center,
                      child: const Text('👤', style: TextStyle(fontSize: 20)),
                    ),
                  ),
                ],
              ),
            ),

            // Welcome Section
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 25, 22, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'ADMINISTRATOR',
                    style: TextStyle(
                      color: AppTheme.primaryLight,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.5,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    'Welcome back${fullName.isNotEmpty ? ', $fullName' : ''}',
                    style: const TextStyle(
                      color: AppTheme.textPrimary,
                      fontSize: 23,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    "Here's an overview of your publishing platform.",
                    style: TextStyle(color: AppTheme.textMuted, fontSize: 13),
                  ),
                ],
              ),
            ),

            // Pending Approval Highlight Card
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: InkWell(
                onTap: () => _openScreen(PendingApprovalsScreen(token: _token)),
                borderRadius: BorderRadius.circular(15),
                child: Container(
                  padding: const EdgeInsets.all(15),
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(color: const Color(0xFFFDE68A)),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.03),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 45,
                        height: 45,
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFFBEB),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        alignment: Alignment.center,
                        child: const Text('🔔', style: TextStyle(fontSize: 23)),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Pending Approvals',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: AppTheme.textPrimary,
                              ),
                            ),
                            SizedBox(height: 4),
                            Text(
                              'Accounts waiting for administrator approval',
                              style: TextStyle(
                                color: AppTheme.textMuted,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        constraints: const BoxConstraints(minWidth: 32),
                        height: 32,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          '$pendingApprovals',
                          style: const TextStyle(
                            color: Color(0xFF92400E),
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Platform Overview Header
            const Padding(
              padding: EdgeInsets.fromLTRB(22, 27, 22, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Platform Overview',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Live statistics',
                    style: TextStyle(color: AppTheme.textHint, fontSize: 11),
                  ),
                ],
              ),
            ),

            // 6 Statistics Cards Grid
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: GridView.builder(
                itemCount: statCards.length,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 1.38,
                ),
                itemBuilder: (_, index) {
                  final item = statCards[index];
                  return Container(
                    padding: const EdgeInsets.all(15),
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(color: AppTheme.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          width: 39,
                          height: 39,
                          decoration: BoxDecoration(
                            color: item['bg'] as Color,
                            borderRadius: BorderRadius.circular(11),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            item['icon'] as String,
                            style: const TextStyle(fontSize: 20),
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item['value'] as String,
                              style: const TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                                color: AppTheme.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              item['label'] as String,
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppTheme.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),

            // Management Header
            const Padding(
              padding: EdgeInsets.fromLTRB(22, 27, 22, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Management',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Manage your platform',
                    style: TextStyle(color: AppTheme.textHint, fontSize: 11),
                  ),
                ],
              ),
            ),

            // Quick Actions List
            ...quickActions.map((item) {
              final badge = item['badge'] as int;
              return Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 11),
                child: InkWell(
                  onTap: item['onTap'] as VoidCallback,
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: const EdgeInsets.all(15),
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppTheme.border),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 45,
                          height: 45,
                          decoration: BoxDecoration(
                            color: AppTheme.primarySoft,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            item['icon'] as String,
                            style: const TextStyle(fontSize: 22),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item['title'] as String,
                                style: const TextStyle(
                                  color: AppTheme.textPrimary,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                item['description'] as String,
                                style: const TextStyle(
                                  color: AppTheme.textHint,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (badge > 0)
                          Container(
                            constraints: const BoxConstraints(minWidth: 23),
                            height: 23,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            margin: const EdgeInsets.only(right: 10),
                            decoration: BoxDecoration(
                              color: const Color(0xFFDC2626),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              '$badge',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 11,
                              ),
                            ),
                          ),
                        const Text(
                          '›',
                          style: TextStyle(
                            fontSize: 25,
                            color: AppTheme.textHint,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),

            const Padding(
              padding: EdgeInsets.symmetric(vertical: 25),
              child: Text(
                'JournalManuscriptTracker · Academic Publishing Platform',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.textHint, fontSize: 10),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
