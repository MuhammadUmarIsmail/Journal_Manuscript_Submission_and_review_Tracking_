import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_config.dart';
import 'reviewer_assignments_screen.dart';

class ReviewerSubmitReviewScreen extends StatefulWidget {
  final int assignmentId;
  final int manuscriptId;
  final int versionNumber;
  final String? manuscriptTitle;
  final String? token;

  const ReviewerSubmitReviewScreen({
    super.key,
    required this.assignmentId,
    this.manuscriptId = 0,
    this.versionNumber = 1,
    this.manuscriptTitle,
    this.token,
  });

  @override
  State<ReviewerSubmitReviewScreen> createState() =>
      _ReviewerSubmitReviewScreenState();
}

class _ReviewerSubmitReviewScreenState
    extends State<ReviewerSubmitReviewScreen> {
  final TextEditingController _authorCommentsController =
      TextEditingController();
  final TextEditingController _editorCommentsController =
      TextEditingController();

  String _token = '';
  int _score = 0;
  String _recommendation = '';
  bool _submitting = false;

  final List<String> _recommendations = const [
    'Accept',
    'MinorRevision',
    'MajorRevision',
    'Reject',
  ];

  @override
  void initState() {
    super.initState();
    _initToken();
  }

  @override
  void dispose() {
    _authorCommentsController.dispose();
    _editorCommentsController.dispose();
    super.dispose();
  }

  Future<void> _initToken() async {
    final prefs = await SharedPreferences.getInstance();
    _token = (widget.token != null && widget.token!.isNotEmpty)
        ? widget.token!
        : (prefs.getString('token') ?? '');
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

  String _getRecommendationLabel(String value) {
    const labels = {
      'Accept': 'Accept',
      'MinorRevision': 'Minor Revision',
      'MajorRevision': 'Major Revision',
      'Reject': 'Reject',
    };
    return labels[value] ?? value;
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

  Future<void> _handleSubmit() async {
    if (_score < 1 || _score > 10) {
      _showSnack('Please select a score between 1 and 10.', isError: true);
      return;
    }

    if (_authorCommentsController.text.trim().isEmpty) {
      _showSnack('Please enter comments for the author.', isError: true);
      return;
    }

    if (_editorCommentsController.text.trim().isEmpty) {
      _showSnack(
        'Please enter confidential comments for the editor.',
        isError: true,
      );
      return;
    }

    if (_recommendation.isEmpty) {
      _showSnack('Please select a recommendation.', isError: true);
      return;
    }

    setState(() => _submitting = true);

    try {
      final response = await http.post(
        Uri.parse(
          '${ApiConfig.baseUrl}/reviewer/assignments/${widget.assignmentId}/review',
        ),
        headers: {
          'Authorization': 'Bearer $_token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'Score': _score,
          'CommentsForAuthor': _authorCommentsController.text.trim(),
          'ConfidentialCommentsForEditor': _editorCommentsController.text
              .trim(),
          'Recommendation': _recommendation,
        }),
      );

      final data = _safeDecode(response.body);
      if (!mounted) return;
      setState(() => _submitting = false);

      if (response.statusCode == 200 || response.statusCode == 201) {
        _showSnack(
          data['message']?.toString() ??
              'Your review has been submitted successfully.',
        );

        Navigator.of(context).popUntil((route) => route.isFirst);
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ReviewerAssignmentsScreen(token: _token),
          ),
        );
      } else {
        _showSnack(
          data['message']?.toString() ?? 'Unable to submit review.',
          isError: true,
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _showSnack('Network error while submitting review.', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title =
        (widget.manuscriptTitle != null &&
            widget.manuscriptTitle!.trim().isNotEmpty)
        ? widget.manuscriptTitle!.trim()
        : 'Manuscript';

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
              'Submit Review',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
            ),
            Text(
              'Evaluate the manuscript',
              style: TextStyle(fontSize: 11.5, color: Color(0xFFCBD5E1)),
            ),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 35),
        children: [
          // INTRO CARD
          Container(
            padding: const EdgeInsets.all(17),
            decoration: BoxDecoration(
              color: const Color(0xFFEAF1FF),
              borderRadius: BorderRadius.circular(13),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Reviewer Evaluation',
                  style: TextStyle(
                    color: Color(0xFF1D4ED8),
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                SizedBox(height: 7),
                Text(
                  'Please evaluate the manuscript carefully. Your comments for the author will be shared with them, while confidential comments are visible only to the editor.',
                  style: TextStyle(
                    color: Color(0xFF475569),
                    fontSize: 12.5,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // VERSION INFO CARD
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Manuscript: $title',
                  style: const TextStyle(
                    color: Color(0xFF172B4D),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  'You are submitting a review for Version ${widget.versionNumber}.',
                  style: const TextStyle(
                    color: Color(0xFF2563EB),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // SCORE CARD
          _card(
            title: 'Manuscript Score',
            helper: 'Select a score from 1 (lowest) to 10 (highest).',
            child: Column(
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: List.generate(10, (index) {
                    final value = index + 1;
                    final selected = _score == value;
                    return InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => setState(() => _score = value),
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: selected
                              ? const Color(0xFF2563EB)
                              : Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: selected
                                ? const Color(0xFF2563EB)
                                : const Color(0xFFCBD5E1),
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          '$value',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: selected
                                ? Colors.white
                                : const Color(0xFF475569),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
                const SizedBox(height: 15),
                Text(
                  'Selected Score: ${_score > 0 ? _score : 'Not selected'} / 10',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xFF2563EB),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // AUTHOR COMMENTS
          _card(
            title: 'Comments for Author',
            helper: 'These comments will be shared with the manuscript author.',
            child: TextField(
              controller: _authorCommentsController,
              minLines: 5,
              maxLines: 8,
              decoration: InputDecoration(
                hintText: 'Write detailed feedback for the author...',
                hintStyle: const TextStyle(color: Color(0xFF94A3B8)),
                filled: true,
                fillColor: const Color(0xFFFAFCFF),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),

          // CONFIDENTIAL COMMENTS FOR EDITOR
          _card(
            title: 'Confidential Comments for Editor',
            helper: 'These comments are private and will only be visible to the editor.',
            child: TextField(
              controller: _editorCommentsController,
              minLines: 5,
              maxLines: 8,
              decoration: InputDecoration(
                hintText: 'Write confidential feedback for the editor...',
                hintStyle: const TextStyle(color: Color(0xFF94A3B8)),
                filled: true,
                fillColor: const Color(0xFFFAFCFF),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),

          // RECOMMENDATION CARD
          _card(
            title: 'Final Recommendation',
            helper: 'Choose your recommendation for this manuscript.',
            child: Column(
              children: _recommendations.map((item) {
                final selected = _recommendation == item;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => setState(() => _recommendation = item),
                    child: Container(
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                        color: selected
                            ? const Color(0xFFEFF6FF)
                            : Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: selected
                              ? const Color(0xFF2563EB)
                              : const Color(0xFFE2E8F0),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            selected
                                ? Icons.radio_button_checked
                                : Icons.radio_button_off,
                            color: selected
                                ? const Color(0xFF2563EB)
                                : const Color(0xFF94A3B8),
                            size: 20,
                          ),
                          const SizedBox(width: 11),
                          Text(
                            _getRecommendationLabel(item),
                            style: TextStyle(
                              fontSize: 12.5,
                              color: selected
                                  ? const Color(0xFF1D4ED8)
                                  : const Color(0xFF475569),
                              fontWeight: selected
                                  ? FontWeight.w800
                                  : FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 18),

          // SUBMIT BUTTON
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2563EB),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(11),
                ),
              ),
              onPressed: _submitting ? null : _handleSubmit,
              child: _submitting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text(
                      'Submit Review',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 13),
          const Text(
            'Please review your feedback carefully before submitting. Submitted reviews cannot be edited through this screen.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Color(0xFF94A3B8),
              fontSize: 10.5,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _card({
    required String title,
    required String helper,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: Color(0xFF172B4D),
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            helper,
            style: const TextStyle(
              color: Color(0xFF8490A3),
              fontSize: 11.5,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}
