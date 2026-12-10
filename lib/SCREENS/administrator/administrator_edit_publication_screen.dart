import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_config.dart';
import '../../core/app_theme.dart';

class AdministratorEditPublicationScreen extends StatefulWidget {
  final Map<String, dynamic> publication;
  final String? token;

  const AdministratorEditPublicationScreen({
    super.key,
    required this.publication,
    this.token,
  });

  @override
  State<AdministratorEditPublicationScreen> createState() =>
      _AdministratorEditPublicationScreenState();
}

class _AdministratorEditPublicationScreenState
    extends State<AdministratorEditPublicationScreen> {
  final _titleController = TextEditingController();
  final _issnController = TextEditingController();
  final _domainController = TextEditingController();
  final _deadlineController = TextEditingController();

  String _token = '';
  String _type = 'Journal';
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    final pub = widget.publication;
    _titleController.text = (pub['Title'] ?? '').toString();
    _type = (pub['Type'] ?? 'Journal').toString();
    _issnController.text = (pub['ISSN_or_Code'] ?? '').toString();
    _domainController.text = (pub['ResearchDomain'] ?? '').toString();

    if (pub['ConferenceDeadline'] != null) {
      final parsed = DateTime.tryParse(pub['ConferenceDeadline'].toString());
      if (parsed != null) {
        _deadlineController.text = parsed.toIso8601String().substring(0, 10);
      }
    }

    _initToken();
  }

  @override
  void dispose() {
    _titleController.dispose();
    _issnController.dispose();
    _domainController.dispose();
    _deadlineController.dispose();
    super.dispose();
  }

  Future<void> _initToken() async {
    final prefs = await SharedPreferences.getInstance();
    _token = (widget.token != null && widget.token!.isNotEmpty)
        ? widget.token!
        : (prefs.getString('token') ?? '');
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

  Future<void> _pickDeadlineDate() async {
    final existing = DateTime.tryParse(_deadlineController.text.trim());
    final picked = await showDatePicker(
      context: context,
      initialDate: existing ?? DateTime.now().add(const Duration(days: 30)),
      firstDate: DateTime(2024),
      lastDate: DateTime(2035),
    );
    if (picked != null && mounted) {
      final yyyy = picked.year.toString().padLeft(4, '0');
      final mm = picked.month.toString().padLeft(2, '0');
      final dd = picked.day.toString().padLeft(2, '0');
      setState(() {
        _deadlineController.text = '$yyyy-$mm-$dd';
      });
    }
  }

  Future<void> _handleSave() async {
    final title = _titleController.text.trim();
    final deadline = _deadlineController.text.trim();

    if (title.isEmpty) {
      _showSnack('Please enter a publication title.', isError: true);
      return;
    }

    if (deadline.isNotEmpty &&
        !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(deadline)) {
      _showSnack('Enter the deadline in YYYY-MM-DD format.', isError: true);
      return;
    }

    final pubId = widget.publication['PublicationID'];
    if (pubId == null) {
      _showSnack('Publication information is missing.', isError: true);
      return;
    }

    setState(() => _loading = true);

    try {
      final payload = {
        'Title': title,
        'Type': _type,
        'ISSN_or_Code': _issnController.text.trim(),
        'ResearchDomain': _domainController.text.trim(),
        'ConferenceDeadline': deadline.isNotEmpty
            ? DateTime.parse('${deadline}T00:00:00').toIso8601String()
            : null,
      };

      final response = await http.patch(
        Uri.parse('${ApiConfig.baseUrl}/administrator/publications/$pubId'),
        headers: {
          'Authorization': 'Bearer $_token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode(payload),
      );

      Map<String, dynamic> data = {};
      if (response.body.isNotEmpty) {
        try {
          data = jsonDecode(response.body) as Map<String, dynamic>;
        } catch (_) {}
      }

      if (!mounted) return;
      setState(() => _loading = false);

      if (response.statusCode == 200 || response.statusCode == 201) {
        _showSnack(
          data['message']?.toString() ?? 'Publication updated successfully.',
        );
        Navigator.pop(context, true);
      } else {
        _showSnack(
          data['message']?.toString() ?? 'Failed to update publication.',
          isError: true,
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
      _showSnack('Failed to update publication.', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pubTitle = (widget.publication['Title'] ?? 'Publication').toString();

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => Navigator.pop(context),
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text(
                  '‹ Back',
                  style: TextStyle(
                    color: AppTheme.primaryLight,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Edit Publication',
              style: TextStyle(
                color: AppTheme.textPrimary,
                fontSize: 23,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Update the details of $pubTitle.',
              style: const TextStyle(color: AppTheme.textMuted, fontSize: 13),
            ),
            const SizedBox(height: 20),

            // Form Card
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(15),
                border: Border.all(color: AppTheme.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _label('Publication Title *'),
                  _inputField(
                    controller: _titleController,
                    hint: 'Enter publication title',
                  ),

                  _label('Publication Type'),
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
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              decoration: BoxDecoration(
                                color: selected
                                    ? AppTheme.primaryLight
                                    : AppTheme.surface,
                                borderRadius: BorderRadius.circular(9),
                                border: Border.all(
                                  color: selected
                                      ? AppTheme.primaryLight
                                      : const Color(0xFFCBD5E1),
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                item,
                                style: TextStyle(
                                  color: selected
                                      ? Colors.white
                                      : AppTheme.textMuted,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),

                  _label('ISSN / Conference Code'),
                  _inputField(
                    controller: _issnController,
                    hint: 'Enter ISSN or conference code',
                  ),

                  _label('Research Domain'),
                  _inputField(
                    controller: _domainController,
                    hint: 'Enter research domain',
                  ),

                  _label('Submission Deadline'),
                  TextField(
                    controller: _deadlineController,
                    style: const TextStyle(
                      color: AppTheme.textPrimary,
                      fontSize: 13,
                    ),
                    decoration: InputDecoration(
                      hintText: 'YYYY-MM-DD (leave empty to clear)',
                      hintStyle: const TextStyle(
                        color: AppTheme.textHint,
                        fontSize: 13,
                      ),
                      suffixIcon: IconButton(
                        tooltip: 'Pick date',
                        icon: const Icon(
                          Icons.calendar_today_outlined,
                          size: 18,
                          color: AppTheme.primaryLight,
                        ),
                        onPressed: _pickDeadlineDate,
                      ),
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 13,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(9),
                        borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(9),
                        borderSide: const BorderSide(
                          color: AppTheme.primaryLight,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 7),
                  const Text(
                    'Enter the deadline using year-month-day format.',
                    style: TextStyle(color: AppTheme.textHint, fontSize: 11),
                  ),

                  const SizedBox(height: 25),
                  SizedBox(
                    height: 50,
                    child: ElevatedButton(
                      onPressed: _loading ? null : _handleSave,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primaryLight,
                        foregroundColor: Colors.white,
                        disabledBackgroundColor: AppTheme.primaryLight
                            .withValues(alpha: 0.6),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        elevation: 0,
                      ),
                      child: _loading
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(
                                color: Colors.white,
                                strokeWidth: 2.2,
                              ),
                            )
                          : const Text(
                              'Save Changes',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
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

  Widget _label(String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 13, bottom: 8),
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

  Widget _inputField({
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
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 13,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(9),
          borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(9),
          borderSide: const BorderSide(color: AppTheme.primaryLight),
        ),
      ),
    );
  }
}
