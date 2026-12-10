import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_config.dart';
import '../../core/app_theme.dart';

class AdminPublicationsScreen extends StatefulWidget {
  final String? token;

  const AdminPublicationsScreen({super.key, this.token});

  @override
  State<AdminPublicationsScreen> createState() =>
      _AdminPublicationsScreenState();
}

class _AdminPublicationsScreenState extends State<AdminPublicationsScreen> {
  String _token = '';
  List _publications = [];
  List _administrators = [];

  bool _loading = true;
  String _filter = 'All';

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
    await Future.wait([_fetchPublications(), _fetchAdministrators()]);
  }

  Future<void> _fetchPublications({bool refresh = false}) async {
    if (!mounted) return;
    if (!refresh) setState(() => _loading = true);

    try {
      final response = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/admin/publications'),
        headers: {
          'Authorization': 'Bearer $_token',
          'Content-Type': 'application/json',
        },
      );

      final data = _safeDecode(response.body);
      if (!mounted) return;

      if (response.statusCode == 200) {
        final rawList = (data['publications'] as List?) ?? [];
        setState(() {
          _publications = rawList
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
          _loading = false;
        });
      } else {
        setState(() => _loading = false);
        _showSnack(
          data['message']?.toString() ?? 'Unable to load publications.',
          isError: true,
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
      _showSnack('Unable to load publications.', isError: true);
    }
  }

  Future<void> _fetchAdministrators() async {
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
        final approvedAdmins = rawUsers
            .map((e) => Map<String, dynamic>.from(e as Map))
            .where(
              (u) =>
                  u['Role'] == 'Administrator' &&
                  (u['IsApproved'] == true || u['IsApproved'] == 1),
            )
            .toList();

        setState(() => _administrators = approvedAdmins);
      }
    } catch (_) {}
  }

  List get _filteredPublications {
    return _publications
        .where((item) => _filter == 'All' || item['Type'] == _filter)
        .toList();
  }

  int _getManuscriptCount(Map<String, dynamic> item) {
    if (item['_count'] is Map && item['_count']['Manuscripts'] != null) {
      return int.tryParse(item['_count']['Manuscripts'].toString()) ?? 0;
    }
    return int.tryParse((item['ManuscriptCount'] ?? 0).toString()) ?? 0;
  }

  int get _totalManuscripts {
    return _publications.fold(
      0,
      (total, item) => total + _getManuscriptCount(item),
    );
  }

  String _formatDate(dynamic date) {
    if (date == null) return 'Not specified';
    final parsed = DateTime.tryParse(date.toString());
    if (parsed == null) return 'Not specified';
    return '${parsed.month}/${parsed.day}/${parsed.year}';
  }

  Future<void> _openCreateOrEditForm([
    Map<String, dynamic>? editingPublication,
  ]) async {
    final resultMsg = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PublicationFormDialog(
        token: _token,
        administrators: _administrators,
        editingPublication: editingPublication,
      ),
    );

    if (resultMsg != null && resultMsg.isNotEmpty && mounted) {
      _showSnack(resultMsg);
      await _fetchPublications(refresh: true);
    }
  }

  Future<void> _openAdministratorAssignment(
    Map<String, dynamic> publication,
  ) async {
    final resultMsg = await showDialog<String>(
      context: context,
      builder: (_) => _AssignAdministratorModal(
        token: _token,
        publication: publication,
        administrators: _administrators,
      ),
    );

    if (resultMsg != null && resultMsg.isNotEmpty && mounted) {
      _showSnack(resultMsg);
      await _fetchPublications(refresh: true);
    }
  }

  Widget _buildPublicationCard(Map<String, dynamic> publication) {
    final isConference = publication['Type'] == 'Conference';
    final assignedAdminName =
        (publication['AssignedAdministrator'] is Map
                ? publication['AssignedAdministrator']['FullName']
                : publication['AdministratorName'])
            ?.toString();
    final assignedEditorName =
        (publication['AssignedEditor'] is Map
                ? publication['AssignedEditor']['FullName']
                : publication['AssignedEditorName'])
            ?.toString();

    return Container(
      margin: const EdgeInsets.fromLTRB(18, 0, 18, 13),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: isConference
                      ? const Color(0xFFF3E8FF)
                      : const Color(0xFFDBEAFE),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Text(
                  (publication['Type'] ?? 'Journal').toString(),
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: isConference
                        ? const Color(0xFF7E22CE)
                        : AppTheme.primary,
                  ),
                ),
              ),
              Text(
                'ID #${publication['PublicationID']}',
                style: const TextStyle(color: AppTheme.textHint, fontSize: 10),
              ),
            ],
          ),
          const SizedBox(height: 13),
          Text(
            (publication['Title'] ?? '').toString(),
            style: const TextStyle(
              color: AppTheme.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w800,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            (publication['ResearchDomain'] ?? '').toString(),
            style: const TextStyle(color: AppTheme.textMuted, fontSize: 12),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Divider(height: 1, color: Color(0xFFF1F5F9)),
          ),
          _infoRow(
            'ISSN / Conference Code',
            (publication['ISSN_or_Code'] ?? '').toString().isNotEmpty
                ? publication['ISSN_or_Code'].toString()
                : 'Not provided',
          ),
          if (isConference)
            _infoRow(
              'Deadline',
              _formatDate(publication['ConferenceDeadline']),
            ),
          _infoRow(
            'Assigned Administrator',
            (assignedAdminName != null && assignedAdminName.isNotEmpty)
                ? assignedAdminName
                : 'Not assigned',
          ),
          _infoRow(
            'Assigned Editor',
            (assignedEditorName != null && assignedEditorName.isNotEmpty)
                ? assignedEditorName
                : 'Waiting for Administrator',
          ),
          _infoRow(
            'Publication Status',
            (publication['Status'] ?? 'Draft').toString(),
          ),
          _infoRow('Manuscripts', '${_getManuscriptCount(publication)}'),
          const SizedBox(height: 7),
          Row(
            children: [
              Expanded(
                child: ElevatedButton(
                  onPressed: () => _openCreateOrEditForm(publication),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primarySoft,
                    foregroundColor: AppTheme.primary,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(9),
                    ),
                    elevation: 0,
                  ),
                  child: const Text(
                    'Edit Details',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: ElevatedButton(
                  onPressed: () => _openAdministratorAssignment(publication),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0F766E),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(9),
                    ),
                    elevation: 0,
                  ),
                  child: Text(
                    publication['AssignedAdministratorID'] != null
                        ? 'Replace Administrator'
                        : 'Assign Administrator',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 11),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(color: AppTheme.textHint, fontSize: 11),
            ),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(
                color: AppTheme.textSecondary,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visiblePubs = _filteredPublications;

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: RefreshIndicator(
        color: AppTheme.primaryLight,
        onRefresh: () => _fetchPublications(refresh: true),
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
                          'Publications',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        SizedBox(height: 5),
                        Text(
                          'Manage journals and conferences',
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
                    child: const Text('📚', style: TextStyle(fontSize: 20)),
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
                        'TOTAL PUBLICATIONS',
                        style: TextStyle(
                          color: AppTheme.textHint,
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${_publications.length}',
                        style: const TextStyle(
                          color: AppTheme.textPrimary,
                          fontSize: 27,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  Container(width: 1, height: 45, color: AppTheme.border),
                  Column(
                    children: [
                      const Text(
                        'TOTAL MANUSCRIPTS',
                        style: TextStyle(
                          color: AppTheme.textHint,
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '$_totalManuscripts',
                        style: const TextStyle(
                          color: AppTheme.textPrimary,
                          fontSize: 27,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Create Button
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: SizedBox(
                height: 48,
                child: ElevatedButton(
                  onPressed: () => _openCreateOrEditForm(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryLight,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                    elevation: 0,
                  ),
                  child: const Text(
                    '+  Create Publication',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ),

            // Filters
            Padding(
              padding: const EdgeInsets.all(18),
              child: Row(
                children: ['All', 'Journal', 'Conference'].map((item) {
                  final active = _filter == item;
                  return Padding(
                    padding: const EdgeInsets.only(right: 9),
                    child: GestureDetector(
                      onTap: () => setState(() => _filter = item),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 17,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: active ? AppTheme.primary : AppTheme.surface,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: active ? AppTheme.primary : AppTheme.border,
                          ),
                        ),
                        child: Text(
                          item,
                          style: TextStyle(
                            color: active ? Colors.white : AppTheme.textMuted,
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
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 13),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'All Publications',
                    style: TextStyle(
                      color: AppTheme.textPrimary,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    '${visiblePubs.length} results',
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
                  child: CircularProgressIndicator(
                    color: AppTheme.primaryLight,
                  ),
                ),
              )
            else if (visiblePubs.isNotEmpty)
              ...visiblePubs.map(
                (publication) => _buildPublicationCard(publication),
              )
            else
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 18),
                padding: const EdgeInsets.all(35),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(color: AppTheme.border),
                ),
                child: const Column(
                  children: [
                    Text('📚', style: TextStyle(fontSize: 35)),
                    SizedBox(height: 12),
                    Text(
                      'No Publications Found',
                      style: TextStyle(
                        color: AppTheme.textPrimary,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SizedBox(height: 8),
                    Text(
                      'Create a publication or select another filter.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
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

class _PublicationFormDialog extends StatefulWidget {
  final String token;
  final List administrators;
  final Map<String, dynamic>? editingPublication;

  const _PublicationFormDialog({
    required this.token,
    required this.administrators,
    this.editingPublication,
  });

  @override
  State<_PublicationFormDialog> createState() => _PublicationFormDialogState();
}

class _PublicationFormDialogState extends State<_PublicationFormDialog> {
  final _titleController = TextEditingController();
  final _issnController = TextEditingController();
  final _domainController = TextEditingController();

  String _type = 'Journal';
  String _deadline = '';
  Map<String, dynamic>? _selectedAdministrator;
  bool _saving = false;
  String? _formError;

  @override
  void initState() {
    super.initState();
    final edit = widget.editingPublication;
    if (edit != null) {
      _titleController.text = (edit['Title'] ?? '').toString();
      _type = (edit['Type'] ?? 'Journal').toString();
      _issnController.text = (edit['ISSN_or_Code'] ?? '').toString();
      _domainController.text = (edit['ResearchDomain'] ?? '').toString();
      _deadline = (edit['ConferenceDeadline'] ?? '').toString();
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _issnController.dispose();
    _domainController.dispose();
    super.dispose();
  }

  Future<void> _pickDeadlineDate() async {
    final now = DateTime.now();
    final initial = DateTime.tryParse(_deadline) ?? now;
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(now) ? now : initial,
      firstDate: now,
      lastDate: DateTime(2035),
    );
    if (pickedDate == null || !mounted) return;

    final yyyy = pickedDate.year.toString().padLeft(4, '0');
    final mm = pickedDate.month.toString().padLeft(2, '0');
    final dd = pickedDate.day.toString().padLeft(2, '0');
    final existingTime = _deadline.contains('T') && _deadline.length >= 19
        ? _deadline.substring(11, 19)
        : '23:59:00';

    setState(() {
      _deadline = '$yyyy-$mm-${dd}T$existingTime';
      _formError = null;
    });
  }

  Future<void> _handleSave() async {
    final title = _titleController.text.trim();
    final domain = _domainController.text.trim();
    final issn = _issnController.text.trim();

    if (title.isEmpty) {
      setState(() => _formError = 'Publication title is required.');
      return;
    }
    if (domain.isEmpty) {
      setState(() => _formError = 'Research domain is required.');
      return;
    }
    if (_type == 'Conference' &&
        (_deadline.trim().isEmpty || DateTime.tryParse(_deadline) == null)) {
      setState(
        () => _formError = 'Please select a valid conference deadline date.',
      );
      return;
    }
    if (widget.editingPublication == null && _selectedAdministrator == null) {
      setState(() => _formError = 'Please select an Administrator.');
      return;
    }

    setState(() {
      _saving = true;
      _formError = null;
    });

    final headers = {
      'Authorization': 'Bearer ${widget.token}',
      'Content-Type': 'application/json',
    };

    try {
      http.Response response;
      if (widget.editingPublication != null) {
        final pubId = widget.editingPublication!['PublicationID'];
        response = await http.patch(
          Uri.parse('${ApiConfig.baseUrl}/admin/publications/$pubId'),
          headers: headers,
          body: jsonEncode({
            'Title': title,
            'Type': _type,
            'ISSN': issn.isEmpty ? null : issn,
            'ISSN_or_Code': issn.isEmpty ? null : issn,
            'ResearchDomain': domain,
            'ConferenceDeadline': _type == 'Conference' ? _deadline : null,
          }),
        );
      } else {
        final adminId = _selectedAdministrator!['UserID'];
        response = await http.post(
          Uri.parse('${ApiConfig.baseUrl}/admin/publications'),
          headers: headers,
          body: jsonEncode({
            'Title': title,
            'Type': _type,
            'ISSN': issn.isEmpty ? null : issn,
            'ISSN_or_Code': issn.isEmpty ? null : issn,
            'ResearchDomain': domain,
            'ConferenceDeadline': _type == 'Conference' ? _deadline : null,
            'AssignedAdministratorID': adminId,
            'AdministratorID': adminId,
          }),
        );
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      if (!mounted) return;

      if (response.statusCode == 200 || response.statusCode == 201) {
        Navigator.pop(
          context,
          widget.editingPublication != null
              ? 'Publication updated successfully.'
              : 'Publication created and Administrator assigned successfully.',
        );
      } else {
        setState(() {
          _saving = false;
          _formError =
              data['message']?.toString() ?? 'Unable to save publication.';
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _formError = 'Unable to save publication.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.editingPublication != null;

    return Dialog(
      backgroundColor: AppTheme.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.90,
          maxWidth: 480,
        ),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    isEdit ? 'Edit Publication' : 'Create Publication',
                    style: const TextStyle(
                      color: AppTheme.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  IconButton(
                    onPressed: _saving ? null : () => Navigator.pop(context),
                    icon: const Icon(Icons.close, color: AppTheme.textMuted),
                  ),
                ],
              ),
              if (_formError != null)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEE2E2),
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: const Color(0xFFEF4444)),
                  ),
                  child: Text(
                    _formError!,
                    style: const TextStyle(
                      color: Color(0xFF991B1B),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _fieldLabel('Publication Title *'),
                      _textBox(
                        controller: _titleController,
                        hint: 'Enter publication title',
                      ),
                      _fieldLabel('Publication Type *'),
                      Row(
                        children: ['Journal', 'Conference'].map((item) {
                          final selected = _type == item;
                          return Expanded(
                            child: Padding(
                              padding: EdgeInsets.only(
                                right: item == 'Journal' ? 5 : 0,
                                left: item == 'Conference' ? 5 : 0,
                              ),
                              child: GestureDetector(
                                onTap: () => setState(() => _type = item),
                                child: Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? const Color(0xFFDBEAFE)
                                        : AppTheme.surface,
                                    borderRadius: BorderRadius.circular(9),
                                    border: Border.all(
                                      color: selected
                                          ? AppTheme.primaryLight
                                          : AppTheme.border,
                                    ),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    item,
                                    style: TextStyle(
                                      color: selected
                                          ? AppTheme.primary
                                          : AppTheme.textMuted,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      _fieldLabel('ISSN / Conference Code'),
                      _textBox(
                        controller: _issnController,
                        hint: 'Enter ISSN or conference code',
                      ),
                      _fieldLabel('Research Domain *'),
                      _textBox(
                        controller: _domainController,
                        hint: 'e.g. Artificial Intelligence',
                      ),
                      if (!isEdit) ...[
                        _fieldLabel('Assign Administrator *'),
                        Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(color: AppTheme.border),
                          ),
                          child: widget.administrators.isEmpty
                              ? const Padding(
                                  padding: EdgeInsets.all(15),
                                  child: Text(
                                    'No approved Administrators available.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: AppTheme.textHint,
                                      fontSize: 12,
                                    ),
                                  ),
                                )
                              : Column(
                                  children: widget.administrators.map((admin) {
                                    final selected =
                                        _selectedAdministrator?['UserID'] ==
                                        admin['UserID'];
                                    return InkWell(
                                      onTap: () => setState(() {
                                        _selectedAdministrator = selected
                                            ? null
                                            : admin;
                                      }),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 12,
                                        ),
                                        decoration: BoxDecoration(
                                          color: selected
                                              ? AppTheme.primarySoft
                                              : Colors.transparent,
                                          border: const Border(
                                            bottom: BorderSide(
                                              color: Color(0xFFF1F5F9),
                                            ),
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
                                                    (admin['FullName'] ?? '')
                                                        .toString(),
                                                    style: const TextStyle(
                                                      color:
                                                          AppTheme.textPrimary,
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 3),
                                                  Text(
                                                    (admin['Email'] ?? '')
                                                        .toString(),
                                                    style: const TextStyle(
                                                      color: AppTheme.textMuted,
                                                      fontSize: 10,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            if (selected)
                                              const Text(
                                                '✓',
                                                style: TextStyle(
                                                  color: AppTheme.primaryLight,
                                                  fontSize: 18,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Select an approved Administrator to manage this publication.',
                          style: TextStyle(
                            color: AppTheme.textHint,
                            fontSize: 10,
                          ),
                        ),
                        if (_selectedAdministrator != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: GestureDetector(
                              onTap: () =>
                                  setState(() => _selectedAdministrator = null),
                              child: Text(
                                'Selected: ${_selectedAdministrator!['FullName']}  ✕ Remove',
                                style: const TextStyle(
                                  color: AppTheme.primaryLight,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                      ],
                      if (_type == 'Conference') ...[
                        _fieldLabel('Conference Deadline *'),
                        OutlinedButton.icon(
                          onPressed: _pickDeadlineDate,
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            side: const BorderSide(color: AppTheme.border),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(9),
                            ),
                          ),
                          icon: const Icon(
                            Icons.calendar_today_outlined,
                            size: 16,
                          ),
                          label: Text(
                            _deadline.isEmpty
                                ? 'Select conference deadline'
                                : _deadline.length >= 10
                                ? _deadline.substring(0, 10)
                                : _deadline,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Select the conference deadline date.',
                          style: TextStyle(
                            color: AppTheme.textHint,
                            fontSize: 10,
                          ),
                        ),
                      ],
                      const SizedBox(height: 22),
                      SizedBox(
                        height: 48,
                        child: ElevatedButton(
                          onPressed: _saving ? null : _handleSave,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.primaryLight,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            elevation: 0,
                          ),
                          child: _saving
                              ? const SizedBox(
                                  height: 20,
                                  width: 20,
                                  child: CircularProgressIndicator(
                                    color: Colors.white,
                                    strokeWidth: 2.2,
                                  ),
                                )
                              : Text(
                                  isEdit
                                      ? 'Save Changes'
                                      : 'Create Publication',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13,
                                  ),
                                ),
                        ),
                      ),
                      TextButton(
                        onPressed: _saving
                            ? null
                            : () => Navigator.pop(context),
                        child: const Text(
                          'Cancel',
                          style: TextStyle(
                            color: AppTheme.textMuted,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _fieldLabel(String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 13, bottom: 7),
      child: Text(
        text,
        style: const TextStyle(
          color: AppTheme.textSecondary,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _textBox({
    required TextEditingController controller,
    required String hint,
  }) {
    return TextField(
      controller: controller,
      style: const TextStyle(color: AppTheme.textPrimary, fontSize: 13),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: AppTheme.textHint, fontSize: 13),
        filled: true,
        fillColor: const Color(0xFFF8FAFC),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 13,
          vertical: 12,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(9),
          borderSide: const BorderSide(color: AppTheme.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(9),
          borderSide: const BorderSide(color: AppTheme.primaryLight),
        ),
      ),
    );
  }
}

class _AssignAdministratorModal extends StatefulWidget {
  final String token;
  final Map<String, dynamic> publication;
  final List administrators;

  const _AssignAdministratorModal({
    required this.token,
    required this.publication,
    required this.administrators,
  });

  @override
  State<_AssignAdministratorModal> createState() =>
      _AssignAdministratorModalState();
}

class _AssignAdministratorModalState extends State<_AssignAdministratorModal> {
  bool _saving = false;

  Future<void> _assign(Map<String, dynamic> administrator) async {
    final currentAdminId =
        widget.publication['AssignedAdministratorID'] ??
        widget.publication['AdministratorID'];
    if (administrator['UserID'] == currentAdminId) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Assign Administrator'),
        content: Text(
          'Assign ${administrator['FullName']} to "${widget.publication['Title']}"?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Assign'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _saving = true);
    try {
      final pubId = widget.publication['PublicationID'];
      final response = await http.patch(
        Uri.parse(
          '${ApiConfig.baseUrl}/admin/publications/$pubId/assign-administrator',
        ),
        headers: {
          'Authorization': 'Bearer ${widget.token}',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'AdministratorID': administrator['UserID']}),
      );

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      if (!mounted) return;
      setState(() => _saving = false);

      if (response.statusCode == 200) {
        Navigator.pop(
          context,
          '${administrator['FullName']} assigned successfully.',
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              data['message']?.toString() ?? 'Unable to assign Administrator.',
            ),
            backgroundColor: const Color(0xFFB91C1C),
          ),
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Unable to assign Administrator.'),
          backgroundColor: Color(0xFFB91C1C),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentAdminId =
        widget.publication['AssignedAdministratorID'] ??
        widget.publication['AdministratorID'];

    return Dialog(
      backgroundColor: AppTheme.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460, maxHeight: 500),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: Text(
                      'Assign / Replace Administrator',
                      style: TextStyle(
                        color: AppTheme.textPrimary,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: _saving ? null : () => Navigator.pop(context),
                    icon: const Icon(Icons.close, color: AppTheme.textMuted),
                  ),
                ],
              ),
              Text(
                (widget.publication['Title'] ?? '').toString(),
                style: const TextStyle(
                  color: AppTheme.textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Select an approved Administrator. They will manage this publication and assign its Editor.',
                style: TextStyle(
                  color: AppTheme.textHint,
                  fontSize: 11,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: widget.administrators.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(20),
                        child: Text(
                          'No approved Administrators available.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: AppTheme.textHint,
                            fontSize: 12,
                          ),
                        ),
                      )
                    : ListView.builder(
                        shrinkWrap: true,
                        itemCount: widget.administrators.length,
                        itemBuilder: (_, index) {
                          final admin = widget.administrators[index];
                          final isCurrent = admin['UserID'] == currentAdminId;
                          return InkWell(
                            onTap: (isCurrent || _saving)
                                ? null
                                : () => _assign(admin),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                color: isCurrent
                                    ? const Color(0xFFF1F5F9)
                                    : Colors.transparent,
                                border: const Border(
                                  bottom: BorderSide(color: Color(0xFFF1F5F9)),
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
                                          (admin['FullName'] ?? '').toString(),
                                          style: const TextStyle(
                                            color: AppTheme.textPrimary,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          (admin['Email'] ?? '').toString(),
                                          style: const TextStyle(
                                            color: AppTheme.textMuted,
                                            fontSize: 10,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    isCurrent ? 'Current' : 'Assign',
                                    style: const TextStyle(
                                      color: AppTheme.primaryLight,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: _saving ? null : () => Navigator.pop(context),
                child: const Text(
                  'Close',
                  style: TextStyle(
                    color: AppTheme.textMuted,
                    fontWeight: FontWeight.w700,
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
