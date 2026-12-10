import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client.dart';

class AuthProvider extends ChangeNotifier {
  AuthProvider._() {
    ApiClient.instance.onUnauthorizedOrSuspended = () {
      logout();
    };
  }

  static final AuthProvider instance = AuthProvider._();

  Map<String, dynamic>? _user;
  String? _token;
  bool _loading = true;

  Map<String, dynamic>? get user => _user;
  String? get token => _token;
  bool get loading => _loading;
  bool get isAuthenticated => _user != null && _token != null;

  int get userId => (_user?['UserID'] ?? _user?['userId'] ?? 0) as int;
  String get fullName =>
      (_user?['FullName'] ?? _user?['fullName'] ?? '').toString();
  String get email => (_user?['Email'] ?? _user?['email'] ?? '').toString();
  String get role => (_user?['Role'] ?? _user?['role'] ?? '').toString();
  String get affiliation => (_user?['Affiliation'] ?? '').toString();
  String get researchDomain => (_user?['ResearchDomain'] ?? '').toString();
  String get specialization => (_user?['Specialization'] ?? '').toString();

  Future<void> restoreSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedToken = prefs.getString('token');
      final savedUser = prefs.getString('user');

      if (savedToken != null &&
          savedToken.isNotEmpty &&
          savedUser != null &&
          savedUser.isNotEmpty) {
        _token = savedToken;
        _user = jsonDecode(savedUser) as Map<String, dynamic>;
      }
    } catch (e) {
      debugPrint('Session restore error: $e');
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> login(String newToken, Map<String, dynamic> userData) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('token', newToken);
    await prefs.setString('user', jsonEncode(userData));

    _token = newToken;
    _user = userData;
    notifyListeners();
  }

  Future<void> updateUser(Map<String, dynamic> updatedData) async {
    final merged = {...?_user, ...updatedData};
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('user', jsonEncode(merged));
    _user = merged;
    notifyListeners();
  }

  Future<void> logout() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('token');
      await prefs.remove('user');
    } catch (e) {
      debugPrint('Logout error: $e');
    } finally {
      _token = null;
      _user = null;
      notifyListeners();
    }
  }
}
