import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_config.dart';
import '../../core/app_theme.dart';

class AdministratorPublicationManuscriptsScreen extends StatefulWidget {
  final Map<String, dynamic> publication;
  final String? token;

  const AdministratorPublicationManuscriptsScreen({
    super.key,
    required this.publication,
    this.token,
  });

  @override
  State<AdministratorPublicationManuscriptsScreen> createState() =>
      _AdministratorPublicationManuscriptsScreenState();
}

class _AdministratorPublicationManuscriptsScreenState
    extends State<AdministratorPublicationManuscriptsScreen> {
  String _token = '';
  List _manuscripts = [];
  bool _loading = true;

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
    await _fetchManuscripts();
  }

  Future<void> _fetchManuscripts({bool refresh = false}) async {
    final pubId = widget.publication['PublicationID'];
    if (pubId == null) return;

    if (!mounted) return;
    if (!refresh) setState(() => _loading = true);

    try {
      final response = await http.get(
        Uri.parse(
          '${ApiConfig.baseUrl}/administrator/publications/$pubId/manuscripts',
        ),
        headers: {
          'Authorization': 'Bearer $_token',
          'Content-Type': 'application/json',
        },
      );

      final data = _safeDecode(response.body);
      if (!mounted) return;

      if (response.statusCode == 200) {
        final rawList = (data['manuscripts'] as List?) ?? [];
        setState(() {
          _manuscripts = rawList
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
          _loading = false;
        });
      } else {
        setState(() => _loading = false);
        _showError(
          data['message']?.toString() ?? 'Failed to load manuscripts.',
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
      _showError('Failed to load manuscripts.');
    }
  }

  String _formatDate(dynamic value) {
    if (value == null) return 'Not available';
    final date = DateTime.tryParse(value.toString());
    if (date == null) return 'Not available';
    return '${date.month}/${date.day}/${date.year}';
  }

  String _formatStatus(dynamic status) {
    if (status == null || status.toString().isEmpty) return 'Unknown';
    return status
        .toString()
        .replaceAllMapped(
          RegExp(r'([a-z])([A-Z])'),
          (m) => '${m.group(1)} ${m.group(2)}',
        )
        .replaceAll('_', ' ');
  }

  Widget _buildManuscriptCard(Map<String, dynamic> item) {
    final mainAuthor = item['MainAuthor'] is Map
        ? Map<String, dynamic>.from(item['MainAuthor'] as Map)
        : <String, dynamic>{};

    final authorName =
        (mainAuthor['FullName'] ?? item['AuthorName'] ?? 'Unknown').toString();
    final authorEmail = (mainAuthor['Email'] ?? item['AuthorEmail'] ?? '')
        .toString();

    return Container(
      margin: const EdgeInsets.only(bottom: 13),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            (item['Title'] ?? 'Untitled Manuscript').toString(),
            style: const TextStyle(
              color: AppTheme.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w800,
              height: 1.45,
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 13),
            child: Divider(height: 1, color: AppTheme.border),
          ),
          _detailRow('Manuscript ID', '#${item['ManuscriptID'] ?? ''}'),
          _detailRow('Main Author', authorName),
          if (authorEmail.isNotEmpty) _detailRow('Author Email', authorEmail),
          _detailRow('Submitted', _formatDate(item['SubmittedDate'])),
          _detailRow(
            'Current Version',
            item['CurrentVersion'] != null ? '${item['CurrentVersion']}' : '—',
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Text(
                  'Status',
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                ),
              ),
              Expanded(
                child: Text(
                  _formatStatus(item['CurrentStatus']),
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    color: AppTheme.primaryLight,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 11),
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
                'Loading manuscripts...',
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
              padding: const EdgeInsets.all(20),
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
                          color: AppTheme.primaryLight,
                          fontSize: 28,
                          height: 1.1,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Submitted Manuscripts',
                          style: TextStyle(
                            color: AppTheme.textPrimary,
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          (widget.publication['Title'] ?? 'Publication')
                              .toString(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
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
              margin: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              padding: const EdgeInsets.all(17),
              decoration: BoxDecoration(
                color: AppTheme.primary,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${_manuscripts.length}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Total Submitted Manuscripts',
                    style: TextStyle(color: Color(0xFFDBEAFE), fontSize: 12),
                  ),
                ],
              ),
            ),

            // Manuscripts List
            Expanded(
              child: RefreshIndicator(
                color: AppTheme.primaryLight,
                onRefresh: () => _fetchManuscripts(refresh: true),
                child: _manuscripts.isEmpty
                    ? ListView(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        children: [
                          Container(
                            padding: const EdgeInsets.all(28),
                            decoration: BoxDecoration(
                              color: AppTheme.surface,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: const Column(
                              children: [
                                Text('📄', style: TextStyle(fontSize: 35)),
                                SizedBox(height: 10),
                                Text(
                                  'No Manuscripts Yet',
                                  style: TextStyle(
                                    color: AppTheme.textPrimary,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                SizedBox(height: 7),
                                Text(
                                  'No authors have submitted manuscripts to this publication.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: AppTheme.textMuted,
                                    fontSize: 12,
                                    height: 1.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 30),
                        itemCount: _manuscripts.length,
                        itemBuilder: (_, index) =>
                            _buildManuscriptCard(_manuscripts[index]),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
