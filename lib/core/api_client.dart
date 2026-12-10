import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_config.dart';

class ApiException implements Exception {
  final String message;
  final int? statusCode;
  final String? code;

  ApiException(this.message, {this.statusCode, this.code});

  @override
  String toString() => message;
}

class ApiClient {
  ApiClient._();
  static final ApiClient instance = ApiClient._();

  static const Duration _timeout = Duration(seconds: 15);

  /// Optional callback triggered if backend returns ACCOUNT_SUSPENDED or 401
  void Function()? onUnauthorizedOrSuspended;

  Future _buildHeaders({bool isJson = true}) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');

    return {
      if (isJson) 'Content-Type': 'application/json',
      'Accept': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  Uri _buildUri(String endpoint, [Map<String, dynamic>? queryParams]) {
    final cleanEndpoint = endpoint.startsWith('/') ? endpoint : '/$endpoint';
    final uri = Uri.parse('${ApiConfig.baseUrl}$cleanEndpoint');

    if (queryParams == null || queryParams.isEmpty) return uri;

    final filtered = <String, String>{};
    queryParams.forEach((key, value) {
      if (value != null && value.toString().isNotEmpty) {
        filtered[key] = value.toString();
      }
    });
    return uri.replace(queryParameters: filtered);
  }

  dynamic _handleResponse(http.Response response) {
    dynamic body;
    try {
      body = response.body.isNotEmpty ? jsonDecode(response.body) : {};
    } catch (_) {
      body = {'message': response.body};
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return body;
    }

    final message = (body is Map && body['message'] != null)
        ? body['message'].toString()
        : 'Request failed with status ${response.statusCode}';
    final code = (body is Map && body['code'] != null)
        ? body['code'].toString()
        : null;

    if (code == 'ACCOUNT_SUSPENDED' || response.statusCode == 401) {
      onUnauthorizedOrSuspended?.call();
    }

    throw ApiException(message, statusCode: response.statusCode, code: code);
  }

  Future<dynamic> get(
    String endpoint, {
    Map<String, dynamic>? queryParams,
  }) async {
    try {
      final headers = await _buildHeaders();
      final response = await http
          .get(_buildUri(endpoint, queryParams), headers: headers)
          .timeout(_timeout);
      return _handleResponse(response);
    } on TimeoutException {
      throw ApiException('Server request timed out. Please try again.');
    } on SocketException {
      throw ApiException('Unable to connect to server. Check your connection.');
    }
  }

  Future<dynamic> post(String endpoint, {Map<String, dynamic>? body}) async {
    try {
      final headers = await _buildHeaders();
      final response = await http
          .post(
            _buildUri(endpoint),
            headers: headers,
            body: body != null ? jsonEncode(body) : null,
          )
          .timeout(_timeout);
      return _handleResponse(response);
    } on TimeoutException {
      throw ApiException('Server request timed out. Please try again.');
    } on SocketException {
      throw ApiException('Unable to connect to server. Check your connection.');
    }
  }

  Future<dynamic> patch(String endpoint, {Map<String, dynamic>? body}) async {
    try {
      final headers = await _buildHeaders();
      final response = await http
          .patch(
            _buildUri(endpoint),
            headers: headers,
            body: body != null ? jsonEncode(body) : null,
          )
          .timeout(_timeout);
      return _handleResponse(response);
    } on TimeoutException {
      throw ApiException('Server request timed out. Please try again.');
    } on SocketException {
      throw ApiException('Unable to connect to server. Check your connection.');
    }
  }

  Future<dynamic> put(String endpoint, {Map<String, dynamic>? body}) async {
    try {
      final headers = await _buildHeaders();
      final response = await http
          .put(
            _buildUri(endpoint),
            headers: headers,
            body: body != null ? jsonEncode(body) : null,
          )
          .timeout(_timeout);
      return _handleResponse(response);
    } on TimeoutException {
      throw ApiException('Server request timed out. Please try again.');
    } on SocketException {
      throw ApiException('Unable to connect to server. Check your connection.');
    }
  }

  Future<dynamic> delete(String endpoint) async {
    try {
      final headers = await _buildHeaders();
      final response = await http
          .delete(_buildUri(endpoint), headers: headers)
          .timeout(_timeout);
      return _handleResponse(response);
    } on TimeoutException {
      throw ApiException('Server request timed out. Please try again.');
    } on SocketException {
      throw ApiException('Unable to connect to server. Check your connection.');
    }
  }

  /// Multipart POST for manuscript / revision uploads
  Future<dynamic> postMultipart(
    String endpoint, {
    required Map<String, String> fields,
    required Map<String, File> files,
  }) async {
    try {
      final headers = await _buildHeaders(isJson: false);
      final request = http.MultipartRequest('POST', _buildUri(endpoint));
      request.headers.addAll(headers);
      request.fields.addAll(fields);

      for (final entry in files.entries) {
        request.files.add(
          await http.MultipartFile.fromPath(entry.key, entry.value.path),
        );
      }

      final streamedResponse = await request.send().timeout(
        const Duration(seconds: 45),
      );
      final response = await http.Response.fromStream(streamedResponse);
      return _handleResponse(response);
    } on TimeoutException {
      throw ApiException('File upload timed out. Please try again.');
    } on SocketException {
      throw ApiException('Unable to connect to server. Check your connection.');
    }
  }

  /// Downloads protected document into local storage and returns File
  Future<File> downloadProtectedFile(
    String endpoint, {
    required String fallbackFileName,
  }) async {
    try {
      final headers = await _buildHeaders(isJson: false);
      final response = await http
          .get(_buildUri(endpoint), headers: headers)
          .timeout(const Duration(seconds: 45));

      if (response.statusCode < 200 || response.statusCode >= 300) {
        _handleResponse(response);
      }

      String fileName = fallbackFileName;
      final disposition = response.headers['content-disposition'];
      if (disposition != null) {
        final match = RegExp(r'filename="?([^";]+)"?').firstMatch(disposition);
        if (match != null && match.group(1) != null) {
          fileName = match.group(1)!;
        }
      }

      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/$fileName');
      await file.writeAsBytes(response.bodyBytes, flush: true);
      return file;
    } on TimeoutException {
      throw ApiException('Download timed out. Please try again.');
    } on SocketException {
      throw ApiException('Unable to connect to server. Check your connection.');
    }
  }
}
