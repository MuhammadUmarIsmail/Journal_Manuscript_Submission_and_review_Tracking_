import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../core/api_config.dart';

class NotificationsScreen extends StatefulWidget {
  final String token;

  const NotificationsScreen({super.key, required this.token});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  List<dynamic> notifications = [];
  int unreadCount = 0;
  bool loading = true;
  bool _unreadOnly = false;

  @override
  void initState() {
    super.initState();
    fetchNotifications();
  }

  Map<String, String> get _headers => {
    'Authorization': 'Bearer ${widget.token}',
    'Content-Type': 'application/json',
  };

  Future<void> fetchNotifications({bool isRefresh = false}) async {
    if (!isRefresh && mounted) setState(() => loading = true);
    try {
      final response = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/notifications'),
        headers: _headers,
      );

      if (response.statusCode == 200 && mounted) {
        final data = jsonDecode(response.body);
        setState(() {
          notifications = data['notifications'] ?? [];
          unreadCount = data['unreadCount'] ?? 0;
        });
      }
    } catch (e) {
      debugPrint('Fetch notifications error: $e');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _markAsRead(int notificationId) async {
    try {
      final response = await http.patch(
        Uri.parse('${ApiConfig.baseUrl}/notifications/$notificationId/read'),
        headers: _headers,
      );

      if (response.statusCode == 200 && mounted) {
        setState(() {
          notifications = notifications.map((item) {
            if (item['NotificationID'] == notificationId) {
              return {...Map<String, dynamic>.from(item), 'IsRead': true};
            }
            return item;
          }).toList();
          unreadCount = unreadCount > 0 ? unreadCount - 1 : 0;
        });
      }
    } catch (e) {
      debugPrint('Mark notification as read error: $e');
    }
  }

  Future<void> _markAllAsRead() async {
    try {
      final response = await http.patch(
        Uri.parse('${ApiConfig.baseUrl}/notifications/read-all'),
        headers: _headers,
      );

      if (response.statusCode == 200 && mounted) {
        setState(() {
          notifications = notifications
              .map(
                (item) => {...Map<String, dynamic>.from(item), 'IsRead': true},
              )
              .toList();
          unreadCount = 0;
        });
      }
    } catch (e) {
      debugPrint('Mark all as read error: $e');
    }
  }

  String _formatDateTime(dynamic date) {
    if (date == null) return '';
    final parsed = DateTime.tryParse(date.toString())?.toLocal();
    if (parsed == null) return date.toString();

    final hour = parsed.hour % 12 == 0 ? 12 : parsed.hour % 12;
    final minute = parsed.minute.toString().padLeft(2, '0');
    final period = parsed.hour >= 12 ? 'PM' : 'AM';

    return '${parsed.year}-${parsed.month.toString().padLeft(2, '0')}-${parsed.day.toString().padLeft(2, '0')} • $hour:$minute $period';
  }

  @override
  Widget build(BuildContext context) {
    final displayed = _unreadOnly
        ? notifications.where((n) => n['IsRead'] != true).toList()
        : notifications;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F172A),
        foregroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Notifications',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
            ),
            Text(
              unreadCount > 0
                  ? '$unreadCount unread alert${unreadCount > 1 ? 's' : ''}'
                  : 'All caught up',
              style: const TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
            ),
          ],
        ),
        actions: [
          if (unreadCount > 0)
            TextButton.icon(
              onPressed: _markAllAsRead,
              icon: const Icon(
                Icons.done_all_rounded,
                size: 18,
                color: Color(0xFF93C5FD),
              ),
              label: const Text(
                'Read All',
                style: TextStyle(
                  color: Color(0xFF93C5FD),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
      body: loading
          ? const Center(
              child: CircularProgressIndicator(color: Color(0xFF1D4ED8)),
            )
          : Column(
              children: [
                Container(
                  color: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      ChoiceChip(
                        label: Text('All (${notifications.length})'),
                        selected: !_unreadOnly,
                        selectedColor: const Color(0xFF1D4ED8),
                        labelStyle: TextStyle(
                          color: !_unreadOnly
                              ? Colors.white
                              : const Color(0xFF334155),
                          fontWeight: FontWeight.w700,
                        ),
                        onSelected: (_) => setState(() => _unreadOnly = false),
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        label: Text('Unread ($unreadCount)'),
                        selected: _unreadOnly,
                        selectedColor: const Color(0xFF1D4ED8),
                        labelStyle: TextStyle(
                          color: _unreadOnly
                              ? Colors.white
                              : const Color(0xFF334155),
                          fontWeight: FontWeight.w700,
                        ),
                        onSelected: (_) => setState(() => _unreadOnly = true),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: Color(0xFFE2E8F0)),
                Expanded(
                  child: RefreshIndicator(
                    color: const Color(0xFF1D4ED8),
                    onRefresh: () => fetchNotifications(isRefresh: true),
                    child: displayed.isEmpty
                        ? ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            children: const [
                              SizedBox(height: 120),
                              Icon(
                                Icons.notifications_none_rounded,
                                size: 56,
                                color: Color(0xFF94A3B8),
                              ),
                              SizedBox(height: 12),
                              Text(
                                'No notifications here',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF1E293B),
                                ),
                              ),
                              SizedBox(height: 6),
                              Padding(
                                padding: EdgeInsets.symmetric(horizontal: 36),
                                child: Text(
                                  'Manuscript updates, assignments, and editorial decisions will appear here.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                              ),
                            ],
                          )
                        : ListView.builder(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.all(16),
                            itemCount: displayed.length,
                            itemBuilder: (context, index) {
                              final item = displayed[index];
                              final bool isUnread = item['IsRead'] != true;
                              final int notificationId = item['NotificationID'];

                              return InkWell(
                                borderRadius: BorderRadius.circular(14),
                                onTap: () {
                                  if (isUnread) _markAsRead(notificationId);
                                },
                                child: Container(
                                  padding: const EdgeInsets.all(16),
                                  margin: const EdgeInsets.only(bottom: 12),
                                  decoration: BoxDecoration(
                                    color: isUnread
                                        ? const Color(0xFFEFF6FF)
                                        : Colors.white,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: isUnread
                                          ? const Color(0xFF93C5FD)
                                          : const Color(0xFFE2E8F0),
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.all(8),
                                            decoration: BoxDecoration(
                                              color: isUnread
                                                  ? const Color(0xFF1D4ED8)
                                                        .withValues(alpha: 0.12)
                                                  : const Color(0xFFF1F5F9),
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                            ),
                                            child: Icon(
                                              isUnread
                                                  ? Icons
                                                        .notifications_active_rounded
                                                  : Icons
                                                        .notifications_outlined,
                                              size: 18,
                                              color: isUnread
                                                  ? const Color(0xFF1D4ED8)
                                                  : const Color(0xFF64748B),
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Text(
                                              item['Title'] ?? '',
                                              style: const TextStyle(
                                                fontSize: 15,
                                                fontWeight: FontWeight.w800,
                                                color: Color(0xFF0F172A),
                                              ),
                                            ),
                                          ),
                                          if (isUnread)
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 8,
                                                    vertical: 3,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFF1D4ED8),
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                              ),
                                              child: const Text(
                                                'NEW',
                                                style: TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 10),
                                      Text(
                                        item['Message'] ?? '',
                                        style: const TextStyle(
                                          fontSize: 13.5,
                                          height: 1.45,
                                          color: Color(0xFF334155),
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      Text(
                                        _formatDateTime(item['CreatedAt']),
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFF94A3B8),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ),
              ],
            ),
    );
  }
}
