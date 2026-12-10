import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_config.dart';

class AuthorSubmitRevisionScreen extends StatefulWidget {
  final int manuscriptId;
  final String? manuscriptTitle;
  final int? currentVersion;
  final String? token;

  const AuthorSubmitRevisionScreen({
    super.key,
    required this.manuscriptId,
    this.manuscriptTitle,
    this.currentVersion,
    this.token,
  });

  @override
  State<AuthorSubmitRevisionScreen> createState() =>
      _AuthorSubmitRevisionScreenState();
}

class _AuthorSubmitRevisionScreenState
    extends State<AuthorSubmitRevisionScreen> {
  final _responseNoteController = TextEditingController();

  String _token = '';
  PlatformFile? _revisedFile;
  PlatformFile? _responseFile;
  bool _uploading = false;

  @override
  void initState() {
    super.initState();
    _initToken();
  }

  @override
  void dispose() {
    _responseNoteController.dispose();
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
            ? const Color(0xFFDC2626)
            : const Color(0xFF16A34A),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _selectDocument(
    void Function(PlatformFile?) setter,
    String label,
  ) async {
    if (_uploading) return;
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

      setState(() => setter(selected));
      _showSnack('$label selected successfully.');
    } catch (_) {
      _showSnack('Unable to select ${label.toLowerCase()}.', isError: true);
    }
  }

  Future<void> _uploadRevision() async {
    if (widget.manuscriptId <= 0) {
      _showSnack('Manuscript ID is missing.', isError: true);
      return;
    }

    if (_revisedFile == null || _revisedFile!.path == null) {
      _showSnack('Please select the revised manuscript.', isError: true);
      return;
    }

    if (_responseFile == null || _responseFile!.path == null) {
      _showSnack(
        'Please select the response-to-reviewers document.',
        isError: true,
      );
      return;
    }

    setState(() => _uploading = true);

    try {
      final uri = Uri.parse(
        '${ApiConfig.baseUrl}/manuscripts/${widget.manuscriptId}/revisions',
      );
      final request = http.MultipartRequest('POST', uri);

      request.headers['Authorization'] = 'Bearer $_token';

      request.files.add(
        await http.MultipartFile.fromPath(
          'RevisedManuscript',
          _revisedFile!.path!,
          filename: _revisedFile!.name,
        ),
      );

      request.files.add(
        await http.MultipartFile.fromPath(
          'ResponseToReviewers',
          _responseFile!.path!,
          filename: _responseFile!.name,
        ),
      );

      request.fields['AuthorResponseNote'] = _responseNoteController.text
          .trim();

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
      setState(() => _uploading = false);

      if (streamedResponse.statusCode == 200 ||
          streamedResponse.statusCode == 201) {
        _showSnack('Revision submitted successfully.');
        Navigator.pop(context, true);
      } else {
        _showSnack(
          data['message']?.toString() ??
              data['error']?.toString() ??
              'Revision upload failed. Please try again.',
          isError: true,
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _uploading = false);
      _showSnack('Revision upload failed. Please try again.', isError: true);
    }
  }

  Widget _renderFilePicker({
    required String label,
    required String description,
    required PlatformFile? file,
    required void Function(PlatformFile?) setter,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$label *',
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: Color(0xFF243247),
            ),
          ),
          const SizedBox(height: 10),
          InkWell(
            onTap: _uploading ? null : () => _selectDocument(setter, label),
            borderRadius: BorderRadius.circular(14),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(23),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFB8C9E8), width: 1.5),
              ),
              child: Column(
                children: [
                  const Text('📄', style: TextStyle(fontSize: 32)),
                  const SizedBox(height: 9),
                  Text(
                    file != null ? 'Choose another file' : 'Choose PDF or DOCX',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF2563EB),
                    ),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    description,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF8490A3),
                    ),
                  ),
                  const SizedBox(height: 7),
                  const Text(
                    'Maximum file size: 10 MB',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: Color(0xFF8490A3)),
                  ),
                ],
              ),
            ),
          ),
          if (file != null)
            Container(
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: const Color(0xFFE8F7EE),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      file.name,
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
                    onTap: _uploading
                        ? null
                        : () => setState(() => setter(null)),
                    child: const Text(
                      'Remove',
                      style: TextStyle(
                        color: Color(0xFFDC2626),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F7FB),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: _uploading ? null : () => Navigator.pop(context),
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
              'Submit Revision',
              style: TextStyle(
                fontSize: 27,
                fontWeight: FontWeight.w800,
                color: Color(0xFF172B4D),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Upload your revised manuscript and a separate document explaining how you addressed each reviewer comment.',
              style: TextStyle(
                color: Color(0xFF68758A),
                fontSize: 14,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 22),

            // Manuscript ID Info Card
            Container(
              padding: const EdgeInsets.all(16),
              margin: const EdgeInsets.only(bottom: 24),
              decoration: BoxDecoration(
                color: const Color(0xFFEAF1FF),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Manuscript ID',
                    style: TextStyle(
                      color: Color(0xFF64748B),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '#${widget.manuscriptId > 0 ? widget.manuscriptId : 'N/A'}',
                    style: const TextStyle(
                      color: Color(0xFF1D4ED8),
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),

            // File Pickers
            _renderFilePicker(
              label: '1. Revised Manuscript',
              description: 'Upload your corrected research manuscript.',
              file: _revisedFile,
              setter: (f) => _revisedFile = f,
            ),
            _renderFilePicker(
              label: '2. Response to Reviewers',
              description: 'Upload a document listing each reviewer comment and your response.',
              file: _responseFile,
              setter: (f) => _responseFile = f,
            ),

            // Additional Note
            const Text(
              'Additional Note (Optional)',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: Color(0xFF243247),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _responseNoteController,
              enabled: !_uploading,
              minLines: 4,
              maxLines: 6,
              style: const TextStyle(color: Color(0xFF243247), fontSize: 14),
              decoration: InputDecoration(
                hintText: 'Add a short message for the editor...',
                hintStyle: const TextStyle(
                  color: Color(0xFF9299A5),
                  fontSize: 14,
                ),
                filled: true,
                fillColor: Colors.white,
                contentPadding: const EdgeInsets.all(14),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFFD8E0EB)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFF2563EB)),
                ),
              ),
            ),
            const SizedBox(height: 25),

            // Upload Button
            SizedBox(
              height: 52,
              child: ElevatedButton(
                onPressed: _uploading ? null : _uploadRevision,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF2563EB),
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: const Color(0xFF2563EB)
                      .withValues(alpha: 0.65),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  elevation: 0,
                ),
                child: _uploading
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2.2,
                        ),
                      )
                    : const Text(
                        'Submit Revised Manuscript',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 18),
            const Text(
              'Your original manuscript and previous versions will be preserved. They will not be overwritten.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Color(0xFF8490A3),
                fontSize: 12,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
