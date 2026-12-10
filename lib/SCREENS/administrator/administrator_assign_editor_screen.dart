import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_config.dart';
import '../../core/app_theme.dart';

class AdministratorAssignEditorScreen extends StatefulWidget {
  final Map<String, dynamic> publication;
  final String? token;

  const AdministratorAssignEditorScreen({
    super.key,
    required this.publication,
    this.token,
  });

  @override
  State<AdministratorAssignEditorScreen> createState() =>
      _AdministratorAssignEditorScreenState();
}

class _AdministratorAssignEditorScreenState
    extends State<AdministratorAssignEditorScreen> {
  String _token = '';
  Map<String, dynamic>? _publication;
  List _editors = [];
  String _selectedEditorId = '';

  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _publication = Map<String, dynamic>.from(widget.publication);
    if (_publication?['AssignedEditorID'] != null) {
      _selectedEditorId = _publication!['AssignedEditorID'].toString();
    }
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

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: const Color(0xFFB91C1C),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _initAndFetch() async {
    final prefs = await SharedPreferences.getInstance();
    _token = (widget.token != null && widget.token!.isNotEmpty)
        ? widget.token!
        : (prefs.getString('token') ?? '');
    await _fetchData();
  }

  Future<void> _fetchData() async {
    final publicationId = _publication?['PublicationID'];
    if (publicationId == null) {
      _showError('Publication information is missing.');
      if (mounted) Navigator.pop(context);
      return;
    }

    if (!mounted) return;
    setState(() => _loading = true);

    final headers = {
      'Authorization': 'Bearer $_token',
      'Content-Type': 'application/json',
    };

    try {
      final responses = await Future.wait([
        http.get(
          Uri.parse(
            '${ApiConfig.baseUrl}/administrator/publications/$publicationId',
          ),
          headers: headers,
        ),
        http.get(
          Uri.parse('${ApiConfig.baseUrl}/administrator/editors'),
          headers: headers,
        ),
      ]);

      final pubRes = responses[0];
      final edRes = responses[1];

      if (!mounted) return;

      if (pubRes.statusCode == 200 && edRes.statusCode == 200) {
        final pubBody = _safeDecode(pubRes.body);
        final edBody = _safeDecode(edRes.body);

        final pubData = pubBody['publication'] is Map
            ? Map<String, dynamic>.from(pubBody['publication'] as Map)
            : _publication;
        final rawEditors = (edBody['editors'] as List?) ?? [];

        setState(() {
          _publication = pubData;
          _editors = rawEditors
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
          if (pubData?['AssignedEditorID'] != null) {
            _selectedEditorId = pubData!['AssignedEditorID'].toString();
          }
          _loading = false;
        });
      } else {
        final err = _safeDecode(
          pubRes.statusCode != 200 ? pubRes.body : edRes.body,
        );
        setState(() => _loading = false);
        _showError(
          err['message']?.toString() ??
              'Failed to load publication or Editors.',
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
      _showError('Failed to load publication or Editors.');
    }
  }

  Future<void> _handleAssignEditor() async {
    if (_selectedEditorId.isEmpty) {
      _showError('Please select an Editor first.');
      return;
    }

    if (_publication?['AssignedEditorID']?.toString() == _selectedEditorId &&
        _publication?['Status'] == 'Live') {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Already Assigned'),
          content: const Text(
            'This Editor is already assigned and the publication is Live.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm Editor Assignment'),
        content: const Text(
          'Are you sure you want to assign this Editor to the publication?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      await _submitAssignment();
    }
  }

  Future<void> _submitAssignment() async {
    final pubId = _publication?['PublicationID'];
    final editorIdNum = int.tryParse(_selectedEditorId);
    if (pubId == null || editorIdNum == null) return;

    setState(() => _saving = true);

    try {
      final response = await http.patch(
        Uri.parse(
          '${ApiConfig.baseUrl}/administrator/publications/$pubId/assign-editor',
        ),
        headers: {
          'Authorization': 'Bearer $_token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'EditorID': editorIdNum}),
      );

      final data = _safeDecode(response.body);
      if (!mounted) return;
      setState(() => _saving = false);

      if (response.statusCode == 200 || response.statusCode == 201) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Success'),
            content: Text(
              data['message']?.toString() ?? 'Editor assigned successfully.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('OK'),
              ),
            ],
          ),
        );
        if (mounted) Navigator.pop(context, true);
      } else {
        _showError(data['message']?.toString() ?? 'Failed to assign Editor.');
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showError('Failed to assign Editor.');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        backgroundColor: AppTheme.background,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: AppTheme.primaryLight),
              SizedBox(height: 10),
              Text(
                'Loading Editors...',
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
              ),
            ],
          ),
        ),
      );
    }

    final pub = _publication;
    if (pub == null) {
      return Scaffold(
        backgroundColor: AppTheme.background,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Publication information could not be loaded.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
                ),
                const SizedBox(height: 15),
                ElevatedButton(
                  onPressed: () => Navigator.pop(context),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryLight,
                    foregroundColor: Colors.white,
                  ),
                  child: const Text('Go Back'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    Map<String, dynamic>? currentEditor;
    for (final e in _editors) {
      if (e['UserID'].toString() == pub['AssignedEditorID']?.toString()) {
        currentEditor = e;
        break;
      }
    }

    final assignedEditorObj = pub['AssignedEditor'] is Map
        ? Map<String, dynamic>.from(pub['AssignedEditor'] as Map)
        : null;

    final currentEditorName =
        (currentEditor?['FullName'] ??
                assignedEditorObj?['FullName'] ??
                pub['AssignedEditorName'] ??
                'No Editor assigned')
            .toString();

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: Column(
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 15),
              child: Row(
                children: [
                  InkWell(
                    onTap: () => Navigator.pop(context),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      width: 40,
                      height: 40,
                      margin: const EdgeInsets.only(right: 12),
                      decoration: BoxDecoration(
                        color: AppTheme.surface,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      alignment: Alignment.center,
                      child: const Text(
                        '‹',
                        style: TextStyle(
                          color: AppTheme.primary,
                          fontSize: 28,
                          height: 1.1,
                        ),
                      ),
                    ),
                  ),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Assign Editor',
                          style: TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'Select an approved Editor for this publication.',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppTheme.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 35),
                children: [
                  // Selected Publication Card
                  Container(
                    padding: const EdgeInsets.all(17),
                    margin: const EdgeInsets.only(bottom: 22),
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(color: AppTheme.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'SELECTED PUBLICATION',
                          style: TextStyle(
                            color: AppTheme.textMuted,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1,
                          ),
                        ),
                        const SizedBox(height: 9),
                        Text(
                          (pub['Title'] ?? '').toString(),
                          style: const TextStyle(
                            color: AppTheme.textPrimary,
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              (pub['Type'] ?? '').toString(),
                              style: const TextStyle(
                                color: AppTheme.textMuted,
                                fontSize: 11,
                              ),
                            ),
                            Text(
                              'ID: #${pub['PublicationID']}',
                              style: const TextStyle(
                                color: AppTheme.textMuted,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(top: 15),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'CURRENT EDITOR',
                                style: TextStyle(
                                  color: AppTheme.textMuted,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                currentEditorName,
                                style: const TextStyle(
                                  color: AppTheme.textPrimary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Status: ${pub['Status'] ?? 'Draft'}',
                                style: const TextStyle(
                                  color: AppTheme.textMuted,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Approved Editors Section Header
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Approved Editors',
                        style: TextStyle(
                          color: AppTheme.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        '${_editors.length} available',
                        style: const TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  if (_editors.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(
                        color: AppTheme.surface,
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: const Column(
                        children: [
                          Text(
                            'No Approved Editors',
                            style: TextStyle(
                              color: AppTheme.textPrimary,
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          SizedBox(height: 8),
                          Text(
                            'There are currently no approved Editors available. Ask the Admin to approve an Editor account first.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: AppTheme.textMuted,
                              fontSize: 12,
                              height: 1.5,
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    ..._editors.map((editor) {
                      final idStr = editor['UserID'].toString();
                      final isSelected = _selectedEditorId == idStr;
                      final fullName = (editor['FullName'] ?? 'E').toString();
                      final domain = (editor['ResearchDomain'] ?? '')
                          .toString();
                      final spec = (editor['Specialization'] ?? '').toString();

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 11),
                        child: InkWell(
                          onTap: () =>
                              setState(() => _selectedEditorId = idStr),
                          borderRadius: BorderRadius.circular(13),
                          child: Container(
                            padding: const EdgeInsets.all(13),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? AppTheme.primarySoft
                                  : AppTheme.surface,
                              borderRadius: BorderRadius.circular(13),
                              border: Border.all(
                                color: isSelected
                                    ? AppTheme.primaryLight
                                    : AppTheme.border,
                                width: isSelected ? 2 : 1,
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 43,
                                  height: 43,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFFDBEAFE),
                                    shape: BoxShape.circle,
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    fullName.isNotEmpty
                                        ? fullName[0].toUpperCase()
                                        : 'E',
                                    style: const TextStyle(
                                      color: AppTheme.primary,
                                      fontSize: 17,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 11),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        fullName,
                                        style: const TextStyle(
                                          color: AppTheme.textPrimary,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        (editor['Email'] ?? '').toString(),
                                        style: const TextStyle(
                                          color: AppTheme.textMuted,
                                          fontSize: 10,
                                        ),
                                      ),
                                      if (domain.isNotEmpty) ...[
                                        const SizedBox(height: 5),
                                        Text(
                                          domain,
                                          style: const TextStyle(
                                            color: AppTheme.textSecondary,
                                            fontSize: 10,
                                          ),
                                        ),
                                      ],
                                      if (spec.isNotEmpty) ...[
                                        const SizedBox(height: 3),
                                        Text(
                                          spec,
                                          style: const TextStyle(
                                            color: AppTheme.textMuted,
                                            fontSize: 10,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  width: 21,
                                  height: 21,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: isSelected
                                          ? AppTheme.primaryLight
                                          : const Color(0xFFCBD5E1),
                                      width: 2,
                                    ),
                                  ),
                                  alignment: Alignment.center,
                                  child: isSelected
                                      ? Container(
                                          width: 11,
                                          height: 11,
                                          decoration: const BoxDecoration(
                                            color: AppTheme.primaryLight,
                                            shape: BoxShape.circle,
                                          ),
                                        )
                                      : null,
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }),

                  const SizedBox(height: 12),
                  SizedBox(
                    height: 50,
                    child: ElevatedButton(
                      onPressed:
                          (_selectedEditorId.isEmpty ||
                              _saving ||
                              _editors.isEmpty)
                          ? null
                          : _handleAssignEditor,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primaryLight,
                        foregroundColor: Colors.white,
                        disabledBackgroundColor: AppTheme.primaryLight
                            .withValues(alpha: 0.5),
                        disabledForegroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(11),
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
                          : const Text(
                              'Assign Selected Editor',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(height: 13),
                  const Text(
                    'Once an Editor is assigned successfully, the publication becomes Live and can receive manuscript submissions.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 11,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
