import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_config.dart';
import 'editor_manuscript_details_screen.dart';

class EditorManuscriptsScreen extends StatefulWidget {
  final String? token;
  final String initialFilter;
  final int? publicationId;
  final String? publicationTitle;
  final String? publicationFilter;

  const EditorManuscriptsScreen({
    super.key,
    this.token,
    this.initialFilter = 'All',
    this.publicationId,
    this.publicationTitle,
    this.publicationFilter,
  });

  @override
  State<EditorManuscriptsScreen> createState() =>
      _EditorManuscriptsScreenState();
}

class _EditorManuscriptsScreenState extends State<EditorManuscriptsScreen> {
  final TextEditingController _searchController = TextEditingController();

  String _token = '';
  String _selectedFilter = 'All';
  String _searchQuery = '';
  List _manuscripts = [];
  bool _isLoading = true;
  String? _errorMessage;

  final List<String> _filters = const [
    'All',
    'Submitted',
    'UnderReview',
    'RevisionRequired',
    'Accepted',
    'Rejected',
    'DeskRejected',
    'Published',
  ];

  @override
  void initState() {
    super.initState();
    _selectedFilter = widget.initialFilter;
    if (widget.publicationFilter != null &&
        widget.publicationFilter!.trim().isNotEmpty) {
      _searchQuery = widget.publicationFilter!.trim();
      _searchController.text = _searchQuery;
    }
    _initAndLoad();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _initAndLoad() async {
    final prefs = await SharedPreferences.getInstance();
    _token = (widget.token != null && widget.token!.isNotEmpty)
        ? widget.token!
        : (prefs.getString('token') ?? '');
    await _loadManuscripts();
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
    return 'Not available';
  }

  String _pubDomain(Map<String, dynamic> m) {
    if (m['Publication'] is Map && m['Publication']['ResearchDomain'] != null) {
      return m['Publication']['ResearchDomain'].toString();
    }
    if ((m['ResearchDomain'] ?? '').toString().isNotEmpty) {
      return m['ResearchDomain'].toString();
    }
    return 'Not specified';
  }

  Future<void> _loadManuscripts() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final response = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/editor/manuscripts'),
        headers: {
          'Authorization': 'Bearer $_token',
          'Content-Type': 'application/json',
        },
      );

      final data = _safeDecode(response.body);
      if (response.statusCode == 200) {
        final rawList =
            (data['manuscripts'] as List?) ?? (data['data'] as List?) ?? [];
        if (!mounted) return;
        setState(() {
          _manuscripts = rawList
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
          _isLoading = false;
        });
      } else {
        if (!mounted) return;
        setState(() {
          _errorMessage =
              data['message']?.toString() ?? 'Unable to load manuscripts.';
          _isLoading = false;
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Network error while loading manuscripts.';
        _isLoading = false;
      });
    }
  }

  List get _filteredManuscripts {
    return _manuscripts.where((m) {
      if (widget.publicationId != null) {
        final mPubId = int.tryParse((m['PublicationID'] ?? '').toString());
        if (mPubId != widget.publicationId) return false;
      }

      final status = (m['CurrentStatus'] ?? '').toString();
      if (_selectedFilter != 'All' && status != _selectedFilter) {
        return false;
      }

      if (_searchQuery.trim().isEmpty) return true;

      final q = _searchQuery.trim().toLowerCase();
      final title = (m['Title'] ?? '').toString().toLowerCase();
      final author = _authorName(m).toLowerCase();
      final pub = _pubTitle(m).toLowerCase();
      final keywords = (m['Keywords'] ?? '').toString().toLowerCase();
      final idStr = (m['ManuscriptID'] ?? '').toString();

      return title.contains(q) ||
          author.contains(q) ||
          pub.contains(q) ||
          keywords.contains(q) ||
          idStr.contains(q);
    }).toList();
  }

  String _getStatusLabel(String status) {
    const labels = {
      'All': 'All',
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

  Color _statusBg(String status) {
    switch (status) {
      case 'Submitted':
        return const Color(0xFFDBEAFE);
      case 'UnderReview':
        return const Color(0xFFFEF3C7);
      case 'RevisionRequired':
        return const Color(0xFFFFEDD5);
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
        return const Color(0xFF1D4ED8);
      case 'UnderReview':
        return const Color(0xFFB45309);
      case 'RevisionRequired':
        return const Color(0xFFC2410C);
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

  String _formatDate(dynamic raw) {
    if (raw == null) return 'Not available';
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

  @override
  Widget build(BuildContext context) {
    final items = _filteredManuscripts;

    return Scaffold(
      backgroundColor: const Color(0xFFF4F7FB),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F172A),
        foregroundColor: Colors.white,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Manuscripts',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
            ),
            Text(
              widget.publicationTitle ?? 'All assigned publications',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11.5, color: Color(0xFFCBD5E1)),
            ),
          ],
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _loadManuscripts,
        color: const Color(0xFF2563EB),
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _errorMessage != null
            ? ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  const SizedBox(height: 60),
                  Text(
                    _errorMessage!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.red),
                  ),
                  const SizedBox(height: 12),
                  Center(
                    child: ElevatedButton(
                      onPressed: _loadManuscripts,
                      child: const Text('Retry'),
                    ),
                  ),
                ],
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                children: [
                  // Summary Card
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2563EB),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${items.length}',
                          style: const TextStyle(
                            fontSize: 32,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          widget.publicationTitle != null
                              ? 'Manuscripts in this publication'
                              : 'Total manuscripts found',
                          style: const TextStyle(
                            color: Color(0xFFDBEAFE),
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Search Bar
                  TextField(
                    controller: _searchController,
                    onChanged: (val) => setState(() => _searchQuery = val),
                    decoration: InputDecoration(
                      hintText: 'Search title, author or ID...',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear),
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _searchQuery = '');
                              },
                            )
                          : null,
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: const EdgeInsets.symmetric(vertical: 0),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(13),
                        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(13),
                        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Filter by Status
                  const Text(
                    'Filter by Status',
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF172554),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 36,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _filters.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (context, index) {
                        final filter = _filters[index];
                        final active = _selectedFilter == filter;
                        return ChoiceChip(
                          label: Text(_getStatusLabel(filter)),
                          selected: active,
                          selectedColor: const Color(0xFF2563EB),
                          backgroundColor: Colors.white,
                          labelStyle: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: active
                                ? Colors.white
                                : const Color(0xFF64748B),
                          ),
                          onSelected: (_) =>
                              setState(() => _selectedFilter = filter),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 18),

                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Manuscript List',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF172554),
                        ),
                      ),
                      Text(
                        '${items.length} results',
                        style: const TextStyle(
                          color: Color(0xFF64748B),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  if (items.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(25),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Column(
                        children: [
                          Text(
                            'No Manuscripts Found',
                            style: TextStyle(
                              fontSize: 16,
                              color: Color(0xFF172554),
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          SizedBox(height: 8),
                          Text(
                            'Try changing your search or status filter.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Color(0xFF64748B),
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    ...items.map((m) => _buildManuscriptCard(m)),
                ],
              ),
      ),
    );
  }

  Widget _buildManuscriptCard(Map<String, dynamic> m) {
    final status = (m['CurrentStatus'] ?? 'Submitted').toString();
    final id = int.tryParse(m['ManuscriptID'].toString()) ?? 0;

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 14),
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFE8EDF4)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () async {
          if (id <= 0) return;
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => EditorManuscriptDetailsScreen(
                manuscriptId: id,
                token: _token,
              ),
            ),
          );
          _loadManuscripts();
        },
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'MANUSCRIPT #$id',
                    style: const TextStyle(
                      color: Color(0xFF94A3B8),
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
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
                      _getStatusLabel(status),
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: _statusFg(status),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                (m['Title'] ?? 'Untitled').toString(),
                style: const TextStyle(
                  color: Color(0xFF172554),
                  fontSize: 16.5,
                  fontWeight: FontWeight.w800,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 12),
              _miniField('Publication', _pubTitle(m)),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: _miniField('Main Author', _authorName(m))),
                  Expanded(
                    child: _miniField(
                      'Current Version',
                      'v${m['CurrentVersion'] ?? 1}',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: _miniField('Research Domain', _pubDomain(m))),
                  Expanded(
                    child: _miniField(
                      'Submitted Date',
                      _formatDate(m['SubmittedDate']),
                    ),
                  ),
                ],
              ),
              const Divider(height: 22, color: Color(0xFFE8EDF4)),
              const Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'View manuscript details',
                    style: TextStyle(
                      color: Color(0xFF2563EB),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: Color(0xFF2563EB),
                    size: 24,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _miniField(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: Color(0xFF94A3B8),
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          style: const TextStyle(
            color: Color(0xFF334155),
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}
