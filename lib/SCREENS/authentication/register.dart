import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../core/api_config.dart';
import '../../core/app_theme.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _domainController = TextEditingController();
  final _specializationController = TextEditingController();
  final _affiliationController = TextEditingController();

  final List<String> _roles = ['Author', 'Reviewer', 'Editor', 'Administrator'];
  String _selectedRole = 'Author';
  bool _showPassword = false;
  bool _loading = false;

  void _showMessage(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.red.shade700 : Colors.green.shade700,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _handleRegister() async {
    final fullName = _nameController.text.trim();
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final domain = _domainController.text.trim();
    final specialization = _specializationController.text.trim();
    final affiliation = _affiliationController.text.trim();

    if (fullName.isEmpty ||
        email.isEmpty ||
        password.isEmpty ||
        domain.isEmpty) {
      _showMessage('Please complete all required fields.', isError: true);
      return;
    }

    if (_selectedRole != 'Author' && specialization.isEmpty) {
      _showMessage(
        'Specialization is required for Editors, Reviewers, and Administrators.',
        isError: true,
      );
      return;
    }

    setState(() => _loading = true);

    try {
      final response = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/auth/register'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'FullName': fullName,
          'Email': email,
          'Password': password,
          'Role': _selectedRole,
          'ResearchDomain': domain,
          'Specialization': specialization.isEmpty ? null : specialization,
          'Affiliation': affiliation.isEmpty ? null : affiliation,
        }),
      );

      final data = jsonDecode(response.body);

      if (response.statusCode == 201 && data['success'] == true) {
        _showMessage(data['message'] ?? 'Account created successfully.');
        if (mounted) Navigator.pop(context);
      } else {
        _showMessage(
          data['message'] ?? 'Registration failed. Please try again.',
          isError: true,
        );
      }
    } catch (e) {
      _showMessage(
        'Connection error. Make sure server is running.',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _buildRoleTile(String role) {
    final selected = _selectedRole == role;
    return GestureDetector(
      onTap: () => setState(() => _selectedRole = role),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: selected ? AppTheme.primarySoft : AppTheme.surface,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: selected ? AppTheme.primaryLight : AppTheme.border,
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          role,
          style: TextStyle(
            color: selected ? AppTheme.primary : AppTheme.textMuted,
            fontSize: 12.5,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _buildInput({
    required String label,
    required TextEditingController controller,
    required String placeholder,
    bool requiredField = false,
    bool isPassword = false,
    TextInputType keyboardType = TextInputType.text,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 17),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$label${requiredField ? ' *' : ''}',
            style: const TextStyle(
              color: AppTheme.textSecondary,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: controller,
            obscureText: isPassword && !_showPassword,
            keyboardType: keyboardType,
            style: const TextStyle(fontSize: 13, color: AppTheme.textPrimary),
            decoration: InputDecoration(
              hintText: placeholder,
              hintStyle: const TextStyle(
                color: AppTheme.textHint,
                fontSize: 13,
              ),
              filled: true,
              fillColor: AppTheme.surface,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 14,
              ),
              suffixIcon: isPassword
                  ? TextButton(
                      onPressed: () =>
                          setState(() => _showPassword = !_showPassword),
                      child: Text(
                        _showPassword ? 'Hide' : 'Show',
                        style: const TextStyle(
                          color: AppTheme.primaryLight,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    )
                  : null,
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: AppTheme.border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(
                  color: AppTheme.primaryLight,
                  width: 1.5,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 30),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 500),
              child: Column(
                children: [
                  // Header
                  Container(
                    width: 55,
                    height: 55,
                    decoration: BoxDecoration(
                      color: AppTheme.primary,
                      borderRadius: BorderRadius.circular(15),
                    ),
                    alignment: Alignment.center,
                    child: const Text('📖', style: TextStyle(fontSize: 29)),
                  ),
                  const SizedBox(height: 15),
                  const Text(
                    'Create your account',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppTheme.textPrimary,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Join JournalManuscriptTracker to submit, review, or manage manuscripts',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 13,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 25),

                  // Card
                  Container(
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppTheme.border),
                      boxShadow: [
                        BoxShadow(
                          color: AppTheme.textPrimary.withValues(alpha: 0.06),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildInput(
                          label: 'Full Name',
                          controller: _nameController,
                          placeholder: 'Enter your full name',
                          requiredField: true,
                        ),
                        _buildInput(
                          label: 'Email Address',
                          controller: _emailController,
                          placeholder: 'your.email@institution.edu',
                          requiredField: true,
                          keyboardType: TextInputType.emailAddress,
                        ),
                        _buildInput(
                          label: 'Password',
                          controller: _passwordController,
                          placeholder: 'Create a password',
                          requiredField: true,
                          isPassword: true,
                        ),

                        // Account Role Selector (2x2 Grid)
                        const Text(
                          'Account Role *',
                          style: TextStyle(
                            color: AppTheme.textSecondary,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(child: _buildRoleTile(_roles[0])),
                            const SizedBox(width: 8),
                            Expanded(child: _buildRoleTile(_roles[1])),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(child: _buildRoleTile(_roles[2])),
                            const SizedBox(width: 8),
                            Expanded(child: _buildRoleTile(_roles[3])),
                          ],
                        ),
                        const SizedBox(height: 17),

                        _buildInput(
                          label: 'Research Domain',
                          controller: _domainController,
                          placeholder: 'e.g. Computer Science',
                          requiredField: true,
                        ),
                        _buildInput(
                          label:
                              'Specialization${_selectedRole != 'Author' ? '' : ' (Optional)'}',
                          controller: _specializationController,
                          placeholder: 'e.g. Artificial Intelligence',
                          requiredField: _selectedRole != 'Author',
                        ),
                        _buildInput(
                          label: 'Affiliation',
                          controller: _affiliationController,
                          placeholder: 'University / Organization',
                        ),

                        // Approval Info Box
                        if (_selectedRole != 'Author')
                          Container(
                            padding: const EdgeInsets.all(12),
                            margin: const EdgeInsets.only(bottom: 17),
                            decoration: BoxDecoration(
                              color: AppTheme.primarySoft,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: AppTheme.primaryBorder),
                            ),
                            child: Text(
                              'Your ${_selectedRole.toLowerCase()} account will require system admin approval before you can log in.',
                              style: const TextStyle(
                                color: AppTheme.infoText,
                                fontSize: 12,
                                height: 1.5,
                              ),
                            ),
                          ),

                        // Create Account Button
                        SizedBox(
                          height: 52,
                          child: ElevatedButton(
                            onPressed: _loading ? null : _handleRegister,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.primary,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              elevation: 0,
                            ),
                            child: _loading
                                ? const SizedBox(
                                    height: 22,
                                    width: 22,
                                    child: CircularProgressIndicator(
                                      color: Colors.white,
                                      strokeWidth: 2.5,
                                    ),
                                  )
                                : const Text(
                                    'Create Account',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                          ),
                        ),
                        const SizedBox(height: 23),

                        // Footer
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Text(
                              'Already have an account? ',
                              style: TextStyle(
                                color: AppTheme.textMuted,
                                fontSize: 13,
                              ),
                            ),
                            GestureDetector(
                              onTap: () => Navigator.pop(context),
                              child: const Text(
                                'Sign in',
                                style: TextStyle(
                                  color: AppTheme.primaryLight,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
