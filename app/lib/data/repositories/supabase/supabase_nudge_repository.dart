import 'package:supabase_flutter/supabase_flutter.dart';

import '../../models/nudge.dart';
import '../../models/nudge_mute.dart';
import '../../models/profile.dart';
import '../nudge_repository.dart';
import 'resilient_stream.dart';

class SupabaseNudgeRepository implements NudgeRepository {
  SupabaseNudgeRepository(this._client);

  final SupabaseClient _client;

  /// Akista tutulan en yeni durtme sayisi.
  ///
  /// 🔴 WP-653: bu pencere YOKTU. `_hydrateNudges` sonucu 50'ye kirpiyordu
  /// ama kirpma ISTEMCIDE oluyordu: sorgu kullanicinin OMUR BOYU aldigi tum
  /// durtme satirlarini cekiyor, realtime her degisimde ayni yuku tekrar
  /// tasiyordu. Sinir artik SUNUCUDA.
  ///
  /// 🔴 WP-811 GUNCELLEMESI — bu yorumun ikinci yarisi ARTIK YANLISTI ve
  /// silindi. "`markRead` hicbir yerden cagrilmadigi icin satirlar sunucuda
  /// omur boyu `read_at = null` kaliyor" diyordu; WP-811 o cagriyi kurdu
  /// (`data/providers/nudge_notification_listener.dart`, kalici `notified`
  /// seti buyudugu an). Pencerenin gerekcesi degismedi — akis hala en yeni
  /// [kNudgeWindow] satiri tasir — ama gerekce artik "okundu bilgisi hic
  /// yazilmiyor" degil, "gecmis sinirsiz buyuyebilir"dir.
  ///
  /// Bu duzeltmenin kendisi bir ders: yorumlar da bayatlar ve bayat bir yorum,
  /// onu okuyan bir sonraki kisiyi yanlis olcume goturur.
  static const int kNudgeWindow = 50;

  @override
  Stream<List<Nudge>> watchReceivedNudges(String userId) {
    // WP-938: canli akis koparsa REST yedegiyle devam eder.
    return resilientTableStream<List<Nudge>>(
      client: _client,
      table: 'nudges',
      primaryKey: const ['id'],
      eqColumn: 'recipient_id',
      eqValue: userId,
      orderBy: 'created_at',
      limit: kNudgeWindow,
      map: _hydrateNudges,
    );
  }

  @override
  Future<Nudge> sendNudge({
    required String groupId,
    required Profile sender,
    required Profile recipient,
    String? message,
  }) async {
    try {
      // WP-444: susturma kararı **sunucudadır**. RPC susturulmuş alıcı için
      // satır/realtime/outbox üretmez ama gönderene normal bir dürtme satırı
      // döndürür; istemci farkı göremez ve süzgeci atlayamaz.
      final row = await _client.rpc(
        'send_nudge',
        params: {
          'p_group_id': groupId,
          'p_recipient_id': recipient.id,
          'p_message': normalizeNudgeMessage(message),
        },
      );
      return Nudge.fromMap(Map<String, dynamic>.from(row as Map)).copyWith(
        senderDisplayName: sender.displayName,
        senderAvatarUrl: sender.avatarUrl,
      );
    } on PostgrestException catch (e) {
      throw NudgeException(_sendErrorCode(e.message), detail: e.message);
    }
  }

  @override
  Future<void> markRead(String nudgeId) async {
    try {
      await _client.rpc('mark_nudge_read', params: {'p_nudge_id': nudgeId});
    } on PostgrestException catch (e) {
      throw NudgeException(NudgeErrorCode.markReadFailed, detail: e.message);
    }
  }

  @override
  Future<List<String>> listMutedNudgeSenderIds() async {
    try {
      final rows = await _client
          .from('nudge_mutes')
          .select('muted_sender_id')
          .eq('user_id', _client.auth.currentUser?.id ?? '');
      return [for (final row in rows) row['muted_sender_id'] as String];
    } on PostgrestException catch (e) {
      throw NudgeException(NudgeErrorCode.mutesUnavailable, detail: e.message);
    }
  }

  @override
  Future<List<NudgeMute>> fetchNudgeMutes() async {
    try {
      // Yalnız çağıranın kendi listesi; RPC ad/avatarı susturulan kişi grubu
      // terk etse bile döndürür (`blocked_user_directory` ile aynı desen).
      final rows = await _client.rpc('nudge_mute_directory');
      return [
        for (final row in (rows as List))
          NudgeMute.fromMap(Map<String, dynamic>.from(row as Map)),
      ];
    } on PostgrestException catch (e) {
      throw NudgeException(NudgeErrorCode.mutesUnavailable, detail: e.message);
    }
  }

  @override
  Future<void> muteNudgesFrom(String userId) async {
    try {
      await _client.rpc('mute_nudges_from', params: {'p_user_id': userId});
    } on PostgrestException catch (e) {
      throw NudgeException(_muteErrorCode(e.message), detail: e.message);
    }
  }

  @override
  Future<void> unmuteNudgesFrom(String userId) async {
    try {
      await _client.rpc('unmute_nudges_from', params: {'p_user_id': userId});
    } on PostgrestException catch (e) {
      throw NudgeException(_muteErrorCode(e.message), detail: e.message);
    }
  }

  Future<List<Nudge>> _hydrateNudges(List<Map<String, dynamic>> rows) async {
    final nudges = rows.map(Nudge.fromMap).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final latest = nudges.take(50).toList();
    final senderIds = latest.map((n) => n.senderId).toSet().toList();
    if (senderIds.isEmpty) return latest;

    final profiles = await _client
        .from('profiles')
        .select('id, display_name, avatar_url')
        .inFilter('id', senderIds);
    final profilesById = {for (final row in profiles) row['id'] as String: row};

    return [
      for (final nudge in latest)
        nudge.copyWith(
          senderDisplayName:
              profilesById[nudge.senderId]?['display_name'] as String?,
          senderAvatarUrl:
              profilesById[nudge.senderId]?['avatar_url'] as String?,
        ),
    ];
  }

  /// WP-477: sunucu hata anahtarını koda çevirir; metin sunum katmanında üretilir.
  NudgeErrorCode _sendErrorCode(String message) {
    if (message.contains('nudge_cooldown')) {
      return NudgeErrorCode.cooldown;
    }
    // WP-947 (`0149`): gönderen saatlik sınırı.
    if (message.contains('nudge_sender_limit')) {
      return NudgeErrorCode.senderLimit;
    }
    // WP-476: çalışan kişi dürtülmez. Sunucu bu dalı engel kontrolünden SONRA
    // çalıştırır, yani engellenmiş biri bu hatadan karşı tarafın durumunu
    // okuyamaz.
    if (message.contains('recipient_is_studying')) {
      return NudgeErrorCode.recipientIsStudying;
    }
    if (message.contains('cannot_nudge_self')) {
      return NudgeErrorCode.cannotNudgeSelf;
    }
    if (message.contains('not_group_member')) {
      return NudgeErrorCode.notGroupMember;
    }
    if (message.contains('nudge_blocked')) {
      return NudgeErrorCode.blocked;
    }
    return NudgeErrorCode.sendFailed;
  }

  NudgeErrorCode _muteErrorCode(String message) =>
      message.contains('cannot_mute_self')
      ? NudgeErrorCode.cannotMuteSelf
      : NudgeErrorCode.muteSaveFailed;
}
