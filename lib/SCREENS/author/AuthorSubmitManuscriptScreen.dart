import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'dart:io';

import '../../core/api_config.dart';
import 'AuthorManuscriptsScreen.dart';
import 'AuthorPublicationsScreen.dart';

class AuthorSubmitManuscriptScreen extends StatefulWidget {
  final String? token;
  final Map<String, dynamic>? publication;
  final int? publicationId;
  final int? initialPublicationId;

  const AuthorSubmitManuscriptScreen({
    super.key,
    this.token,
    this.publication,
    this.publicationId,
    this.initialPublicationId,
  });

  @override
  State<AuthorSubmitManuscriptScreen> createState() =>
      _AuthorSubmitManuscriptScreenState();
}

class _AuthorSubmitManuscriptScreenState
    extends State<AuthorSubmitManuscriptScreen> {
  final _titleController = TextEditingController();
  final _abstractController = TextEditingController();
  final _keywordsController = TextEditingController();

  String _token = '';
  Map<String, dynamic>? _selectedPublication;
  final List _coAuthors = [];
  PlatformFile? _file;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    if (widget.publication != null) {
      _selectedPublication = Map<String, dynamic>.from(widget.publication!);
    }
    _initScreen();
  }

  @override
  void dispose() {
    _titleController.dispose();
    _abstractController.dispose();
    _keywordsController.dispose();
    for (final ca in _coAuthors) {
      ca['FullName']?.dispose();
      ca['Email']?.dispose();
      ca['Affiliation']?.dispose();
    }
    super.dispose();
  }

  Future<void> _initScreen() async {
    final prefs = await SharedPreferences.getInstance();
    _token = (widget.token != null && widget.token!.isNotEmpty)
        ? widget.token!
        : (prefs.getString('token') ?? '');

    final targetId = widget.publicationId ?? widget.initialPublicationId;
    if (_selectedPublication == null && targetId != null && targetId > 0) {
      await _loadPublicationById(targetId);
    }
  }

  Future<void> _loadPublicationById(int pubId) async {
    try {
      final response = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/publications'),
        headers: {
          'Authorization': 'Bearer $_token',
          'Content-Type': 'application/json',
        },
      );

      if (response.statusCode == 200 && response.body.isNotEmpty) {
        final decoded = jsonDecode(response.body);
        final list = (decoded is Map ? decoded['publications'] : null) as List?;
        if (list != null && mounted) {
          for (final item in list) {
            if (item is Map &&
                int.tryParse(item['PublicationID'].toString()) == pubId) {
              setState(() {
                _selectedPublication = Map<String, dynamic>.from(item);
              });
              break;
            }
          }
        }
      }
    } catch (_) {}
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError
            ? const Color(0xFFDC2626)
            : const Color(0xFF16A34A),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _selectManuscriptFile() async {
    if (_submitting) return;
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'docx'],
      );

      if (files.isEmpty) return;
      final selected = files.first;

      if (selected.path == null || selected.path!.isEmpty) {
        _showSnack('Unable to prepare the selected file.', isError: true);
        return;
      }

      final fileSize = await File(selected.path!).length();
      if (fileSize > 10 * 1024 * 1024) {
        _showSnack('File size must not exceed 10 MB.', isError: true);
        return;
      }

      final name = selected.name.toLowerCase();
      if (!name.endsWith('.pdf') && !name.endsWith('.docx')) {
        _showSnack('Please select a PDF or DOCX file.', isError: true);
        return;
      }

      setState(() => _file = selected);
      _showSnack('Manuscript file selected successfully.');
    } catch (e) {
      _showSnack('Unable to select the manuscript file.', isError: true);
    }
  }

  void _addCoAuthor() {
    setState(() {
      _coAuthors.add({
        'FullName': TextEditingController(),
        'Email': TextEditingController(),
        'Affiliation': TextEditingController(),
      });
    });
  }

  void _removeCoAuthor(int index) {
    final removed = _coAuthors.removeAt(index);
    removed['FullName']?.dispose();
    removed['Email']?.dispose();
    removed['Affiliation']?.dispose();
    setState(() {});
  }

  bool _validateForm() {
    if (_selectedPublication?['PublicationID'] == null) {
      _showSnack('Please select a publication first.', isError: true);
      return false;
    }

    if (_titleController.text.trim().isEmpty) {
      _showSnack('Please enter the manuscript title.', isError: true);
      return false;
    }

    if (_abstractController.text.trim().isEmpty) {
      _showSnack('Please enter the manuscript abstract.', isError: true);
      return false;
    }

    if (_file == null || _file!.path == null) {
      _showSnack('Please select your manuscript file.', isError: true);
      return false;
    }

    final emailPattern = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

    for (int i = 0; i < _coAuthors.length; i++) {
      final name = _coAuthors[i]['FullName']!.text.trim();
      final email = _coAuthors[i]['Email']!.text.trim();

      if (name.isEmpty || email.isEmpty) {
        _showSnack(
          'Please complete the name and email for co-author ${i + 1}.',
          isError: true,
        );
        return false;
      }

      if (!emailPattern.hasMatch(email)) {
        _showSnack(
          'Enter a valid email for co-author ${i + 1}.',
          isError: true,
        );
        return false;
      }
    }

    return true;
  }

  Future<void> _submitManuscript() async {
    if (!_validateForm()) return;

    setState(() => _submitting = true);

    try {
      final uri = Uri.parse('${ApiConfig.baseUrl}/manuscripts');
      final request = http.MultipartRequest('POST', uri);

      request.headers['Authorization'] = 'Bearer $_token';

      request.fields['PublicationID'] = _selectedPublication!['PublicationID']
          .toString();
      request.fields['Title'] = _titleController.text.trim();
      request.fields['Abstract'] = _abstractController.text.trim();
      request.fields['Keywords'] = _keywordsController.text.trim();

      final coAuthorsPayload = _coAuthors
          .map(
            (ca) => {
              'FullName': ca['FullName']!.text.trim(),
              'Email': ca['Email']!.text.trim(),
              'Affiliation': ca['Affiliation']!.text.trim(),
            },
          )
          .toList();

      request.fields['CoAuthors'] = jsonEncode(coAuthorsPayload);

      request.files.add(
        await http.MultipartFile.fromPath(
          'ManuscriptFile',
          _file!.path!,
          filename: _file!.name,
        ),
      );

      final streamedResponse = await request.send().timeout(
        const Duration(seconds: 120),
      );
      final responseBody = await streamedResponse.stream.bytesToString();

      Map<String, dynamic> data = {};
      if (responseBody.isNotEmpty) {
        try {
          data = jsonDecode(responseBody) as Map<String, dynamic>;
        } catch (_) {}
      }

      if (!mounted) return;
      setState(() => _submitting = false);

      if (streamedResponse.statusCode == 200 ||
          streamedResponse.statusCode == 201) {
        _showSnack('Manuscript submitted successfully.');
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => AuthorManuscriptsScreen(token: _token),
          ),
        );
      } else {
        _showSnack(
          data['message']?.toString() ??
              data['error']?.toString() ??
              'Manuscript submission failed.',
          isError: true,
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _showSnack('Manuscript submission failed.', isError: true);
    }
  }

  String _formatDate(dynamic raw) {
    if (raw == null) return '';
    final dt = DateTime.tryParse(raw.toString());
    if (dt == null) return raw.toString();
    return '${dt.month}/${dt.day}/${dt.year}';
  }

  @override
  Widget build(BuildContext context) {
    final pub = _selectedPublication;
    final hasPub = pub != null && pub['PublicationID'] != null;

    return Scaffold(
      backgroundColor: const Color(0xFFF4F7FB),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 45),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: _submitting ? null : () => Navigator.pop(context),
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text(
                  '‹ Back',
                  style: TextStyle(
                    color: Color(0xFF2563EB),
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Submit Manuscript',
              style: TextStyle(
                fontSize: 27,
                fontWeight: FontWeight.w800,
                color: Color(0xFF172B4D),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Submit your research to your selected journal or conference.',
              style: TextStyle(
                color: Color(0xFF68758A),
                fontSize: 14,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 22),

            // 1. Selected Publication
            _sectionContainer(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '1. Selected Publication',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF243247),
                    ),
                  ),
                  const SizedBox(height: 15),
                  if (hasPub) ...[
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            (pub['Title'] ?? '').toString(),
                            style: const TextStyle(
                              color: Color(0xFF243247),
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFE0EAFE),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            (pub['Type'] ?? '').toString(),
                            style: const TextStyle(
                              color: Color(0xFF1D4ED8),
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Research Domain: ${pub['ResearchDomain'] ?? ''}',
                      style: const TextStyle(
                        color: Color(0xFF68758A),
                        fontSize: 12,
                      ),
                    ),
                    if ((pub['ISSN_or_Code'] ?? '').toString().isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        'ISSN / Code: ${pub['ISSN_or_Code']}',
                        style: const TextStyle(
                          color: Color(0xFF68758A),
                          fontSize: 12,
                        ),
                      ),
                    ],
                    if (pub['Type'] == 'Conference' &&
                        pub['ConferenceDeadline'] != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Submission Deadline: ${_formatDate(pub['ConferenceDeadline'])}',
                        style: const TextStyle(
                          color: Color(0xFFB45309),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    InkWell(
                      onTap: _submitting
                          ? null
                          : () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) =>
                                    AuthorPublicationsScreen(token: _token),
                              ),
                            ),
                      borderRadius: BorderRadius.circular(9),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEAF1FF),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: const Text(
                          'Change Publication',
                          style: TextStyle(
                            color: Color(0xFF2563EB),
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                  ] else
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        children: [
                          const Text(
                            'No publication selected. Please select a publication first.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Color(0xFF68758A)),
                          ),
                          const SizedBox(height: 12),
                          GestureDetector(
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) =>
                                    AuthorPublicationsScreen(token: _token),
                              ),
                            ),
                            child: const Text(
                              'Browse Publications',
                              style: TextStyle(
                                color: Color(0xFF2563EB),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),

            // 2. Manuscript Details
            _sectionContainer(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '2. Manuscript Details',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF243247),
                    ),
                  ),
                  _label('Manuscript Title *'),
                  _inputField(
                    controller: _titleController,
                    hint: 'Enter manuscript title',
                    maxLength: 255,
                  ),
                  _label('Abstract *'),
                  _inputField(
                    controller: _abstractController,
                    hint: 'Write your research abstract...',
                    maxLines: 6,
                    minLines: 5,
                  ),
                  _label('Keywords'),
                  _inputField(
                    controller: _keywordsController,
                    hint: 'AI, Machine Learning, Healthcare',
                    maxLength: 255,
                  ),
                ],
              ),
            ),

            // 3. Co-Authors
            _sectionContainer(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        '3. Co-Authors',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF243247),
                        ),
                      ),
                      InkWell(
                        onTap: _submitting ? null : _addCoAuthor,
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEAF1FF),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text(
                            '+ Add',
                            style: TextStyle(
                              color: Color(0xFF2563EB),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (_coAuthors.isEmpty)
                    const Text(
                      'No co-authors added. You can submit as the main author.',
                      style: TextStyle(
                        color: Color(0xFF8490A3),
                        fontSize: 12,
                        height: 1.5,
                      ),
                    )
                  else
                    ...List.generate(_coAuthors.length, (index) {
                      final ca = _coAuthors[index];
                      return Container(
                        padding: const EdgeInsets.all(12),
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFE1E7EF)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Co-author ${index + 1}',
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF243247),
                                  ),
                                ),
                                GestureDetector(
                                  onTap: _submitting
                                      ? null
                                      : () => _removeCoAuthor(index),
                                  child: const Text(
                                    'Remove',
                                    style: TextStyle(
                                      color: Color(0xFFDC2626),
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            _inputField(
                              controller: ca['FullName']!,
                              hint: 'Full name *',
                            ),
                            _inputField(
                              controller: ca['Email']!,
                              hint: 'Email address *',
                              keyboardType: TextInputType.emailAddress,
                            ),
                            _inputField(
                              controller: ca['Affiliation']!,
                              hint: 'Affiliation (optional)',
                            ),
                          ],
                        ),
                      );
                    }),
                ],
              ),
            ),

            // 4. Manuscript File
            _sectionContainer(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '4. Manuscript File',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF243247),
                    ),
                  ),
                  const SizedBox(height: 15),
                  InkWell(
                    onTap: _submitting ? null : _selectManuscriptFile,
                    borderRadius: BorderRadius.circular(13),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(23),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(
                          color: const Color(0xFFB8C9E8),
                          width: 1.5,
                        ),
                      ),
                      child: Column(
                        children: [
                          const Text('📄', style: TextStyle(fontSize: 32)),
                          const SizedBox(height: 9),
                          Text(
                            _file != null
                                ? 'Choose another file'
                                : 'Choose PDF or DOCX',
                            style: const TextStyle(
                              color: Color(0xFF2563EB),
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 7),
                          const Text(
                            'Maximum file size: 10 MB',
                            style: TextStyle(
                              color: Color(0xFF8490A3),
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_file != null)
                    Container(
                      margin: const EdgeInsets.only(top: 12),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE8F7EE),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              _file!.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFF166534),
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          GestureDetector(
                            onTap: _submitting
                                ? null
                                : () => setState(() => _file = null),
                            child: const Text(
                              'Remove',
                              style: TextStyle(
                                color: Color(0xFFDC2626),
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),

            // Submit Button
            const SizedBox(height: 5),
            SizedBox(
              height: 53,
              child: ElevatedButton(
                onPressed: (_submitting || !hasPub) ? null : _submitManuscript,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF2563EB),
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: const Color(0xFF2563EB)
                      .withValues(alpha: 0.65),
                  disabledForegroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  elevation: 0,
                ),
                child: _submitting
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2.2,
                        ),
                      )
                    : const Text(
                        'Submit Manuscript',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 15),
            const Text(
              'Please review all information before submitting.\nOnce submitted, manuscript details cannot be edited directly.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Color(0xFF8490A3),
                fontSize: 11,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionContainer({required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(16),
      margin: const EdgeInsets.only(bottom: 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: const Color(0xFFE8EDF4)),
      ),
      child: child,
    );
  }

  Widget _label(String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 8),
      child: Text(
        text,
        style: const TextStyle(
          color: Color(0xFF344256),
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _inputField({
    required TextEditingController controller,
    required String hint,
    int? maxLength,
    int maxLines = 1,
    int? minLines,
    TextInputType? keyboardType,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        controller: controller,
        enabled: !_submitting,
        maxLength: maxLength,
        maxLines: maxLines,
        minLines: minLines,
        keyboardType: keyboardType,
        style: const TextStyle(color: Color(0xFF243247), fontSize: 14),
        decoration: InputDecoration(
          hintText: hint,
          counterText: '',
          hintStyle: const TextStyle(color: Color(0xFF9299A5), fontSize: 14),
          filled: true,
          fillColor: const Color(0xFFF8FAFC),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 13,
            vertical: 12,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: Color(0xFFDCE3ED)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: Color(0xFF2563EB)),
          ),
        ),
      ),
    );
  }
}
