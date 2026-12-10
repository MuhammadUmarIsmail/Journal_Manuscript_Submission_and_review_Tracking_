import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_config.dart';
import 'reviewer_submit_review_screen.dart';

class ReviewerAssignmentDetailsScreen extends StatefulWidget {
  final int assignmentId;
  final int manuscriptId;
  final Map<String, dynamic>? initialAssignmentData;
  final String? token;

  const ReviewerAssignmentDetailsScreen({
    super.key,
    required this.assignmentId,
    this.manuscriptId = 0,
    this.initialAssignmentData,
    this.token,
  });

  @override
  State<ReviewerAssignmentDetailsScreen> createState() =>
      _ReviewerAssignmentDetailsScreenState();
}

class _ReviewerAssignmentDetailsScreenState
    extends State<ReviewerAssignmentDetailsScreen> {
  String _token = '';
  Map<String, dynamic>? _assignment;
  bool _isLoading = true;
  bool _actionLoading = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    if (widget.initialAssignmentData != null) {
      _assignment = Map<String, dynamic>.from(widget.initialAssignmentData!);
    }
    _initAndLoad();
  }

  Future<void> _initAndLoad() async {
    final prefs = await SharedPreferences.getInstance();
    _token = (widget.token != null && widget.token!.isNotEmpty)
        ? widget.token!
        : (prefs.getString('token') ?? '');
    await _fetchAssignment();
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

  Future<void> _fetchAssignment() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final response = await http.get(
        Uri.parse(
          '${ApiConfig.baseUrl}/reviewer/assignments/${widget.assignmentId}',
        ),
        headers: {
          'Authorization': 'Bearer $_token',
          'Content-Type': 'application/json',
        },
      );

      final data = _safeDecode(response.body);
      if (response.statusCode == 200) {
        final rawAssignment = data['assignment'] ?? data;
        if (rawAssignment is Map) {
          if (!mounted) return;
          setState(() {
            _assignment = Map<String, dynamic>.from(rawAssignment);
            _isLoading = false;
          });
          return;
        }
      }

      if (!mounted) return;
      setState(() {
        _errorMessage =
            data['message']?.toString() ?? 'Unable to load assignment details.';
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Network error while loading assignment details.';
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

  Future<void> _handleAccept() async {
    setState(() => _actionLoading = true);

    try {
      final response = await http.patch(
        Uri.parse(
          '${ApiConfig.baseUrl}/reviewer/assignments/${widget.assignmentId}/accept',
        ),
        headers: {
          'Authorization': 'Bearer $_token',
          'Content-Type': 'application/json',
        },
      );

      final data = _safeDecode(response.body);
      if (!mounted) return;
      setState(() => _actionLoading = false);

      if (response.statusCode == 200 || response.statusCode == 201) {
        _showSnack(
          data['message']?.toString() ?? 'Assignment accepted successfully.',
        );
        await _fetchAssignment();
      } else {
        _showSnack(
          data['message']?.toString() ?? 'Unable to accept assignment.',
          isError: true,
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _actionLoading = false);
      _showSnack('Network error while accepting assignment.', isError: true);
    }
  }

  Future<void> _handleReject() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(
          'Reject Assignment',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        content: const Text(
          'Are you sure you want to reject this review assignment?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Reject'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    await _confirmReject();
  }

  Future<void> _confirmReject() async {
    setState(() => _actionLoading = true);

    try {
      final response = await http.patch(
        Uri.parse(
          '${ApiConfig.baseUrl}/reviewer/assignments/${widget.assignmentId}/reject',
        ),
        headers: {
          'Authorization': 'Bearer $_token',
          'Content-Type': 'application/json',
        },
      );

      final data = _safeDecode(response.body);
      if (!mounted) return;
      setState(() => _actionLoading = false);

      if (response.statusCode == 200 || response.statusCode == 201) {
        _showSnack(data['message']?.toString() ?? 'Assignment rejected.');
        await _fetchAssignment();
      } else {
        _showSnack(
          data['message']?.toString() ?? 'Unable to reject assignment.',
          isError: true,
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _actionLoading = false);
      _showSnack('Network error while rejecting assignment.', isError: true);
    }
  }

  Future<void> _handleDownload(String fileType) async {
    if (_token.isEmpty) {
      _showSnack('Please log in again to download files.', isError: true);
      return;
    }

    setState(() => _actionLoading = true);

    try {
      final url =
          '${ApiConfig.baseUrl}/reviewer/assignments/${widget.assignmentId}/file?fileType=$fileType';

      final response = await http.get(
        Uri.parse(url),
        headers: {'Authorization': 'Bearer $_token'},
      );

      if (response.statusCode < 200 || response.statusCode >= 300) {
        final errData = _safeDecode(response.body);
        throw Exception(
          errData['message']?.toString() ??
              'Download failed: ${response.statusCode}',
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
        if (originalName.contains('.')) {
          extension = originalName.split('.').last.toLowerCase();
        }
      }

      if (extension != 'pdf' && extension != 'docx') {
        if (contentType.contains('application/pdf')) {
          extension = 'pdf';
        } else if (contentType.contains(
          'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        )) {
          extension = 'docx';
        }
      }

      if (extension != 'pdf' && extension != 'docx') {
        throw Exception(
          'Unsupported file format. Only PDF and DOCX are supported.',
        );
      }

      const fileLabels = {
        'original': 'Original-Manuscript',
        'manuscript': 'Revised-Manuscript',
        'response': 'Response-To-Reviewers',
      };

      final versionNumber = _assignment?['VersionNumber'] ?? 1;
      final fileName =
          'ScholarTrack-${fileLabels[fileType]}-${widget.assignmentId}-V$versionNumber.$extension';

      final dir = await getApplicationDocumentsDirectory();
      final localPath = '${dir.path}/$fileName';
      final file = File(localPath);
      await file.writeAsBytes(response.bodyBytes, flush: true);

      if (!mounted) return;
      setState(() => _actionLoading = false);

      _showSnack('File downloaded successfully!\n\nFile: $fileName');
      await OpenFilex.open(localPath);
    } catch (e) {
      if (!mounted) return;
      setState(() => _actionLoading = false);
      final msg = e.toString().replaceFirst('Exception: ', '');
      _showSnack(
        msg.isNotEmpty ? msg : 'Unable to download file.',
        isError: true,
      );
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

  @override
  Widget build(BuildContext context) {
    final assignment = _assignment;
    final manuscript = assignment?['Manuscript'] is Map
        ? Map<String, dynamic>.from(assignment!['Manuscript'] as Map)
        : <String, dynamic>{};
    final publication = manuscript['Publication'] is Map
        ? Map<String, dynamic>.from(manuscript['Publication'] as Map)
        : <String, dynamic>{};

    final status =
        (assignment?['AssignmentStatus'] ?? assignment?['Status'] ?? 'Unknown')
            .toString();
    final versionNumber =
        int.tryParse((assignment?['VersionNumber'] ?? 1).toString()) ?? 1;

    final rawAllowed = assignment?['AllowedDocuments'];
    final allowedDocuments = rawAllowed is List
        ? rawAllowed.map((e) => e.toString()).toList()
        : <String>[];

    final canDownloadOriginal = allowedDocuments.contains('Original');
    final canDownloadRevised = allowedDocuments.contains('Revised');
    final canDownloadResponse = allowedDocuments.contains('Response');

    final manuscriptTitle =
        (manuscript['Title'] ??
                assignment?['Title'] ??
                assignment?['ManuscriptTitle'] ??
                'Manuscript')
            .toString();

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
              'Assignment Details',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
            ),
            Text(
              'Review manuscript information',
              style: TextStyle(fontSize: 11.5, color: Color(0xFFCBD5E1)),
            ),
          ],
        ),
      ),
      body: _isLoading && assignment == null
          ? const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: Color(0xFF2563EB)),
                  SizedBox(height: 12),
                  Text(
                    'Loading assignment...',
                    style: TextStyle(color: Color(0xFF64748B)),
                  ),
                ],
              ),
            )
          : assignment == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _errorMessage ?? 'Assignment not found.',
                      style: const TextStyle(
                        color: Color(0xFFDC2626),
                        fontSize: 15,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 15),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF2563EB),
                        foregroundColor: Colors.white,
                      ),
                      onPressed: _fetchAssignment,
                      child: const Text('Try Again'),
                    ),
                  ],
                ),
              ),
            )
          : RefreshIndicator(
              onRefresh: _fetchAssignment,
              color: const Color(0xFF2563EB),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 35),
                children: [
                  // MANUSCRIPT CARD
                  _card(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'MANUSCRIPT',
                          style: TextStyle(
                            color: Color(0xFF2563EB),
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          manuscriptTitle,
                          style: const TextStyle(
                            fontSize: 18.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF172B4D),
                            height: 1.35,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          (publication['Title'] ??
                                  assignment['PublicationTitle'] ??
                                  'Publication details unavailable')
                              .toString(),
                          style: const TextStyle(
                            color: Color(0xFF2563EB),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Divider(height: 28, color: Color(0xFFE2E8F0)),
                        const Text(
                          'Abstract',
                          style: TextStyle(
                            color: Color(0xFF334155),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          (manuscript['Abstract'] ??
                                  assignment['Abstract'] ??
                                  'No abstract available.')
                              .toString(),
                          style: const TextStyle(
                            color: Color(0xFF64748B),
                            fontSize: 12.5,
                            height: 1.55,
                          ),
                        ),
                        const SizedBox(height: 14),
                        const Text(
                          'Keywords',
                          style: TextStyle(
                            color: Color(0xFF334155),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          (manuscript['Keywords'] ??
                                  assignment['Keywords'] ??
                                  'No keywords provided.')
                              .toString(),
                          style: const TextStyle(
                            color: Color(0xFF64748B),
                            fontSize: 12.5,
                            height: 1.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // ASSIGNMENT INFORMATION CARD
                  _card(
                    title: 'Assignment Information',
                    children: [
                      _infoRow(
                        'Assignment ID',
                        '${assignment['AssignmentID'] ?? widget.assignmentId}',
                      ),
                      _infoRow('Version', '$versionNumber'),
                      _infoRow('Status', status),
                      _infoRow(
                        'Assigned Date',
                        _formatDate(assignment['AssignedDate']),
                      ),
                      _infoRow('Due Date', _formatDate(assignment['DueDate'])),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // MANUSCRIPT FILES CARD
                  _card(
                    title: 'Manuscript Files',
                    children: [
                      const Text(
                        'Download only the documents authorized by the Editor for this review assignment.',
                        style: TextStyle(
                          color: Color(0xFF64748B),
                          fontSize: 12.5,
                          height: 1.5,
                        ),
                      ),
                      if (status == 'Accepted' || status == 'Completed') ...[
                        if (canDownloadOriginal)
                          _downloadButton(
                            label: 'Download Original Manuscript',
                            onTap: () => _handleDownload('original'),
                          ),
                        if (canDownloadRevised)
                          _downloadButton(
                            label:
                                'Download Revised Manuscript (Version $versionNumber)',
                            onTap: () => _handleDownload('manuscript'),
                          ),
                        if (canDownloadResponse)
                          _downloadButton(
                            label: 'Download Response to Reviewers',
                            onTap: () => _handleDownload('response'),
                          ),
                        if (allowedDocuments.isEmpty)
                          Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(top: 12),
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEFF6FF),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: const Color(0xFFBFDBFE),
                              ),
                            ),
                            child: const Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'No Documents Assigned',
                                  style: TextStyle(
                                    color: Color(0xFF1D4ED8),
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                SizedBox(height: 5),
                                Text(
                                  'The Editor has not authorized any documents for this assignment.',
                                  style: TextStyle(
                                    color: Color(0xFF64748B),
                                    fontSize: 12.5,
                                    height: 1.4,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (_actionLoading)
                          const Padding(
                            padding: EdgeInsets.only(top: 12),
                            child: Center(
                              child: CircularProgressIndicator(
                                color: Color(0xFF2563EB),
                              ),
                            ),
                          ),
                      ] else
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(top: 12),
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEFF6FF),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFFBFDBFE)),
                          ),
                          child: const Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Accept Assignment to Download',
                                style: TextStyle(
                                  color: Color(0xFF1D4ED8),
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              SizedBox(height: 5),
                              Text(
                                'You must accept this review assignment before accessing its files.',
                                style: TextStyle(
                                  color: Color(0xFF64748B),
                                  fontSize: 12.5,
                                  height: 1.4,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // RESPOND TO INVITATION (PENDING)
                  if (status == 'Pending')
                    _card(
                      title: 'Respond to Invitation',
                      children: [
                        const Text(
                          'Accept this invitation to begin reviewing the manuscript, or reject it if you cannot take the assignment.',
                          style: TextStyle(
                            color: Color(0xFF64748B),
                            fontSize: 12.5,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 15),
                        SizedBox(
                          width: double.infinity,
                          height: 46,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF2563EB),
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(9),
                              ),
                            ),
                            onPressed: _actionLoading ? null : _handleAccept,
                            child: _actionLoading
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Text(
                                    'Accept Assignment',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          height: 46,
                          child: TextButton(
                            style: TextButton.styleFrom(
                              backgroundColor: const Color(0xFFFEE2E2),
                              foregroundColor: const Color(0xFFDC2626),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(9),
                              ),
                            ),
                            onPressed: _actionLoading ? null : _handleReject,
                            child: const Text(
                              'Reject Assignment',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),

                  // SUBMIT REVIEW BUTTON (ACCEPTED)
                  if (status == 'Accepted')
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF2563EB),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(9),
                          ),
                        ),
                        onPressed: () async {
                          final assignId =
                              int.tryParse(
                                assignment['AssignmentID'].toString(),
                              ) ??
                              widget.assignmentId;
                          final msId =
                              int.tryParse(
                                (assignment['ManuscriptID'] ??
                                        manuscript['ManuscriptID'] ??
                                        widget.manuscriptId)
                                    .toString(),
                              ) ??
                              0;

                          final submitted = await Navigator.push<bool>(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ReviewerSubmitReviewScreen(
                                assignmentId: assignId,
                                manuscriptId: msId,
                                versionNumber: versionNumber,
                                manuscriptTitle: manuscriptTitle,
                                token: _token,
                              ),
                            ),
                          );
                          if (submitted == true) {
                            _fetchAssignment();
                          }
                        },
                        child: const Text(
                          'Submit Review',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),

                  // COMPLETED BANNER
                  if (status == 'Completed')
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(15),
                      decoration: BoxDecoration(
                        color: const Color(0xFFDCFCE7),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      alignment: Alignment.center,
                      child: const Text(
                        '✓ You have submitted your review.',
                        style: TextStyle(
                          color: Color(0xFF15803D),
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                    ),

                  // REJECTED BANNER
                  if (status == 'Rejected' || status == 'Declined')
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(15),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEE2E2),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      alignment: Alignment.center,
                      child: const Text(
                        'This assignment has been rejected.',
                        style: TextStyle(
                          color: Color(0xFFB91C1C),
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }

  Widget _downloadButton({required String label, required VoidCallback onTap}) {
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: SizedBox(
        width: double.infinity,
        child: TextButton(
          style: TextButton.styleFrom(
            backgroundColor: const Color(0xFFEAF1FF),
            foregroundColor: const Color(0xFF2563EB),
            padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(9),
            ),
          ),
          onPressed: _actionLoading ? null : onTap,
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xFF2563EB),
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }

  Widget _card({
    String? title,
    List<Widget> children = const [],
    Widget? child,
  }) {
    return Container(
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child:
          child ??
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (title != null) ...[
                Text(
                  title,
                  style: const TextStyle(
                    color: Color(0xFF172B4D),
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 15),
              ],
              ...children,
            ],
          ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 11),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFFF1F5F9))),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(color: Color(0xFF8490A3), fontSize: 12.5),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(
                color: Color(0xFF334155),
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
