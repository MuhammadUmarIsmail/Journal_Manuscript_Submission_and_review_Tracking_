import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_config.dart';
import 'AuthorSubmitRevisionScreen.dart';

class AuthorManuscriptDetailsScreen extends StatefulWidget {
  final int manuscriptId;
  final String? token;

  const AuthorManuscriptDetailsScreen({
    super.key,
    required this.manuscriptId,
    this.token,
  });

  @override
  State<AuthorManuscriptDetailsScreen> createState() =>
      _AuthorManuscriptDetailsScreenState();
}

class _AuthorManuscriptDetailsScreenState
    extends State<AuthorManuscriptDetailsScreen> {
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

  String _token = '';
  Map<String, dynamic>? _manuscript;
  bool _loading = true;
  String? _downloadingFile;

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

  void _showSnack(String message, {Color backgroundColor = _red}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: backgroundColor,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _initAndFetch() async {
    final prefs = await SharedPreferences.getInstance();
    _token = (widget.token != null && widget.token!.isNotEmpty)
        ? widget.token!
        : (prefs.getString('token') ?? '');
    await _fetchDetails();
  }

  Future<void> _fetchDetails({bool isRefresh = false}) async {
    if (!mounted) return;
    if (!isRefresh) setState(() => _loading = true);

    try {
      final response = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/manuscripts/${widget.manuscriptId}'),
        headers: {
          'Authorization': 'Bearer $_token',
          'Content-Type': 'application/json',
        },
      );

      final data = _safeDecode(response.body);
      if (!mounted) return;

      if (response.statusCode == 200) {
        final raw = data['manuscript'] ?? data['data'] ?? data;
        setState(() {
          _manuscript = raw is Map ? Map<String, dynamic>.from(raw) : null;
          _loading = false;
        });
      } else {
        setState(() => _loading = false);
        _showSnack(
          data['message']?.toString() ?? 'Unable to load manuscript details',
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
      _showSnack('Unable to load manuscript details');
    }
  }

  Future<void> _downloadDocument(int versionNumber, String fileType) async {
    final downloadKey = '$versionNumber-$fileType';
    setState(() => _downloadingFile = downloadKey);

    try {
      if (_token.isEmpty) {
        _showSnack('Please log in again to download the document.');
        return;
      }

      final url =
          '${ApiConfig.baseUrl}/manuscripts/${widget.manuscriptId}/versions/$versionNumber/files/$fileType';

      final response = await http.get(
        Uri.parse(url),
        headers: {'Authorization': 'Bearer $_token'},
      );

      if (response.statusCode < 200 || response.statusCode >= 300) {
        final err = _safeDecode(response.body);
        throw Exception(
          err['message']?.toString() ??
              'Download failed. Server returned ${response.statusCode}',
        );
      }

      final contentDisposition = response.headers['content-disposition'] ?? '';
      final contentType = response.headers['content-type'] ?? '';

      String extension = '';
      final filenameMatch = RegExp(
        r'''filename\*?=(?:UTF-8''|")?([^";]+)''',
        caseSensitive: false,
      ).firstMatch(contentDisposition);

      if (filenameMatch != null && filenameMatch.group(1) != null) {
        final originalName = Uri.decodeComponent(
          filenameMatch.group(1)!.replaceAll('"', '').trim(),
        );
        extension = originalName.split('.').last.toLowerCase();
      }

      if (!['pdf', 'docx'].contains(extension)) {
        if (contentType.contains('application/pdf')) {
          extension = 'pdf';
        } else if (contentType.contains(
          'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        )) {
          extension = 'docx';
        }
      }

      if (!['pdf', 'docx'].contains(extension)) {
        throw Exception(
          'Unsupported document format. Only PDF and DOCX are supported.',
        );
      }

      final fileName =
          'ScholarTrack-Manuscript-${widget.manuscriptId}-V$versionNumber-$fileType.$extension';
      final dir = await getApplicationDocumentsDirectory();
      final localPath = '${dir.path}/$fileName';
      final file = File(localPath);
      await file.writeAsBytes(response.bodyBytes, flush: true);

      if (!mounted) return;
      _showSnack('Document downloaded successfully.', backgroundColor: _green);

      await OpenFilex.open(localPath);
    } catch (e) {
      _showSnack(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) {
        setState(() => _downloadingFile = null);
      }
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
    const labels = {
      'Submitted': 'Submitted',
      'UnderReview': 'Under Review',
      'RevisionRequired': 'Revision Required',
      'Accepted': 'Accepted',
      'Rejected': 'Rejected',
      'Published': 'Published',
    };
    return labels[status] ?? status;
  }

  String _formatDateTime(dynamic date) {
    if (date == null) return 'Date unavailable';
    final dt = DateTime.tryParse(date.toString());
    if (dt == null) return 'Date unavailable';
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
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '${months[dt.month - 1]} ${dt.day}, ${dt.year}, $hh:$mm';
  }

  String _formatDate(dynamic date) {
    if (date == null) return 'Not available';
    final dt = DateTime.tryParse(date.toString());
    if (dt == null) return 'Not available';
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
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '${dt.day} ${months[dt.month - 1]} ${dt.year}, $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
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
                'Loading manuscript details...',
                style: TextStyle(color: _muted, fontSize: 13),
              ),
            ],
          ),
        ),
      );
    }

    final ms = _manuscript;
    if (ms == null) {
      return Scaffold(
        backgroundColor: _background,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Manuscript not found',
                style: TextStyle(
                  fontSize: 18,
                  color: _text,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 14),
              ElevatedButton(
                onPressed: () => Navigator.pop(context),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _primary,
                  foregroundColor: _white,
                ),
                child: const Text('Go Back'),
              ),
            ],
          ),
        ),
      );
    }

    final status = (ms['CurrentStatus'] ?? '').toString();
    final statusColor = _getStatusColor(status);

    final rawVersions = (ms['ManuscriptVersions'] as List?) ?? [];
    final versions =
        rawVersions.map((e) => Map<String, dynamic>.from(e as Map)).toList()
          ..sort(
            (a, b) => (int.tryParse(b['VersionNumber'].toString()) ?? 0)
                .compareTo(int.tryParse(a['VersionNumber'].toString()) ?? 0),
          );

    final versionsAsc = [...versions]
      ..sort(
        (a, b) => (int.tryParse(a['VersionNumber'].toString()) ?? 0).compareTo(
          int.tryParse(b['VersionNumber'].toString()) ?? 0,
        ),
      );

    final rawCoAuthors = (ms['ManuscriptCoAuthors'] as List?) ?? [];
    final coAuthors = rawCoAuthors
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    final rawAssignments = (ms['ReviewAssignments'] as List?) ?? [];
    final reviewAssignments = rawAssignments
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    final rawHistory = (ms['ManuscriptHistory'] as List?) ?? [];
    final history =
        rawHistory.map((e) => Map<String, dynamic>.from(e as Map)).toList()
          ..sort((a, b) {
            final ta =
                DateTime.tryParse((a['Timestamp'] ?? '').toString()) ??
                DateTime.fromMillisecondsSinceEpoch(0);
            final tb =
                DateTime.tryParse((b['Timestamp'] ?? '').toString()) ??
                DateTime.fromMillisecondsSinceEpoch(0);
            return ta.compareTo(tb);
          });

    final pub = ms['Publication'] is Map
        ? Map<String, dynamic>.from(ms['Publication'] as Map)
        : null;

    final keywordsList = (ms['Keywords'] ?? '')
        .toString()
        .split(',')
        .map((k) => k.trim())
        .where((k) => k.isNotEmpty)
        .toList();

    return Scaffold(
      backgroundColor: _background,
      body: SafeArea(
        child: RefreshIndicator(
          color: _primary,
          onRefresh: () => _fetchDetails(isRefresh: true),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 35),
            children: [
              // Header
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
                            color: _primary,
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 10),
                        const Text(
                          'Manuscript Details',
                          style: TextStyle(
                            color: _text,
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          'Manuscript #${ms['ManuscriptID']}',
                          style: const TextStyle(color: _muted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  InkWell(
                    onTap: () => Navigator.pop(context),
                    borderRadius: BorderRadius.circular(13),
                    child: Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: _white,
                        borderRadius: BorderRadius.circular(13),
                      ),
                      alignment: Alignment.center,
                      child: const Text(
                        '‹',
                        style: TextStyle(
                          color: _primary,
                          fontSize: 30,
                          fontWeight: FontWeight.w600,
                          height: 1.1,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),

              // Main Info Card
              Container(
                padding: const EdgeInsets.all(18),
                margin: const EdgeInsets.only(bottom: 24),
                decoration: BoxDecoration(
                  color: _white,
                  borderRadius: BorderRadius.circular(17),
                  border: Border.all(color: _border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (ms['Title'] ?? '').toString(),
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: _text,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 13),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        _formatStatus(status),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: statusColor,
                        ),
                      ),
                    ),
                    Container(
                      height: 1,
                      color: _border,
                      margin: const EdgeInsets.symmetric(vertical: 17),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Current Version',
                              style: TextStyle(color: _muted, fontSize: 11),
                            ),
                            const SizedBox(height: 7),
                            Text(
                              '${ms['CurrentVersion'] ?? 1}',
                              style: const TextStyle(
                                color: _text,
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            const Text(
                              'Submitted Date',
                              style: TextStyle(color: _muted, fontSize: 11),
                            ),
                            const SizedBox(height: 7),
                            Text(
                              _formatDate(ms['SubmittedDate']),
                              style: const TextStyle(
                                color: _text,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // Manuscript Progress Tracking
              Container(
                padding: const EdgeInsets.all(16),
                margin: const EdgeInsets.only(bottom: 20),
                decoration: BoxDecoration(
                  color: _white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: _border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Manuscript Progress',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF243247),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      margin: const EdgeInsets.only(bottom: 20),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEFF6FF),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Current Status',
                            style: TextStyle(
                              fontSize: 12,
                              color: Color(0xFF64748B),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            _formatStatus(status),
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: _primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (history.isEmpty)
                      const Text(
                        'No progress history available yet.',
                        style: TextStyle(
                          fontSize: 13,
                          color: Color(0xFF64748B),
                        ),
                      )
                    else
                      ...List.generate(history.length, (index) {
                        final item = history[index];
                        final isLast = index == history.length - 1;
                        return IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                width: 24,
                                child: Column(
                                  children: [
                                    Container(
                                      width: 13,
                                      height: 13,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: isLast
                                            ? _primary
                                            : const Color(0xFF94A3B8),
                                        border: Border.all(
                                          color: isLast
                                              ? const Color(0xFFBFDBFE)
                                              : const Color(0xFFE2E8F0),
                                          width: 2,
                                        ),
                                      ),
                                    ),
                                    if (!isLast)
                                      Expanded(
                                        child: Container(
                                          width: 2,
                                          margin: const EdgeInsets.symmetric(
                                            vertical: 3,
                                          ),
                                          color: const Color(0xFFCBD5E1),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.only(
                                    left: 12,
                                    bottom: 20,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _formatStatus(
                                          (item['Status'] ?? '').toString(),
                                        ),
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFF243247),
                                        ),
                                      ),
                                      const SizedBox(height: 5),
                                      Text(
                                        _formatDateTime(item['Timestamp']),
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: Color(0xFF64748B),
                                        ),
                                      ),
                                      if ((item['Remarks'] ?? '')
                                          .toString()
                                          .isNotEmpty) ...[
                                        const SizedBox(height: 7),
                                        Text(
                                          item['Remarks'].toString(),
                                          style: const TextStyle(
                                            fontSize: 12,
                                            color: Color(0xFF475569),
                                            height: 1.5,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                  ],
                ),
              ),

              // Reviewer Feedback
              _sectionTitle('Reviewer Feedback'),
              _card(
                child: reviewAssignments.isEmpty
                    ? const Text(
                        'No reviewer assignments or feedback available yet.',
                        style: TextStyle(color: _muted, fontSize: 12),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: versionsAsc.map((version) {
                          final vNum =
                              int.tryParse(
                                version['VersionNumber'].toString(),
                              ) ??
                              1;
                          final assignments = reviewAssignments
                              .where(
                                (a) =>
                                    int.tryParse(
                                      a['VersionNumber'].toString(),
                                    ) ==
                                    vNum,
                              )
                              .toList();

                          if (assignments.isEmpty) {
                            return const SizedBox.shrink();
                          }

                          return Padding(
                            padding: const EdgeInsets.only(bottom: 18),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Version $vNum',
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    color: _primary,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                ...List.generate(assignments.length, (index) {
                                  final assignment = assignments[index];
                                  final reviews =
                                      (assignment['Reviews'] as List?) ?? [];

                                  return Container(
                                    width: double.infinity,
                                    margin: const EdgeInsets.only(bottom: 12),
                                    padding: const EdgeInsets.all(14),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF8FAFC),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: _border),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Review ${index + 1}',
                                          style: const TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w800,
                                            color: _text,
                                          ),
                                        ),
                                        const SizedBox(height: 7),
                                        Text(
                                          'Assignment: ${assignment['AssignmentStatus'] ?? ''}',
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: _primary,
                                          ),
                                        ),
                                        const SizedBox(height: 7),
                                        Text(
                                          'Assigned: ${_formatDate(assignment['AssignedDate'])}',
                                          style: const TextStyle(
                                            fontSize: 10,
                                            color: _muted,
                                          ),
                                        ),
                                        if (reviews.isEmpty) ...[
                                          const SizedBox(height: 10),
                                          const Text(
                                            'Reviewer feedback has not been submitted yet.',
                                            style: TextStyle(
                                              color: _muted,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ] else
                                          ...reviews.map((rawRev) {
                                            final review =
                                                Map<String, dynamic>.from(
                                                  rawRev as Map,
                                                );
                                            final rec =
                                                (review['Recommendation'] ?? '')
                                                    .toString()
                                                    .replaceAllMapped(
                                                      RegExp(r'([A-Z])'),
                                                      (m) => ' ${m[1]}',
                                                    )
                                                    .trim();
                                            return Container(
                                              margin: const EdgeInsets.only(
                                                top: 14,
                                              ),
                                              padding: const EdgeInsets.only(
                                                top: 12,
                                              ),
                                              decoration: const BoxDecoration(
                                                border: Border(
                                                  top: BorderSide(
                                                    color: _border,
                                                  ),
                                                ),
                                              ),
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Row(
                                                    mainAxisAlignment:
                                                        MainAxisAlignment
                                                            .spaceBetween,
                                                    children: [
                                                      const Text(
                                                        'Score',
                                                        style: TextStyle(
                                                          fontSize: 11,
                                                          fontWeight:
                                                              FontWeight.w800,
                                                          color: _text,
                                                        ),
                                                      ),
                                                      Text(
                                                        '${review['Score']}/10',
                                                        style: const TextStyle(
                                                          fontSize: 17,
                                                          fontWeight:
                                                              FontWeight.w800,
                                                          color: _green,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                  const SizedBox(height: 10),
                                                  const Text(
                                                    'Recommendation',
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      color: _text,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 5),
                                                  Text(
                                                    rec,
                                                    style: const TextStyle(
                                                      fontSize: 12,
                                                      color: _primary,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 10),
                                                  const Text(
                                                    'Comments for Author',
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      color: _text,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 6),
                                                  Text(
                                                    (review['CommentsForAuthor'] ??
                                                            'No comments provided.')
                                                        .toString(),
                                                    style: const TextStyle(
                                                      fontSize: 12,
                                                      color: Color(0xFF475569),
                                                      height: 1.6,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 7),
                                                  Text(
                                                    'Submitted: ${_formatDate(review['SubmittedDate'])}',
                                                    style: const TextStyle(
                                                      fontSize: 10,
                                                      color: _muted,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            );
                                          }),
                                      ],
                                    ),
                                  );
                                }),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
              ),

              // Publication Information
              _sectionTitle('Publication Information'),
              _card(
                child: Column(
                  children: [
                    _infoRow(
                      'Publication',
                      (pub?['Title'] ?? ms['PublicationTitle'])?.toString(),
                    ),
                    _infoRow(
                      'Publication Type',
                      (pub?['Type'] ?? ms['PublicationType'])?.toString(),
                    ),
                    _infoRow(
                      'Publication ID',
                      ms['PublicationID']?.toString(),
                      isLast: true,
                    ),
                  ],
                ),
              ),

              // Abstract
              _sectionTitle('Abstract'),
              _card(
                child: Text(
                  (ms['Abstract'] ?? 'No abstract provided.').toString(),
                  style: const TextStyle(
                    color: _text,
                    fontSize: 13,
                    height: 1.6,
                  ),
                ),
              ),

              // Keywords
              _sectionTitle('Keywords'),
              _card(
                child: keywordsList.isEmpty
                    ? const Text(
                        'No keywords provided.',
                        style: TextStyle(color: _muted, fontSize: 12),
                      )
                    : Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: keywordsList
                            .map(
                              (kw) => Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEFF6FF),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  kw,
                                  style: const TextStyle(
                                    color: _primary,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                      ),
              ),

              // Co-authors
              _sectionTitle('Co-authors (${coAuthors.length})'),
              _card(
                child: coAuthors.isEmpty
                    ? const Text(
                        'No co-authors added.',
                        style: TextStyle(color: _muted, fontSize: 12),
                      )
                    : Column(
                        children: coAuthors.map((author) {
                          final name = (author['FullName'] ?? 'A').toString();
                          final affiliation = (author['Affiliation'] ?? '')
                              .toString();
                          return Container(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            decoration: const BoxDecoration(
                              border: Border(
                                bottom: BorderSide(color: _border),
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 39,
                                  height: 39,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFFDBEAFE),
                                    shape: BoxShape.circle,
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    name.isNotEmpty
                                        ? name[0].toUpperCase()
                                        : 'A',
                                    style: const TextStyle(
                                      color: _primary,
                                      fontSize: 17,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        name,
                                        style: const TextStyle(
                                          color: _text,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        (author['Email'] ?? '').toString(),
                                        style: const TextStyle(
                                          color: _muted,
                                          fontSize: 11,
                                        ),
                                      ),
                                      if (affiliation.isNotEmpty) ...[
                                        const SizedBox(height: 4),
                                        Text(
                                          affiliation,
                                          style: const TextStyle(
                                            color: _muted,
                                            fontSize: 11,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
              ),

              // Version History
              _sectionTitle('Version History (${versions.length})'),
              _card(
                child: versions.isEmpty
                    ? const Text(
                        'No version history available.',
                        style: TextStyle(color: _muted, fontSize: 12),
                      )
                    : Column(
                        children: List.generate(versions.length, (index) {
                          final version = versions[index];
                          final vNum =
                              int.tryParse(
                                version['VersionNumber'].toString(),
                              ) ??
                              1;
                          final isLatest = index == 0;
                          final isLast = index == versions.length - 1;

                          return IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(
                                  width: 25,
                                  child: Column(
                                    children: [
                                      Container(
                                        width: 11,
                                        height: 11,
                                        margin: const EdgeInsets.only(top: 4),
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: isLatest
                                              ? _primary
                                              : const Color(0xFFCBD5E1),
                                        ),
                                      ),
                                      if (!isLast)
                                        Expanded(
                                          child: Container(
                                            width: 2,
                                            margin: const EdgeInsets.only(
                                              top: 4,
                                            ),
                                            color: _border,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.only(
                                      left: 8,
                                      bottom: 22,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Text(
                                              'Version $vNum',
                                              style: const TextStyle(
                                                color: _text,
                                                fontSize: 14,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                            if (isLatest) ...[
                                              const SizedBox(width: 9),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 8,
                                                      vertical: 4,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: const Color(
                                                    0xFFDBEAFE,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(10),
                                                ),
                                                child: const Text(
                                                  'Latest',
                                                  style: TextStyle(
                                                    color: _primary,
                                                    fontSize: 9,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                        const SizedBox(height: 7),
                                        Text(
                                          'Uploaded: ${_formatDate(version['UploadedAt'])}',
                                          style: const TextStyle(
                                            color: _muted,
                                            fontSize: 10,
                                          ),
                                        ),
                                        const SizedBox(height: 12),
                                        const Text(
                                          'Author Response Note',
                                          style: TextStyle(
                                            color: _text,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const SizedBox(height: 5),
                                        Text(
                                          (version['AuthorResponseNote'] ??
                                                  'No response note provided.')
                                              .toString(),
                                          style: const TextStyle(
                                            color: _muted,
                                            fontSize: 11,
                                            height: 1.5,
                                          ),
                                        ),
                                        const SizedBox(height: 12),

                                        // Download Manuscript Version
                                        _downloadBtn(
                                          label:
                                              _downloadingFile ==
                                                  '$vNum-manuscript'
                                              ? 'Downloading...'
                                              : '↓ Download Manuscript',
                                          onPressed: _downloadingFile != null
                                              ? null
                                              : () => _downloadDocument(
                                                  vNum,
                                                  'manuscript',
                                                ),
                                          isResponse: false,
                                        ),

                                        // Original manuscript (Version 1)
                                        if (vNum == 1)
                                          _downloadBtn(
                                            label:
                                                _downloadingFile ==
                                                    '$vNum-original'
                                                ? 'Downloading...'
                                                : '↓ Download Original Manuscript',
                                            onPressed: _downloadingFile != null
                                                ? null
                                                : () => _downloadDocument(
                                                    vNum,
                                                    'original',
                                                  ),
                                            isResponse: false,
                                          ),

                                        // Response document (Version > 1)
                                        if (vNum > 1)
                                          _downloadBtn(
                                            label:
                                                _downloadingFile ==
                                                    '$vNum-response'
                                                ? 'Downloading...'
                                                : '↓ Download Response to Reviewers',
                                            onPressed: _downloadingFile != null
                                                ? null
                                                : () => _downloadDocument(
                                                    vNum,
                                                    'response',
                                                  ),
                                            isResponse: true,
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                      ),
              ),

              // Revision Action Button
              if (status == 'RevisionRequired') ...[
                const SizedBox(height: 6),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () async {
                      final submitted = await Navigator.push<bool>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => AuthorSubmitRevisionScreen(
                            manuscriptId: widget.manuscriptId,
                            manuscriptTitle: ms['Title']?.toString(),
                            currentVersion: int.tryParse(
                              ms['CurrentVersion'].toString(),
                            ),
                            token: _token,
                          ),
                        ),
                      );
                      if (submitted == true) {
                        _fetchDetails(isRefresh: true);
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _primary,
                      foregroundColor: _white,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      elevation: 0,
                    ),
                    child: const Text(
                      'Submit Revised Manuscript',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],

              const SizedBox(height: 16),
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

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 3, bottom: 12),
      child: Text(
        text,
        style: const TextStyle(
          color: Color(0xFF243247),
          fontSize: 17,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      margin: const EdgeInsets.only(bottom: 23),
      decoration: BoxDecoration(
        color: _white,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: _border),
      ),
      child: child,
    );
  }

  Widget _infoRow(String label, String? value, {bool isLast = false}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: BoxDecoration(
        border: isLast
            ? null
            : const Border(bottom: BorderSide(color: _border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: _muted, fontSize: 11)),
          const SizedBox(height: 5),
          Text(
            (value != null && value.isNotEmpty) ? value : 'Not provided',
            style: const TextStyle(
              color: _text,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _downloadBtn({
    required String label,
    required VoidCallback? onPressed,
    required bool isResponse,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 9),
      child: SizedBox(
        width: double.infinity,
        child: OutlinedButton(
          onPressed: onPressed,
          style: OutlinedButton.styleFrom(
            backgroundColor: isResponse
                ? const Color(0xFFF0FDF4)
                : const Color(0xFFEFF6FF),
            foregroundColor: isResponse ? const Color(0xFF15803D) : _primary,
            side: BorderSide(
              color: isResponse
                  ? const Color(0xFFBBF7D0)
                  : const Color(0xFFBFDBFE),
            ),
            padding: const EdgeInsets.symmetric(vertical: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(9),
            ),
          ),
          child: Text(
            label,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ),
      ),
    );
  }
}
