import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_config.dart';
import 'editor_assign_reviewers_screen.dart';
import 'editor_reviews_screen.dart';

class EditorManuscriptDetailsScreen extends StatefulWidget {
  final int manuscriptId;
  final String? token;

  const EditorManuscriptDetailsScreen({
    super.key,
    required this.manuscriptId,
    this.token,
  });

  @override
  State<EditorManuscriptDetailsScreen> createState() =>
      _EditorManuscriptDetailsScreenState();
}

class _EditorManuscriptDetailsScreenState
    extends State<EditorManuscriptDetailsScreen> {
  final TextEditingController _deskRejectController = TextEditingController();

  String _token = '';
  Map<String, dynamic>? _manuscript;
  bool _isLoading = true;
  bool _showDeskRejectForm = false;
  bool _isDeskRejecting = false;
  String? _downloadingKey;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _initAndLoad();
  }

  @override
  void dispose() {
    _deskRejectController.dispose();
    super.dispose();
  }

  Future<void> _initAndLoad() async {
    final prefs = await SharedPreferences.getInstance();
    _token = (widget.token != null && widget.token!.isNotEmpty)
        ? widget.token!
        : (prefs.getString('token') ?? '');
    await _loadDetails();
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

  Future<void> _loadDetails() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final response = await http.get(
        Uri.parse(
          '${ApiConfig.baseUrl}/editor/manuscripts/${widget.manuscriptId}',
        ),
        headers: {
          'Authorization': 'Bearer $_token',
          'Content-Type': 'application/json',
        },
      );

      final data = _safeDecode(response.body);
      if (response.statusCode == 200) {
        final ms = data['manuscript'] ?? data['data'] ?? data;
        if (ms is Map) {
          if (!mounted) return;
          setState(() {
            _manuscript = Map<String, dynamic>.from(ms);
            _isLoading = false;
          });
          return;
        }
      }

      if (!mounted) return;
      setState(() {
        _errorMessage =
            data['message']?.toString() ?? 'Unable to load manuscript details.';
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Network error while loading manuscript details.';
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

  Future<void> _downloadManuscript(int versionNumber, String fileType) async {
    final key = '${versionNumber}_$fileType';
    setState(() => _downloadingKey = key);

    try {
      final url =
          '${ApiConfig.baseUrl}/editor/manuscripts/${widget.manuscriptId}/versions/$versionNumber/file?fileType=$fileType';

      final response = await http.get(
        Uri.parse(url),
        headers: {'Authorization': 'Bearer $_token'},
      );

      if (response.statusCode == 200) {
        final dir = await getApplicationDocumentsDirectory();
        final contentDisposition =
            response.headers['content-disposition'] ?? '';
        final ext = contentDisposition.toLowerCase().contains('.docx')
            ? '.docx'
            : '.pdf';
        final localPath =
            '${dir.path}/Manuscript_${widget.manuscriptId}_v${versionNumber}_$fileType$ext';
        final file = File(localPath);
        await file.writeAsBytes(response.bodyBytes, flush: true);

        if (!mounted) return;
        setState(() => _downloadingKey = null);
        await OpenFilex.open(localPath);
      } else {
        final data = _safeDecode(response.body);
        if (!mounted) return;
        setState(() => _downloadingKey = null);
        _showSnack(
          data['message']?.toString() ??
              'Download failed with status ${response.statusCode}',
          isError: true,
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _downloadingKey = null);
      _showSnack('Unable to download manuscript: $e', isError: true);
    }
  }

  Future<void> _confirmDeskReject() async {
    final remarks = _deskRejectController.text.trim();
    if (remarks.isEmpty) {
      _showSnack('Please enter a reason for desk rejection.', isError: true);
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(
          'Confirm Desk Rejection',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        content: const Text(
          'Are you sure you want to desk-reject this manuscript? This action will notify the author.',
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
            child: const Text('Desk Reject'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    await _submitDeskRejection(remarks);
  }

  Future<void> _submitDeskRejection(String remarks) async {
    if (_isDeskRejecting) return;
    setState(() => _isDeskRejecting = true);

    try {
      final response = await http.patch(
        Uri.parse(
          '${ApiConfig.baseUrl}/editor/manuscripts/${widget.manuscriptId}/desk-reject',
        ),
        headers: {
          'Authorization': 'Bearer $_token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'Remarks': remarks}),
      );

      final data = _safeDecode(response.body);
      if (!mounted) return;
      setState(() => _isDeskRejecting = false);

      if (response.statusCode == 200 || response.statusCode == 201) {
        setState(() {
          _showDeskRejectForm = false;
          _deskRejectController.clear();
        });
        _showSnack(
          data['message']?.toString() ??
              'Manuscript desk-rejected successfully.',
        );
        await _loadDetails();
      } else {
        _showSnack(
          data['message']?.toString() ?? 'Unable to desk-reject manuscript.',
          isError: true,
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _isDeskRejecting = false);
      _showSnack('Network error while desk-rejecting.', isError: true);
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

  String _formatDateTime(dynamic raw) {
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
    final hour = dt.hour.toString().padLeft(2, '0');
    final minute = dt.minute.toString().padLeft(2, '0');
    return '${months[dt.month - 1]} ${dt.day}, ${dt.year} • $hour:$minute';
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
      case 'Rejected':
      case 'DeskRejected':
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
      case 'Rejected':
      case 'DeskRejected':
        return const Color(0xFFB91C1C);
      default:
        return const Color(0xFF475569);
    }
  }

  String _getStatusLabel(String status) {
    const labels = {
      'UnderReview': 'Under Review',
      'RevisionRequired': 'Revision Required',
      'DeskRejected': 'Desk Rejected',
    };
    return labels[status] ?? (status.isEmpty ? 'Unknown' : status);
  }

  @override
  Widget build(BuildContext context) {
    final ms = _manuscript;
    final status = (ms?['CurrentStatus'] ?? '').toString();
    final currentVersion =
        int.tryParse((ms?['CurrentVersion'] ?? 1).toString()) ?? 1;

    final rawVersions = (ms?['ManuscriptVersions'] as List?) ?? [];
    final versions = rawVersions
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    Map<String, dynamic>? currentVersionData;
    for (final v in versions) {
      if (int.tryParse((v['VersionNumber'] ?? 0).toString()) ==
          currentVersion) {
        currentVersionData = v;
        break;
      }
    }

    final hasRevisedManuscript = currentVersion >= 2;
    final hasResponseDocument = currentVersionData?['HasResponseFile'] == true;

    final rawAssignments = (ms?['ReviewAssignments'] as List?) ?? [];
    final allAssignments = rawAssignments
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    final currentAssignments = allAssignments.where((a) {
      final v = int.tryParse((a['VersionNumber'] ?? 1).toString()) ?? 1;
      return v == currentVersion;
    }).toList();

    final activeCurrentAssignments = currentAssignments
        .where((a) => a['AssignmentStatus'] != 'Rejected')
        .toList();

    final coAuthors = ((ms?['ManuscriptCoAuthors'] as List?) ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    final publication = ms?['Publication'] is Map
        ? Map<String, dynamic>.from(ms!['Publication'] as Map)
        : <String, dynamic>{};

    final mainAuthor = ms?['MainAuthor'] is Map
        ? Map<String, dynamic>.from(ms!['MainAuthor'] as Map)
        : <String, dynamic>{};

    final canAssignReviewers =
        (status == 'Submitted' || status == 'RevisionRequired') &&
        currentAssignments.isEmpty;

    final canViewReviews =
        status == 'UnderReview' || currentAssignments.isNotEmpty;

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
              'Manuscript Details',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
            ),
            Text(
              'Manuscript #${widget.manuscriptId}',
              style: const TextStyle(fontSize: 11.5, color: Color(0xFFCBD5E1)),
            ),
          ],
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _loadDetails,
        color: const Color(0xFF2563EB),
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _errorMessage != null || ms == null
            ? ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  const SizedBox(height: 60),
                  Text(
                    _errorMessage ?? 'Manuscript not found.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.red, fontSize: 15),
                  ),
                  const SizedBox(height: 14),
                  Center(
                    child: ElevatedButton(
                      onPressed: _loadDetails,
                      child: const Text('Retry'),
                    ),
                  ),
                ],
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
                children: [
                  // Main Overview Card
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: const Color(0xFFE8EDF4)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'MANUSCRIPT #${ms['ManuscriptID']}',
                              style: const TextStyle(
                                fontSize: 10.5,
                                color: Color(0xFF94A3B8),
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
                        const SizedBox(height: 14),
                        Text(
                          (ms['Title'] ?? '').toString(),
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF172554),
                            height: 1.35,
                          ),
                        ),
                        const SizedBox(height: 16),

                        // Editor Document Downloads
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(13),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Manuscript Documents',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF172554),
                                ),
                              ),
                              const SizedBox(height: 5),
                              const Text(
                                'Download and inspect the available documents before making an editorial decision.',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: Color(0xFF64748B),
                                  height: 1.4,
                                ),
                              ),
                              const SizedBox(height: 12),
                              _downloadBtn(
                                label: 'Download Original Manuscript',
                                color: const Color(0xFF2563EB),
                                isLoading: _downloadingKey == '1_original',
                                onTap: () => _downloadManuscript(1, 'original'),
                              ),
                              if (hasRevisedManuscript)
                                _downloadBtn(
                                  label:
                                      'Download Revised Manuscript (v$currentVersion)',
                                  color: const Color(0xFF0F766E),
                                  isLoading:
                                      _downloadingKey ==
                                      '${currentVersion}_manuscript',
                                  onTap: () => _downloadManuscript(
                                    currentVersion,
                                    'manuscript',
                                  ),
                                ),
                              if (hasResponseDocument)
                                _downloadBtn(
                                  label:
                                      'Download Response to Reviewers (v$currentVersion)',
                                  color: const Color(0xFF7C3AED),
                                  isLoading:
                                      _downloadingKey ==
                                      '${currentVersion}_response',
                                  onTap: () => _downloadManuscript(
                                    currentVersion,
                                    'response',
                                  ),
                                ),
                              if (currentVersion == 1)
                                const Text(
                                  'No revised manuscript or response document is available for the initial submission.',
                                  style: TextStyle(
                                    color: Color(0xFF64748B),
                                    fontSize: 11,
                                    height: 1.4,
                                  ),
                                ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 16),
                        const Divider(height: 1, color: Color(0xFFE8EDF4)),
                        const SizedBox(height: 14),

                        Row(
                          children: [
                            Expanded(
                              child: _overviewStat(
                                'v$currentVersion',
                                'Current Version',
                              ),
                            ),
                            Expanded(
                              child: _overviewStat(
                                '${versions.length}',
                                'Total Versions',
                              ),
                            ),
                            Expanded(
                              child: _overviewStat(
                                '${activeCurrentAssignments.length}',
                                'Current Reviewers',
                              ),
                            ),
                          ],
                        ),

                        // Desk Rejection Section
                        if (status == 'Submitted' &&
                            currentAssignments.isEmpty) ...[
                          const SizedBox(height: 18),
                          Container(
                            padding: const EdgeInsets.all(15),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: const Color(0xFFFECACA),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Editorial Screening',
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF991B1B),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                const Text(
                                  'You can reject this manuscript before assigning reviewers if it does not meet the publication requirements.',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: Color(0xFF64748B),
                                    height: 1.4,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                if (!_showDeskRejectForm)
                                  SizedBox(
                                    width: double.infinity,
                                    height: 46,
                                    child: ElevatedButton(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: const Color(
                                          0xFFDC2626,
                                        ),
                                        foregroundColor: Colors.white,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            11,
                                          ),
                                        ),
                                      ),
                                      onPressed: () => setState(
                                        () => _showDeskRejectForm = true,
                                      ),
                                      child: const Text(
                                        'Desk Reject Manuscript',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                  )
                                else ...[
                                  const Text(
                                    'Rejection Remarks *',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF334155),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  TextField(
                                    controller: _deskRejectController,
                                    maxLines: 4,
                                    enabled: !_isDeskRejecting,
                                    decoration: InputDecoration(
                                      hintText: 'Explain why this manuscript is being rejected...',
                                      hintStyle: const TextStyle(
                                        color: Color(0xFF94A3B8),
                                      ),
                                      filled: true,
                                      fillColor: const Color(0xFFF8FAFC),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  SizedBox(
                                    width: double.infinity,
                                    height: 46,
                                    child: ElevatedButton(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: const Color(
                                          0xFFDC2626,
                                        ),
                                        foregroundColor: Colors.white,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            11,
                                          ),
                                        ),
                                      ),
                                      onPressed: _isDeskRejecting
                                          ? null
                                          : _confirmDeskReject,
                                      child: _isDeskRejecting
                                          ? const SizedBox(
                                              width: 20,
                                              height: 20,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: Colors.white,
                                              ),
                                            )
                                          : const Text(
                                              'Confirm Desk Rejection',
                                              style: TextStyle(
                                                fontWeight: FontWeight.w800,
                                                fontSize: 13,
                                              ),
                                            ),
                                    ),
                                  ),
                                  Center(
                                    child: TextButton(
                                      onPressed: _isDeskRejecting
                                          ? null
                                          : () {
                                              setState(() {
                                                _showDeskRejectForm = false;
                                                _deskRejectController.clear();
                                              });
                                            },
                                      child: const Text(
                                        'Cancel',
                                        style: TextStyle(
                                          color: Color(0xFF64748B),
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Publication Information
                  _sectionCard(
                    title: 'Publication Information',
                    children: [
                      _infoRow('Publication', publication['Title']?.toString()),
                      _infoRow('Type', publication['Type']?.toString()),
                      _infoRow(
                        'Research Domain',
                        publication['ResearchDomain']?.toString(),
                      ),
                      _infoRow(
                        'Publication ID',
                        ms['PublicationID']?.toString(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Main Author
                  _sectionCard(
                    title: 'Main Author',
                    children: [
                      _infoRow('Full Name', mainAuthor['FullName']?.toString()),
                      _infoRow('Email', mainAuthor['Email']?.toString()),
                      _infoRow(
                        'Affiliation',
                        mainAuthor['Affiliation']?.toString(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Manuscript Content
                  _sectionCard(
                    title: 'Manuscript Content',
                    children: [
                      const Text(
                        'Abstract',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF334155),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        (ms['Abstract'] ?? 'No abstract available.').toString(),
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF475569),
                          height: 1.55,
                        ),
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'Keywords',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF334155),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        (ms['Keywords'] ?? 'No keywords provided.').toString(),
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF475569),
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 12),
                      _infoRow(
                        'Submitted On',
                        _formatDate(ms['SubmittedDate'] ?? ms['CreatedAt']),
                      ),
                      _infoRow(
                        'Last Updated',
                        _formatDateTime(ms['UpdatedAt']),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Co-Authors
                  if (coAuthors.isNotEmpty) ...[
                    _sectionCard(
                      title: 'Co-Authors (${coAuthors.length})',
                      children: coAuthors.map((ca) {
                        final name =
                            (ca['FullName'] ?? ca['Name'] ?? 'Co-Author')
                                .toString();
                        final email = (ca['Email'] ?? '').toString();
                        final affiliation = (ca['Affiliation'] ?? '')
                            .toString();
                        return Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF172554),
                                ),
                              ),
                              if (email.isNotEmpty) ...[
                                const SizedBox(height: 3),
                                Text(
                                  email,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF2563EB),
                                  ),
                                ),
                              ],
                              if (affiliation.isNotEmpty) ...[
                                const SizedBox(height: 3),
                                Text(
                                  affiliation,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 14),
                  ],

                  // Current Reviewer Assignments
                  if (currentAssignments.isNotEmpty) ...[
                    _sectionCard(
                      title: 'Reviewer Assignments (v$currentVersion)',
                      children: currentAssignments.map((a) {
                        final reviewer = a['Reviewer'] is Map
                            ? Map<String, dynamic>.from(a['Reviewer'] as Map)
                            : <String, dynamic>{};
                        final reviewerName =
                            (reviewer['FullName'] ??
                                    a['ReviewerName'] ??
                                    'Reviewer')
                                .toString();
                        final assignStatus =
                            (a['AssignmentStatus'] ?? 'Pending').toString();

                        return Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      reviewerName,
                                      style: const TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w800,
                                        color: Color(0xFF172554),
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Due: ${_formatDate(a['DueDate'])}',
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        color: Color(0xFF64748B),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: _statusBg(assignStatus),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  assignStatus,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: _statusFg(assignStatus),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 14),
                  ],

                  // Editorial Actions
                  if (canAssignReviewers) ...[
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF2563EB),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => EditorAssignReviewersScreen(
                                manuscriptId: widget.manuscriptId,
                                token: _token,
                              ),
                            ),
                          );
                          _loadDetails();
                        },
                        icon: const Icon(Icons.person_add_alt_1_rounded),
                        label: const Text(
                          'Assign Reviewers',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],

                  if (canViewReviews)
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0F172A),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => EditorReviewsScreen(
                                manuscriptId: widget.manuscriptId,
                                token: _token,
                              ),
                            ),
                          );
                          _loadDetails();
                        },
                        icon: const Icon(Icons.rate_review_rounded),
                        label: const Text(
                          'View Reviews & Make Decision',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }

  Widget _downloadBtn({
    required String label,
    required Color color,
    required bool isLoading,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: SizedBox(
        width: double.infinity,
        child: ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: color,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          onPressed: isLoading ? null : onTap,
          icon: isLoading
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.download_rounded, size: 18),
          label: Text(
            label,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
          ),
        ),
      ),
    );
  }

  Widget _overviewStat(String value, String label) {
    return Column(
      children: [
        Text(
          value,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            color: Color(0xFF172554),
          ),
        ),
        const SizedBox(height: 3),
        Text(
          label,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 11,
            color: Color(0xFF64748B),
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  Widget _sectionCard({required String title, required List<Widget> children}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE8EDF4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w800,
              color: Color(0xFF172554),
            ),
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }

  Widget _infoRow(String label, String? value) {
    final display =
        (value != null && value.trim().isNotEmpty && value != 'null')
        ? value.trim()
        : 'Not available';
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFFF1F5F9))),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              display,
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFF1E293B),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
