import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_config.dart';

class EditorAssignReviewersScreen extends StatefulWidget {
  final int manuscriptId;
  final String? manuscriptTitle;
  final int? currentVersion;
  final String? researchDomain;
  final int? replaceAssignmentId;
  final String? token;

  const EditorAssignReviewersScreen({
    super.key,
    required this.manuscriptId,
    this.manuscriptTitle,
    this.currentVersion,
    this.researchDomain,
    this.replaceAssignmentId,
    this.token,
  });

  @override
  State<EditorAssignReviewersScreen> createState() =>
      _EditorAssignReviewersScreenState();
}

class _EditorAssignReviewersScreenState
    extends State<EditorAssignReviewersScreen> {
  final TextEditingController _searchController = TextEditingController();

  String _token = '';
  List _reviewers = [];
  final Set<int> _selectedReviewerIds = {};
  late List<String> _availableDocuments;
  late Set<String> _allowedDocuments;
  DateTime? _dueDate;
  String _searchQuery = '';

  bool _isLoading = true;
  bool _isSubmitting = false;
  String? _errorMessage;

  int get _versionNumber => widget.currentVersion ?? 1;
  bool get _isReplaceMode => widget.replaceAssignmentId != null;

  @override
  void initState() {
    super.initState();
    _availableDocuments = _versionNumber == 1
        ? ['Original']
        : ['Original', 'Revised', 'Response'];
    _allowedDocuments = Set<String>.from(_availableDocuments);
    _initAndLoadReviewers();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _initAndLoadReviewers() async {
    final prefs = await SharedPreferences.getInstance();
    _token = (widget.token != null && widget.token!.isNotEmpty)
        ? widget.token!
        : (prefs.getString('token') ?? '');
    await _loadReviewers();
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

  Future<void> _loadReviewers() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final response = await http.get(
        Uri.parse(
          '${ApiConfig.baseUrl}/editor/reviewers?manuscriptId=${widget.manuscriptId}',
        ),
        headers: {
          'Authorization': 'Bearer $_token',
          'Content-Type': 'application/json',
        },
      );

      final data = _safeDecode(response.body);
      if (response.statusCode == 200) {
        final raw =
            (data['reviewers'] as List?) ?? (data['data'] as List?) ?? [];
        if (!mounted) return;
        setState(() {
          _reviewers = raw
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
          _isLoading = false;
        });
      } else {
        if (!mounted) return;
        setState(() {
          _errorMessage =
              data['message']?.toString() ??
              'Unable to load matching reviewers.';
          _isLoading = false;
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Network error while fetching reviewers.';
        _isLoading = false;
      });
    }
  }

  List get _filteredReviewers {
    if (_searchQuery.trim().isEmpty) return _reviewers;
    final q = _searchQuery.trim().toLowerCase();
    return _reviewers.where((r) {
      final name = (r['FullName'] ?? '').toString().toLowerCase();
      final email = (r['Email'] ?? '').toString().toLowerCase();
      final domain = (r['ResearchDomain'] ?? '').toString().toLowerCase();
      final spec = (r['Specialization'] ?? '').toString().toLowerCase();
      return name.contains(q) ||
          email.contains(q) ||
          domain.contains(q) ||
          spec.contains(q);
    }).toList();
  }

  void _toggleReviewer(int reviewerId) {
    setState(() {
      if (_isReplaceMode) {
        if (_selectedReviewerIds.contains(reviewerId)) {
          _selectedReviewerIds.remove(reviewerId);
        } else {
          _selectedReviewerIds
            ..clear()
            ..add(reviewerId);
        }
        return;
      }

      if (_selectedReviewerIds.contains(reviewerId)) {
        _selectedReviewerIds.remove(reviewerId);
      } else {
        if (_selectedReviewerIds.length >= 2) {
          _showSnack(
            'You can select a maximum of two reviewers.',
            isError: true,
          );
          return;
        }
        _selectedReviewerIds.add(reviewerId);
      }
    });
  }

  void _toggleDocument(String docType) {
    setState(() {
      if (_allowedDocuments.contains(docType)) {
        _allowedDocuments.remove(docType);
      } else {
        _allowedDocuments.add(docType);
      }
    });
  }

  Future<void> _pickDueDate() async {
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    final picked = await showDatePicker(
      context: context,
      initialDate: _dueDate ?? DateTime(now.year, now.month, now.day + 14),
      firstDate: tomorrow,
      lastDate: DateTime(now.year + 2),
    );
    if (picked != null) {
      setState(() => _dueDate = picked);
    }
  }

  String _formattedDueDate(DateTime date) {
    final y = date.year.toString();
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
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

  Future<void> _handleAssign() async {
    if (_isReplaceMode && _selectedReviewerIds.length != 1) {
      _showSnack('Please select 1 replacement reviewer.', isError: true);
      return;
    }
    if (!_isReplaceMode &&
        (_selectedReviewerIds.isEmpty || _selectedReviewerIds.length > 2)) {
      _showSnack('Please select one or two reviewers.', isError: true);
      return;
    }
    if (_allowedDocuments.isEmpty) {
      _showSnack(
        'Please select at least one document for reviewers.',
        isError: true,
      );
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      final Uri uri;
      final Map<String, dynamic> payload;

      if (_isReplaceMode) {
        uri = Uri.parse(
          '${ApiConfig.baseUrl}/editor/manuscripts/${widget.manuscriptId}/replace-reviewer',
        );
        payload = {
          'RejectedAssignmentID': widget.replaceAssignmentId,
          'NewReviewerID': _selectedReviewerIds.first,
          'AllowedDocuments': _allowedDocuments.toList(),
          if (_dueDate != null)
            'DueDate': '${_formattedDueDate(_dueDate!)}T23:59:59',
        };
      } else {
        uri = Uri.parse(
          '${ApiConfig.baseUrl}/editor/manuscripts/${widget.manuscriptId}/assign-reviewers',
        );
        payload = {
          'ReviewerIDs': _selectedReviewerIds.toList(),
          'AllowedDocuments': _allowedDocuments.toList(),
          if (_dueDate != null)
            'DueDate': '${_formattedDueDate(_dueDate!)}T23:59:59',
        };
      }

      final response = await http.post(
        uri,
        headers: {
          'Authorization': 'Bearer $_token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode(payload),
      );

      final data = _safeDecode(response.body);
      if (!mounted) return;
      setState(() => _isSubmitting = false);

      if (response.statusCode == 200 || response.statusCode == 201) {
        _showSnack(
          data['message']?.toString() ??
              '${_selectedReviewerIds.length} reviewer(s) assigned successfully.',
        );
        Navigator.pop(context, true);
      } else {
        _showSnack(
          data['message']?.toString() ?? 'Unable to assign reviewers.',
          isError: true,
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      _showSnack('Network error while assigning reviewers.', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _filteredReviewers;

    const docMeta = {
      'Original': {
        'title': 'Original Manuscript',
        'desc': "The author's initial submission.",
      },
      'Revised': {
        'title': 'Revised Manuscript',
        'desc': 'The latest revised manuscript.',
      },
      'Response': {
        'title': 'Response to Reviewers',
        'desc': "The author's responses to reviewer comments.",
      },
    };

    return Scaffold(
      backgroundColor: const Color(0xFFF4F7FB),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F172A),
        foregroundColor: Colors.white,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _isReplaceMode ? 'Replace Reviewer' : 'Assign Reviewers',
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
            ),
            const Text(
              'Select one or two qualified reviewers',
              style: TextStyle(fontSize: 11.5, color: Color(0xFFCBD5E1)),
            ),
          ],
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _loadReviewers,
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
                      onPressed: _loadReviewers,
                      child: const Text('Retry'),
                    ),
                  ),
                ],
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
                children: [
                  // Manuscript Information Banner
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2563EB),
                      borderRadius: BorderRadius.circular(17),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'MANUSCRIPT #${widget.manuscriptId}',
                          style: const TextStyle(
                            color: Color(0xFFBFDBFE),
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          widget.manuscriptTitle ?? 'Manuscript',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 17.5,
                            fontWeight: FontWeight.w800,
                            height: 1.35,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.only(top: 10),
                          decoration: const BoxDecoration(
                            border: Border(
                              top: BorderSide(color: Color(0xFF60A5FA)),
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                'Version',
                                style: TextStyle(
                                  color: Color(0xFFDBEAFE),
                                  fontSize: 12,
                                ),
                              ),
                              Text(
                                '$_versionNumber',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Selection Progress Card
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(color: const Color(0xFFE8EDF4)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Reviewer Selection',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF172554),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _isReplaceMode
                                  ? 'Select 1 replacement reviewer'
                                  : 'Select one or two qualified reviewers',
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                        Container(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(
                            color: const Color(0xFFEFF6FF),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            '${_selectedReviewerIds.length}/${_isReplaceMode ? 1 : 2}',
                            style: const TextStyle(
                              color: Color(0xFF2563EB),
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),

                  // Documents to Share Card
                  Container(
                    padding: const EdgeInsets.all(17),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Documents to Share with Reviewers',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF172554),
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Select which documents all assigned reviewers will be allowed to access.',
                          style: TextStyle(
                            color: Color(0xFF64748B),
                            fontSize: 12,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 14),
                        ..._availableDocuments.map((doc) {
                          final selected = _allowedDocuments.contains(doc);
                          final info = docMeta[doc]!;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(11),
                              onTap: () => _toggleDocument(doc),
                              child: Container(
                                padding: const EdgeInsets.all(13),
                                decoration: BoxDecoration(
                                  color: selected
                                      ? const Color(0xFFEFF6FF)
                                      : Colors.white,
                                  borderRadius: BorderRadius.circular(11),
                                  border: Border.all(
                                    color: selected
                                        ? const Color(0xFF2563EB)
                                        : const Color(0xFFE2E8F0),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            info['title']!,
                                            style: const TextStyle(
                                              color: Color(0xFF172554),
                                              fontSize: 13,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            info['desc']!,
                                            style: const TextStyle(
                                              color: Color(0xFF64748B),
                                              fontSize: 11.5,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Icon(
                                      selected
                                          ? Icons.check_box_rounded
                                          : Icons
                                                .check_box_outline_blank_rounded,
                                      color: selected
                                          ? const Color(0xFF2563EB)
                                          : const Color(0xFFCBD5E1),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }),
                        Text(
                          '${_allowedDocuments.length} document(s) selected. All assigned reviewers will receive the same access permissions.',
                          style: const TextStyle(
                            color: Color(0xFF2563EB),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Matching Reviewers Header & Search
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Matching Reviewers',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF172554),
                        ),
                      ),
                      Text(
                        '${items.length} available',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: Color(0xFF64748B),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (_reviewers.isNotEmpty) ...[
                    TextField(
                      controller: _searchController,
                      onChanged: (val) => setState(() => _searchQuery = val),
                      decoration: InputDecoration(
                        hintText: 'Search reviewer by name or domain...',
                        prefixIcon: const Icon(Icons.search),
                        filled: true,
                        fillColor: Colors.white,
                        contentPadding: const EdgeInsets.symmetric(vertical: 0),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(11),
                          borderSide: const BorderSide(
                            color: Color(0xFFE2E8F0),
                          ),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(11),
                          borderSide: const BorderSide(
                            color: Color(0xFFE2E8F0),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],

                  if (items.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: const Column(
                        children: [
                          Text(
                            'No Matching Reviewers',
                            style: TextStyle(
                              color: Color(0xFF172554),
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          SizedBox(height: 8),
                          Text(
                            "No approved reviewers matching this manuscript's research domain were found. Try again later or contact the administrator.",
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Color(0xFF64748B),
                              fontSize: 12.5,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    ...items.map((r) => _buildReviewerCard(r)),

                  // Review Deadline Card
                  Container(
                    margin: const EdgeInsets.only(top: 8, bottom: 18),
                    padding: const EdgeInsets.all(17),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(color: const Color(0xFFE8EDF4)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Review Deadline',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF172554),
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Set an optional deadline for selected reviewers.',
                          style: TextStyle(
                            color: Color(0xFF64748B),
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 13,
                                    horizontal: 14,
                                  ),
                                  alignment: Alignment.centerLeft,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                onPressed: _pickDueDate,
                                icon: const Icon(
                                  Icons.calendar_today_rounded,
                                  size: 18,
                                ),
                                label: Text(
                                  _dueDate == null
                                      ? 'Select review due date (Optional)'
                                      : 'Due Date: ${_formattedDueDate(_dueDate!)}',
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ),
                            ),
                            if (_dueDate != null) ...[
                              const SizedBox(width: 8),
                              IconButton(
                                tooltip: 'Clear date',
                                onPressed: () =>
                                    setState(() => _dueDate = null),
                                icon: const Icon(
                                  Icons.close,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),

                  // Assign Button
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF2563EB),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed:
                          (_selectedReviewerIds.isEmpty ||
                              _isSubmitting ||
                              _reviewers.isEmpty)
                          ? null
                          : _handleAssign,
                      child: _isSubmitting
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(
                              'Assign ${_selectedReviewerIds.length} Reviewer${_selectedReviewerIds.length == 1 ? '' : 's'}',
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Selected reviewers will receive a notification and can access the manuscript to complete their review.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Color(0xFF94A3B8),
                      fontSize: 11.5,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildReviewerCard(Map<String, dynamic> r) {
    final userId = int.tryParse((r['UserID'] ?? 0).toString()) ?? 0;
    final selected = _selectedReviewerIds.contains(userId);
    final name = (r['FullName'] ?? 'Reviewer').toString();
    final initial = name.isNotEmpty ? name[0].toUpperCase() : 'R';

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      color: selected ? const Color(0xFFF8FBFF) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(15),
        side: BorderSide(
          color: selected ? const Color(0xFF2563EB) : const Color(0xFFE2E8F0),
          width: selected ? 2 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(15),
        onTap: () {
          if (userId > 0) _toggleReviewer(userId);
        },
        child: Padding(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 45,
                    height: 45,
                    decoration: BoxDecoration(
                      color: const Color(0xFFDBEAFE),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      initial,
                      style: const TextStyle(
                        fontSize: 19,
                        color: Color(0xFF2563EB),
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
                          name,
                          style: const TextStyle(
                            color: Color(0xFF172554),
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          (r['Email'] ?? '').toString(),
                          style: const TextStyle(
                            color: Color(0xFF64748B),
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    selected
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    color: selected
                        ? const Color(0xFF2563EB)
                        : const Color(0xFFCBD5E1),
                    size: 26,
                  ),
                ],
              ),
              const Divider(height: 24, color: Color(0xFFE8EDF4)),
              const Text(
                'Research Domain',
                style: TextStyle(
                  color: Color(0xFF94A3B8),
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                (r['ResearchDomain'] ?? 'Not specified').toString(),
                style: const TextStyle(
                  color: Color(0xFF334155),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 9),
              const Text(
                'Specialization',
                style: TextStyle(
                  color: Color(0xFF94A3B8),
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                (r['Specialization'] ?? 'Not specified').toString(),
                style: const TextStyle(
                  color: Color(0xFF334155),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (selected) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFDBEAFE),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  alignment: Alignment.center,
                  child: const Text(
                    'Selected for review',
                    style: TextStyle(
                      color: Color(0xFF1D4ED8),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
