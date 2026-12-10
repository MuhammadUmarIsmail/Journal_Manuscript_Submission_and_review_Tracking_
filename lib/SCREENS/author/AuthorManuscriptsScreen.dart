import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_config.dart';
import 'AuthorDashboardScreen.dart';
import 'AuthorManuscriptDetailsScreen.dart';
import 'AuthorSubmitManuscriptScreen.dart';

class AuthorManuscriptsScreen extends StatefulWidget {
  final String? token;
  final String initialFilter;

  const AuthorManuscriptsScreen({
    super.key,
    this.token,
    this.initialFilter = 'All',
  });

  @override
  State<AuthorManuscriptsScreen> createState() =>
      _AuthorManuscriptsScreenState();
}

class _AuthorManuscriptsScreenState extends State<AuthorManuscriptsScreen> {
  static const Color _primary = Color(0xFF2563EB);
  static const Color _background = Color(0xFFF4F7FB);
  static const Color _white = Color(0xFFFFFFFF);
  static const Color _text = Color(0xFF172033);
  static const Color _muted = Color(0xFF7B8798);
  static const Color _border = Color(0xFFE8EDF4);
  static const Color _green = Color(0xFF16A34A);
  static const Color _orange = Color(0xFFEA8A16);
  static const Color _red = Color(0xFFDC2626);
  static const Color _purple = Color(0xFF9333EA);

  static const List<String> _filters = [
    'All',
    'Submitted',
    'UnderReview',
    'RevisionRequired',
    'Accepted',
    'Published',
    'Rejected',
  ];

  final TextEditingController _searchController = TextEditingController();
  String _token = '';
  List _manuscripts = [];
  String _activeFilter = 'All';
  String _search = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _activeFilter = widget.initialFilter;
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
    await _fetchManuscripts();
  }

  Future<void> _fetchManuscripts({bool isRefresh = false}) async {
    if (!mounted) return;
    if (!isRefresh) setState(() => _loading = true);

    try {
      final response = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/manuscripts/my'),
        headers: {
          'Authorization': 'Bearer $_token',
          'Content-Type': 'application/json',
        },
      );

      if (!mounted) return;

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        List rawList = [];
        if (decoded is List) {
          rawList = decoded;
        } else if (decoded is Map) {
          rawList =
              (decoded['manuscripts'] as List?) ??
              (decoded['data'] as List?) ??
              [];
        }
        setState(() {
          _manuscripts = rawList
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
          _loading = false;
        });
      } else {
        final err = _safeDecode(response.body);
        setState(() => _loading = false);
        _showError(err['message']?.toString() ?? 'Unable to load manuscripts');
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
      _showError('Unable to load manuscripts');
    }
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
      case 'Submitted':
        return _purple;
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

  List get _filteredManuscripts {
    return _manuscripts.where((item) {
      final status = (item['CurrentStatus'] ?? '').toString();
      final matchesStatus =
          _activeFilter == 'All' ||
          (_activeFilter == 'InPipeline'
              ? [
                  'Submitted',
                  'DeskAccepted',
                  'UnderReview',
                  'RevisionSubmitted',
                ].contains(status)
              : status == _activeFilter);

      final query = _search.toLowerCase().trim();
      final title = (item['Title'] ?? '').toString().toLowerCase();
      final pub = item['Publication'] is Map
          ? Map<String, dynamic>.from(item['Publication'] as Map)
          : null;
      final pubTitle = (pub?['Title'] ?? item['PublicationTitle'] ?? '')
          .toString()
          .toLowerCase();
      final idStr = (item['ManuscriptID'] ?? '').toString();

      final matchesSearch =
          query.isEmpty ||
          title.contains(query) ||
          pubTitle.contains(query) ||
          idStr.contains(query);

      return matchesStatus && matchesSearch;
    }).toList();
  }

  Future<void> _openScreen(Widget screen) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    await _fetchManuscripts(isRefresh: true);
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
    final pubType = (pub?['Type'] ?? item['PublicationType'] ?? 'Publication')
        .toString();
    final msId = int.tryParse(item['ManuscriptID'].toString()) ?? 0;

    return Padding(
      padding: const EdgeInsets.only(bottom: 13),
      child: InkWell(
        onTap: () {
          if (msId <= 0) return;
          _openScreen(
            AuthorManuscriptDetailsScreen(manuscriptId: msId, token: _token),
          );
        },
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: _white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 43,
                    height: 43,
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    alignment: Alignment.center,
                    child: const Text(
                      'M',
                      style: TextStyle(
                        color: _primary,
                        fontSize: 20,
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
                          'Manuscript #${item['ManuscriptID']}',
                          style: const TextStyle(color: _muted, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    '›',
                    style: TextStyle(color: _muted, fontSize: 27),
                  ),
                ],
              ),
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(top: 15),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Publication',
                      style: TextStyle(
                        color: _muted,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      pubTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: _text,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      pubType,
                      style: const TextStyle(color: _primary, fontSize: 10),
                    ),
                  ],
                ),
              ),
              Container(
                margin: const EdgeInsets.symmetric(vertical: 13),
                height: 1,
                color: _border,
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Submitted',
                        style: TextStyle(color: _muted, fontSize: 10),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        _formatDate(item['SubmittedDate']),
                        style: const TextStyle(
                          color: _text,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Version',
                        style: TextStyle(color: _muted, fontSize: 10),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        '${item['CurrentVersion'] ?? 1}',
                        style: const TextStyle(
                          color: _text,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      const Text(
                        'Status',
                        style: TextStyle(color: _muted, fontSize: 10),
                      ),
                      const SizedBox(height: 5),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          _formatStatus(status),
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: statusColor,
                          ),
                        ),
                      ),
                    ],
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
    final visibleList = _filteredManuscripts;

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
                'Loading manuscripts...',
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
          onRefresh: () => _fetchManuscripts(isRefresh: true),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 35),
            children: [
              // Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'JournalManuscriptTracker',
                          style: TextStyle(
                            color: _primary,
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        SizedBox(height: 12),
                        Text(
                          'My Manuscripts',
                          style: TextStyle(
                            fontSize: 25,
                            fontWeight: FontWeight.w800,
                            color: _text,
                          ),
                        ),
                        SizedBox(height: 6),
                        Text(
                          'Manage and track your research submissions',
                          style: TextStyle(color: _muted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  InkWell(
                    onTap: () {
                      if (Navigator.canPop(context)) {
                        Navigator.pop(context);
                      } else {
                        Navigator.pushReplacement(
                          context,
                          MaterialPageRoute(
                            builder: (_) =>
                                AuthorDashboardScreen(token: _token),
                          ),
                        );
                      }
                    },
                    borderRadius: BorderRadius.circular(13),
                    child: Container(
                      height: 42,
                      width: 42,
                      decoration: BoxDecoration(
                        color: _white,
                        borderRadius: BorderRadius.circular(13),
                      ),
                      alignment: Alignment.center,
                      child: const Text(
                        '‹',
                        style: TextStyle(
                          color: _primary,
                          fontSize: 32,
                          height: 1.1,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),

              // Summary Card
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: _primary,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Total Manuscripts',
                      style: TextStyle(color: Color(0xFFDBEAFE), fontSize: 13),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '${_manuscripts.length}',
                      style: const TextStyle(
                        color: _white,
                        fontSize: 35,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Research papers submitted by you',
                      style: TextStyle(color: Color(0xFFDBEAFE), fontSize: 12),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Search Box
              Container(
                height: 50,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: _white,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: _border),
                ),
                child: Row(
                  children: [
                    const Text(
                      '⌕',
                      style: TextStyle(fontSize: 24, color: _muted),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _searchController,
                        onChanged: (val) => setState(() => _search = val),
                        style: const TextStyle(color: _text, fontSize: 13),
                        decoration: const InputDecoration(
                          hintText: 'Search by title or publication...',
                          hintStyle: TextStyle(
                            color: Color(0xFF9AA5B5),
                            fontSize: 13,
                          ),
                          border: InputBorder.none,
                          isDense: true,
                        ),
                      ),
                    ),
                    if (_search.isNotEmpty)
                      GestureDetector(
                        onTap: () {
                          _searchController.clear();
                          setState(() => _search = '');
                        },
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 5),
                          child: Text(
                            '×',
                            style: TextStyle(fontSize: 23, color: _muted),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 22),

              // Filter by Status
              const Text(
                'Filter by Status',
                style: TextStyle(
                  color: _text,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(bottom: 16),
                child: Row(
                  children: _filters.map((filter) {
                    final selected = _activeFilter == filter;
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: GestureDetector(
                        onTap: () => setState(() => _activeFilter = filter),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 15,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: selected ? _primary : _white,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: selected ? _primary : _border,
                            ),
                          ),
                          child: Text(
                            filter == 'All' ? 'All' : _formatStatus(filter),
                            style: TextStyle(
                              color: selected ? _white : _muted,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),

              // List Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Your Submissions',
                    style: TextStyle(
                      color: _text,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    '${visibleList.length} found',
                    style: const TextStyle(color: _muted, fontSize: 12),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              if (visibleList.isEmpty)
                Container(
                  padding: const EdgeInsets.all(25),
                  margin: const EdgeInsets.only(bottom: 20),
                  decoration: BoxDecoration(
                    color: _white,
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(color: _border),
                  ),
                  child: Column(
                    children: [
                      const Text(
                        'No manuscripts found',
                        style: TextStyle(
                          fontSize: 16,
                          color: _text,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _manuscripts.isEmpty
                            ? "You haven't submitted any manuscripts yet."
                            : 'Try another search or status filter.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 12,
                          color: _muted,
                          height: 1.5,
                        ),
                      ),
                      if (_manuscripts.isEmpty) ...[
                        const SizedBox(height: 18),
                        ElevatedButton(
                          onPressed: () => _openScreen(
                            AuthorSubmitManuscriptScreen(token: _token),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _primary,
                            foregroundColor: _white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 12,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child: const Text(
                            'Submit Manuscript',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                )
              else
                ...visibleList.map((item) => _manuscriptCard(item)),

              // Bottom Action
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () =>
                      _openScreen(AuthorSubmitManuscriptScreen(token: _token)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _primary,
                    foregroundColor: _white,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13),
                    ),
                    elevation: 0,
                  ),
                  child: const Text(
                    '+ Submit New Manuscript',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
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
}
