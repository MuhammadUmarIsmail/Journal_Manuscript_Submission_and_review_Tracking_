import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_config.dart';
import 'reviewer_assignment_details_screen.dart';

class ReviewerAssignmentsScreen extends StatefulWidget {
  final String? token;
  final String initialFilter;

  const ReviewerAssignmentsScreen({
    super.key,
    this.token,
    this.initialFilter = 'All',
  });

  @override
  State<ReviewerAssignmentsScreen> createState() =>
      _ReviewerAssignmentsScreenState();
}

class _ReviewerAssignmentsScreenState extends State<ReviewerAssignmentsScreen> {
  String _token = '';
  String _activeFilter = 'All';
  List _assignments = [];
  bool _isLoading = true;
  int? _actionLoadingId;
  String? _errorMessage;

  final List<String> _filters = const [
    'All',
    'Pending',
    'Accepted',
    'Completed',
    'Rejected',
  ];

  @override
  void initState() {
    super.initState();
    _activeFilter = widget.initialFilter;
    _initAndLoad();
  }

  Future<void> _initAndLoad() async {
    final prefs = await SharedPreferences.getInstance();
    _token = (widget.token != null && widget.token!.isNotEmpty)
        ? widget.token!
        : (prefs.getString('token') ?? '');
    await _fetchAssignments();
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

  Future<void> _fetchAssignments() async {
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
              data['message']?.toString() ?? 'Unable to load assignments.';
          _isLoading = false;
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Network error while loading assignments.';
        _isLoading = false;
      });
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
      ),
    );
  }

  Future<void> _handleAccept(int assignmentId) async {
    setState(() => _actionLoadingId = assignmentId);
    try {
      final response = await http.patch(
        Uri.parse(
          '${ApiConfig.baseUrl}/reviewer/assignments/$assignmentId/accept',
        ),
        headers: {
          'Authorization': 'Bearer $_token',
          'Content-Type': 'application/json',
        },
      );

      final data = _safeDecode(response.body);
      if (!mounted) return;
      setState(() => _actionLoadingId = null);

      if (response.statusCode == 200 || response.statusCode == 201) {
        _showSnack(
          data['message']?.toString() ??
              'Review assignment accepted successfully.',
        );
        await _fetchAssignments();
      } else {
        _showSnack(
          data['message']?.toString() ?? 'Unable to accept assignment.',
          isError: true,
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _actionLoadingId = null);
      _showSnack('Network error while accepting assignment.', isError: true);
    }
  }

  Future<void> _handleReject(int assignmentId) async {
    setState(() => _actionLoadingId = assignmentId);
    try {
      final response = await http.patch(
        Uri.parse(
          '${ApiConfig.baseUrl}/reviewer/assignments/$assignmentId/reject',
        ),
        headers: {
          'Authorization': 'Bearer $_token',
          'Content-Type': 'application/json',
        },
      );

      final data = _safeDecode(response.body);
      if (!mounted) return;
      setState(() => _actionLoadingId = null);

      if (response.statusCode == 200 || response.statusCode == 201) {
        _showSnack(
          data['message']?.toString() ?? 'Review assignment rejected.',
        );
        await _fetchAssignments();
      } else {
        _showSnack(
          data['message']?.toString() ?? 'Unable to reject assignment.',
          isError: true,
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _actionLoadingId = null);
      _showSnack('Network error while rejecting assignment.', isError: true);
    }
  }

  String _assignmentStatus(Map<String, dynamic> item) {
    return (item['AssignmentStatus'] ?? item['Status'] ?? 'Pending').toString();
  }

  List get _filteredAssignments {
    if (_activeFilter == 'All') return _assignments;
    return _assignments.where((item) {
      final st = _assignmentStatus(item);
      if (_activeFilter == 'Rejected') {
        return st == 'Rejected' || st == 'Declined';
      }
      return st == _activeFilter;
    }).toList();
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
    if (raw == null) return 'Not specified';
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
    _fetchAssignments();
  }

  @override
  Widget build(BuildContext context) {
    final items = _filteredAssignments;

    return Scaffold(
      backgroundColor: const Color(0xFFF4F7FB),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F172A),
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'My Assignments',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
            ),
            Text(
              'Manage your manuscript review invitations',
              style: TextStyle(fontSize: 11.5, color: Color(0xFFCBD5E1)),
            ),
          ],
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _fetchAssignments,
        color: const Color(0xFF2563EB),
        child: _isLoading
            ? const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(color: Color(0xFF2563EB)),
                    SizedBox(height: 12),
                    Text(
                      'Loading Assignments...',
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
                  Text(
                    _errorMessage!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.red),
                  ),
                  const SizedBox(height: 12),
                  Center(
                    child: ElevatedButton(
                      onPressed: _fetchAssignments,
                      child: const Text('Retry'),
                    ),
                  ),
                ],
              )
            : Column(
                children: [
                  const SizedBox(height: 14),
                  // SUMMARY CARD
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.symmetric(horizontal: 18),
                    padding: const EdgeInsets.all(17),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${_assignments.length}',
                          style: const TextStyle(
                            fontSize: 27,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF2563EB),
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Total Review Assignments',
                          style: TextStyle(
                            fontSize: 12,
                            color: Color(0xFF64748B),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // FILTERS
                  SizedBox(
                    height: 38,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      itemCount: _filters.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (context, index) {
                        final filter = _filters[index];
                        final active = _activeFilter == filter;
                        return ChoiceChip(
                          label: Text(filter),
                          selected: active,
                          selectedColor: const Color(0xFF2563EB),
                          backgroundColor: Colors.white,
                          labelStyle: TextStyle(
                            color: active
                                ? Colors.white
                                : const Color(0xFF64748B),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                          onSelected: (_) =>
                              setState(() => _activeFilter = filter),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 12),

                  // LIST
                  Expanded(
                    child: items.isEmpty
                        ? ListView(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 12,
                            ),
                            children: [
                              Container(
                                padding: const EdgeInsets.all(25),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(13),
                                ),
                                child: const Column(
                                  children: [
                                    Text(
                                      'No assignments found',
                                      style: TextStyle(
                                        color: Color(0xFF243247),
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    SizedBox(height: 7),
                                    Text(
                                      'There are no assignments in this category.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: Color(0xFF8490A3),
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(18, 0, 18, 30),
                            itemCount: items.length,
                            itemBuilder: (context, index) {
                              final item = items[index];
                              final status = _assignmentStatus(item);
                              final assignId =
                                  int.tryParse(
                                    item['AssignmentID'].toString(),
                                  ) ??
                                  0;
                              final isProcessing = _actionLoadingId == assignId;

                              final manuscript = item['Manuscript'] is Map
                                  ? item['Manuscript'] as Map
                                  : {};
                              final publication =
                                  manuscript['Publication'] is Map
                                  ? manuscript['Publication'] as Map
                                  : {};

                              final title =
                                  (manuscript['Title'] ??
                                          item['Title'] ??
                                          'Manuscript Assignment')
                                      .toString();
                              final pubTitle =
                                  (publication['Title'] ??
                                          item['PublicationTitle'] ??
                                          'Publication')
                                      .toString();

                              return Container(
                                margin: const EdgeInsets.only(bottom: 13),
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(13),
                                  border: Border.all(
                                    color: const Color(0xFFE2E8F0),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      title,
                                      maxLines: 3,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Color(0xFF243247),
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                        height: 1.4,
                                      ),
                                    ),
                                    const SizedBox(height: 7),
                                    Text(
                                      pubTitle,
                                      style: const TextStyle(
                                        color: Color(0xFF2563EB),
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 13),
                                    _infoRow(
                                      'Version',
                                      '${item['VersionNumber'] ?? 1}',
                                    ),
                                    _infoRow(
                                      'Assigned Date',
                                      _formatDate(item['AssignedDate']),
                                    ),
                                    _infoRow(
                                      'Due Date',
                                      _formatDate(item['DueDate']),
                                    ),
                                    const Divider(
                                      height: 20,
                                      color: Color(0xFFF1F5F9),
                                    ),
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 11,
                                            vertical: 7,
                                          ),
                                          decoration: BoxDecoration(
                                            color: _statusBg(status),
                                            borderRadius: BorderRadius.circular(
                                              20,
                                            ),
                                          ),
                                          child: Text(
                                            status,
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w800,
                                              color: _statusFg(status),
                                            ),
                                          ),
                                        ),
                                        TextButton(
                                          style: TextButton.styleFrom(
                                            backgroundColor: const Color(
                                              0xFFEAF1FF,
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 13,
                                              vertical: 9,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                          ),
                                          onPressed: () =>
                                              _openAssignment(item),
                                          child: const Text(
                                            'View Details',
                                            style: TextStyle(
                                              color: Color(0xFF2563EB),
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),

                                    // PENDING ACTIONS
                                    if (status == 'Pending') ...[
                                      const SizedBox(height: 14),
                                      Row(
                                        children: [
                                          Expanded(
                                            child: ElevatedButton(
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor: const Color(
                                                  0xFF16A34A,
                                                ),
                                                foregroundColor: Colors.white,
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      vertical: 12,
                                                    ),
                                                shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(9),
                                                ),
                                              ),
                                              onPressed:
                                                  (isProcessing ||
                                                      assignId <= 0)
                                                  ? null
                                                  : () =>
                                                        _handleAccept(assignId),
                                              child: isProcessing
                                                  ? const SizedBox(
                                                      width: 18,
                                                      height: 18,
                                                      child:
                                                          CircularProgressIndicator(
                                                            strokeWidth: 2,
                                                            color: Colors.white,
                                                          ),
                                                    )
                                                  : const Text(
                                                      'Accept',
                                                      style: TextStyle(
                                                        fontSize: 12,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                      ),
                                                    ),
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: TextButton(
                                              style: TextButton.styleFrom(
                                                backgroundColor: const Color(
                                                  0xFFFEE2E2,
                                                ),
                                                foregroundColor: const Color(
                                                  0xFFDC2626,
                                                ),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      vertical: 12,
                                                    ),
                                                shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(9),
                                                ),
                                              ),
                                              onPressed:
                                                  (isProcessing ||
                                                      assignId <= 0)
                                                  ? null
                                                  : () =>
                                                        _handleReject(assignId),
                                              child: const Text(
                                                'Reject',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],

                                    // ACCEPTED ACTION
                                    if (status == 'Accepted') ...[
                                      const SizedBox(height: 14),
                                      SizedBox(
                                        width: double.infinity,
                                        child: ElevatedButton(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: const Color(
                                              0xFF2563EB,
                                            ),
                                            foregroundColor: Colors.white,
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 13,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(9),
                                            ),
                                          ),
                                          onPressed: () =>
                                              _openAssignment(item),
                                          child: const Text(
                                            'Start Review',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],

                                    // COMPLETED MESSAGE
                                    if (status == 'Completed') ...[
                                      const SizedBox(height: 13),
                                      Container(
                                        width: double.infinity,
                                        padding: const EdgeInsets.all(11),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFDCFCE7),
                                          borderRadius: BorderRadius.circular(
                                            9,
                                          ),
                                        ),
                                        alignment: Alignment.center,
                                        child: const Text(
                                          '✓ Review submitted',
                                          style: TextStyle(
                                            color: Color(0xFF15803D),
                                            fontWeight: FontWeight.w800,
                                            fontSize: 11.5,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(color: Color(0xFF8490A3), fontSize: 11.5),
          ),
          Text(
            value,
            style: const TextStyle(
              color: Color(0xFF334155),
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
