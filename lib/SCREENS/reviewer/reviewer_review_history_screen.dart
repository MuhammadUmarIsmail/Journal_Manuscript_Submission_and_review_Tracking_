import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_config.dart';
import 'reviewer_assignment_details_screen.dart';

class ReviewerReviewHistoryScreen extends StatefulWidget {
  final String? token;

  const ReviewerReviewHistoryScreen({super.key, this.token});

  @override
  State<ReviewerReviewHistoryScreen> createState() =>
      _ReviewerReviewHistoryScreenState();
}

class _ReviewerReviewHistoryScreenState
    extends State<ReviewerReviewHistoryScreen> {
  String _token = '';
  List _reviews = [];
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _initAndLoad();
  }

  Future<void> _initAndLoad() async {
    final prefs = await SharedPreferences.getInstance();
    _token = (widget.token != null && widget.token!.isNotEmpty)
        ? widget.token!
        : (prefs.getString('token') ?? '');
    await _fetchHistory();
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

  Future<void> _fetchHistory() async {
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
        final completed = rawList
            .map((e) => Map<String, dynamic>.from(e as Map))
            .where((item) {
              final status = (item['AssignmentStatus'] ?? item['Status'] ?? '')
                  .toString();
              return status == 'Completed';
            })
            .toList();

        if (!mounted) return;
        setState(() {
          _reviews = completed;
          _isLoading = false;
        });
      } else {
        if (!mounted) return;
        setState(() {
          _errorMessage =
              data['message']?.toString() ?? 'Unable to load review history.';
          _isLoading = false;
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Network error while loading review history.';
        _isLoading = false;
      });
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

  Map<String, dynamic>? _getReview(Map<String, dynamic> item) {
    if (item['Reviews'] is List && (item['Reviews'] as List).isNotEmpty) {
      final first = (item['Reviews'] as List).first;
      if (first is Map) return Map<String, dynamic>.from(first);
    }
    if (item['Review'] is Map) {
      return Map<String, dynamic>.from(item['Review'] as Map);
    }
    return null;
  }

  String _getRecommendationLabel(String? value) {
    const labels = {
      'Accept': 'Accept',
      'MinorRevision': 'Minor Revision',
      'MajorRevision': 'Major Revision',
      'Reject': 'Reject',
    };
    if (value == null) return 'Not available';
    return labels[value] ?? 'Not available';
  }

  @override
  Widget build(BuildContext context) {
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
              'Review History',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
            ),
            Text(
              'Your previously submitted reviews',
              style: TextStyle(fontSize: 11.5, color: Color(0xFFCBD5E1)),
            ),
          ],
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _fetchHistory,
        color: const Color(0xFF2563EB),
        child: _isLoading
            ? const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(color: Color(0xFF2563EB)),
                    SizedBox(height: 12),
                    Text(
                      'Loading review history...',
                      style: TextStyle(
                        color: Color(0xFF64748B),
                        fontSize: 12.5,
                      ),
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
                      onPressed: _fetchHistory,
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
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${_reviews.length}',
                          style: const TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF2563EB),
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Completed Reviews',
                          style: TextStyle(
                            color: Color(0xFF64748B),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 15),

                  // REVIEW LIST
                  Expanded(
                    child: _reviews.isEmpty
                        ? ListView(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 10,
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
                                      'No review history yet',
                                      style: TextStyle(
                                        color: Color(0xFF172B4D),
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    SizedBox(height: 8),
                                    Text(
                                      'Your completed manuscript reviews will appear here.',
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
                            itemCount: _reviews.length,
                            itemBuilder: (context, index) {
                              final item = _reviews[index];
                              final review = _getReview(item);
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
                                          'Manuscript')
                                      .toString();
                              final pubTitle =
                                  (publication['Title'] ??
                                          item['PublicationTitle'] ??
                                          'Publication')
                                      .toString();
                              final assignId =
                                  int.tryParse(
                                    item['AssignmentID'].toString(),
                                  ) ??
                                  0;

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
                                            color: const Color(0xFFDCFCE7),
                                            borderRadius: BorderRadius.circular(
                                              20,
                                            ),
                                          ),
                                          child: const Text(
                                            'Completed',
                                            style: TextStyle(
                                              color: Color(0xFF15803D),
                                              fontSize: 10,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                        Text(
                                          _formatDate(
                                            review?['SubmittedDate'] ??
                                                item['AssignedDate'],
                                          ),
                                          style: const TextStyle(
                                            color: Color(0xFF8490A3),
                                            fontSize: 10.5,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 13),
                                    Text(
                                      title,
                                      style: const TextStyle(
                                        color: Color(0xFF172B4D),
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                        height: 1.4,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      pubTitle,
                                      style: const TextStyle(
                                        color: Color(0xFF2563EB),
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const Divider(
                                      height: 28,
                                      color: Color(0xFFE2E8F0),
                                    ),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              const Text(
                                                'SCORE',
                                                style: TextStyle(
                                                  color: Color(0xFF94A3B8),
                                                  fontSize: 9.5,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                              const SizedBox(height: 7),
                                              RichText(
                                                text: TextSpan(
                                                  children: [
                                                    TextSpan(
                                                      text:
                                                          '${review?['Score'] ?? 'N/A'}',
                                                      style: const TextStyle(
                                                        color: Color(
                                                          0xFF2563EB,
                                                        ),
                                                        fontSize: 22,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                      ),
                                                    ),
                                                    if (review?['Score'] !=
                                                        null)
                                                      const TextSpan(
                                                        text: '/10',
                                                        style: TextStyle(
                                                          color: Color(
                                                            0xFF94A3B8,
                                                          ),
                                                          fontSize: 12,
                                                        ),
                                                      ),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              const Text(
                                                'RECOMMENDATION',
                                                style: TextStyle(
                                                  color: Color(0xFF94A3B8),
                                                  fontSize: 9.5,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                              const SizedBox(height: 9),
                                              Text(
                                                _getRecommendationLabel(
                                                  review?['Recommendation']
                                                      ?.toString(),
                                                ),
                                                style: const TextStyle(
                                                  color: Color(0xFF334155),
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 16),
                                    SizedBox(
                                      width: double.infinity,
                                      child: TextButton(
                                        style: TextButton.styleFrom(
                                          backgroundColor: const Color(
                                            0xFFEAF1FF,
                                          ),
                                          foregroundColor: const Color(
                                            0xFF2563EB,
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 12,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              9,
                                            ),
                                          ),
                                        ),
                                        onPressed: assignId <= 0
                                            ? null
                                            : () async {
                                                await Navigator.push(
                                                  context,
                                                  MaterialPageRoute(
                                                    builder: (_) =>
                                                        ReviewerAssignmentDetailsScreen(
                                                          assignmentId:
                                                              assignId,
                                                          token: _token,
                                                        ),
                                                  ),
                                                );
                                                _fetchHistory();
                                              },
                                        child: const Text(
                                          'View Assignment Details',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                    ),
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
}
