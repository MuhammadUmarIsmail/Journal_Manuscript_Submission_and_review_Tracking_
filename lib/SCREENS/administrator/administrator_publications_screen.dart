import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_config.dart';
import '../../core/app_theme.dart';
import 'administrator_assign_editor_screen.dart';
import 'administrator_edit_publication_screen.dart';
import '../admin/administrator_publication_manuscripts_screen.dart';

class AdministratorPublicationsScreen extends StatefulWidget {
  final String? token;
  final Map<String, dynamic>? user;
  final int? initialPublicationId;

  const AdministratorPublicationsScreen({
    super.key,
    this.token,
    this.user,
    this.initialPublicationId,
  });

  @override
  State<AdministratorPublicationsScreen> createState() =>
      _AdministratorPublicationsScreenState();
}

class _AdministratorPublicationsScreenState
    extends State<AdministratorPublicationsScreen> {
  String _token = '';
  List _publications = [];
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
    await _fetchPublications();
  }

  Future<void> _fetchPublications({bool refresh = false}) async {
    if (!mounted) return;
    if (!refresh) setState(() => _loading = true);

    try {
      final response = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/administrator/publications'),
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
        _showError(
          data['message']?.toString() ?? 'Failed to load publications.',
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
      _showError('Failed to load publications.');
    }
  }

  List get _filteredPublications {
    return _publications.where((item) {
      if (_filter == 'Live') return item['Status'] == 'Live';
      if (_filter == 'Draft') return item['Status'] == 'Draft';
      return true;
    }).toList();
  }

  int _getManuscriptCount(Map<String, dynamic> item) {
    if (item['_count'] is Map && item['_count']['Manuscripts'] != null) {
      return int.tryParse(item['_count']['Manuscripts'].toString()) ?? 0;
    }
    return int.tryParse((item['ManuscriptCount'] ?? 0).toString()) ?? 0;
  }

  String _formatDate(dynamic value) {
    if (value == null) return '';
    final parsed = DateTime.tryParse(value.toString());
    if (parsed == null) return value.toString();
    return '${parsed.month}/${parsed.day}/${parsed.year}';
  }

  Future<void> _openScreen(Widget screen) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    await _fetchPublications(refresh: true);
  }

  Widget _renderPublication(Map<String, dynamic> item) {
    final editor = item['AssignedEditor'] is Map
        ? Map<String, dynamic>.from(item['AssignedEditor'] as Map)
        : null;
    final editorName = (editor?['FullName'] ?? item['AssignedEditorName'] ?? '')
        .toString();
    final hasEditor = editorName.isNotEmpty || item['AssignedEditorID'] != null;
    final isLive = item['Status'] == 'Live';
    final msCount = _getManuscriptCount(item);

    return Container(
      margin: const EdgeInsets.only(bottom: 13),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: AppTheme.border),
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
                  color: AppTheme.primarySoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,
                child: Text(
                  item['Type'] == 'Conference' ? '🎤' : '📘',
                  style: const TextStyle(fontSize: 21),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (item['Title'] ?? '').toString(),
                      style: const TextStyle(
                        color: AppTheme.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      (item['Type'] ?? '').toString(),
                      style: const TextStyle(
                        color: AppTheme.textMuted,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 5),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: isLive
                      ? const Color(0xFFDCFCE7)
                      : const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  (item['Status'] ?? 'Draft').toString(),
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: isLive
                        ? const Color(0xFF15803D)
                        : const Color(0xFFB45309),
                  ),
                ),
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 13),
            child: Divider(height: 1, color: Color(0xFFF1F5F9)),
          ),
          _detailRow('Publication ID', '#${item['PublicationID']}'),
          _detailRow(
            'Research Domain',
            (item['ResearchDomain'] ?? '').toString().isNotEmpty
                ? item['ResearchDomain'].toString()
                : 'Not specified',
          ),
          _detailRow(
            'Assigned Editor',
            editorName.isNotEmpty ? editorName : 'No editor assigned',
          ),
          _detailRow('Manuscripts', '$msCount'),
          if (item['ConferenceDeadline'] != null)
            _detailRow('Deadline', _formatDate(item['ConferenceDeadline'])),
          const SizedBox(height: 6),

          // Button 1: Manage Editor / Assign Editor
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () => _openScreen(
                AdministratorAssignEditorScreen(
                  publication: item,
                  token: _token,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primarySoft,
                foregroundColor: AppTheme.primary,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9),
                ),
                elevation: 0,
              ),
              child: Text(
                hasEditor ? 'Manage Editor' : 'Assign Editor',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
          const SizedBox(height: 9),

          // Button 2: Edit Publication Details
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: () => _openScreen(
                AdministratorEditPublicationScreen(
                  publication: item,
                  token: _token,
                ),
              ),
              style: OutlinedButton.styleFrom(
                backgroundColor: const Color(0xFFF1F5F9),
                foregroundColor: AppTheme.textSecondary,
                side: const BorderSide(color: Color(0xFFCBD5E1)),
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9),
                ),
              ),
              child: const Text(
                'Edit Publication Details',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
              ),
            ),
          ),
          const SizedBox(height: 9),

          // Button 3: View Manuscripts (count)
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () => _openScreen(
                AdministratorPublicationManuscriptsScreen(
                  publication: item,
                  token: _token,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primaryLight,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9),
                ),
                elevation: 0,
              ),
              child: Text(
                'View Manuscripts ($msCount)',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(color: AppTheme.textMuted, fontSize: 11),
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
    final visibleList = _filteredPublications;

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
                'Loading publications...',
                style: TextStyle(color: AppTheme.textMuted, fontSize: 13),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: Column(
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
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
                          'My Publications',
                          style: TextStyle(
                            color: AppTheme.textPrimary,
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        SizedBox(height: 5),
                        Text(
                          'Manage your assigned journals and conferences.',
                          style: TextStyle(
                            color: AppTheme.textMuted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Summary Card
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(20, 0, 20, 18),
              padding: const EdgeInsets.all(17),
              decoration: BoxDecoration(
                color: AppTheme.primary,
                borderRadius: BorderRadius.circular(15),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${_publications.length}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Total Assigned Publications',
                    style: TextStyle(color: Color(0xFFDBEAFE), fontSize: 12),
                  ),
                ],
              ),
            ),

            // Filters
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 15),
              child: Row(
                children: ['All', 'Draft', 'Live'].map((item) {
                  final selected = _filter == item;
                  return Padding(
                    padding: const EdgeInsets.only(right: 9),
                    child: GestureDetector(
                      onTap: () => setState(() => _filter = item),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 19,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: selected
                              ? AppTheme.primaryLight
                              : AppTheme.surface,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: selected
                                ? AppTheme.primaryLight
                                : AppTheme.border,
                          ),
                        ),
                        child: Text(
                          item,
                          style: TextStyle(
                            color: selected ? Colors.white : AppTheme.textMuted,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),

            // Publications List
            Expanded(
              child: RefreshIndicator(
                color: AppTheme.primaryLight,
                onRefresh: () => _fetchPublications(refresh: true),
                child: visibleList.isEmpty
                    ? ListView(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        children: [
                          Container(
                            padding: const EdgeInsets.all(28),
                            decoration: BoxDecoration(
                              color: AppTheme.surface,
                              borderRadius: BorderRadius.circular(15),
                            ),
                            child: const Column(
                              children: [
                                Text('📭', style: TextStyle(fontSize: 35)),
                                SizedBox(height: 10),
                                Text(
                                  'No Publications Found',
                                  style: TextStyle(
                                    color: AppTheme.textPrimary,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                SizedBox(height: 7),
                                Text(
                                  'There are no publications in this category.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: AppTheme.textMuted,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 30),
                        itemCount: visibleList.length,
                        itemBuilder: (_, index) =>
                            _renderPublication(visibleList[index]),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
