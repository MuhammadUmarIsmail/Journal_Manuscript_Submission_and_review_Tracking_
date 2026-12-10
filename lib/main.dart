import 'package:flutter/material.dart';

import 'core/app_theme.dart';
import 'Screens/authentication/login.dart';

void main() {
  runApp(const JournalSubmissionApp());
}

class JournalSubmissionApp extends StatelessWidget {
  const JournalSubmissionApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'JournalManuscriptTracker',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: const LoginScreen(),
    );
  }
}
