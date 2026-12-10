import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_config.dart';
import '../../core/app_theme.dart';

class AdminUsersScreen extends StatefulWidget {
  final String? token;

  const AdminUsersScreen({super.key, this.token});

  @override
  State<AdminUsersScreen> createState() => _AdminUsersScreenState();
}

class _AdminUsersScreenState extends State<AdminUsersScreen> {
  static const List<String> _filters = [
    'All',
    'Author',
    'Editor',
    'Reviewer',
    'Administrator',
    'Pending',
  ];

  final TextEditingController _searchController = TextEditingController();

  String _token = '';
  List _users = [];
  String _search = '';
  String _activeFilter = 'All';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _initAndFetch();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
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

  Future<void> _initAndFetch() async {
    final prefs = await SharedPreferences.getInstance();
    _token = (widget.token != null && widget.token!.isNotEmpty)
        ? widget.token!
        : (prefs.getString('token') ?? '');
    await _fetchUsers();
  }

  Future<void> _fetchUsers({bool refresh = false}) async {
    if (!mounted) return;
    if (!refresh) setState(() => _loading = true);

    try {
      final response = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/admin/users'),
        headers: {
          'Authorization': 'Bearer $_token',
          'Content-Type': 'application/json',
        },
      );

      final data = _safeDecode(response.body);
      if (!mounted) return;

      if (response.statusCode == 200) {
        final rawUsers = (data['users'] as List?) ?? [];
        setState(() {
          _users = rawUsers
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
          _loading = false;
        });
      } else {
        setState(() => _loading = false);
        _showSnack(
          data['message']?.toString() ?? 'Unable to load users.',
          isError: true,
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
      _showSnack('Unable to load users.', isError: true);
    }
  }

  bool _isApproved(Map<String, dynamic> user) {
    final val = user['IsApproved'];
    return val == true || val == 1;
  }

  int get _pendingCount {
    return _users.where((user) {
      return !_isApproved(user) &&
          ['Administrator', 'Editor', 'Reviewer'].contains(user['Role']);
    }).length;
  }

  List get _filteredUsers {
    final query = _search.trim().toLowerCase();

    return _users.where((user) {
      final name = (user['FullName'] ?? '').toString().toLowerCase();
      final email = (user['Email'] ?? '').toString().toLowerCase();
      final matchesSearch =
          query.isEmpty || name.contains(query) || email.contains(query);

      bool matchesFilter = true;
      if (_activeFilter == 'Pending') {
        matchesFilter = !_isApproved(user);
      } else if (_activeFilter != 'All') {
        matchesFilter = (user['Role'] ?? '').toString() == _activeFilter;
      }

      return matchesSearch && matchesFilter;
    }).toList();
  }

  Map<String, Color> _getRoleColors(String role) {
    switch (role) {
      case 'Author':
        return {'bg': const Color(0xFFEFF6FF), 'fg': const Color(0xFF1D4ED8)};
      case 'Administrator':
        return {'bg': const Color(0xFFFFF7ED), 'fg': const Color(0xFFEA580C)};
      case 'Editor':
        return {'bg': const Color(0xFFF5F3FF), 'fg': const Color(0xFF7C3AED)};
      case 'Reviewer':
        return {'bg': const Color(0xFFECFDF5), 'fg': const Color(0xFF059669)};
      default:
        return {'bg': const Color(0xFFF1F5F9), 'fg': const Color(0xFF475569)};
    }
  }

  String _formatDate(dynamic date) {
    if (date == null) return 'Not available';
    final parsed = DateTime.tryParse(date.toString());
    if (parsed == null) return 'Not available';
    return '${parsed.month}/${parsed.day}/${parsed.year}';
  }

  Future<void> _openUserDetails(Map<String, dynamic> tappedUser) async {
    final userId = int.tryParse(tappedUser['UserID'].toString()) ?? 0;
    if (userId <= 0) return;

    await showDialog<void>(
      context: context,
      builder: (_) => _UserDetailsDialog(
        userId: userId,
        initialUser: tappedUser,
        token: _token,
        formatDate: _formatDate,
        onStatusUpdated: (updatedUser, message) {
          setState(() {
            _users = _users.map((item) {
              if (int.tryParse(item['UserID'].toString()) == userId) {
                return {...item, 'AccountStatus': updatedUser['AccountStatus']};
              }
              return item;
            }).toList();
          });
          _showSnack(message);
        },
        onError: (msg) => _showSnack(msg, isError: true),
      ),
    );
  }

  Widget _buildUserCard(Map<String, dynamic> user) {
    final fullName = (user['FullName'] ?? 'User').toString();
    final email = (user['Email'] ?? '').toString();
    final role = (user['Role'] ?? '').toString();
    final roleColors = _getRoleColors(role);
    final approved = _isApproved(user);
    final suspended = (user['AccountStatus'] ?? '').toString() == 'Suspended';

    final statusBg = !approved
        ? const Color(0xFFFEF3C7)
        : suspended
        ? const Color(0xFFFEE2E2)
        : const Color(0xFFDCFCE7);
    final statusDot = !approved
        ? const Color(0xFFD97706)
        : suspended
        ? const Color(0xFFDC2626)
        : const Color(0xFF16A34A);
    final statusFg = !approved
        ? const Color(0xFF92400E)
        : suspended
        ? const Color(0xFF991B1B)
        : const Color(0xFF166534);
    final statusLabel = !approved
        ? 'Pending'
        : suspended
        ? 'Suspended'
        : 'Active';

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 11),
      child: InkWell(
        onTap: () => _openUserDetails(user),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppTheme.border),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: const Color(0xFFDBEAFE),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      fullName.isNotEmpty ? fullName[0].toUpperCase() : 'U',
                      style: const TextStyle(
                        fontSize: 18,
                        color: AppTheme.primary,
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
                          fullName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppTheme.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          email,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppTheme.textMuted,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Text(
                    '›',
                    style: TextStyle(color: AppTheme.textHint, fontSize: 25),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Divider(height: 1, color: Color(0xFFF1F5F9)),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: roleColors['bg'],
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Text(
                      role,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: roleColors['fg'],
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: statusBg,
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          margin: const EdgeInsets.only(right: 6),
                          decoration: BoxDecoration(
                            color: statusDot,
                            shape: BoxShape.circle,
                          ),
                        ),
                        Text(
                          statusLabel,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: statusFg,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visibleUsers = _filteredUsers;

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: RefreshIndicator(
        color: AppTheme.primary,
        onRefresh: () => _fetchUsers(refresh: true),
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            // Header
            Container(
              color: AppTheme.navyDark,
              padding: EdgeInsets.fromLTRB(
                20,
                MediaQuery.of(context).padding.top + 16,
                20,
                25,
              ),
              child: Row(
                children: [
                  InkWell(
                    onTap: () => Navigator.pop(context),
                    child: const Padding(
                      padding: EdgeInsets.only(right: 12),
                      child: Text(
                        '‹',
                        style: TextStyle(color: Colors.white, fontSize: 34),
                      ),
                    ),
                  ),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'User Management',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        SizedBox(height: 5),
                        Text(
                          'Manage registered platform users',
                          style: TextStyle(
                            color: Color(0xFF93C5FD),
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: const Color(0xFF243B60),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    alignment: Alignment.center,
                    child: const Text('👥', style: TextStyle(fontSize: 20)),
                  ),
                ],
              ),
            ),

            // Summary Card
            Container(
              margin: const EdgeInsets.all(18),
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(15),
                border: Border.all(color: AppTheme.border),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  Column(
                    children: [
                      const Text(
                        'TOTAL REGISTERED USERS',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.textHint,
                          letterSpacing: 0.6,
                        ),
                      ),
                      const SizedBox(height: 7),
                      Text(
                        '${_users.length}',
                        style: const TextStyle(
                          color: AppTheme.textPrimary,
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  Container(width: 1, height: 45, color: AppTheme.border),
                  Column(
                    children: [
                      const Text(
                        'PENDING APPROVALS',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.textHint,
                          letterSpacing: 0.6,
                        ),
                      ),
                      const SizedBox(height: 7),
                      Text(
                        '$_pendingCount',
                        style: const TextStyle(
                          color: Color(0xFFD97706),
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Search Input
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: TextField(
                controller: _searchController,
                onChanged: (val) => setState(() => _search = val),
                style: const TextStyle(
                  color: AppTheme.textPrimary,
                  fontSize: 13,
                ),
                decoration: InputDecoration(
                  hintText: 'Search by name or email...',
                  hintStyle: const TextStyle(
                    color: AppTheme.textHint,
                    fontSize: 13,
                  ),
                  prefixIcon: const Icon(
                    Icons.search,
                    color: AppTheme.textMuted,
                  ),
                  suffixIcon: _search.isNotEmpty
                      ? IconButton(
                          icon: const Icon(
                            Icons.close,
                            color: AppTheme.textMuted,
                            size: 18,
                          ),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _search = '');
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: AppTheme.surface,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 14,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(11),
                    borderSide: const BorderSide(color: AppTheme.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(11),
                    borderSide: const BorderSide(color: AppTheme.primaryLight),
                  ),
                ),
              ),
            ),

            // Role & Pending Filters
            SizedBox(
              height: 68,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 16,
                ),
                itemCount: _filters.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, index) {
                  final filter = _filters[index];
                  final active = _activeFilter == filter;
                  final label = filter == 'Pending'
                      ? 'Pending ($_pendingCount)'
                      : filter == 'All'
                      ? 'All (${_users.length})'
                      : filter;

                  return GestureDetector(
                    onTap: () => setState(() => _activeFilter = filter),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 15,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: active ? AppTheme.primary : AppTheme.surface,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: active ? AppTheme.primary : AppTheme.border,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        label,
                        style: TextStyle(
                          color: active ? Colors.white : AppTheme.textMuted,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),

            // List Header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 13),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Registered Users',
                    style: TextStyle(
                      color: AppTheme.textPrimary,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    '${visibleUsers.length} results',
                    style: const TextStyle(
                      color: AppTheme.textHint,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),

            if (_loading)
              const Padding(
                padding: EdgeInsets.only(top: 40),
                child: Center(
                  child: CircularProgressIndicator(color: AppTheme.primary),
                ),
              )
            else if (visibleUsers.isNotEmpty)
              ...visibleUsers.map((user) => _buildUserCard(user))
            else
              const Padding(
                padding: EdgeInsets.all(40),
                child: Column(
                  children: [
                    Text('🔍', style: TextStyle(fontSize: 35)),
                    SizedBox(height: 12),
                    Text(
                      'No users found',
                      style: TextStyle(
                        color: AppTheme.textPrimary,
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                    SizedBox(height: 7),
                    Text(
                      'Try another search or change the selected filter.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppTheme.textHint, fontSize: 12),
                    ),
                  ],
                ),
              ),

            const SizedBox(height: 35),
          ],
        ),
      ),
    );
  }
}

class _UserDetailsDialog extends StatefulWidget {
  final int userId;
  final Map<String, dynamic> initialUser;
  final String token;
  final String Function(dynamic) formatDate;
  final void Function(Map<String, dynamic> updatedUser, String message)
  onStatusUpdated;
  final void Function(String message) onError;

  const _UserDetailsDialog({
    required this.userId,
    required this.initialUser,
    required this.token,
    required this.formatDate,
    required this.onStatusUpdated,
    required this.onError,
  });

  @override
  State<_UserDetailsDialog> createState() => _UserDetailsDialogState();
}

class _UserDetailsDialogState extends State<_UserDetailsDialog> {
  Map<String, dynamic>? _selectedUser;
  bool _detailsLoading = true;
  bool _togglingAccess = false;

  @override
  void initState() {
    super.initState();
    _loadDetails();
  }

  Future<void> _loadDetails() async {
    try {
      final response = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/admin/users/${widget.userId}'),
        headers: {
          'Authorization': 'Bearer ${widget.token}',
          'Content-Type': 'application/json',
        },
      );

      if (!mounted) return;
      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        final userMap = (decoded is Map && decoded['user'] is Map)
            ? Map<String, dynamic>.from(decoded['user'] as Map)
            : widget.initialUser;
        setState(() {
          _selectedUser = userMap;
          _detailsLoading = false;
        });
      } else {
        setState(() {
          _selectedUser = widget.initialUser;
          _detailsLoading = false;
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _selectedUser = widget.initialUser;
        _detailsLoading = false;
      });
    }
  }

  Future<void> _handleToggleSuspension() async {
    final user = _selectedUser;
    if (user == null) return;

    final isApproved = user['IsApproved'] == true || user['IsApproved'] == 1;
    if (!isApproved) {
      widget.onError('Approve this user before changing their access.');
      return;
    }

    final isSuspended = (user['AccountStatus'] ?? '').toString() == 'Suspended';
    final fullName = (user['FullName'] ?? 'User').toString();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          isSuspended ? 'Restore User Access' : 'Suspend User Access',
        ),
        content: Text(
          isSuspended
              ? 'Restore access for $fullName?'
              : 'Suspend $fullName? They will no longer be able to access JournalManuscriptTracker.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(
              foregroundColor: isSuspended
                  ? const Color(0xFF16A34A)
                  : const Color(0xFFDC2626),
            ),
            child: Text(isSuspended ? 'Unsuspend' : 'Suspend'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _togglingAccess = true);
    try {
      final response = await http.patch(
        Uri.parse(
          '${ApiConfig.baseUrl}/admin/users/${widget.userId}/toggle-suspension',
        ),
        headers: {
          'Authorization': 'Bearer ${widget.token}',
          'Content-Type': 'application/json',
        },
      );

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      if (!mounted) return;
      setState(() => _togglingAccess = false);

      if (response.statusCode == 200 && data['user'] is Map) {
        final updated = Map<String, dynamic>.from(data['user'] as Map);
        setState(() {
          _selectedUser = {...user, 'AccountStatus': updated['AccountStatus']};
        });
        widget.onStatusUpdated(
          updated,
          data['message']?.toString() ?? 'User access updated.',
        );
      } else {
        widget.onError(
          data['message']?.toString() ?? 'Unable to update user access.',
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _togglingAccess = false);
      widget.onError('Unable to update user access.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = _selectedUser;
    final approved =
        user != null && (user['IsApproved'] == true || user['IsApproved'] == 1);
    final suspended =
        user != null && (user['AccountStatus'] ?? '').toString() == 'Suspended';

    final detailRows = user == null
        ? <List<String>>[]
        : [
            ['User ID', '${user['UserID'] ?? ''}'],
            ['Role', '${user['Role'] ?? ''}'],
            ['Research Domain', '${user['ResearchDomain'] ?? ''}'],
            ['Specialization', '${user['Specialization'] ?? ''}'],
            ['Affiliation', '${user['Affiliation'] ?? ''}'],
            ['Approval Status', approved ? 'Approved' : 'Pending Approval'],
            [
              'Access Status',
              !approved
                  ? 'Not Yet Approved'
                  : suspended
                  ? 'Suspended'
                  : 'Active',
            ],
            ['Registered On', widget.formatDate(user['CreatedAt'])],
          ];

    return Dialog(
      backgroundColor: AppTheme.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      insetPadding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.85,
          maxWidth: 460,
        ),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'User Details',
                    style: TextStyle(
                      fontSize: 19,
                      color: AppTheme.textPrimary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close, color: AppTheme.textMuted),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (_detailsLoading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 40),
                  child: CircularProgressIndicator(color: AppTheme.primary),
                )
              else if (user != null)
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        Container(
                          width: 65,
                          height: 65,
                          decoration: BoxDecoration(
                            color: const Color(0xFFDBEAFE),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            (user['FullName'] ?? 'U')
                                .toString()
                                .substring(0, 1)
                                .toUpperCase(),
                            style: const TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.primary,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          (user['FullName'] ?? '').toString(),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          (user['Email'] ?? '').toString(),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: AppTheme.textMuted,
                            fontSize: 12,
                          ),
                        ),
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 18),
                          child: Divider(height: 1, color: AppTheme.border),
                        ),
                        ...detailRows.map((row) {
                          final val = row[1].trim();
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 14),
                            child: SizedBox(
                              width: double.infinity,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    row[0],
                                    style: const TextStyle(
                                      color: AppTheme.textHint,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    val.isEmpty || val == 'null'
                                        ? 'Not provided'
                                        : val,
                                    style: const TextStyle(
                                      color: AppTheme.textPrimary,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
                ),
              if (user != null && approved && user['Role'] != 'Admin') ...[
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton(
                    onPressed: _togglingAccess ? null : _handleToggleSuspension,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: suspended
                          ? const Color(0xFF16A34A)
                          : const Color(0xFFDC2626),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      elevation: 0,
                    ),
                    child: _togglingAccess
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2.2,
                            ),
                          )
                        : Text(
                            suspended
                                ? 'Unsuspend User Access'
                                : 'Suspend User Access',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(context),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    elevation: 0,
                  ),
                  child: const Text(
                    'Close',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
