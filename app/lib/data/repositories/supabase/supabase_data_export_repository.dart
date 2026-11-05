import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/stats/istanbul_calendar.dart';
import '../../../core/stats/session_window.dart';
import '../../../core/stats/study_stats.dart';
import '../../models/study_session.dart';
import '../../models/subject.dart';
import '../../models/user_study_summary.dart';
import '../data_export_repository.dart';

class SupabaseDataExportRepository implements DataExportRepository {
  SupabaseDataExportRepository(this._client);

  final SupabaseClient _client;
  static const _pageSize = 1000;

  @override
  Future<DataExportBundle> buildExport({
    required String userId,
    required DataExportRange range,
  }) async {
    // Self-only: RLS + explicit user_id filter.
    final profileRow = await _client
        .from('profiles')
        .select(
          'id, display_name, daily_goal_minutes, animal, monthly_report_opt_in, created_at',
        )
        .eq('id', userId)
        .maybeSingle();

    final subjectRows = await _client
        .from('subjects')
        .select()
        .eq('user_id', userId);
    final subjects = (subjectRows as List)
        .map((r) => Subject.fromMap(Map<String, dynamic>.from(r as Map)))
        .toList();

    final sessions = await _fetchSessions(userId, range);

    UserStudySummary? summary;
    try {
      final s = await _client.rpc(
        'user_study_summary',
        params: {'p_user_id': userId},
      );
      // Some deployments use auth.uid only — ignore shape mismatch.
      if (s is Map) {
        summary = UserStudySummary.fromMap(Map<String, dynamic>.from(s));
      }
    } catch (_) {
      // Fallback: summary optional.
    }

    List<Map<String, dynamic>> achievements = const [];
    try {
      final rows = await _client
          .from('user_achievements')
          .select('achievement_id, unlocked_at, progress')
          .eq('user_id', userId);
      achievements = [
        for (final r in (rows as List))
          Map<String, dynamic>.from(r as Map),
      ];
    } catch (_) {
      achievements = const [];
    }

    // 🔴 WP-845: `0143` (WP-838) tema tercihini ve kullanıcının kendi
    // oluşturduğu temaları sunucuya taşıdı, ama bu dışa aktarma o tabloyu
    // okumuyordu — kullanıcının kendi adlandırdığı özel temalar, "verilerimi
    // indir" çıktısında hiç görünmüyordu. Veri hakkı gereği sunucuda tutulan
    // kişisel içerik dışa aktarmada da bulunmalı. Satır yoksa (hiç senkron
    // olmamış kullanıcı) alan `null` kalır; okuma hatası dışa aktarmayı
    // düşürmez, kardeş alanlar gibi isteğe bağlıdır.
    Map<String, dynamic>? themePrefs;
    try {
      final row = await _client
          .from('user_theme_prefs')
          .select('prefs')
          .eq('user_id', userId)
          .maybeSingle();
      final prefs = row?['prefs'];
      if (prefs is Map) themePrefs = Map<String, dynamic>.from(prefs);
    } catch (_) {
      themePrefs = null;
    }

    int? xp;
    try {
      final gp = await _client
          .from('gamification_profiles')
          .select('xp, crown_rank')
          .eq('user_id', userId)
          .maybeSingle();
      if (gp != null) {
        xp = (gp['xp'] as num?)?.toInt();
      }
    } catch (_) {}

    // WP-942: KVKK m.11 erişim hakkı. Kullanıcının kendi yazdığı ve kendisiyle
    // ilgili sunucu verisi de dosyada olmalı. Bir bölüm okunamazsa dosya yine
    // üretilir, eksik bölüm `incomplete_sections` içinde açıkça yazılır.
    final incomplete = <String>[];
    Future<List<Map<String, dynamic>>> section(
      String name,
      String table,
      String columns,
      String ownerColumn,
      String orderColumn,
    ) async {
      try {
        return await _fetchOwnRows(
          table: table,
          columns: columns,
          ownerColumn: ownerColumn,
          orderColumn: orderColumn,
          userId: userId,
        );
      } catch (_) {
        incomplete.add(name);
        return const [];
      }
    }

    final groupMemberships = await section(
      'group_memberships', 'group_members',
      'group_id, role, joined_at, left_at', 'user_id', 'joined_at',
    );
    final messages = await section(
      'messages', 'class_messages',
      'group_id, body, created_at', 'user_id', 'created_at',
    );
    final nudgesSent = await section(
      'nudges_sent', 'nudges',
      'group_id, recipient_id, message, created_at', 'sender_id', 'created_at',
    );
    final nudgesReceived = await section(
      'nudges_received', 'nudges',
      'group_id, sender_id, message, created_at', 'recipient_id', 'created_at',
    );
    final supportTickets = await section(
      'support_tickets', 'feedback_tickets',
      'id, kind, ticket_type, subject, message, status, created_at', 'user_id', 'created_at',
    );
    final supportMessages = await section(
      'support_messages', 'feedback_ticket_messages',
      'ticket_id, message, created_at', 'sender_id', 'created_at',
    );
    // Rapor edilen içeriğin kopyası başkasının verisidir, bilerek alınmaz.
    final reportsFiled = await section(
      'reports_filed', 'ugc_reports',
      'target_type, reason, details, status, created_at', 'reporter_id', 'created_at',
    );
    final blockedUsers = await section(
      'blocked_users', 'user_blocks',
      'blocked_id, created_at', 'blocker_id', 'created_at',
    );
    final communityTerms = await section(
      'community_terms', 'community_terms_acceptances',
      'version, accepted_at', 'user_id', 'accepted_at',
    );

    final payload = <String, dynamic>{
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'schema_version': 2,
      'user_id': userId,
      'email': _client.auth.currentUser?.email,
      'profile': profileRow == null
          ? null
          : {
              'display_name': profileRow['display_name'],
              'daily_goal_minutes': profileRow['daily_goal_minutes'],
              'animal': profileRow['animal'],
              'monthly_report_opt_in': profileRow['monthly_report_opt_in'],
              'created_at': profileRow['created_at'],
            },
      'summary': summary?.toMap(),
      'xp': xp,
      'subjects': [for (final s in subjects) s.toMap()],
      'sessions': [for (final s in sessions) s.toMap()],
      'achievements': achievements,
      'theme_prefs': themePrefs,
      'group_memberships': groupMemberships,
      'messages': messages,
      'nudges_sent': nudgesSent,
      'nudges_received': nudgesReceived,
      'support_tickets': supportTickets,
      'support_messages': supportMessages,
      'reports_filed': reportsFiled,
      'blocked_users': blockedUsers,
      'community_terms': communityTerms,
      'incomplete_sections': incomplete,
      'range': range.name,
    };

    return DataExportBundle(
      payload: payload,
      sessionCount: sessions.length,
    );
  }

  Future<List<Map<String, dynamic>>> _fetchOwnRows({
    required String table,
    required String columns,
    required String ownerColumn,
    required String orderColumn,
    required String userId,
  }) async {
    final all = <Map<String, dynamic>>[];
    var from = 0;
    while (true) {
      final rows = await _client
          .from(table)
          .select(columns)
          .eq(ownerColumn, userId)
          .order(orderColumn, ascending: false)
          .range(from, from + _pageSize - 1);
      final batch = [
        for (final row in rows as List) Map<String, dynamic>.from(row as Map),
      ];
      all.addAll(batch);
      if (batch.length < _pageSize) break;
      from += _pageSize;
      if (from > 100000) break; // safety cap
    }
    return all;
  }

  Future<List<StudySession>> _fetchSessions(
    String userId,
    DataExportRange range,
  ) async {
    DateTime? gte;
    final now = DateTime.now();
    switch (range) {
      case DataExportRange.hot90:
        gte = sessionHotWindowStart(now: now);
      case DataExportRange.year:
        // Istanbul takvim yılı başlangıcı.
        gte = startOfYear(istanbulDay(now));
      case DataExportRange.all:
        gte = null;
    }

    final all = <StudySession>[];
    var from = 0;
    while (true) {
      final filter = _client.from('study_sessions').select().eq('user_id', userId);
      final withTime = gte == null
          ? filter
          : filter.gte('start_time', gte.toUtc().toIso8601String());
      final rows = await withTime
          .order('start_time', ascending: false)
          // WP-936: aynı başlangıç saatli iki oturum sayfa sınırında
          // tekrarlanmasın/atlanmasın — ikincil anahtar sabit sıra verir.
          .order('id', ascending: false)
          .range(from, from + _pageSize - 1);
      final batch = (rows as List)
          .map((r) => StudySession.fromMap(Map<String, dynamic>.from(r as Map)))
          .toList();
      all.addAll(batch);
      if (batch.length < _pageSize) break;
      from += _pageSize;
      if (from > 100000) break; // safety cap
    }
    return all;
  }
}
