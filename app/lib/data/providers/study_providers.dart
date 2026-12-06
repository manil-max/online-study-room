import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide Presence;
import 'package:uuid/uuid.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:online_study_room/l10n/app_localizations.dart';

import '../../core/config/supabase_config.dart';
import '../../core/background/timer_foreground_service.dart';
import '../../core/background/timer_v2_command_outbox.dart';
import '../../core/l10n/system_localizations.dart';
import '../../core/notifications/notification_auto_ask_flag.dart';
import '../../core/notifications/timer_external_command_store.dart';
import '../../core/notifications/timer_notification_service.dart';
import '../../core/notifications/timer_sync_signal.dart';
import '../../core/observability/observability_service.dart';
import '../../core/observability/timer_diagnostic_journal.dart';
import '../../core/prefs/app_prefs.dart';
import '../../core/stats/canonical_stats_projection.dart';
import '../../core/stats/study_stats.dart';
import '../../core/theme/motion_tokens.dart';
import '../../features/android_widgets/android_widget_service.dart';
import '../models/daily_stat.dart';
import '../models/global_timer.dart';
import '../models/goal_streak.dart';
import '../models/presence.dart';
import '../models/profile.dart';
import '../models/study_session.dart';
import '../models/subject.dart';
import '../models/user_study_summary.dart';
import '../repositories/study_repository.dart';
import '../repositories/presence_repository.dart';
import '../repositories/offline/offline_first_study_repository.dart';
import '../repositories/in_memory/in_memory_study_repository.dart';
import '../repositories/supabase/supabase_study_repository.dart';
import 'offline_providers.dart';
import 'auth_providers.dart';
import 'group_providers.dart';
import 'presence_providers.dart';
import 'global_timer_providers.dart';
import 'goal_streak_providers.dart';
import 'subject_providers.dart';
import '../../core/stats/istanbul_calendar.dart';

SupabaseClient? _supabaseClientOrNull() {
  if (!SupabaseConfig.isConfigured) return null;
  try {
    return Supabase.instance.client;
  } catch (_) {
    return null;
  }
}

const _timerV2CommandFlushAdapter = TimerV2CommandFlushAdapter();

/// WP-448: silinen ya da artık erişilemeyen ders tercihi için UI'nın bir kez
/// göstereceği açıklama. Tercih aynı anda "Genel"e çevrildiğinden, uygulama
/// yeniden açıldığında veya ders listesi yeniden aktığında tekrar üretilmez.
///
/// WP-468: burada **metin taşınmaz, sinyal taşınır.** Provider katmanının
/// `BuildContext`i yoktur; hazır çevrilmiş bir cümle üretmeye kalkışmak dilin
/// veri katmanına sızması demektir ve l10n kapısı bunu gömülü metin olarak
/// reddeder. Cümleyi gösteren yüzey (`study_timer_card`) kendi
/// `AppLocalizations`ından okur.
final selectedStudySubjectFallbackNoticeProvider =
    NotifierProvider<SelectedStudySubjectFallbackNoticeNotifier, bool>(
      SelectedStudySubjectFallbackNoticeNotifier.new,
    );

class SelectedStudySubjectFallbackNoticeNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  /// Bekleyen bir açıklama olduğunu işaretler; gösterildikten sonra [clear]
  /// çağrılır ki aynı düşüş ikinci kez anlatılmasın.
  void show() => state = true;

  void clear() => state = false;
}

/// WP-598: "az önce durduruldu mu" penceresini ölçen saat.
///
/// Neden ayrı bir sağlayıcı: bu pencerenin testi zamanın **enjekte edilmesini**
/// ister. Duvar saatini içeriden okuyan bir kural test edilemez, test edilemeyen
/// kural da sessizce ölür (WP-595 `implausible_run_guard` aynı gerekçeyle
/// yazıldı). Yalnız bu pencere buradan okur; koşunun `startedAt`i eskisi gibi
/// `DateTime.now()`dır — iki saati karıştırmamak için.
final studyTimerClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// Durdurmadan sonra Başlat'ın **onay** istediği pencere.
///
/// 🔴 Ölçüldü, tahmin edilmedi: 2026-08-08 gecesi gerçek kullanıcı sayacı arka
/// arkaya üç kez durdurdu ve her seferinde 6 sn / 1 sn / 3 sn sonra yeniden
/// başlattı (`docs/analiz/WP-595-sayac-xp-teshis.md` §1). Üçüncüsünde sonucu
/// görmeden ekranı bıraktı; sabah 11 sa 22 dk "çalışma" kaydedildi ve verilen
/// XP geri alınamadı. Kök neden: Durdur zinciri bitince AYNI konumdaki düğme
/// "Çalışmaya başla"ya dönüyor, sabırsız parmak ikinci kez iniyor.
///
/// 10 sn ölçülen üç vakayı da kapsar. Pencere içindeki dokunuş **yasak değil,
/// onaylıdır**: meşru "dersi değiştirip devam etme" akışı kilitlenmez, yalnız
/// ikinci bir dokunuş ister.
const Duration kAccidentalRestartCooldown = Duration(seconds: 10);

/// Saf karar: bu Başlat isteği "az önce durdurdum" penceresine mi düşüyor?
///
/// [now] zorunludur, varsayılanı yoktur (bkz. [studyTimerClockProvider]).
/// Saat geriye giderse ([now] < [lastStoppedAt]) fark negatif olur ve onay
/// İSTENMEZ: geriye giden saat ayrı bir arızadır (WP-542); onu bu pencereyle
/// karıştırmak kullanıcıyı kalıcı biçimde onay istemeye mahkûm ederdi.
bool startNeedsRestartConfirmation({
  required DateTime? lastStoppedAt,
  required DateTime now,
  Duration cooldown = kAccidentalRestartCooldown,
}) {
  if (lastStoppedAt == null) return false;
  final sinceStop = now.difference(lastStoppedAt);
  if (sinceStop.isNegative) return false;
  return sinceStop < cooldown;
}

/// WP-598: yüzeyin bir kez gösterip temizlediği sinyal.
///
/// WP-468 kuralı: burada **metin değil sinyal** taşınır; cümleyi gösteren yüzey
/// kendi `AppLocalizations`ından okur (provider katmanının `BuildContext`i yok).
class TimerOneShotNoticeNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void show() => state = true;

  void clear() => state = false;
}

/// "Az önce durdurdun; sayaç yeniden başlatılmadı" açıklaması.
///
/// Sessiz yutma yasak: reddedilen dokunuş kullanıcıya SÖYLENİR, yoksa
/// "düğme bozuk" denir.
final accidentalRestartNoticeProvider =
    NotifierProvider<TimerOneShotNoticeNotifier, bool>(
      TimerOneShotNoticeNotifier.new,
    );

/// WP-598 (H2): "uygulamayı kapatmak sayacı durdurmaz" açıklaması.
///
/// Foreground service'in devam etmesi tasarım gereğidir; hata bunun hiçbir
/// yerde yazmamasıydı (`app_tr.arb` taramasında sıfır dize). Kalıcı bildirim
/// metnini Kotlin üretir (WP-563: bu katmana bildirim yüzeyi eklemek yasak),
/// bu yüzden bilgi **başlatma anındaki geri bildirime** konur — ömürde bir kez.
final timerBackgroundHintNoticeProvider =
    NotifierProvider<TimerOneShotNoticeNotifier, bool>(
      TimerOneShotNoticeNotifier.new,
    );

/// FCM anlık sinyaldir, teslim garantisi değildir. Uygulama foreground'dayken
/// bu düşük frekanslı snapshot turu iki açık cihazın FCM kaçırması durumunda da
/// server-authoritative timer state'inde birleşmesini sağlar.
///
/// WP-969: 5 sn → 30 sn (sunucu yükü 720 → 120 istek/saat/açık cihaz). Uzun
/// aralığın açtığı "iki cihaz farklı görünür" penceresini, kritik anlarda
/// beklemeden atılan tur kapatır: uygulama öne gelince (`_onAppResumed`),
/// kullanıcının kendi Başlat/Durdur'unun yayınından sonra
/// (`_publishGlobalTimerCommands`), aynadaki Durdur'dan sonra
/// (`stopMirroredRun`) ve FCM sinyalinde (`TimerSyncSignal`).
const kGlobalTimerForegroundReconcileInterval = Duration(seconds: 30);

/// WP-969: periyodik turun aralığı. Üretimde daima
/// [kGlobalTimerForegroundReconcileInterval]; testler 30 sn beklememek için
/// kısa bir değerle ezer.
final globalTimerForegroundReconcileIntervalProvider = Provider<Duration>(
  (ref) => kGlobalTimerForegroundReconcileInterval,
);

/// WP-373: controller tazelik kirası sunucuda 150 sn'dir; 60 sn'lik tur normal
/// foreground çalışmada geniş pay bırakır.
///
/// Snapshot turunun aksine bu tur lifecycle'da iptal edilmez; yine de Android
/// Dart isolate'ini askıya alabilir. `0119` recovery grace bu platform gerçeğini
/// güvenli biçimde karşılar. Maliyeti saatte 60 istek —
/// 30 sn'lik snapshot turunun (120/saat) yarısı (WP-969 öncesi 5 sn / 720).
const kGlobalTimerHeartbeatInterval = Duration(seconds: 60);

/// Aktif StudyRepository. Remote katman Supabase veya bellek-içi olabilir;
/// ikisinin üstüne offline-first cache sarılır.
final studyRepositoryProvider = Provider<StudyRepository>((ref) {
  final cache = ref.watch(offlineCacheStoreProvider);
  final client = _supabaseClientOrNull();
  if (client != null) {
    return OfflineFirstStudyRepository(
      remote: SupabaseStudyRepository(client),
      cache: cache,
    );
  }
  final remote = InMemoryStudyRepository();
  ref.onDispose(remote.dispose);
  return OfflineFirstStudyRepository(remote: remote, cache: cache);
});

/// Giriş yapan kullanıcının **sıcak pencere** oturumları (son 90 gün, yeni → eski).
/// Ömür boyu / yıl toplamları için [userStudySummaryProvider].
final userSessionsProvider = StreamProvider<List<StudySession>>((ref) {
  final user = ref.watch(authStateProvider).value;
  if (user == null) return Stream.value(const []);
  return ref.watch(studyRepositoryProvider).watchUserSessions(user.id);
});

/// Hafif özet: lifetime / bu yıl / 90g saniye (RPC veya bellek-içi).
final userStudySummaryProvider = FutureProvider<UserStudySummary>((ref) async {
  final user = ref.watch(authStateProvider).value;
  if (user == null) return UserStudySummary.empty;
  // Yeni oturum kaydı sonrası özeti yenile.
  ref.watch(userSessionsProvider);
  return ref.watch(studyRepositoryProvider).fetchUserStudySummary(user.id);
});

/// Kullanıcının sınıfının **per-user-per-gün** toplamları (grup geneli
/// istatistik/sıralama/seri için). Ham oturumlar artık akıtılmaz; veri sunucuda
/// toplanır (F1). Leaderboard, grup serisi ve trend bundan hesaplanır.
final groupDailyStatsProvider = StreamProvider<List<DailyStat>>((ref) {
  final group = ref.watch(userGroupProvider).value;
  if (group == null) return Stream.value(const []);
  return ref.watch(studyRepositoryProvider).watchGroupDailyStats(group.id);
});

/// OPT N3: oturum listesinden tek sefer `gün → saniye` haritası.
/// Streak / bugün / grafikler bunu paylaşır (çoklu O(n) taramayı keser).
final dailyTotalsProvider = Provider<Map<DateTime, int>>((ref) {
  final sessions = ref.watch(userSessionsProvider).value ?? const [];
  return dailyTotals(sessions);
});

/// Kullanıcının bugün KAYDEDİLMİŞ toplam süresi (saniye). Devam eden oturum hariç
/// (canlı kısım UI'da anlık eklenir).
final todayRecordedSecondsProvider = Provider<int>((ref) {
  final totals = ref.watch(dailyTotalsProvider);
  final now = DateTime.now();
  final today = dayOf(now);
  // 🔴 WP-865: gün yalnız oturum listesi değişince yeniden okunuyordu.
  // Uygulama gece yarısını açık geçirirse "bugün" dünün toplamında kalıyor,
  // canlı kısım ise yeni güne kırpılıyordu: kart dünün toplamı + bugünün
  // dakikalarını gösterirdi (avcı İDDİA 1). Sağlayıcı artık bir sonraki
  // İstanbul gece yarısında kendini yeniler; bu değeri okuyan her yüzey
  // (sayaç kartı, hedef/bugün kartları, odak ekranı, varlık) birlikte döner.
  final wait = durationUntilNextIstanbulDay(now);
  final rollover = Timer(wait, ref.invalidateSelf);
  ref.onDispose(rollover.cancel);
  return totals[today] ?? 0;
});

/// WP-865: [now]dan bir sonraki İstanbul gün başlangıcına kalan süre (+1 sn
/// pay: tam sınırda okunan saat hâlâ dünde kalmasın).
Duration durationUntilNextIstanbulDay(DateTime now) {
  final start = istanbulDayStart(now);
  final next = istanbulDayStart(start.add(const Duration(hours: 36)));
  return next.difference(now) + const Duration(seconds: 1);
}

/// Kullanıcının günlük hedefi (dakika). Profil yoksa varsayılan (§3.7).
final dailyGoalMinutesProvider = Provider<int>((ref) {
  return ref.watch(authStateProvider).value?.dailyGoalMinutes ??
      kDefaultDailyGoalMinutes;
});

/// Günlük hedefe bağlı güncel seri (üst üste hedef tutturulan gün, §3.7).
final currentStreakProvider = Provider<int>((ref) {
  final sessions = ref.watch(userSessionsProvider).value ?? const [];
  final goalSeconds = ref.watch(dailyGoalMinutesProvider) * 60;
  final totals = ref.watch(dailyTotalsProvider);
  return currentStreak(sessions, goalSeconds, totals: totals);
});

/// UI ve widget için aynı session kümesinden türetilen canonical özet.
final canonicalStatsProjectionProvider = Provider<CanonicalStatsProjection>((
  ref,
) {
  final sessions =
      ref.watch(userSessionsProvider).value ?? const <StudySession>[];
  return CanonicalStatsProjection.fromSessions(sessions);
});

/// Sınıftaki her üyenin bugün KAYDEDİLMİŞ toplam süresi (userId -> saniye).
/// Canlı sınıf ekranında "bugünkü toplam" buradan okunur; devam eden oturumun
/// anlık kısmı UI'da presence üzerinden eklenir.
final groupTodaySecondsProvider = Provider<Map<String, int>>((ref) {
  final stats = ref.watch(groupDailyStatsProvider).value ?? const [];
  return todaySecondsByUser(stats);
});

/// Sayaç modu (§2H). Kronometre yukarı sayar; geri sayım ve pomodoro hedef
/// süreye ulaşınca otomatik biter/geçiş yapar.
enum TimerMode { stopwatch, countdown, pomodoro }

/// Pomodoro fazı. Kronometre/geri sayım her zaman `work` sayılır.
enum TimerPhase { work, rest }

/// Bir faz tamamlandığında UI'ın (ses/titreşim/uyarı) tepki vermesi için sinyal.
enum TimerEvent { countdownDone, workDone, breakDone, allDone }

enum TimerVerification {
  idle,
  pending,
  verified,
  statisticsOnly,
  updateRequired,
}

/// Sınırlar (dakika). UI ve mantık ortak kullanır.
const int kMinTimerMinutes = 1;
const int kMaxTimerMinutes = 180;
const int kMinPomodoroCycles = 1;
const int kMaxPomodoroCycles = 12;

/// Bir çalışma/mola fazının hedef süresi (saniye); kronometrede hedef yoktur → null.
/// Saf fonksiyon (testli).
int? timerPhaseTargetSeconds({
  required TimerMode mode,
  required TimerPhase phase,
  required int countdownMinutes,
  required int workMinutes,
  required int breakMinutes,
}) {
  switch (mode) {
    case TimerMode.stopwatch:
      return null;
    case TimerMode.countdown:
      return countdownMinutes * 60;
    case TimerMode.pomodoro:
      return (phase == TimerPhase.work ? workMinutes : breakMinutes) * 60;
  }
}

/// Bir faz hedefe ulaştığında ne olacağının saf kararı (testli). Timer/UI'dan
/// bağımsız: kayıt gerekli mi, sayaç bitti mi, sıradaki faz/döngü ne.
class PhaseTransition {
  const PhaseTransition({
    required this.finished,
    required this.recordWork,
    required this.nextPhase,
    required this.nextCycle,
    required this.event,
  });

  /// Sayaç tamamen bitti mi (geri sayım sonu / son pomodoro döngüsü).
  final bool finished;

  /// Biten çalışma aralığı `study_sessions`'a yazılacak mı (mola → false).
  final bool recordWork;

  /// Bitmediyse sıradaki faz ve döngü numarası.
  final TimerPhase nextPhase;
  final int nextCycle;
  final TimerEvent event;
}

/// Çalışan bir faz hedefe ulaştığında sıradaki geçişi hesaplar (saf, testli).
/// - countdown: biter, çalışma kaydedilir.
/// - pomodoro work: son döngüyse biter (kaydet); değilse molaya geçer (kaydet).
/// - pomodoro rest: sıradaki çalışma döngüsüne geçer (kayıt yok).
PhaseTransition nextPhaseTransition({
  required TimerMode mode,
  required TimerPhase phase,
  required int cycle,
  required int cycles,
}) {
  if (mode == TimerMode.countdown) {
    return const PhaseTransition(
      finished: true,
      recordWork: true,
      nextPhase: TimerPhase.work,
      nextCycle: 1,
      event: TimerEvent.countdownDone,
    );
  }
  if (mode == TimerMode.pomodoro && phase == TimerPhase.work) {
    final lastCycle = cycle >= cycles;
    return PhaseTransition(
      finished: lastCycle,
      recordWork: true,
      nextPhase: lastCycle ? TimerPhase.work : TimerPhase.rest,
      nextCycle: lastCycle ? 1 : cycle,
      event: lastCycle ? TimerEvent.allDone : TimerEvent.workDone,
    );
  }
  if (mode == TimerMode.pomodoro && phase == TimerPhase.rest) {
    return PhaseTransition(
      finished: false,
      recordWork: false,
      nextPhase: TimerPhase.work,
      nextCycle: cycle + 1,
      event: TimerEvent.breakDone,
    );
  }
  // Kronometre (hedefsiz) — teoride çağrılmaz; güvenli varsayılan.
  return const PhaseTransition(
    finished: true,
    recordWork: true,
    nextPhase: TimerPhase.work,
    nextCycle: 1,
    event: TimerEvent.countdownDone,
  );
}

/// Çalışma sayacının durumu (§3.5 + §2H mod/faz).
class StudyTimerState {
  const StudyTimerState({
    this.mode = TimerMode.stopwatch,
    this.isRunning = false,
    this.isStopping = false,
    this.startedAt,
    this.subjectId,
    this.phase = TimerPhase.work,
    this.cycle = 1,
    this.countdownMinutes = 25,
    this.workMinutes = 25,
    this.breakMinutes = 5,
    this.cycles = 4,
    this.eventSeq = 0,
    this.lastEvent,
    this.accumulatedSeconds = 0,
    this.commandSeq = 0,
    this.lastUpdatedAt,
    this.liveRunId,
    this.liveRunToken,
    this.isGlobalTimerMirror = false,
    this.globalTimerRunId,
    this.globalTimerRunRevision,
    this.globalTimerStoppedRemotelyAt,
    this.verification = TimerVerification.idle,
    this.settlingSeconds = 0,
    this.settlingBaseline = 0,
    this.settlingDay,
  });

  final TimerMode mode;
  final bool isRunning;

  /// WP-250: durdurma BAŞLADI ama henüz bitmedi (DB yazımı/ağ bekleniyor).
  /// Bu bayrak kalktığı an UI canlı süreyi saymayı bırakır. `isRunning` hâlâ
  /// true'dur — çünkü sayaç teknik olarak kapanmadı; ama kullanıcı açısından
  /// süre durmuştur. Bu ayrım olmadan, DB yazımı beklenirken kayıtlı toplam
  /// güncellenince canlı süre ikinci kez ekleniyordu (oturum boyu kadar şişme).
  final bool isStopping;

  /// Çalışırken mevcut FAZ segmentinin başlangıcı (anlık süre buradan hesaplanır).
  final DateTime? startedAt;

  /// Seçili ders (opsiyonel — null ise "derssiz"). Bkz. project.md §3.7.
  final String? subjectId;

  /// Pomodoro fazı (çalışma/mola). Diğer modlarda her zaman `work`.
  final TimerPhase phase;

  /// Pomodoro'da kaçıncı döngüdeyiz (1..cycles).
  final int cycle;

  /// Geri sayım hedefi (dakika).
  final int countdownMinutes;

  /// Pomodoro çalışma/mola süreleri (dakika) ve toplam döngü sayısı.
  final int workMinutes;
  final int breakMinutes;
  final int cycles;

  /// Her faz tamamlanışında artan sayaç + son olay (UI ses/titreşim/uyarı için).
  final int eventSeq;
  final TimerEvent? lastEvent;
  final int accumulatedSeconds;
  final int commandSeq;
  final DateTime? lastUpdatedAt;
  final String? liveRunId;
  final String? liveRunToken;

  /// WP-343: başka cihazdaki V2 run'ın salt-görünüm mirror'ı. Bu koşu yerel
  /// session/XP üretmez; yalnız aynı remote run'ın stop'u kapatabilir.
  final bool isGlobalTimerMirror;
  final String? globalTimerRunId;
  final int? globalTimerRunRevision;

  /// WP-379: Kaynak cihaz, başka cihazdan onaylı durdurmayı bu zamanla açıklar.
  final DateTime? globalTimerStoppedRemotelyAt;
  final TimerVerification verification;

  /// WP-250 — "yerleşmeyi bekleyen" kayıt bilgisi. `study_sessions`'a yazılmış
  /// ama `todayRecordedSecondsProvider`'a henüz yansımamış olabilecek aralık:
  /// [settlingSeconds] o aralığın süresi, [settlingBaseline] yazım başlarken
  /// kayıtlı olan bugünkü toplam, [settlingDay] aralığın Istanbul günü.
  /// UI bu üçlüyle toplamı sabit tutar (bkz. `resolveTodayDisplayTotal`).
  /// Kayıt yerleşince `recorded >= baseline + settling` olur ve alanlar
  /// kendiliğinden etkisizleşir; ayrıca her yeni `start()` bunları sıfırlar.
  final int settlingSeconds;
  final int settlingBaseline;
  final DateTime? settlingDay;

  bool get isVerifiedRun => liveRunId != null && liveRunToken != null;

  /// Mevcut fazın hedef süresi (saniye); kronometrede null.
  int? get phaseTargetSeconds => timerPhaseTargetSeconds(
    mode: mode,
    phase: phase,
    countdownMinutes: countdownMinutes,
    workMinutes: workMinutes,
    breakMinutes: breakMinutes,
  );

  StudyTimerState copyWith({
    TimerMode? mode,
    bool? isRunning,
    bool? isStopping,
    DateTime? startedAt,
    bool clearStartedAt = false,
    String? subjectId,
    bool clearSubject = false,
    TimerPhase? phase,
    int? cycle,
    int? countdownMinutes,
    int? workMinutes,
    int? breakMinutes,
    int? cycles,
    int? eventSeq,
    TimerEvent? lastEvent,
    int? accumulatedSeconds,
    int? commandSeq,
    DateTime? lastUpdatedAt,
    String? liveRunId,
    String? liveRunToken,
    bool clearLiveRun = false,
    bool? isGlobalTimerMirror,
    String? globalTimerRunId,
    int? globalTimerRunRevision,
    bool clearGlobalTimerMirror = false,
    DateTime? globalTimerStoppedRemotelyAt,
    bool clearGlobalTimerStoppedRemotelyAt = false,
    TimerVerification? verification,
    int? settlingSeconds,
    int? settlingBaseline,
    DateTime? settlingDay,
    bool clearSettling = false,
  }) {
    return StudyTimerState(
      mode: mode ?? this.mode,
      isRunning: isRunning ?? this.isRunning,
      isStopping: isStopping ?? this.isStopping,
      startedAt: clearStartedAt ? null : (startedAt ?? this.startedAt),
      subjectId: clearSubject ? null : (subjectId ?? this.subjectId),
      phase: phase ?? this.phase,
      cycle: cycle ?? this.cycle,
      countdownMinutes: countdownMinutes ?? this.countdownMinutes,
      workMinutes: workMinutes ?? this.workMinutes,
      breakMinutes: breakMinutes ?? this.breakMinutes,
      cycles: cycles ?? this.cycles,
      eventSeq: eventSeq ?? this.eventSeq,
      lastEvent: lastEvent ?? this.lastEvent,
      accumulatedSeconds: accumulatedSeconds ?? this.accumulatedSeconds,
      commandSeq: commandSeq ?? this.commandSeq,
      lastUpdatedAt: lastUpdatedAt ?? this.lastUpdatedAt,
      liveRunId: clearLiveRun ? null : (liveRunId ?? this.liveRunId),
      liveRunToken: clearLiveRun ? null : (liveRunToken ?? this.liveRunToken),
      isGlobalTimerMirror: clearGlobalTimerMirror
          ? false
          : (isGlobalTimerMirror ?? this.isGlobalTimerMirror),
      globalTimerRunId: clearGlobalTimerMirror
          ? null
          : (globalTimerRunId ?? this.globalTimerRunId),
      globalTimerRunRevision: clearGlobalTimerMirror
          ? null
          : (globalTimerRunRevision ?? this.globalTimerRunRevision),
      globalTimerStoppedRemotelyAt: clearGlobalTimerStoppedRemotelyAt
          ? null
          : (globalTimerStoppedRemotelyAt ?? this.globalTimerStoppedRemotelyAt),
      verification: verification ?? this.verification,
      // clearSettling her zaman kazanır (null geçilemeyen alanları sıfırlamanın
      // tek yolu budur; `settlingDay: null` "değiştirme" anlamına gelir).
      settlingSeconds: clearSettling
          ? 0
          : (settlingSeconds ?? this.settlingSeconds),
      settlingBaseline: clearSettling
          ? 0
          : (settlingBaseline ?? this.settlingBaseline),
      settlingDay: clearSettling ? null : (settlingDay ?? this.settlingDay),
    );
  }
}

/// Çalışma sayacını yönetir: başlat / durdur + geri sayım/pomodoro otomatik
/// faz geçişleri; her tamamlanan **çalışma** aralığını `study_sessions`'a yazar.
/// Mola fazında presence `onBreak` olur (kamp ateşi sahnesi mola→karanlık, 2G).
/// Not: süre arka planda kesintisiz sayılır (bkz. project.md §3.5).
class StudyTimerNotifier extends Notifier<StudyTimerState> {
  static const _uuid = Uuid();
  static const _kMode = 'timer_mode';
  static const _kCountdown = 'timer_countdown_min';
  static const _kWork = 'timer_work_min';
  static const _kBreak = 'timer_break_min';
  static const _kCycles = 'timer_cycles';
  static const _kActiveStartedAt = 'timer_active_started_at';
  static const _kActiveMode = 'timer_active_mode';
  static const _kActivePhase = 'timer_active_phase';
  static const _kActiveCycle = 'timer_active_cycle';
  static const _kActiveTargetSeconds = 'timer_active_target_seconds';
  static const _kActiveSubject = 'timer_active_subject';
  static const _kActiveAccumulated = 'timer_active_accumulated_seconds';
  static const _kActiveCommandSeq = 'timer_active_command_seq';
  static const _kActiveUpdatedAt = 'timer_active_updated_at';
  // Widget'ın native Chronometer'ı için güvenilir epoch-millis anahtarı.
  static const _kActiveStartedAtMs = 'timer_active_started_at_ms';
  static const _kActiveLiveRunId = 'timer_active_live_run_id';
  static const _kActiveLiveRunToken = 'timer_active_live_run_token';
  static const _kActiveStartOrigin = 'timer_active_start_origin';
  static const _kGlobalMirrorRunId = 'timer_global_mirror_run_id';
  static const _kGlobalMirrorRunRevision = 'timer_global_mirror_run_revision';
  static const _kSelectedStudySubjectPrefix = 'selected_study_subject.';
  static const _kGeneralStudySubject = '__general__';

  /// WP-598 (H2): arka plan açıklaması gösterildi mi. Ömürde bir kez;
  /// bayrağı **yüzey gösterdiğinde** yazarız ([acknowledgeBackgroundHint]),
  /// başlatma anında değil — yoksa app kapalıyken (widget'tan) başlatılan
  /// sayaçta açıklama hiç görülmeden "gösterildi" sayılırdı.
  static const _kBackgroundHintSeen = 'timer_background_hint_seen';

  /// Native `StudyTimerService` ile çift yönlü method channel: Dart→native
  /// (start/stop), native→Dart (`reconcile`).
  static const MethodChannel _timerChannel = MethodChannel(
    'com.manilmax.online_study_room/timer',
  );

  Timer? _tick;
  Timer? _widgetRefreshDebounce;

  /// WP-167: soğuk açılış auth-retry gecikmesi; dispose'ta iptal edilmezse
  /// widget testlerinde FakeTimer sızıntısı oluşur.
  Timer? _authRetryTimer;
  Timer? _globalTimerForegroundRefresh;
  Timer? _globalTimerHeartbeat;
  Completer<void>? _authRetryCompleter;
  StreamSubscription<TimerNotificationAction>? _notificationCommands;
  StreamSubscription<TimerSyncSignal>? _timerSyncSignals;
  AppLifecycleListener? _lifecycleListener;
  bool _disposed = false;
  Future<void>? _verifiedStartFuture;

  /// WP-246 (D2): `stop()` reentrancy kilidi. `stop()` içindeki kayıt/finalize
  /// ağ RTT'si beklerken `state` hâlâ `running` kalır; bu pencerede her ek
  /// Durdur basışı `stop()`'a yeniden girip AYNI aralığı tekrar kaydediyordu
  /// (ardı ardına basınca toplam süre birden fazla artıyordu). Devam eden bir
  /// durdurma varken ikinci giriş reddedilir.
  bool _stopInFlight = false;

  /// WP-243: sayaç reconcile yarışı koruması — DETERMİNİSTİK (zaman penceresi
  /// yok; WP-241'in 1.5sn heuristik bastırması "bazen çalışıyor bazen çalışmıyor"
  /// belirsizliğinin kök nedeniydi).
  ///
  /// [_stoppedStartedAtMs]: Dart'ın en son DURDURDUĞU çalışmanın `startedAt`
  /// epoch-ms'i. Her başlatmanın ms'i benzersizdir. Native `writeIdle` diske
  /// düşmeden gelen geç/echo `reconcile`, prefs'te hâlâ AYNI ms ile `running`
  /// okur → onu YENİDEN BENİMSEMEYİZ (durdurmayı geri almaz). FARKLI ms =
  /// gerçekten yeni bir native başlatma → benimsenir. Böylece "bildirimden
  /// başlatılanı uygulama içinden durduramama" yarışı içerik-temelli kapanır.
  int? _stoppedStartedAtMs;

  /// WP-598: en son koşunun BİTTİĞİ an ([_finish] damgalar).
  /// Kalıcı değildir: kaza penceresi saniyelerle ölçülür, araya soğuk açılış
  /// giriyorsa dokunuş zaten kazara değildir.
  DateTime? _lastRunEndedAt;

  /// WP-598: pencere içindeki ilk dokunuş reddedilip açıklama gösterildi;
  /// ikinci dokunuş artık bilinçlidir ve geçer.
  bool _restartConfirmationArmed = false;

  /// [_reconcileInFlight]: eşzamanlı reconcile çağrılarını tek çalışmaya
  /// birleştirir. [_reconcileAgainRequested]: çalışırken yeni bir broadcast
  /// gelirse, mevcut tur bitince prefs'i TAZE okuyup bir tur daha çalışırız
  /// (son durumu asla düşürme).
  Future<void>? _reconcileInFlight;
  bool _reconcileAgainRequested = false;

  /// WP-542: DUVAR SAATINDEN BAGIMSIZ gecen-sure zemini.
  ///
  /// Cihaz saati koşu ortasinda geriye gidebilir (ag saati duzeltmesi ya da
  /// kullanicinin elle degistirmesi). O anda `DateTime.now()` `startedAt`'in
  /// ONUNE duser, bitis-baslangic farki NEGATIF cikar ve `_recordSession`
  /// bunu `duration <= 0` gorup sessizce dusururdu: 40 dakikalik calisma ne
  /// sunucuya ne cache'e yazilir, kullaniciya uyari da gitmezdi.
  ///
  /// `Stopwatch` monotoniktir — duvar saati oynatilsa bile ileri sayar. Kosu
  /// ilk goruldugunde bir ZEMIN olculur ([_elapsedFloorSeconds]: duvar farki
  /// ile prefs'teki son yazim damgasinin buyugu), o andan sonraki her saniye
  /// ise monotonik olcuye gelir. Toplam icin [_monotonicElapsedSeconds].
  DateTime? _runClockStartedAt;
  int _runClockBaselineSeconds = 0;
  final Stopwatch _runClockStopwatch = Stopwatch();
  Future<void>? _globalTimerReconcileInFlight;
  Future<void>? _globalTimerHeartbeatInFlight;
  String? _subjectFallbackInFlightForUserId;

  // Süre kaynağı ürün açısından fark yaratmaz: manuel giriş, uygulama içi
  // sayaç ve native sayaç aynı XP/başarım yolunu kullanır. Eski live-run
  // altyapısı geçmiş kayıtları okuyabilmek için DB'de kalır; yeni sayaçlar
  // artık ona başvurmaz.
  bool get _verifiedServerAvailable => false;

  /// WP-430: bir sayaç geçişini tek çağrıda hem yerel uçuş kaydına hem
  /// (telemetri açıksa) sayısal breadcrumb'a yazar.
  ///
  /// Kimlikler yalnız journal tarafında ve **özetlenerek** durur; breadcrumb'a
  /// slug + tamsayıdan başka bir şey çıkmaz. Çağrı hiçbir zaman ürün akışını
  /// bekletmez ya da kesmez: tanı aracı, sayacın çalışmasının ön koşulu değildir.
  void _journalTransition({
    required String event,
    required String reason,
    required String outcome,
    String origin = TimerJournalOrigins.unknown,
    String trigger = TimerJournalTriggers.unknown,
    String? runId,
    int? runRevision,
    int? stateVersion,
    int? queueAgeMs,
    int? elapsedSeconds,
  }) {
    ObservabilityService.instance.timerTransition(
      event: event,
      reason: reason,
      outcome: outcome,
      origin: origin,
      stateVersion: stateVersion,
      queueAgeMs: queueAgeMs,
    );
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      unawaited(
        ref
            .read(timerDiagnosticJournalProvider)
            .record(
              event: event,
              reason: reason,
              outcome: outcome,
              origin: origin,
              trigger: trigger,
              accountId: ref.read(authStateProvider).value?.id,
              runId: runId,
              deviceId: prefs.getString(globalTimerDeviceIdKey),
              runRevision: runRevision,
              stateVersion: stateVersion,
              queueAgeMs: queueAgeMs,
              elapsedSeconds: elapsedSeconds,
            ),
      );
    } catch (_) {
      // Tanı kaydı ürün akışını asla kesmez (prefs/provider hazır değilse sus).
    }
  }

  /// WP-542: monotonik koşu saatini [snapshot]'a göre kurar/sıfırlar.
  ///
  /// Çağrı noktaları bilinçli olarak azdır: `build()` (soğuk açılışta benimseme),
  /// `_persistActiveTimer()` (her koşu geçişi bu yoldan geçer) ve
  /// `_clearActiveTimer()` (terminal geçiş). Aynı `startedAt` için tekrar
  /// çağrılması zararsızdır — zemin yalnız koşu DEĞİŞİNCE yeniden ölçülür.
  void _syncRunClock(StudyTimerState snapshot) {
    final started = snapshot.startedAt;
    if (!snapshot.isRunning || started == null) {
      _runClockStartedAt = null;
      _runClockBaselineSeconds = 0;
      _runClockStopwatch
        ..stop()
        ..reset();
      return;
    }
    if (_runClockStartedAt == started) return;
    _runClockStartedAt = started;
    // Zemin, ELDEKI EN BUYUK guvenilir alt sinirdir:
    //   * duvar farki — saat normalse dogru cevap;
    //   * `lastUpdatedAt` farki — prefs'e en son yazilan an. Saat ZATEN geriye
    //     gitmisken acilan uygulamada duvar farki negatiftir, ama bu damga
    //     sicramadan ONCEKI gercek zamanda yazilmistir; kosunun en az o kadar
    //     surdugunu kanitlar.
    // Ikisi de kullanilamiyorsa 0 ve uzerine yalniz monotonik sure eklenir.
    _runClockBaselineSeconds = _elapsedFloorSeconds(
      started,
      snapshot.lastUpdatedAt,
    );
    _runClockStopwatch
      ..reset()
      ..start();
  }

  /// [started]'dan bu yana gecmis olabilecek EN AZ sure (negatifse 0).
  static int _elapsedFloorSeconds(DateTime started, DateTime? persistedAt) {
    final wall = DateTime.now().difference(started).inSeconds;
    final persisted = persistedAt == null
        ? 0
        : persistedAt.difference(started).inSeconds;
    final best = wall > persisted ? wall : persisted;
    return best > 0 ? best : 0;
  }

  /// Duvar saatinden bağımsız geçen süre; izlenen bir koşu yoksa `null`.
  int? get _monotonicElapsedSeconds {
    if (_runClockStartedAt == null) return null;
    return _runClockBaselineSeconds + _runClockStopwatch.elapsed.inSeconds;
  }

  /// Yüzeyde o an GÖRÜNEN saniye — kaydedilen oturumla karşılaştırılacak sayı.
  /// Hayalet koşu iddiası ancak bu iki sayının birlikte kaydıyla kanıtlanır.
  int? get _visibleElapsedSeconds {
    final started = state.startedAt;
    if (!state.isRunning || started == null) return null;
    final elapsed = DateTime.now().difference(started).inSeconds;
    return elapsed < 0 ? 0 : elapsed;
  }

  /// WP-431 (K1): ayna koşusunun sunucu kimliğini **kanonik** anahtara yazar.
  ///
  /// `timer_global_mirror_run_id` yalnız Dart'ın okuduğu bir alandır; native
  /// durdurma zarfı `timer_v2_run_id` + `timer_v2_run_revision` ister. Rol de
  /// açıkça yazılır: native `handleStop` yerel oturum yazıp yazmayacağına
  /// buradan bakar.
  Future<void> _persistMirrorRunIdentity(GlobalTimerRun run) async {
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setString(TimerV2CommandEnvelope.runIdKey, run.id);
    await prefs.setString(
      TimerV2CommandEnvelope.runRevisionKey,
      run.revision.toString(),
    );
    await prefs.setString(
      TimerControllerRole.prefsKey,
      TimerControllerRole.mirror.name,
    );
  }

  /// WP-431 yaşam döngüsü: hesap değişiminde eski hesabın sayaç gerçeği yeni
  /// hesaba **taşınmaz**. Kimlik bileti, rol ve ayna durumu hesaba özeldir;
  /// kuyruk kayıtları ise karantinada kalır (silinmez — sahibi geri dönebilir).
  Future<void> _clearAccountScopedTimerState() async {
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.remove(TimerV2CommandEnvelope.runIdKey);
    await prefs.remove(TimerV2CommandEnvelope.runRevisionKey);
    await prefs.remove(TimerControllerRole.prefsKey);
    await prefs.remove(_kGlobalMirrorRunId);
    await prefs.remove(_kGlobalMirrorRunRevision);
    await _timerV2CommandFlushAdapter.bindActiveAccount(prefs, null);
  }

  /// Auth henüz yoksa 400ms bekler; dispose olursa Timer iptal + await serbest.
  Future<void> _awaitAuthRetryWindow() {
    _cancelAuthRetryWindow();
    final completer = Completer<void>();
    _authRetryCompleter = completer;
    _authRetryTimer = Timer(const Duration(milliseconds: 400), () {
      if (!completer.isCompleted) completer.complete();
    });
    return completer.future;
  }

  void _cancelAuthRetryWindow() {
    _authRetryTimer?.cancel();
    _authRetryTimer = null;
    final pending = _authRetryCompleter;
    _authRetryCompleter = null;
    if (pending != null && !pending.isCompleted) {
      pending.complete();
    }
  }

  @override
  StudyTimerState build() {
    _notificationCommands = ref
        .read(timerNotificationServiceProvider)
        .commands
        .listen((action) {
          if (action == TimerNotificationAction.stop) {
            // WP-599: uygulama AYAKTAYKEN kalici bildirimin Durdur'u. Ekrandaki
            // dugmeyle ayni satiri yaziyordu; artik kendi damgasini birakir.
            unawaited(stop(trigger: TimerJournalTriggers.notificationButton));
          }
        });
    // WP-371: snapshot turu **yalnız uygulama görünürken** atar. Sayaç
    // çalışırken native foreground servis süreci canlı tuttuğu için, iptal
    // edilmezse ekran kapalıyken de saatlerce 5 sn'de bir ağ turu döner.
    // O pencerede senkronu zaten timer-sync FCM taşır.
    _lifecycleListener = AppLifecycleListener(
      onResume: () {
        _startGlobalTimerForegroundRefresh();
        unawaited(_onAppResumed());
      },
      onHide: _onAppHidden,
      onPause: _onAppHidden,
    );
    // Native foreground servis (widget/bildirim Başlat-Durdur) uygulama AÇIKKEN de
    // anında yansısın diye native taraf `reconcile` çağırır; biz bu method channel
    // çağrısında arka plan durumunu uzlaştırırız. Uygulama kapalıyken tetiklenmez;
    // aralıklar app açılışında kuyruğu işlenir.
    try {
      _timerChannel.setMethodCallHandler((call) async {
        if (call.method == 'reconcile') {
          await _syncBackgroundTimerState();
        }
      });
    } catch (_) {
      // Platform kanalı olmayan test/web hostu.
    }
    ref.onDispose(() {
      _disposed = true;
      _tick?.cancel();
      _widgetRefreshDebounce?.cancel();
      _globalTimerForegroundRefresh?.cancel();
      _globalTimerHeartbeat?.cancel();
      _cancelAuthRetryWindow();
      _notificationCommands?.cancel();
      _timerSyncSignals?.cancel();
      _lifecycleListener?.dispose();
      try {
        _timerChannel.setMethodCallHandler(null);
      } catch (_) {}
    });
    // Stats/leaderboard widget'ları saniyelik timer tick'iyle değil, kaynak
    // veriler değiştiğinde güncellenir. Bir oturum yazılması, senkron akışı,
    // gruba giriş/çıkış ve grup toplamlarının gelmesi aynı kısa pencereye
    // düşebileceği için native widget güncellemelerini tek olaya birleştiririz.
    ref.listen(userSessionsProvider, (_, next) {
      if (next.hasValue) _scheduleStatsWidgetRefresh();
    });
    ref.listen(groupDailyStatsProvider, (_, next) {
      if (next.hasValue) _scheduleStatsWidgetRefresh();
    });
    ref.listen(groupMembersProvider, (_, next) {
      if (next.hasValue) _scheduleStatsWidgetRefresh();
    });
    ref.listen(userGroupProvider, (prev, next) {
      if (next.hasValue) _scheduleStatsWidgetRefresh();
      // Widget/bildirim start sırasında group henüz yüklenmemiş olabilir;
      // _publishPresence sessizce no-op olur. Grup hazır olunca bir kez
      // yeniden yaz (H3 — kamp ateşi / şu an çalışanlar).
      final group = next.asData?.value;
      if (group != null && state.isRunning && state.startedAt != null) {
        _publishPresence(
          status: state.phase == TimerPhase.work
              ? PresenceStatus.studying
              : PresenceStatus.onBreak,
          startedAt: state.startedAt,
        );
      }
    });
    ref.listen(authStateProvider, (prev, next) {
      if (next.value == null) {
        unawaited(TimerSyncSignal.clear());
        // WP-431: A hesabından çıkıp B'ye girince A'nın sayacı restore olmaz.
        unawaited(_clearAccountScopedTimerState());
        // WP-956: A'nın "bugün" süresi (settling*) ve çalışan koşusu B'ye
        // taşınıyordu. Çıkışta sayaç durumu tümüyle sıfırlanır — ama YALNIZ
        // gerçek çıkışta (önce bir kullanıcı vardı). Soğuk açılışta auth
        // henüz yüklenmemişken gelen geçici `null`, prefs'ten geri yüklenen
        // meşru koşuyu öldürmemeli (bkz. `_awaitAuthRetryWindow`).
        if (prev?.value != null) {
          _resetForSignedOut();
        } else if (state.subjectId != null) {
          state = state.copyWith(clearSubject: true);
        }
      }
    });
    ref.listen(userSubjectsProvider, (_, next) {
      final subjects = next.value;
      if (subjects != null) {
        unawaited(_restoreSelectedStudySubject(subjects));
      }
    });
    _timerSyncSignals = TimerSyncSignal.stream.listen((signal) {
      if (!_disposed) unawaited(_syncBackgroundTimerState(signal: signal));
    });
    _startGlobalTimerForegroundRefresh();
    _startGlobalTimerHeartbeat();
    // WP-856: canlı "bugün" sağlayıcısı sayacı kendisi kurmaz, yalnız varsa
    // izler; sayaç şimdi doğduğu için onu bir kez yeniden hesaplat. Build
    // sırasında başka sağlayıcıya dokunulmaz → microtask.
    scheduleMicrotask(() {
      if (!_disposed) ref.invalidate(todayLiveTotalProvider);
    });
    final prefs = ref.read(sharedPreferencesProvider);
    final modeName = prefs.getString(_kMode);
    final mode = TimerMode.values.firstWhere(
      (m) => m.name == modeName,
      orElse: () => TimerMode.stopwatch,
    );
    final activeMode = TimerMode.values.firstWhere(
      (m) => m.name == prefs.getString(_kActiveMode),
      orElse: () => mode,
    );
    final activePhase = TimerPhase.values.firstWhere(
      (p) => p.name == prefs.getString(_kActivePhase),
      orElse: () => TimerPhase.work,
    );
    final activeStartedAt = DateTime.tryParse(
      prefs.getString(_kActiveStartedAt) ?? '',
    );
    final activeSubject = prefs.getString(_kActiveSubject);
    // 🔴 WP-431 (K2 · V56-S04) — soğuk açılışta AYNA DİRİLTİLMEZ.
    //
    // Eskiden `isGlobalTimerMirror` prefs'ten okunuyor ve ayna koşusu
    // `isRunning: true` ile geri geliyordu. Telefon gece boyu kapalı kalıp
    // sabah açıldığında, koşu sunucuda saatler önce bitmiş olsa bile ekranda
    // canlı bir sayaç beliriyordu. Ayna bir PROJEKSİYONDUR: kaynağı doğrulanana
    // kadar gösterilemez. Aşağıdaki microtask yerel izi de temizler, ardından
    // ilk snapshot turu koşu hâlâ canlıysa onu yeniden benimser.
    final restoredMirrorRunId = prefs.getString(_kGlobalMirrorRunId);
    final restoringMirror =
        restoredMirrorRunId != null && activeStartedAt != null;
    final initial = StudyTimerState(
      mode: activeStartedAt == null ? mode : activeMode,
      isRunning: activeStartedAt != null && !restoringMirror,
      startedAt: restoringMirror ? null : activeStartedAt,
      subjectId: activeSubject == '' ? null : activeSubject,
      phase: activeStartedAt == null ? TimerPhase.work : activePhase,
      cycle: activeStartedAt == null
          ? 1
          : (prefs.getInt(_kActiveCycle) ?? 1)
                .clamp(kMinPomodoroCycles, kMaxPomodoroCycles)
                .toInt(),
      countdownMinutes: prefs.getInt(_kCountdown) ?? 25,
      workMinutes: prefs.getInt(_kWork) ?? 25,
      breakMinutes: prefs.getInt(_kBreak) ?? 5,
      cycles: prefs.getInt(_kCycles) ?? 4,
      accumulatedSeconds: prefs.getInt(_kActiveAccumulated) ?? 0,
      commandSeq: prefs.getInt(_kActiveCommandSeq) ?? 0,
      lastUpdatedAt: DateTime.tryParse(
        prefs.getString(_kActiveUpdatedAt) ?? '',
      ),
      liveRunId: _normalizeRunToken(prefs.getString(_kActiveLiveRunId)),
      liveRunToken: _normalizeRunToken(prefs.getString(_kActiveLiveRunToken)),
      isGlobalTimerMirror: false,
      globalTimerRunId: null,
      globalTimerRunRevision: null,
      verification:
          _normalizeRunToken(prefs.getString(_kActiveLiveRunToken)) == null
          ? (activeStartedAt == null
                ? TimerVerification.idle
                : TimerVerification.statisticsOnly)
          : TimerVerification.verified,
    );
    // 🔴 WP-644 — VARSAYILANLAR DA DİSKE YAZILIR.
    //
    // Yukarıdaki okumalar `?? 25` / `?? 4` gibi varsayılanları **yalnız
    // bellekte** üretiyordu; diske ancak kullanıcı ayarı elle değiştirince
    // (`setPomodoro`, `setCountdownMinutes`, `setMode`) yazılıyordu. Yani
    // pomodoro ayar sayfasını hiç açmamış kullanıcıda `timer_work_min`
    // anahtarı diskte **hiç yoktu**.
    //
    // Bedeli native tarafta ödeniyordu: `TimerStateStore.endBreakPlan`
    // `readIntCompat(KEY_WORK_MINUTES, 0)` okuyup hedefi `null` üretiyor,
    // `writeRunning` hedef anahtarını siliyor, widget projeksiyonu hedefsiz
    // bir pomodoro koşusunu IDLE sayıyordu. Sonuç: varsayılan ayarla çalışan
    // kullanıcı bildirimden "Çalışmaya dön"e bastığında ana ekran widget'ı
    // sayacı **DURMUŞ** gösteriyordu — sayacın kendisi gerçekten akıyorken.
    // Aynı boşluk `timer_cycles` yokluğunda "imkânsız tur" tavanını da
    // etkisiz bırakıyordu.
    //
    // Kural: Dart bu ayarların tek gerçeğidir; o hâlde gerçeği **yazmak**
    // zorundadır. Yalnız eksik anahtarlar yazılır; kullanıcı seçimi ezilmez.
    _persistTimerSettingDefaults(mode, initial);
    // WP-542: soğuk açılışta benimsenen koşu için monotonik zemini HEMEN kur.
    // Bu satır olmadan, uygulama açıldıktan sonra saat geriye giderse elde
    // hiçbir bağımsız süre ölçüsü kalmaz ve oturum yine kaybolur.
    _syncRunClock(initial);
    ObservabilityService.instance.timerRestore(
      hadActiveTimer: activeStartedAt != null,
    );
    // WP-430: soğuk açılışta neyi geri yükledik? Sahibin "sabah kalktım sekiz
    // saat görünüyordu" vakasında zaman çizelgesinin ilk satırı budur; ayna mı
    // yoksa bu cihazın kendi koşusu mu geri geldiğini burada ayırıyoruz.
    _journalTransition(
      event: TimerJournalEvents.coldStartRestore,
      reason: TimerJournalReasons.coldStart,
      outcome: activeStartedAt == null
          ? TimerJournalOutcomes.dropped
          : TimerJournalOutcomes.applied,
      origin: restoringMirror
          ? TimerJournalOrigins.mirror
          : TimerJournalOrigins.app,
      runId: restoredMirrorRunId,
      runRevision: prefs.getInt(_kGlobalMirrorRunRevision),
      elapsedSeconds: activeStartedAt == null
          ? null
          : DateTime.now().difference(activeStartedAt).inSeconds,
    );
    Future.microtask(() async {
      if (restoringMirror) {
        // Yerel izi düşür — ama sunucuya DOKUNMA. Koşunun sahibi başka cihaz
        // olabilir ve orada çalışmaya devam ediyordur; buradan bir stop komutu
        // göndermek onun sayacını haksızca kapatırdı.
        _clearActiveTimer();
        await prefs.setString(TimerForegroundService.fgModeKey, 'idle');
        await TimerForegroundService.discardProjection();
        _journalTransition(
          event: TimerJournalEvents.coldStartRestore,
          reason: TimerJournalReasons.coldStart,
          outcome: TimerJournalOutcomes.stale,
          origin: TimerJournalOrigins.mirror,
          runId: restoredMirrorRunId,
          elapsedSeconds: DateTime.now().difference(activeStartedAt).inSeconds,
        );
        if (_disposed) return;
      }
      // WP-136: soğuk açılışta store'dan türet (resume bekleme).
      await _syncBackgroundTimerState();
      if (_disposed) return;
      // Auth geç gelebilir → pending kuyruk için kısa yeniden deneme.
      // WP-167: Future.delayed dispose'ta iptal edilmiyordu → FakeTimer sızıntısı.
      if (ref.read(authStateProvider).value == null) {
        await _awaitAuthRetryWindow();
        if (!_disposed) await _syncBackgroundTimerState();
      }
      if (_disposed || !state.isRunning) return;
      _publishPresence(
        status: state.phase == TimerPhase.work
            ? PresenceStatus.studying
            : PresenceStatus.onBreak,
        startedAt: state.startedAt,
      );
      _startTick();
      unawaited(_syncTimerSurfaces());
    });
    return initial;
  }

  Future<void> _onAppResumed() async {
    await _sendGlobalTimerHeartbeat();
    await _syncBackgroundTimerState();
  }

  void _onAppHidden() {
    _stopGlobalTimerForegroundRefresh();
    // Android Dart zamanlayicisini askıya almadan hemen önce kirayı yenile.
    // Aynı hide/pause geçişi iki callback üretebilir; in-flight kilidi tek isteğe indirir.
    unawaited(_sendGlobalTimerHeartbeat());
  }

  void _startGlobalTimerForegroundRefresh() {
    if (_disposed) return;
    if (ref.read(globalTimerModeProvider) != GlobalTimerMode.foregroundMirror) {
      return;
    }
    _globalTimerForegroundRefresh?.cancel();
    _globalTimerForegroundRefresh = Timer.periodic(
      ref.read(globalTimerForegroundReconcileIntervalProvider),
      (_) => unawaited(_reconcileGlobalTimerForeground()),
    );
  }

  void _stopGlobalTimerForegroundRefresh() {
    _globalTimerForegroundRefresh?.cancel();
    _globalTimerForegroundRefresh = null;
  }

  /// WP-373: kira tazeleme turu. Snapshot turundan farklı olarak yaşam
  /// döngüsüne **bağlanmaz** — ekran kapalıyken de çalışması gerekir, yoksa
  /// süpürücü koşan sayacı ölü sanıp kapatır ve karşı cihaz durur.
  ///
  /// Koşullar her turda taze okunur (sahip cihaz + çalışan sayaç); boştayken
  /// tur ağa çıkmaz, yalnız iki alan kontrol eder.
  void _startGlobalTimerHeartbeat() {
    if (_disposed) return;
    if (ref.read(globalTimerModeProvider) != GlobalTimerMode.foregroundMirror) {
      return;
    }
    _globalTimerHeartbeat?.cancel();
    _globalTimerHeartbeat = Timer.periodic(kGlobalTimerHeartbeatInterval, (_) {
      unawaited(_sendGlobalTimerHeartbeat());
    });
  }

  Future<void> _sendGlobalTimerHeartbeat() {
    if (_disposed || !state.isRunning || state.isGlobalTimerMirror) {
      return Future<void>.value();
    }
    final active = _globalTimerHeartbeatInFlight;
    if (active != null) return active;
    final operation = ref.read(globalTimerCoordinatorProvider).heartbeat().then(
      (result) async {
        // WP-944: sunucu bu koşuyu artık çalışır görmüyor → başka cihaz
        // durdurdu. Ekran kapalıyken de dakikada bir gelen tek kesin işaret
        // budur; snapshot turu `ownerStop` ile sayacı kapatır.
        if (result == GlobalTimerHeartbeatResult.runNotActive && !_disposed) {
          await _reconcileGlobalTimerForeground();
        }
      },
    );
    _globalTimerHeartbeatInFlight = operation;
    return operation.whenComplete(() {
      if (identical(_globalTimerHeartbeatInFlight, operation)) {
        _globalTimerHeartbeatInFlight = null;
      }
    });
  }

  /// WP-368 (V51-2): başlatma zincirini **sırayla** yürütür ve komut kuyruğunu
  /// beklemeden sunucuya boşaltır.
  ///
  /// İki ayrı arıza buradan kapanır:
  ///
  /// 1. **Yayın hiç olmuyordu.** Kuyruğu boşaltan tek çağrı
  ///    [_syncBackgroundTimerState] idi (soğuk açılış + öne gelme). Yani A
  ///    cihazında başlatılan koşu, uygulama bir kez arka plana atılıp geri
  ///    gelene kadar sunucuya hiç yazılmıyordu. B cihazı açıldığında snapshot
  ///    boş dönüyor → sayaç `00.00.00` kalıyor ve B kendi sayacını
  ///    başlatabiliyordu. İkinci eşzamanlı sayaç ayrı bir hata değil, bunun
  ///    sonucuydu.
  /// 2. **Hesap bağı yarışı.** `bindActiveAccount` ile
  ///    [TimerForegroundService.start] ikisi de `unawaited`'dı. Bind yetişmezse
  ///    native zarfı boş `account_id` ile yazıyor, adapter onu karantinaya
  ///    alıyor ve `flushShadow` (`command.accountId != user.id`) o komutu bir
  ///    daha **asla** göndermiyordu.
  ///
  /// Sunucu tarafında ikinci bir `start` zarfı risk değildir: koşan bir run
  /// varsa `apply_global_timer_command` `adopt_existing` döner, çift run açmaz.
  Future<void> _bindStartAndPublishGlobalTimerCommand({
    required DateTime startedAt,
    required String mode,
    required String phase,
    required int cycle,
    int? targetSeconds,
    String? subjectId,
  }) async {
    try {
      await _timerV2CommandFlushAdapter.bindActiveAccount(
        ref.read(sharedPreferencesProvider),
        ref.read(authStateProvider).value?.id,
      );
    } catch (_) {
      // Bind edilemedi: zarf karantinada kalır ama sayaç yine de başlamalı.
    }
    try {
      await TimerForegroundService.start(
        startedAt: startedAt,
        mode: mode,
        phase: phase,
        cycle: cycle,
        targetSeconds: targetSeconds,
        subjectId: subjectId,
        startOrigin: 'dart_app',
      );
    } catch (_) {
      // Native yazım olmadıysa yayınlanacak zarf da yoktur.
      return;
    }
    await _publishGlobalTimerCommands();
  }

  /// WP-368: durdurma zarfını da beklemeden yayınlar. Aksi halde diğer cihaz
  /// koşuyu durmuş göremiyor ve aynalanmış sayaç orada çalışmaya devam ediyor.
  Future<void> _stopForegroundAndPublishGlobalTimerCommand() async {
    try {
      await TimerForegroundService.stop();
    } catch (_) {
      return;
    }
    await _publishGlobalTimerCommands();
  }

  /// 🔴 WP-613: kalıcı bildirimi/widget'ı **şu anki faza** göre yeniden kurar.
  ///
  /// Native panel yalnız `handleStart`/`handleStop` komutlarında doğar; etiketi
  /// ("Odaklanıyorsun" / mola), kronometre zemini ve düğmeleri o an prefs'ten
  /// okunur ve bir daha tazelenmez (`StudyTimerService.kt` handleStart). Faz
  /// geçişinde Dart'tan hiçbir komut gitmediği için bildirim koşunun **ilk
  /// saniyesinde donuyordu**: pomodoro molasında hâlâ "Odaklanıyorsun" yazıyor,
  /// süreyi ilk çalışma başlangıcından sayıyor ve `rest` fazında doğan
  /// "Çalışmaya dön" düğmesi üretimde HİÇ çıkmıyordu. Uygulama kapalıyken
  /// sayacın tek yüzeyi bu bildirimdir; yani kullanıcı molada olduğunu
  /// göremiyor, molayı bitiremiyor ve yanlış süre görüyordu.
  ///
  /// Native tarafta değişiklik gerekmez: `handleStart` zaten yeni faz/başlangıç
  /// ile store'u yazıp bildirimi baştan kurar. Yeni bir V2 `start` zarfı da
  /// doğmaz — o kol yalnız `mode == "stopwatch" && phase == "work"` iken
  /// çalışır, faz geçişi ise tanımı gereği pomodorodur.
  ///
  /// Ayna koşusu bu yoldan geçmez: ayna daima kronometredir, hedefi yoktur ve
  /// `_startTick` onun için hiç kurulmaz. Yine de açıkça dışarıda tutulur.
  Future<void> _pushRunPhaseToForegroundService() async {
    final startedAt = state.startedAt;
    if (!state.isRunning || startedAt == null || state.isGlobalTimerMirror) {
      return;
    }
    await TimerForegroundService.start(
      startedAt: startedAt,
      mode: state.mode.name,
      phase: state.phase.name,
      cycle: state.cycle,
      targetSeconds: state.phaseTargetSeconds,
      subjectId: state.subjectId,
      liveRunId: state.liveRunId,
      liveRunToken: state.liveRunToken,
      startOrigin: 'dart_app',
    );
  }

  /// Kuyruktaki V2 zarflarını sunucuya yayınlar. Yayın "yangına-at-unut"tur:
  /// ağ/RLS/flag hatası sayaç akışını kesmez, zarf kuyrukta kalır ve sonraki
  /// resume turunda yeniden denenir.
  Future<void> _publishGlobalTimerCommands() async {
    if (_disposed) return;
    try {
      await ref.read(globalTimerCoordinatorProvider).flushShadow();
    } catch (_) {
      // Bilinçli yutma: yayın sayacın çalışmasının ön koşulu değildir.
    }
    // WP-969: periyodik tur 30 sn'ye çıktı; kullanıcının kendi aksiyonundan
    // sonra sunucu gerçeğini bir sonraki turu beklemeden oku.
    await _reconcileGlobalTimerForeground();
  }

  /// WP-245 (D1): boş/whitespace token'ı `null` sayar. Native FGS, verified
  /// koşusu OLMAYAN her başlatmayı prefs'e `""` ile yazar (`StudyTimerService`
  /// handleStart `.orEmpty()` + `TimerStateStore.writeRunning`). Dart bu `""`'ı
  /// gerçek verified token sanırsa `stop()` `finalizeLiveRun("")` çağırıp RPC
  /// exception'ı ile kilitleniyor → `_finish()` hiç çalışmıyordu (sayaç durmaz,
  /// oturum yazılmaz). Bu tek nokta, token okunan HER yerde `""`'ı nötrler.
  static String? _normalizeRunToken(String? raw) =>
      (raw == null || raw.isEmpty) ? null : raw;

  /// Arka plandaki (FGS) durum ile ana isolate'i uzlaştırır: önce app-kapalı
  /// Durdur/Başlat toggle'ının etkilerini ([_reconcileBackgroundTimer]), sonra
  /// widget'ın tek-atımlık başlat/durdur komutunu ([_processPendingExternalCommand])
  /// işler. Hem soğuk açılışta hem onResume/onTaskData'da çağrılır.
  Future<void> _syncBackgroundTimerState({TimerSyncSignal? signal}) async {
    if (_disposed) return;
    // WP-243: zaman-penceresi bastırması KALDIRILDI. Echo'lar artık içerik
    // temelli kapanır: Dart-origin başlatmanın echo'su startedAt eşleştiği için
    // zaten idempotenttir (aşağıda stateNeedsNativeUpdate=false); durdurmanın
    // echo'su [_stoppedStartedAtMs] ile ayırt edilir. Böylece gerçek
    // bildirim/widget aksiyonları bir daha asla yanlışlıkla yutulmaz.
    await _reconcileBackgroundTimer();
    if (_disposed) return;
    await _processPendingExternalCommand();
    if (_disposed) return;
    // WP-342: yalnız rollout açıldığında V2 envelope shadow RPC'ye gider.
    // Bu çağrı legacy timer durumunu veya native action akışını değiştirmez.
    await ref.read(globalTimerCoordinatorProvider).flushShadow();
    if (_disposed) return;
    await _reconcileGlobalTimerForeground(signal: signal);
    await TimerSyncSignal.clear();
  }

  /// Tek bir auth'lu snapshot sonucunu uygular. FCM, lifecycle ve foreground
  /// poll aynı anda gelirse yalnız bir tur çalışır; gecikmiş bir FCM payload'ı
  /// uygulanmaz, her zaman sunucunun güncel snapshot'ı okunur.
  Future<void> _reconcileGlobalTimerForeground({TimerSyncSignal? signal}) {
    if (_disposed) return Future<void>.value();
    final current = _globalTimerReconcileInFlight;
    if (current != null) return current;
    final future = _reconcileGlobalTimerForegroundImpl(signal: signal);
    _globalTimerReconcileInFlight = future;
    return future.whenComplete(() => _globalTimerReconcileInFlight = null);
  }

  Future<void> _reconcileGlobalTimerForegroundImpl({
    TimerSyncSignal? signal,
  }) async {
    final coordinator = ref.read(globalTimerCoordinatorProvider);
    final directive = await coordinator.reconcileForeground(
      localRunning: state.isRunning,
      localIsMirror: state.isGlobalTimerMirror,
      localMirrorRunId: state.globalTimerRunId,
    );
    if (_disposed || directive == null) return;
    if (signal != null && await _applyRemoteMirrorStop(signal, directive)) {
      return;
    }
    await _applyGlobalTimerForegroundDirective(directive);
  }

  /// WP-379: FCM yalnız snapshot tetikleyicisidir; durdurma kararını snapshot
  /// doğrular. Sinyalin run kimliği, yeni/yerel bir koşuyu yanlışlıkla kapatmamak
  /// için bu cihazın sunucudan onay almış V2 kimliğiyle eşleşmelidir.
  Future<bool> _applyRemoteMirrorStop(
    TimerSyncSignal signal,
    GlobalTimerForegroundDirective directive,
  ) async {
    if (directive.snapshot.run != null ||
        !state.isRunning ||
        state.isGlobalTimerMirror) {
      // WP-430 / V56-S03: hızlı sinyal yolu burada AYNA cihazı bilerek dışarıda
      // bırakır (`state.isGlobalTimerMirror`). Ayna, uzak durdurmayı yalnız
      // yaşam döngüsüne bağlı snapshot turundan öğrenebilir; cihaz uyurken o tur
      // ölüdür. Bu satır o boşluğun ölçülebilir izidir.
      _journalTransition(
        event: TimerJournalEvents.syncSignal,
        reason: TimerJournalReasons.remoteSignal,
        outcome: TimerJournalOutcomes.deferred,
        origin: state.isGlobalTimerMirror
            ? TimerJournalOrigins.mirror
            : TimerJournalOrigins.app,
        runId: signal.runId,
        runRevision: signal.runRevision,
        stateVersion: signal.stateVersion,
        elapsedSeconds: _visibleElapsedSeconds,
      );
      return false;
    }
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.reload();
    if (prefs.getString(TimerV2CommandEnvelope.runIdKey) != signal.runId) {
      // Sinyalin koşu kimliği bu cihazın onaylı kimliğiyle eşleşmiyor: sinyal
      // uygulanmaz. Ayna cihazda bu anahtar HİÇ yazılmadığı için burası her
      // zaman `dropped` döner (V56-S01'in ikinci yüzü).
      _journalTransition(
        event: TimerJournalEvents.syncSignal,
        reason: TimerJournalReasons.remoteSignal,
        outcome: TimerJournalOutcomes.dropped,
        runId: signal.runId,
        runRevision: signal.runRevision,
        stateVersion: signal.stateVersion,
        elapsedSeconds: _visibleElapsedSeconds,
      );
      return false;
    }
    _journalTransition(
      event: TimerJournalEvents.syncSignal,
      reason: TimerJournalReasons.remoteSignal,
      outcome: TimerJournalOutcomes.applied,
      runId: signal.runId,
      runRevision: signal.runRevision,
      stateVersion: signal.stateVersion,
      elapsedSeconds: _visibleElapsedSeconds,
    );
    await _finishRemotelyStoppedOwnRun(
      directive,
      runId: signal.runId,
      runRevision: signal.runRevision,
    );
    return true;
  }

  /// WP-944: başka cihazın durdurduğu, bu cihaza ait koşuyu kapatır.
  ///
  /// İki eski kusur birlikte kapanır:
  ///  * Sayaç ancak FCM sinyali gelirse duruyordu (tablette çoğu zaman gelmez).
  ///  * Durunca oturum HİÇ yazılmıyordu: ayna cihaz yazmaz, sahip cihaz
  ///    `_finish` → STOP_SILENT ile sessiz kapanırdı. Kullanıcı tableti
  ///    bildirimden elle durdurunca da gerçek 4 dk yerine 88 dk yazılıyordu.
  ///
  /// Oturumun sonu: şimdi, ama en fazla son canlılık kanıtı + bir heartbeat
  /// aralığı. Kanıt yoksa başlangıç + bir aralık. Sahte süre yazılmaz.
  Future<void> _finishRemotelyStoppedOwnRun(
    GlobalTimerForegroundDirective directive, {
    required String? runId,
    int? runRevision,
  }) async {
    final prefs = ref.read(sharedPreferencesProvider);
    final startedAt = state.startedAt;
    final subjectId = state.subjectId;
    final wasWork = state.phase == TimerPhase.work;
    final aliveAt = GlobalTimerCoordinator.lastAliveAt(prefs, runId);
    // `_finish()` native stop'a da gider. Bu koşu sunucuda zaten durduğu için
    // kimliği önce kaldırırız; aksi halde ikinci, zehirli bir stop zarfı doğar.
    await prefs.remove(TimerV2CommandEnvelope.runIdKey);
    await prefs.remove(TimerV2CommandEnvelope.runRevisionKey);
    await prefs.remove(GlobalTimerCoordinator.lastAliveKey);
    if (_disposed ||
        _stopInFlight ||
        !state.isRunning ||
        state.isGlobalTimerMirror ||
        state.startedAt != startedAt) {
      return;
    }
    _stopInFlight = true;
    try {
      if (wasWork && startedAt != null) {
        final cap = (aliveAt ?? startedAt).add(kGlobalTimerHeartbeatInterval);
        final now = DateTime.now();
        final end = cap.isBefore(now) ? cap : now;
        if (end.isAfter(startedAt)) {
          await _recordSession(startedAt, end, subjectId);
        }
      }
    } catch (_) {
      // Oturum yazılamasa da sayaç DURMALI (WP-246 D4 ile aynı kural).
    } finally {
      _stopInFlight = false;
      if (!_disposed && state.isRunning && state.startedAt == startedAt) {
        _finish(
          globalTimerStoppedRemotelyAt: directive.snapshot.serverTime.toLocal(),
        );
      }
    }
    await ref
        .read(globalTimerCoordinatorProvider)
        .acknowledgeForeground(
          directive,
          status: 'native_applied',
          runId: runId,
          runRevision: runRevision,
        );
  }

  Future<void> _applyGlobalTimerForegroundDirective(
    GlobalTimerForegroundDirective directive,
  ) async {
    final coordinator = ref.read(globalTimerCoordinatorProvider);
    final run = directive.snapshot.run;
    try {
      switch (directive.kind) {
        case GlobalTimerForegroundDirectiveKind.mirrorStart:
          final remoteStartedAt = run?.effectiveStartedAt;
          if (run == null || remoteStartedAt == null || state.isRunning) {
            await coordinator.acknowledgeForeground(
              directive,
              status: 'deferred',
            );
            return;
          }
          state = state.copyWith(
            isRunning: true,
            isStopping: false,
            startedAt: remoteStartedAt,
            // WP-431: ayna koşusu tanımı gereği global bir STOPWATCH koşusudur.
            // Yerel mod (ör. countdown) korunursa native `handleStop`'un eski
            // `mode == "stopwatch"` kapısı durdurma zarfını sessizce düşürürdü.
            mode: TimerMode.stopwatch,
            phase: TimerPhase.work,
            cycle: 1,
            accumulatedSeconds: 0,
            lastUpdatedAt: DateTime.now(),
            clearLiveRun: true,
            isGlobalTimerMirror: true,
            globalTimerRunId: run.id,
            globalTimerRunRevision: run.revision,
            verification: TimerVerification.statisticsOnly,
            clearSettling: true,
          );
          _persistActiveTimer();
          // 🔴 WP-431 (K1) — V56-S01'in kök nedeni buydu. Ayna cihaz koşuyu
          // GÖSTERİYOR ama sunucunun verdiği kimlik biletini hiç almıyordu;
          // native durdurma zarfı `timer_v2_run_id` olmadan kurulamıyor ve
          // bildirim/widget Durdur'u sessizce düşüyordu. Kimlik artık ayna
          // cihazda da kanonik anahtara yazılır.
          await _persistMirrorRunIdentity(run);
          await TimerForegroundService.start(
            startedAt: remoteStartedAt,
            mode: state.mode.name,
            phase: state.phase.name,
            cycle: state.cycle,
            targetSeconds: state.phaseTargetSeconds,
            startOrigin: 'global_timer_mirror',
          );
          _startTick();
          unawaited(_syncTimerSurfaces());
          // WP-430 / V56-S02+S04: bu cihazda **kullanıcı** başlatmadı; uzak koşu
          // projeksiyon olarak açıldı. `queue_age_ms`, uzak başlangıcın kaç ms
          // önce olduğunu verir: bayat bir koşunun aynalanması hayalet sürenin
          // doğduğu andır.
          _journalTransition(
            event: TimerJournalEvents.mirrorAdopted,
            reason: TimerJournalReasons.remoteSnapshot,
            outcome: TimerJournalOutcomes.applied,
            origin: TimerJournalOrigins.mirror,
            runId: run.id,
            runRevision: run.revision,
            stateVersion: directive.snapshot.stateVersion,
            queueAgeMs: DateTime.now()
                .difference(remoteStartedAt)
                .inMilliseconds,
          );
          await coordinator.acknowledgeForeground(
            directive,
            status: 'native_applied',
            runId: run.id,
            runRevision: run.revision,
          );
        case GlobalTimerForegroundDirectiveKind.mirrorStop:
          if (!state.isRunning || !state.isGlobalTimerMirror) {
            await coordinator.acknowledgeForeground(
              directive,
              status: 'deferred',
            );
            return;
          }
          _finish();
          await coordinator.acknowledgeForeground(
            directive,
            status: 'native_applied',
          );
        case GlobalTimerForegroundDirectiveKind.needsReconcile:
          // WP-431 (K2 · V56-S04): sunucu `running` diyor ama koşu güvenle
          // gösterilemiyor (kira dolmuş ya da yaş sınırı aşılmış). Bu cihaz
          // canlı sayaç AÇMAZ — hayalet süre tam olarak burada doğuyordu.
          _journalTransition(
            event: TimerJournalEvents.mirrorAdopted,
            reason: TimerJournalReasons.remoteSnapshot,
            outcome: TimerJournalOutcomes.stale,
            origin: TimerJournalOrigins.mirror,
            runId: run?.id,
            runRevision: run?.revision,
            stateVersion: directive.snapshot.stateVersion,
          );
          await coordinator.acknowledgeForeground(
            directive,
            status: 'deferred',
            runId: run?.id,
            runRevision: run?.revision,
            errorCode: 'needs_reconcile',
          );
        case GlobalTimerForegroundDirectiveKind.staleOwnRunCleanup:
          // WP-491: bu koşunun sahibi BU cihaz — dünkü Durdur sunucuya
          // ulaşmamış (bkz. `docs/qa/V58-GHOST-RUN-DIAGNOSIS.md`). Başka
          // cihaz yok; canlı sayaç hiç açılmadan, kullanıcıya yanlış "diğer
          // cihaz" diyaloğu gösterilmeden koşu doğrudan sunucuda kapatılır.
          // Hayalet süreden oturum YAZILMAZ (mutlak kural korunur).
          if (run == null) {
            await coordinator.acknowledgeForeground(
              directive,
              status: 'deferred',
            );
            return;
          }
          _journalTransition(
            event: TimerJournalEvents.mirrorAdopted,
            reason: TimerJournalReasons.remoteSnapshot,
            outcome: TimerJournalOutcomes.ghostNoSession,
            origin: TimerJournalOrigins.recovery,
            runId: run.id,
            runRevision: run.revision,
            stateVersion: directive.snapshot.stateVersion,
            queueAgeMs: run.effectiveStartedAt == null
                ? null
                : DateTime.now()
                      .difference(run.effectiveStartedAt!)
                      .inMilliseconds,
          );
          await coordinator.stopMirroredRun(
            runId: run.id,
            expectedRunRevision: run.revision,
          );
          await coordinator.acknowledgeForeground(
            directive,
            status: 'native_applied',
            runId: run.id,
            runRevision: run.revision,
          );
        case GlobalTimerForegroundDirectiveKind.ownerStop:
          // WP-944: "tabletten başlat, telefondan durdur → tablet akmaya devam
          // ediyor". Başka cihaz bu cihazın koşusunu durdurdu; FCM sinyali
          // gelmese de snapshot turu sayacı kapatır (sinyal yoluyla aynı iş).
          if (!state.isRunning || state.isGlobalTimerMirror || _stopInFlight) {
            await coordinator.acknowledgeForeground(
              directive,
              status: 'deferred',
            );
            return;
          }
          final stoppedRunId = ref
              .read(sharedPreferencesProvider)
              .getString(TimerV2CommandEnvelope.runIdKey);
          _journalTransition(
            event: TimerJournalEvents.syncSignal,
            reason: TimerJournalReasons.remoteSnapshot,
            outcome: TimerJournalOutcomes.applied,
            runId: stoppedRunId,
            stateVersion: directive.snapshot.stateVersion,
            elapsedSeconds: _visibleElapsedSeconds,
          );
          await _finishRemotelyStoppedOwnRun(directive, runId: stoppedRunId);
        case GlobalTimerForegroundDirectiveKind.deferred:
          await coordinator.acknowledgeForeground(
            directive,
            status: 'deferred',
            runId: run?.id,
            runRevision: run?.revision,
          );
      }
    } catch (_) {
      _journalTransition(
        event: TimerJournalEvents.snapshotReconciled,
        reason: TimerJournalReasons.remoteSnapshot,
        outcome: TimerJournalOutcomes.failed,
        runId: run?.id,
        runRevision: run?.revision,
        stateVersion: directive.snapshot.stateVersion,
      );
      await coordinator
          .acknowledgeForeground(
            directive,
            status: 'failed',
            errorCode: 'apply_failed',
          )
          .catchError((_) {});
    }
  }

  /// WP-241/243: eşzamanlı reconcile çağrılarını tek çalışmaya birleştirir.
  /// Çalışırken gelen ek broadcast'ler [_reconcileAgainRequested] ile
  /// işaretlenir ve mevcut tur bitince prefs TAZE okunarak bir tur daha
  /// çalıştırılır — son durumu asla düşürmez (WP-241 coalescing'in stale
  /// sonucu döndürme kusuru giderildi).
  Future<void> _reconcileBackgroundTimer() {
    if (_disposed) return Future<void>.value();
    final existing = _reconcileInFlight;
    if (existing != null) {
      _reconcileAgainRequested = true;
      return existing;
    }
    final future = _runReconcileLoop();
    _reconcileInFlight = future;
    return future;
  }

  Future<void> _runReconcileLoop() async {
    try {
      do {
        _reconcileAgainRequested = false;
        await _reconcileBackgroundTimerImpl();
        if (_disposed) return;
      } while (_reconcileAgainRequested && !_disposed);
    } finally {
      _reconcileInFlight = null;
    }
  }

  /// FGS bildiriminden gelen app-kapalı Durdur↔Başlat toggle'ını uzlaştırır:
  /// (1) Durdur ile üretilmiş tamamlanmış çalışma aralıklarını oturum olarak
  /// kaydeder; (2) FGS moduna göre sayacın çalışır/durur durumunu düzeltir.
  /// Server-authoritative kayıt korunur — arka plan yalnız aralık verisini
  /// kuyruğa yazar, gerçek oturum yazımı burada (kimlik doğrulamalı) yapılır.
  Future<void> _reconcileBackgroundTimerImpl() async {
    if (_disposed) return;
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.reload();
    if (_disposed) return;
    final authenticatedUser = ref.read(authStateProvider).value;
    await _timerV2CommandFlushAdapter.bindActiveAccount(
      prefs,
      authenticatedUser?.id,
    );
    if (_disposed) return;

    // WP-250: native taraf ZATEN idle ise (app-kapalı Durdur), bu tur kesinlikle
    // `_finish()` ile bitecek. Aşağıdaki kuyruk kaydı ağ bekler; o sırada ekranın
    // canlı süreyi saymaya devam etmesi, arka planda geçen ölü zamanı da toplama
    // ekliyordu. Bayrağı ŞİMDİ kaldır: canlı katkı anında 0 olur.
    // DİKKAT: bu bayrak reconcile'ın TAMAMINDA değil, yalnız bu koşulda kalkar.
    // Reconcile uygulama önplandayken her Başlat/Durdur broadcast'inde de çalışır;
    // koşulsuz kaldırılırsa yeni başlamış sayaç 0 saniye görünür (regresyon).
    final nativeIdleAtEntry =
        !((prefs.getString(_kActiveStartedAt)?.isNotEmpty ?? false) ||
            (prefs.getInt(_kActiveStartedAtMs) ?? 0) > 0);
    if (state.isRunning && nativeIdleAtEntry) {
      // Kuyruk kaydı `recorded`'ı zaten güncelleyecek → settling'e gerek yok.
      // Not: state.isStopping == true olsa bile (kullanıcı panikle Durdur'a basmışsa)
      // canlı süre ölü zaman içerir, bu yüzden settling yinede silinmelidir.
      state = state.copyWith(isStopping: true, clearSettling: true);
    }

    // 1. App-kapalı Durdur'ların ürettiği tamamlanmış aralıkları oturum yaz.
    // Kimlik henüz hazır değilse kuyruğu KORU (clear yarışı yok — WP-136).
    //
    // WP-251: eskiden "hepsi başarılıysa anahtarı komple sil" mantığı vardı ve
    // iki kusur üretiyordu: (a) tek kayıt hata alınca BAŞARILI olanlar da
    // kuyrukta kalıp sonraki açılışta tekrar yazılıyordu → DB'de çift oturum
    // (hata kalıcıysa her açılışta bir kopya daha); (b) toptan silme, biz ağ
    // beklerken native'in eklediği YENİ aralığı da siliyordu → oturum kaybı.
    // Artık yalnız işlenen kayıtlar, kalıcı kimlikleriyle kuyruktan düşürülür.
    final raw = prefs.getString(TimerForegroundService.pendingIntervalsKey);
    if (raw != null && authenticatedUser != null) {
      final processedKeys = <String>{};
      var queueBroken = false;
      try {
        final decoded = jsonDecode(raw);
        if (decoded is! List) {
          queueBroken = true;
        } else {
          for (final entry in decoded) {
            if (_disposed) return;
            if (entry is! Map) continue;
            final key = _pendingEntryKey(entry);
            final v2Disposition = _timerV2CommandFlushAdapter.inspect(
              entry,
              authenticatedAccountId: authenticatedUser.id,
            );
            switch (v2Disposition) {
              case TimerV2CommandDisposition.discard:
                // Bozuk V2 kaydı legacy interval olarak yorumlanmaz; aksi halde
                // eksik alanlı komut sonsuza kadar kuyruğu tıkayabilir.
                processedKeys.add(key);
                break;
              case TimerV2CommandDisposition.quarantine:
                // Hesabı belirsiz/uyuşmayan envelope saklanır. Server apply
                // gelmeden önce başka hesaba gönderme veya sessiz silme yoktur.
                break;
              case TimerV2CommandDisposition.deferred:
                // WP-340 shadow mod: Delivery C RPC'si gelene kadar V2 komutu
                // yalnız doğrulanır ve kuyrukta kalır.
                break;
              case TimerV2CommandDisposition.notV2:
                break;
            }
            if (v2Disposition != TimerV2CommandDisposition.notV2) continue;
            final runToken = entry['runToken']?.toString();
            final action = entry['action']?.toString();

            // (a) Verified komut kayıtları (pause/resume/finalize).
            if (runToken != null && runToken.isNotEmpty && action != null) {
              try {
                final repo = ref.read(studyRepositoryProvider);
                switch (action) {
                  case 'pause':
                    await repo.pauseLiveRun(runToken);
                  case 'resume':
                    await repo.resumeLiveRun(runToken);
                  case 'finalize':
                    await _finalizeVerifiedRun(runToken);
                  default:
                    throw const FormatException('unknown verified command');
                }
                processedKeys.add(key);
              } on FormatException {
                // Tanınmayan komut sonsuza kadar kuyruğu tıkamasın.
                processedKeys.add(key);
              } catch (_) {
                // Ağ/sunucu hatası → kuyrukta kalsın, sonra tekrar denenir.
              }
              continue;
            }

            // (b) Tamamlanmış çalışma aralıkları.
            final start = DateTime.tryParse(entry['start']?.toString() ?? '');
            final end = DateTime.tryParse(entry['end']?.toString() ?? '');
            final subjectRaw = entry['subject']?.toString();
            final subject = (subjectRaw == null || subjectRaw.isEmpty)
                ? null
                : subjectRaw;
            if (start == null || end == null || !end.isAfter(start)) {
              // Anlamsız kayıt: düş, yoksa kuyruk sonsuza kadar tıkanır.
              processedKeys.add(key);
              continue;
            }
            try {
              final rawId = entry['id']?.toString();
              await _recordSession(
                start,
                end,
                subject,
                sessionId: (rawId != null && rawId.isNotEmpty) ? rawId : null,
              );
              // Oturum yazıldı → kuyruktan düşer. Telemetri hatası bunu geri
              // almamalı (yoksa aynı oturum tekrar tekrar denenir).
              processedKeys.add(key);
              try {
                final origin = entry['origin']?.toString();
                final build = await _clientBuildNumber();
                await ref
                    .read(studyRepositoryProvider)
                    .recordVerifiedSessionRollout(
                      platform: _rolloutPlatform,
                      clientBuild: build,
                      capability: true,
                      origin: origin == 'native_widget'
                          ? LiveStartOrigin.nativeWidget
                          : LiveStartOrigin.nativeNotification,
                      outcome: LiveRolloutOutcome.unverifiedFallback,
                    );
              } catch (_) {
                // Telemetri best-effort; oturum zaten yazıldı.
              }
            } catch (_) {
              // Kayıt başarısız → kuyrukta kalsın.
            }
          }
        }
      } catch (_) {
        queueBroken = true;
      }
      if (queueBroken) {
        await prefs.remove(TimerForegroundService.pendingIntervalsKey);
      } else if (processedKeys.isNotEmpty) {
        await _dropProcessedPendingEntries(processedKeys);
      }
    }
    if (_disposed) return;
    // Pending yazımı sonrası store'u yeniden oku (SSOT).
    await prefs.reload();
    if (_disposed) return;

    // 2. SSOT: started_at(_ms) + fg_mode → Dart state türet.
    // WP-135 sonrası native yazımlar commit; yine de keys önceliklidir.
    final hasActiveStart =
        (prefs.getString(_kActiveStartedAt)?.isNotEmpty ?? false) ||
        (prefs.getInt(_kActiveStartedAtMs) ?? 0) > 0;
    final fgModeRaw = prefs.getString(TimerForegroundService.fgModeKey);
    final fgMode = fgModeRaw ?? (hasActiveStart ? 'running' : 'idle');

    if (fgMode == 'idle' || !hasActiveStart) {
      if (state.isRunning && !hasActiveStart) {
        // Gerçek app-kapalı Durdur: native started_at sildi, Dart hâlâ running.
        _journalTransition(
          event: TimerJournalEvents.nativeReconciled,
          reason: TimerJournalReasons.nativeStoreIdle,
          outcome: TimerJournalOutcomes.applied,
          origin: state.isGlobalTimerMirror
              ? TimerJournalOrigins.mirror
              : TimerJournalOrigins.notification,
          runId: state.globalTimerRunId,
          elapsedSeconds: _visibleElapsedSeconds,
        );
        _finish();
      } else if (state.isRunning && hasActiveStart && fgMode == 'idle') {
        // Nadir tutarsızlık: start keys var ama fg idle — native'i yeniden it.
        // WP-250: sayaç YAŞAMAYA DEVAM ediyor → erken kaldırılmış olabilecek
        // durdurma bayrağını geri al, yoksa canlı süre 0'da kilitli kalır.
        if (state.isStopping) {
          state = state.copyWith(isStopping: false);
        }
        final started = state.startedAt;
        if (started != null) {
          unawaited(
            TimerForegroundService.start(
              startedAt: started,
              mode: state.mode.name,
              phase: state.phase.name,
              cycle: state.cycle,
              targetSeconds: state.phaseTargetSeconds,
              subjectId: state.subjectId,
              liveRunId: state.liveRunId,
              liveRunToken: state.liveRunToken,
              startOrigin: prefs.getString(_kActiveStartOrigin) ?? 'dart_app',
            ),
          );
        }
      }
      return;
    }

    // running + hasActiveStart: store'dan UI/presence/widget hizala.
    final ms = prefs.getInt(_kActiveStartedAtMs) ?? 0;
    final fgStart =
        DateTime.tryParse(prefs.getString(_kActiveStartedAt) ?? '') ??
        (ms > 0 ? DateTime.fromMillisecondsSinceEpoch(ms) : null);
    // WP-243: içerik-temelli echo bastırma. Dart bu çalışmayı zaten durdurduysa
    // (aynı startedAt-ms), bu prefs okuması native `writeIdle` diske düşmeden
    // gelen GEÇ echo'dur → yeniden benimseme (durdurmayı geri alma). Native
    // durdurma zaten yolda; sıradaki tur/broadcast idle okuyup no-op olur.
    final fgStartMs = fgStart?.millisecondsSinceEpoch;
    if (!state.isRunning &&
        _stoppedStartedAtMs != null &&
        fgStartMs == _stoppedStartedAtMs) {
      return;
    }
    final fgPhase = TimerPhase.values.firstWhere(
      (phase) => phase.name == prefs.getString(_kActivePhase),
      orElse: () => TimerPhase.work,
    );
    final fgCycle = (prefs.getInt(_kActiveCycle) ?? 1)
        .clamp(kMinPomodoroCycles, kMaxPomodoroCycles)
        .toInt();
    final fgModeName = prefs.getString(_kActiveMode);
    // WP-245 (D1): native "" token'ını gerçek verified sanma → stop() kilitlenir.
    final fgLiveRunId = _normalizeRunToken(prefs.getString(_kActiveLiveRunId));
    final fgLiveRunToken = _normalizeRunToken(
      prefs.getString(_kActiveLiveRunToken),
    );
    final fgTimerMode = TimerMode.values.firstWhere(
      (m) => m.name == fgModeName,
      orElse: () => state.mode,
    );
    // WP-247 (D3): startedAt'i SSOT granülerliğinde (ms) karşılaştır. Dart
    // `startedAt`'i mikrosaniyeli tutar; native ISO'yu milisaniyeden üretir
    // (`TimerStateStore.writeRunning`). Ham `!=` her in-app start echo'sunda
    // µs farkı yüzünden true dönüp gereksiz adoption tetikliyordu — bu, D1
    // token zehirinin taşıyıcısıydı. ms eşitliği echo'yu gerçek no-op yapar.
    final stateNeedsNativeUpdate =
        !state.isRunning ||
        state.startedAt?.millisecondsSinceEpoch !=
            fgStart?.millisecondsSinceEpoch ||
        state.phase != fgPhase ||
        state.cycle != fgCycle ||
        state.mode != fgTimerMode;
    if (fgStart != null && stateNeedsNativeUpdate) {
      state = state.copyWith(
        isRunning: true,
        // WP-250: native'den çalışan bir koşu benimsendi → durdurma bayrağı düşer.
        isStopping: false,
        startedAt: fgStart,
        phase: fgPhase,
        cycle: fgCycle,
        mode: fgTimerMode,
        accumulatedSeconds: 0,
        lastUpdatedAt: DateTime.now(),
        liveRunId: fgLiveRunId,
        liveRunToken: fgLiveRunToken,
        clearLiveRun: fgLiveRunToken == null,
        verification: fgLiveRunToken == null
            ? TimerVerification.statisticsOnly
            : TimerVerification.verified,
      );
      _persistActiveTimer();
      // WP-430 / V56-S02: Dart, native SSOT'tan çalışan bir koşuyu BENİMSEDİ.
      // Kullanıcı bu cihazda başlatmayı hatırlamıyorsa fail burada görünür:
      // `queue_age_ms`, benimsenen başlangıcın kaç ms geçmişte olduğunu verir.
      _journalTransition(
        event: TimerJournalEvents.nativeReconciled,
        reason: TimerJournalReasons.nativeStoreRunning,
        outcome: TimerJournalOutcomes.applied,
        origin: TimerJournalOrigins.unknown,
        queueAgeMs: DateTime.now().difference(fgStart).inMilliseconds,
        elapsedSeconds: DateTime.now().difference(fgStart).inSeconds,
      );
      _publishPresence(
        status: fgPhase == TimerPhase.work
            ? PresenceStatus.studying
            : PresenceStatus.onBreak,
        startedAt: fgStart,
      );
      _startTick();
      unawaited(_syncTimerSurfaces());
    }
  }

  /// WP-251: kuyruk kaydının kalıcı kimliği. Native artık her kayda `id` yazar;
  /// eski sürümlerden kalmış id'siz kayıtlar için içerikten türetilen anahtar
  /// kullanılır (aynı kaydı iki kez işlememek için yeterli).
  static String _pendingEntryKey(Map<dynamic, dynamic> entry) {
    final id = entry['id']?.toString();
    if (id != null && id.isNotEmpty) return 'id:$id';
    return 'legacy:${entry['action']}|${entry['runToken']}|'
        '${entry['start']}|${entry['end']}|${entry['subject']}';
  }

  /// İşlenen kayıtları kuyruktan düşürür (WP-251).
  ///
  /// Kuyruk TAZE okunur: biz ağ beklerken native yeni bir aralık eklemiş
  /// olabilir. Eski davranış (anahtarı komple silme) o aralığı da siliyordu →
  /// kullanıcının çalışması kayboluyordu.
  Future<void> _dropProcessedPendingEntries(Set<String> processedKeys) async {
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.reload();
    final raw = prefs.getString(TimerForegroundService.pendingIntervalsKey);
    if (raw == null) return;
    List<dynamic> decoded;
    try {
      final parsed = jsonDecode(raw);
      if (parsed is! List) {
        await prefs.remove(TimerForegroundService.pendingIntervalsKey);
        return;
      }
      decoded = parsed;
    } catch (_) {
      await prefs.remove(TimerForegroundService.pendingIntervalsKey);
      return;
    }
    final remaining = [
      for (final entry in decoded)
        if (entry is! Map || !processedKeys.contains(_pendingEntryKey(entry)))
          entry,
    ];
    if (remaining.isEmpty) {
      await prefs.remove(TimerForegroundService.pendingIntervalsKey);
    } else {
      await prefs.setString(
        TimerForegroundService.pendingIntervalsKey,
        jsonEncode(remaining),
      );
    }
  }

  /// Bildirim/widget aksiyonunun [SharedPreferences]'e yazdığı bekleyen
  /// Durdur/Başlat komutunu işler. Hem uygulama öne gelince (onResume) hem de
  /// soğuk açılışta ([build] içindeki microtask) çağrılır; komut tek seferliktir
  /// (işlenince temizlenir).
  Future<void> _processPendingExternalCommand() async {
    if (_disposed) return;
    final store = ref.read(timerExternalCommandStoreProvider);
    await store.reload();
    if (_disposed) return;
    final pending = store.pendingCommand;
    if (pending == null || pending.sequence < state.commandSeq) return;
    // Komutu önce tüket: stop() kayıt/senkron beklerken aynı komut tekrar
    // işlenmez ve soğuk açılış kuyruğu deterministik kalır.
    await store.clearCommand();

    state = state.copyWith(commandSeq: pending.sequence);
    // WP-430: dış komutun **yaşı** ve sonucu kaydedilir.
    //
    // 🔴 Tanı bulgusu (V56-S02): `pending.at` bugün HİÇBİR üretici tarafından
    // yazılmıyor (`timerNotificationBackgroundHandler` ve
    // `TimerExternalCommandStore.setCommand` yalnız `command` + `sequence`
    // yazar). Yani komutun yaşı bilinmiyor: aylar önce kuyruğa düşmüş bir
    // `start` bile soğuk açılışta yeni bir koşu doğurabilir. Yaş alanı
    // `queue_age_ms` olarak kaydedilir; `unknown` çıkması kusurun kanıtıdır.
    final commandAge = pending.at == null
        ? null
        : DateTime.now().difference(pending.at!).inMilliseconds;
    final willApply =
        (pending.command == 'start' && !state.isRunning) ||
        (pending.command == 'stop' && state.isRunning);
    _journalTransition(
      event: TimerJournalEvents.externalCommand,
      reason: TimerJournalReasons.externalCommandQueue,
      outcome: willApply
          ? TimerJournalOutcomes.applied
          : TimerJournalOutcomes.dropped,
      origin: TimerJournalOrigins.notification,
      queueAgeMs: commandAge,
      elapsedSeconds: _visibleElapsedSeconds,
    );
    if (pending.command == 'start' && !state.isRunning) {
      // WP-598: bu Başlat bildirimden/widget'tan geldi ve uygulama kapalıyken
      // basıldı. Kaza korkuluğu burada REDDEDİLMEZ: ekranda gösterilecek bir
      // açıklama yok, reddetmek sessiz yutma olurdu (düzeltmenin kendisi bir
      // sessiz yutma üretemez).
      start(
        guardAccidentalRestart: false,
        trigger: TimerJournalTriggers.externalCommandQueue,
      );
    } else if (pending.command == 'stop' && state.isRunning) {
      // App-kapalı basılan Durdur'da gerçek durdurma anını (pending.at) kullan.
      await stop(
        at: pending.at,
        trigger: TimerJournalTriggers.externalCommandQueue,
      );
    }
  }

  /// Aktif dersi seçer (yalnızca sayaç dururken; null → derssiz).
  void selectSubject(String? subjectId) {
    if (state.isRunning) return;
    state = state.copyWith(
      subjectId: subjectId,
      clearSubject: subjectId == null,
    );
    final userId = ref.read(authStateProvider).value?.id;
    if (userId == null) return;
    unawaited(
      ref
          .read(sharedPreferencesProvider)
          .setString(
            _selectedStudySubjectKey(userId),
            subjectId ?? _kGeneralStudySubject,
          ),
    );
  }

  static String _selectedStudySubjectKey(String userId) =>
      '$_kSelectedStudySubjectPrefix$userId';

  /// Yerel tercih yalnız aynı hesabın ders listesinden doğrulanarak uygulanır.
  /// `_kActiveSubject` aktif koşunun snapshot'ıdır; burada okunmaz ya da
  /// yazılmaz. Böylece başka cihazın global ayna koşusu da yerel seçimle
  /// değiştirilemez.
  Future<void> _restoreSelectedStudySubject(List<Subject> subjects) async {
    if (_disposed || state.isRunning) return;
    final userId = ref.read(authStateProvider).value?.id;
    if (userId == null) return;
    final prefs = ref.read(sharedPreferencesProvider);
    final preference = prefs.getString(_selectedStudySubjectKey(userId));
    if (_disposed || ref.read(authStateProvider).value?.id != userId) return;

    if (preference == null || preference == _kGeneralStudySubject) {
      if (state.subjectId != null) {
        state = state.copyWith(clearSubject: true);
      }
      return;
    }
    if (subjects.any((subject) => subject.id == preference)) {
      if (state.subjectId != preference) {
        state = state.copyWith(subjectId: preference);
      }
      return;
    }

    // Silinmiş/erişilemeyen tercih: anahtarı kalıcı "Genel" işaretine çevir.
    // Bu yazım, sonraki liste olaylarında veya restart'ta ikinci fallback
    // açıklamasını engeller.
    if (_subjectFallbackInFlightForUserId == userId) return;
    _subjectFallbackInFlightForUserId = userId;
    try {
      await prefs.setString(
        _selectedStudySubjectKey(userId),
        _kGeneralStudySubject,
      );
    } finally {
      if (_subjectFallbackInFlightForUserId == userId) {
        _subjectFallbackInFlightForUserId = null;
      }
    }
    if (_disposed || ref.read(authStateProvider).value?.id != userId) return;
    if (state.subjectId != null) {
      state = state.copyWith(clearSubject: true);
    }
    ref.read(selectedStudySubjectFallbackNoticeProvider.notifier).show();
  }

  /// Modu değiştirir (yalnız dururken). Faz/döngü sıfırlanır, seçim kalıcılaşır.
  /// 🔴 WP-608: sayaç AYARI bilerek değiştirildiyse "az önce durdurdum"
  /// penceresi kapanır.
  ///
  /// WP-598'in koruduğu şey, durdurduktan saniyeler sonra **aynı yere** inen
  /// ikinci parmaktır. Mod değiştirmek, geri sayım süresini ya da pomodoro
  /// ayarını değiştirmek ise kazara olmaz: kullanıcı başka bir kontrole
  /// dokunup bir karar vermiştir. Orada ikinci bir onay istemek, kullanıcıyı
  /// kendi niyetini iki kez doğrulamaya zorlar.
  ///
  /// 🔴 Bunu CI yakaladı, yerel kapı göremezdi: Android emülatör smoke'u üç
  /// modu arka arkaya deniyor (countdown → pomodoro → kronometre) ve ikinci
  /// turda başlatma onaya takılıp `timer_active_started_at_ms` hiç
  /// yazılmıyordu. O kapı WP-572'de ilk kez gerçekten koşmaya başlamıştı.
  void _clearRestartWindow() {
    _lastRunEndedAt = null;
    _restartConfirmationArmed = false;
  }

  void setMode(TimerMode mode) {
    if (state.isRunning) return;
    _clearRestartWindow();
    state = state.copyWith(mode: mode, phase: TimerPhase.work, cycle: 1);
    ref.read(sharedPreferencesProvider).setString(_kMode, mode.name);
  }

  /// Geri sayım süresini ayarlar (dakika; yalnız dururken).
  void setCountdownMinutes(int minutes) {
    if (state.isRunning) return;
    _clearRestartWindow();
    final m = minutes.clamp(kMinTimerMinutes, kMaxTimerMinutes);
    state = state.copyWith(countdownMinutes: m);
    ref.read(sharedPreferencesProvider).setInt(_kCountdown, m);
  }

  /// Pomodoro ayarlarını değiştirir (dakika + döngü; yalnız dururken).
  void setPomodoro({int? workMinutes, int? breakMinutes, int? cycles}) {
    if (state.isRunning) return;
    _clearRestartWindow();
    final w = (workMinutes ?? state.workMinutes).clamp(
      kMinTimerMinutes,
      kMaxTimerMinutes,
    );
    final b = (breakMinutes ?? state.breakMinutes).clamp(
      kMinTimerMinutes,
      kMaxTimerMinutes,
    );
    final c = (cycles ?? state.cycles).clamp(
      kMinPomodoroCycles,
      kMaxPomodoroCycles,
    );
    state = state.copyWith(workMinutes: w, breakMinutes: b, cycles: c);
    final prefs = ref.read(sharedPreferencesProvider);
    prefs.setInt(_kWork, w);
    prefs.setInt(_kBreak, b);
    prefs.setInt(_kCycles, c);
  }

  /// Sayac ayarlarinin **eksik** anahtarlarini diske yazar (WP-644).
  ///
  /// Native taraf (`TimerStateStore`) bu anahtarlarin tek okuyucusudur ve
  /// yokluklarinda sessizce `0`'a duser. Dart varsayilani yalniz bellekte
  /// uretip diske yazmayinca iki gercek doguyordu: Dart 25 dakika sayarken
  /// native hedefi `null` biliyor, widget de kosan sayaci DURMUS ciziyordu.
  ///
  /// Var olan deger **ezilmez** — bu bir tasima degil, bosluk doldurmadir.
  void _persistTimerSettingDefaults(TimerMode mode, StudyTimerState initial) {
    final prefs = ref.read(sharedPreferencesProvider);
    // Kullanicinin SECTIGI mod yazilir; kosan bir ayna/aktif kosunun gecici
    // modu (`initial.mode`) degil. Ikisi ayni olmayabilir.
    if (!prefs.containsKey(_kMode)) {
      unawaited(prefs.setString(_kMode, mode.name));
    }
    if (!prefs.containsKey(_kCountdown)) {
      unawaited(prefs.setInt(_kCountdown, initial.countdownMinutes));
    }
    if (!prefs.containsKey(_kWork)) {
      unawaited(prefs.setInt(_kWork, initial.workMinutes));
    }
    if (!prefs.containsKey(_kBreak)) {
      unawaited(prefs.setInt(_kBreak, initial.breakMinutes));
    }
    if (!prefs.containsKey(_kCycles)) {
      unawaited(prefs.setInt(_kCycles, initial.cycles));
    }
  }

  /// Çalışmaya başla (mevcut moda göre ilk fazı kurar).
  ///
  /// WP-598: [guardAccidentalRestart] varsayılan olarak AÇIK — ekrandaki her
  /// Başlat yüzeyi (kart + tam ekran odak) korumayı bedavaya alır, korumanın
  /// yüzeylere kopyalanması gerekmez. Yalnız **geri bildirim kanalı olmayan**
  /// çağrı yerleri kapatır: bildirim/widget kuyruğundan gelen Başlat uygulama
  /// kapalıyken uygulanır, orada reddetmek sessiz yutma olurdu.
  ///
  /// WP-599: [trigger] bu başlatmanın **kaynağıdır** ve günlüğe aynen düşer.
  /// Varsayılanı `user_button`, çünkü ekrandaki düğmeler `start`'ı tear-off
  /// olarak (`onPressed: notifier.start`) geçiyor ve argüman veremiyor.
  ///
  /// 🔴 Varsayılanın bedeli: kaynağını bildirmeyen YENİ bir çağıran sessizce
  /// "parmak" damgası alır — düzeltmeye çalıştığımız yalanın ta kendisi. O
  /// yüzden kural yoruma bırakılmadı: `test/core/
  /// timer_start_source_contract_wp599_test.dart` lib/ içindeki tüm çağrı
  /// yerlerini tarar ve parmak yüzeyleri dışında `trigger:` yazmayanı kırmızıya
  /// düşürür.
  void start({
    bool guardAccidentalRestart = true,
    String trigger = TimerJournalTriggers.userButton,
  }) {
    if (state.isRunning) return;
    if (guardAccidentalRestart &&
        !_acceptStartAfterStop(ref.read(studyTimerClockProvider)(), trigger)) {
      return;
    }
    final now = DateTime.now();
    // WP-243: yeni çalışma başlıyor → önceki durdurma echo-koruması artık
    // geçersiz (bu başlatmanın ms'i farklı; eski ms'i tutmaya gerek yok).
    _stoppedStartedAtMs = null;
    state = state.copyWith(
      isRunning: true,
      // WP-250: yeni başlangıç (eski "durduruluyor" kalmışsa temizle)
      isStopping: false,
      startedAt: now,
      phase: TimerPhase.work,
      cycle: 1,
      accumulatedSeconds: 0,
      lastUpdatedAt: now,
      clearLiveRun: true,
      clearGlobalTimerMirror: true,
      clearGlobalTimerStoppedRemotelyAt: true,
      verification: TimerVerification.idle,
      // WP-250: yeni çalışma başladı, ekranda tutulan "eski settling" temizlenir.
      clearSettling: true,
    );
    _persistActiveTimer();
    // WP-430 / V56-S02: her başlatmanın görülebilir bir kaynağı olmalı.
    // Uygulama içi başlatma burada `app` origin'iyle iz bırakır; kaynağı
    // olmayan bir `mirror_adopted` ya da `external_command` satırı, kullanıcının
    // hatırlamadığı başlatmanın gerçek failini gösterir.
    //
    // 🔴 WP-599: o kural yalnız UZAK/AYNA başlatmaları kapsıyordu. Cihaz
    // entegrasyonu (Samsung Routines / ana ekran kısayolu) `start()`'ı doğrudan
    // çağırdığı için buradan parmakla BİREBİR aynı satır çıkıyordu. Sahibin
    // "sayacı gerçekten kardeşim mi başlattı" sorusu bu yüzden cevapsız kaldı
    // (`docs/analiz/WP-595-sayac-xp-teshis.md`). Kaynak artık [trigger] ile
    // satıra yazılır; `reason` da ondan türetilir ki ikisi birbirini
    // yalanlayamasın.
    _journalTransition(
      event: TimerJournalEvents.startRequested,
      reason: TimerJournalTriggers.reasonFor(trigger),
      outcome: TimerJournalOutcomes.applied,
      origin: TimerJournalOrigins.app,
      trigger: trigger,
    );
    // Native broadcast / apply yarışında reconcile'ın idle sanmaması için
    // fg_mode'u Dart tarafında da hemen running yaz.
    ref
        .read(sharedPreferencesProvider)
        .setString(TimerForegroundService.fgModeKey, 'running');
    // WP-368: hesap bağı → native yazım → sunucuya yayın artık tek sıralı
    // zincir. Ayrıntı [_bindStartAndPublishGlobalTimerCommand].
    unawaited(
      _bindStartAndPublishGlobalTimerCommand(
        startedAt: now,
        mode: state.mode.name,
        phase: state.phase.name,
        cycle: state.cycle,
        targetSeconds: state.phaseTargetSeconds,
        subjectId: state.subjectId,
      ),
    );
    _publishPresence(status: PresenceStatus.studying, startedAt: now);
    _startTick();
    unawaited(_showTimerSurfaces(requestPermission: true));
    if (_verifiedServerAvailable) {
      final requestId = _uuid.v4();
      _verifiedStartFuture = _startVerifiedRun(requestId);
    } else {
      _verifiedStartFuture = null;
    }
    _teachBackgroundBehaviourOnce();
  }

  /// WP-598 (H1): "az önce durdurdum" penceresindeki Başlat'ı **onaya** bağlar.
  ///
  /// `true` → başlatma sürsün. `false` → bu dokunuş koşu AÇMAZ; kullanıcıya
  /// ne olduğu söylenir ve bir sonraki dokunuş geçer.
  ///
  /// Asimetri kapanıyor: `stop()` WP-246'dan beri ikinci girişe karşı korunuyor
  /// (`_stopInFlight`), `start()` korunmuyordu — gecenin 11 saatlik sahte
  /// oturumu tam olarak bu boşluktan geçti.
  bool _acceptStartAfterStop(DateTime now, String trigger) {
    if (!startNeedsRestartConfirmation(
      lastStoppedAt: _lastRunEndedAt,
      now: now,
    )) {
      // Pencere kapandı: normal başlatma. Bekleyen onay varsa da düşer.
      _restartConfirmationArmed = false;
      return true;
    }
    if (_restartConfirmationArmed) {
      // Kullanıcı açıklamayı gördü ve bir kez daha dokundu → gerçekten istiyor.
      _restartConfirmationArmed = false;
      return true;
    }
    _restartConfirmationArmed = true;
    ref.read(accidentalRestartNoticeProvider.notifier).show();
    // `deferred` = istek düşürülmedi, ONAY bekliyor. Bir dahaki olayda günlükte
    // "kaç kez kazara başlatılmaya çalışıldı" sorusunun cevabı budur.
    _journalTransition(
      event: TimerJournalEvents.startRequested,
      reason: TimerJournalTriggers.reasonFor(trigger),
      outcome: TimerJournalOutcomes.deferred,
      origin: TimerJournalOrigins.app,
      trigger: trigger,
    );
    return false;
  }

  /// WP-598 (H2): sayacın uygulama kapansa da çalıştığını **bir kez** söyler.
  ///
  /// Her açılışta bağıran uyarı değil: bayrak yazıldıktan sonra bir daha
  /// gösterilmez.
  void _teachBackgroundBehaviourOnce() {
    final prefs = ref.read(sharedPreferencesProvider);
    if (prefs.getBool(_kBackgroundHintSeen) ?? false) return;
    ref.read(timerBackgroundHintNoticeProvider.notifier).show();
  }

  /// Yüzey açıklamayı GÖSTERDİ → ömürlük bayrak şimdi yazılır.
  void acknowledgeBackgroundHint() {
    ref.read(timerBackgroundHintNoticeProvider.notifier).clear();
    ref.read(sharedPreferencesProvider).setBool(_kBackgroundHintSeen, true);
  }

  Future<int> _clientBuildNumber() async {
    try {
      return int.tryParse((await PackageInfo.fromPlatform()).buildNumber) ?? 0;
    } catch (_) {
      return 0;
    }
  }

  String get _rolloutPlatform {
    if (kIsWeb) return 'web';
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => 'android',
      TargetPlatform.iOS => 'ios',
      TargetPlatform.windows => 'windows',
      _ => 'other',
    };
  }

  Future<void> _startVerifiedRun(String requestId) async {
    final user = ref.read(authStateProvider).value;
    if (user == null || !state.isRunning) return;
    final repo = ref.read(studyRepositoryProvider);
    final build = await _clientBuildNumber();
    try {
      final config = await repo.fetchVerifiedSessionConfig();
      if (config.minimumVerifiedXpBuild case final minimum?
          when build < minimum) {
        if (state.isRunning) {
          state = state.copyWith(
            verification: TimerVerification.updateRequired,
          );
          _persistActiveTimer();
        }
        await repo.recordVerifiedSessionRollout(
          platform: _rolloutPlatform,
          clientBuild: build,
          capability: true,
          origin: LiveStartOrigin.dartApp,
          outcome: LiveRolloutOutcome.unverifiedFallback,
        );
        return;
      }
      final groupId = ref.read(userGroupProvider).value?.id;
      LiveStudyRun run;
      try {
        run = await repo.startLiveRun(
          userId: user.id,
          clientRequestId: requestId,
          groupId: groupId,
          subjectId: state.subjectId,
          clientBuild: build,
        );
      } catch (_) {
        // Ağ cevabı kaybı: aynı idempotency anahtarıyla bir kez daha sor.
        run = await repo.startLiveRun(
          userId: user.id,
          clientRequestId: requestId,
          groupId: groupId,
          subjectId: state.subjectId,
          clientBuild: build,
        );
      }
      if (!state.isRunning || _disposed) return;
      state = state.copyWith(
        liveRunId: run.id,
        liveRunToken: run.runToken,
        verification: TimerVerification.verified,
      );
      _persistActiveTimer();
      await TimerForegroundService.start(
        startedAt: state.startedAt!,
        mode: state.mode.name,
        phase: state.phase.name,
        cycle: state.cycle,
        targetSeconds: state.phaseTargetSeconds,
        subjectId: state.subjectId,
        liveRunId: run.id,
        liveRunToken: run.runToken,
        startOrigin: 'dart_app',
      );
      await repo.recordVerifiedSessionRollout(
        platform: _rolloutPlatform,
        clientBuild: build,
        capability: true,
        origin: LiveStartOrigin.dartApp,
      );
    } catch (_) {
      if (state.isRunning && !_disposed) {
        state = state.copyWith(verification: TimerVerification.statisticsOnly);
        _persistActiveTimer();
      }
      await repo
          .recordVerifiedSessionRollout(
            platform: _rolloutPlatform,
            clientBuild: build,
            capability: true,
            origin: LiveStartOrigin.dartApp,
            outcome: LiveRolloutOutcome.unverifiedFallback,
          )
          .catchError((_) {});
    }
  }

  /// Kullanıcı elle durdurur: çalışma fazındaysa geçen süreyi kaydet, çevrimdışına çek.
  ///
  /// [at]: durdurma gerçekten ne zaman istendi. Bildirim/widget "Durdur"u app
  /// kapalıyken basıldıysa o an buradan gelir; yoksa (uygulama içi Durdur) şimdi.
  /// Böylece app-kapalı durdurmada, uygulamanın açıldığı ana kadar geçen süre
  /// yanlışlıkla oturuma eklenmez.
  ///
  /// WP-599: [trigger] durdurmanın **kaynağıdır**. "Durdurduğumu sanıyordum"
  /// vakasının simetriği: bir rutin ya da bildirim düğmesi sayacı durdurduysa
  /// bunu da bilmek gerekir. Eski kod nedeni `at == null` olup olmamasından
  /// türetiyordu; oysa `pending.at`'i bugün hiçbir üretici yazmıyor (bkz.
  /// [_consumePendingExternalCommand] yorumu), yani app-kapalı durdurma da
  /// `user_action` görünüyordu.
  Future<void> stop({
    DateTime? at,
    String trigger = TimerJournalTriggers.userButton,
  }) async {
    // WP-246 (D2): devam eden bir durdurma varken ikinci giriş, aynı aralığı
    // tekrar kaydedip toplamı şişiriyordu → reddet.
    if (_stopInFlight) return;
    _journalTransition(
      event: TimerJournalEvents.stopRequested,
      reason: TimerJournalTriggers.reasonFor(trigger),
      outcome: state.isRunning
          ? TimerJournalOutcomes.applied
          : TimerJournalOutcomes.deferred,
      origin: state.isGlobalTimerMirror
          ? TimerJournalOrigins.mirror
          : TimerJournalOrigins.app,
      trigger: trigger,
      runId: state.globalTimerRunId,
      runRevision: state.globalTimerRunRevision,
      elapsedSeconds: _visibleElapsedSeconds,
    );
    if (state.isGlobalTimerMirror) return stopMirroredRun();
    _stopInFlight = true;
    try {
      if (!state.isRunning) {
        // WP-233: uygulama ÖNPLANDAYKEN bildirimden Başlat'a basılırsa resume
        // olayı hiç tetiklenmez, dolayısıyla native SSOT bu isolate'e adopte
        // edilmez ve state.isRunning false kalır. Eskiden burada sessizce
        // dönerdik → kullanıcı sayacı uygulama içinden durduramıyordu.
        // Pes etmeden önce native durumla bir kez uzlaş.
        await _reconcileBackgroundTimer();
        if (_disposed || !state.isRunning) return;
      }
      final startedAt = state.startedAt;
      final subjectId = state.subjectId;
      final wasWork = state.phase == TimerPhase.work;
      final end = (at != null && startedAt != null && at.isAfter(startedAt))
          ? at
          : DateTime.now();

      // WP-542 (SESSİZ VERİ KAYBI): cihaz saati koşu sırasında geriye gittiyse
      // (ağ saati düzeltmesi ya da kullanıcı elle değiştirdiyse) `end`,
      // `startedAt`'in ÖNÜNE düşer. ESKİ DAVRANIŞ: `recordedSeconds` negatif →
      // settling temizlenir → `_recordSession` `duration <= 0` görüp jurnale
      // `dropped` yazıp SESSİZCE `return` ederdi. 40 dakikalık çalışma ne
      // sunucuya ne cache'e yazılırdı; kullanıcıya hiçbir uyarı gitmezdi.
      //
      // KARAR: oturum YİNE DE yazılır. Süre duvar saatinden değil, duvar
      // saatinden bağımsız koşu saatinden ([_monotonicElapsedSeconds]) alınır:
      // benimseme anındaki alt sınır + o andan beri geçen MONOTONİK süre.
      // Hiçbir ölçü yoksa 1 saniyelik bir iz yazılır — yanlış ama GÖRÜNÜR bir
      // kayıt, sessiz kayıptan iyidir; kullanıcı geçmişten düzeltebilir.
      //
      // NOT: yukarıdaki `end` satırının metni WP-432 repro testi tarafından
      // birebir sabitlenmiştir; düzeltme bu yüzden ayrı bir değişkende yapılır.
      var effectiveEnd = end;
      if (wasWork && startedAt != null && !end.isAfter(startedAt)) {
        final monotonic = _monotonicElapsedSeconds ?? 0;
        final recoveredSeconds = monotonic > 0 ? monotonic : 1;
        effectiveEnd = startedAt.add(Duration(seconds: recoveredSeconds));
        _journalTransition(
          event: TimerJournalEvents.stopRequested,
          // `stale` = elimizdeki duvar saati okuması artık güvenilir değil;
          // süre bağımsız kaynaktan kurtarıldı.
          reason: TimerJournalTriggers.reasonFor(trigger),
          outcome: TimerJournalOutcomes.stale,
          origin: TimerJournalOrigins.app,
          trigger: trigger,
          runId: state.globalTimerRunId,
          runRevision: state.globalTimerRunRevision,
          elapsedSeconds: recoveredSeconds,
        );
      }

      // WP-250 (KRİTİK — sıra değiştirilemez): aşağıdaki `await`'lerin toplamı
      // gerçek cihazda 100ms+ sürer (offline cache yazımı → yerel stream emit →
      // ardından ağ RTT'si). Flutter bu boşlukta bir kare çizer. O karede
      // `recorded` YENİ oturumu zaten içerir; sayaç hâlâ `isRunning` olduğu için
      // canlı süre de eklenirse toplam, oturumun tamamı kadar şişer.
      // Bu yüzden ilk await'ten ÖNCE:
      //   (1) canlı akışı kes  → isStopping = true
      //   (2) DB'ye verilecek saniyeyi + o anki kayıtlı toplamı yayınla
      // Böylece UI, kayıt yerleşmeden de yerleştikten de AYNI sayıyı gösterir.
      final recordedSeconds = (wasWork && startedAt != null)
          ? effectiveEnd.difference(startedAt).inSeconds
          : 0;
      if (recordedSeconds > 0 && startedAt != null) {
        state = state.copyWith(
          isStopping: true,
          settlingSeconds: recordedSeconds,
          settlingBaseline: ref.read(todayRecordedSecondsProvider),
          // Oturum `dayOf(start)` gününe yazılır; bugün değilse bugüne uygulanmaz.
          settlingDay: dayOf(startedAt),
        );
      } else {
        // Mola durduruldu ya da süre 0 → kaydedilecek bir şey yok.
        state = state.copyWith(isStopping: true, clearSettling: true);
      }

      // WP-250: kaydetmeden ÖNCE native durumla uzlaş. Kullanıcı app kapalıyken
      // bildirimden durdurup sonra uygulama içinden tekrar Durdur'a basarsa,
      // Dart state'i hâlâ "çalışıyor" olduğu için aradaki ölü zaman gerçek bir
      // oturum gibi yazılıyordu (hayalet süre). Uzlaşma bunu görüp `_finish()`
      // çağırır; aşağıdaki kimlik kontrolü de kaydı iptal eder.
      //
      // DİKKAT: `_reconcileBackgroundTimerImpl` DEĞİL, serileştirilmiş sarmalayıcı
      // çağrılır. Impl'i doğrudan çağırmak WP-241/243'te kapatılan yarışı geri
      // açar: native Durdur yayını zaten bir reconcile başlatmışsa iki gövde
      // eşzamanlı çalışıp AYNI bekleyen kuyruğu iki kez kaydeder (DB'de çift
      // oturum). Sarmalayıcı, devam eden turu bekler ve tek çalıştırma garanti eder.
      await _reconcileBackgroundTimer();

      await _verifiedStartFuture;

      // WP-104: oturum kaydını native FGS teardown (_finish → STOP_SILENT)
      // öncesine al. Süreç erken ölürse bile offline-first cache/outbox oturumu
      // tutar; STOP_SILENT kuyruğa interval yazmadığı için çift kayıt üretmez.
      try {
        // WP-250: yukarıdaki uzlaşma sayacın native'de ÇOKTAN durduğunu gördüyse
        // `_finish()` çağrılmış ve `startedAt` null olmuştur → ölü zamanı yazma.
        // Kimlik karşılaştırması (`==`) daha güçlüdür: uzlaşma bu arada BAŞKA bir
        // native koşuyu benimsemiş olabilir (kullanıcı widget'tan yeni sayaç
        // başlattıysa). O durumda elimizdeki aralık artık geçerli değildir;
        // yazarsak yeni koşunun süresine yamanmış yanlış bir oturum üretiriz.
        if (wasWork && startedAt != null && state.startedAt == startedAt) {
          if (state.liveRunToken case final token?) {
            await _finalizeVerifiedRun(token);
          } else {
            await _recordSession(startedAt, effectiveEnd, subjectId);
          }
        }
      } finally {
        // WP-246 (D4): kayıt/finalize hata verse bile sayaç DURMALI. Oturum
        // offline-first cache/outbox'ta zaten güvende; aksi halde tek bir hata
        // "sayaç durdurulamıyor"a dönüşüyordu (D1 mayınının belirtisi buydu).
        _finish();
      }
    } finally {
      _stopInFlight = false;
    }
  }

  /// WP-956: çıkış düğmesi bunu `signOut`'tan ÖNCE çağırır. Çalışan koşu
  /// hâlâ bu hesabın oturumu açıkken kaydedilip durdurulur; böylece süre
  /// kaybolmaz ve bir sonraki hesaba taşınmaz.
  ///
  /// Ayna koşu (sahibi başka cihaz) DURDURULMAZ: kullanıcı ortak bir
  /// tabletten çıkıyor diye telefonundaki sayacı kapatmak yanlış olurdu.
  /// O durumda yalnız bu cihazdaki projeksiyon düşer.
  Future<void> stopBeforeSignOut() async {
    if (!state.isRunning) return;
    if (state.isGlobalTimerMirror) {
      _resetForSignedOut();
      return;
    }
    try {
      // Çıkış düğmesi kullanıcının parmağıdır (WP-599 kaynak sözleşmesi).
      await stop(trigger: TimerJournalTriggers.userButton);
    } catch (_) {
      // Kayıt yazılamasa da çıkış sürmeli; sıfırlama dinleyicide yapılır.
    }
  }

  /// WP-956: oturum kapandı — bu hesaba ait sayaç izi bırakılmaz.
  ///
  /// Kullanıcı ayarları (mod, pomodoro süreleri) cihaza aittir, korunur.
  /// Çalışan bir koşu buraya kadar gelmişse ([stopBeforeSignOut] çağrılmadan,
  /// ör. oturum süresi doldu) oturum yazılamaz (kullanıcı yok); koşu yerelde
  /// ve native tarafta düşürülür, sunucudaki koşuyu kira süpürücüsü kapatır.
  void _resetForSignedOut() {
    final wasRunning = state.isRunning;
    final startedAt = state.startedAt;
    _tick?.cancel();
    _tick = null;
    if (wasRunning) {
      _stoppedStartedAtMs = startedAt?.millisecondsSinceEpoch;
      _journalTransition(
        event: TimerJournalEvents.runTerminal,
        reason: TimerJournalReasons.userAction,
        outcome: state.isGlobalTimerMirror
            ? TimerJournalOutcomes.localOnly
            : TimerJournalOutcomes.ghostNoSession,
        origin: state.isGlobalTimerMirror
            ? TimerJournalOrigins.mirror
            : TimerJournalOrigins.app,
        elapsedSeconds: _visibleElapsedSeconds,
      );
    }
    _lastRunEndedAt = null;
    _restartConfirmationArmed = false;
    state = state.copyWith(
      isRunning: false,
      isStopping: false,
      clearStartedAt: true,
      clearSubject: true,
      phase: TimerPhase.work,
      cycle: 1,
      accumulatedSeconds: 0,
      clearLiveRun: true,
      clearGlobalTimerMirror: true,
      clearGlobalTimerStoppedRemotelyAt: true,
      verification: TimerVerification.idle,
      clearSettling: true,
    );
    if (!wasRunning) return;
    _clearActiveTimer();
    ref
        .read(sharedPreferencesProvider)
        .setString(TimerForegroundService.fgModeKey, 'idle');
    unawaited(TimerForegroundService.discardProjection());
    unawaited(ref.read(timerNotificationServiceProvider).cancel());
    unawaited(_syncTimerWidget());
  }

  /// WP-379: Aynadaki Durdur, yerel kapatma değil global koşu komutudur.
  /// Sunucu stop'u kabul etmeden `_finish()` çağrılmaz; böylece revision
  /// uyuşmazlığı/ağ hatası ayna cihazını yanlışlıkla boşta gösteremez.
  Future<void> stopMirroredRun() async {
    if (!state.isGlobalTimerMirror) return;
    if (_stopInFlight) return;
    _stopInFlight = true;
    try {
      // 🔴 WP-806: karar artik `planTimerStop`tan gelir, burada UCUNCU KEZ
      // elle yazilmaz. WP-431 bu fonksiyonu "Durdur'un tek karar noktasi"
      // diye belgelemisti ama uretimde HIC cagrilmiyordu: ayni kural burada
      // (kimlik kontrolu), native tarafta (`StudyTimerService.kt:742`
      // `recordInterval && !isMirror`) ve planda ayri ayri duruyordu. Ucu de
      // bugun ayni sonucu veriyordu -- ama hicbir sey verdiklerini olcmuyordu.
      final plan = planTimerStop(
        role: TimerControllerRole.mirror,
        runId: state.globalTimerRunId,
        expectedRunRevision: state.globalTimerRunRevision,
        wasWorkPhase: state.phase == TimerPhase.work,
      );
      if (!plan.emitServerCommand) {
        throw StateError(
          plan.blockedReason ?? 'global_timer_mirror_identity_required',
        );
      }
      state = state.copyWith(isStopping: true, clearSettling: true);
      await ref
          .read(globalTimerCoordinatorProvider)
          .stopMirroredRun(
            runId: plan.runId!,
            expectedRunRevision: plan.expectedRunRevision!,
          );
      if (_disposed || !state.isGlobalTimerMirror) return;
      _finish();
    } finally {
      _stopInFlight = false;
      // Başarılı `_finish()` aynayı kaldırır. Hata/revision reddinde ise ayna
      // görünür kalır ve kullanıcı tekrar deneyebilir.
      if (!_disposed && state.isGlobalTimerMirror && state.isStopping) {
        state = state.copyWith(isStopping: false, clearSettling: true);
      }
      // WP-969: kabul de ret de olsa sunucu gerçeğini 30 sn beklemeden oku.
      unawaited(_reconcileGlobalTimerForeground());
    }
  }

  void _startTick() {
    _tick?.cancel();
    // Kronometrede otomatik geçiş yok; timer yalnız geri sayım/pomodoro için.
    if (state.phaseTargetSeconds == null) return;
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
  }

  void _onTick() {
    final target = state.phaseTargetSeconds;
    final startedAt = state.startedAt;
    if (!state.isRunning || target == null || startedAt == null) return;
    final elapsed = DateTime.now().difference(startedAt).inSeconds;
    if (elapsed >= target) {
      // Geç tetiklense bile hedef süreyi (target) kaydet → overshoot sayılmaz.
      _completePhase(target);
    }
  }

  /// Faz bitişinin dokunsal imzası: **çift** darbe.
  ///
  /// 🔴 WP-808: tek darbe başlat/durdur ile karışıyordu. Çift darbe "bir şey
  /// bitti, sıradakine geçildi" demektir ve kullanıcı telefona bakmadan
  /// molaya geçtiğini anlar. Titreşim erişilebilirlikteki "animasyonları
  /// azalt" ayarına bağlanmaz — o ayrı bir ayardır.
  Future<void> _pulsePhaseEndHaptic() async {
    await HapticFeedback.mediumImpact();
    await Future<void>.delayed(MotionTokens.hapticPulseGap);
    await HapticFeedback.mediumImpact();
  }

  /// Mevcut faz hedefe ulaştı: saf karara göre kaydet/geçiş yap.
  Future<void> _completePhase(int targetSeconds) async {
    await _verifiedStartFuture;
    final startedAt = state.startedAt;
    final subjectId = state.subjectId;
    if (startedAt == null) return;
    final phaseEnd = startedAt.add(Duration(seconds: targetSeconds));

    final t = nextPhaseTransition(
      mode: state.mode,
      phase: state.phase,
      cycle: state.cycle,
      cycles: state.cycles,
    );
    unawaited(_pulsePhaseEndHaptic());

    if (state.liveRunToken case final token?) {
      try {
        if (t.finished) {
          await _finalizeVerifiedRun(token);
        } else if (t.nextPhase == TimerPhase.rest) {
          await ref.read(studyRepositoryProvider).pauseLiveRun(token);
        } else {
          await ref.read(studyRepositoryProvider).resumeLiveRun(token);
        }
      } catch (_) {
        state = state.copyWith(verification: TimerVerification.statisticsOnly);
      }
    }

    // WP-250: bu geçişte `study_sessions`'a kaç saniye yazılacağını ÖNCEDEN
    // hesapla. `state` birazdan değişeceği için `isVerifiedRun` kontrolü de
    // burada yapılmalı — eskiden `_finish()` liveRun'ı temizledikten SONRA
    // kontrol ediliyordu ve verified koşuda hem finalize hem ek kayıt üretme
    // riski vardı (bugün ölü yol, yine de tutarlı hale getiriyoruz).
    final willRecord = t.recordWork && !state.isVerifiedRun;
    final settling = willRecord ? targetSeconds : 0;
    final settlingBaseline = willRecord
        ? ref.read(todayRecordedSecondsProvider)
        : 0;
    final settlingDay = willRecord ? dayOf(startedAt) : null;

    if (t.finished) {
      _finish(
        lastEvent: t.event,
        settlingSeconds: settling,
        settlingBaseline: settlingBaseline,
        settlingDay: settlingDay,
        // 🔴 WP-613: sayaç KENDİ bitti; kullanıcı Durdur'a basmadı.
        endedByStopRequest: false,
      );
    } else {
      final now = DateTime.now();
      state = state.copyWith(
        phase: t.nextPhase,
        cycle: t.nextCycle,
        startedAt: now,
        eventSeq: state.eventSeq + 1,
        lastEvent: t.event,
        settlingSeconds: settling,
        settlingBaseline: settlingBaseline,
        settlingDay: settlingDay,
        clearSettling: !willRecord,
      );
      _publishPresence(
        status: t.nextPhase == TimerPhase.work
            ? PresenceStatus.studying
            : PresenceStatus.onBreak,
        startedAt: now,
      );
      _persistActiveTimer();
      // 🔴 WP-613: buradan native servise komut GİTMİYORDU. Bkz.
      // [_pushRunPhaseToForegroundService] — bildirim koşunun ilk saniyesinde
      // donuyor, molada "Odaklanıyorsun" diyor ve "Çalışmaya dön" düğmesi
      // üretimde hiç çıkmıyordu.
      unawaited(_pushRunPhaseToForegroundService());
      _startTick();
      unawaited(_syncTimerSurfaces());
    }

    // Çalışma fazı hedefe ulaştıysa süreyi kaydet (mola kaydedilmez).
    if (willRecord) {
      await _recordSession(startedAt, phaseEnd, subjectId);
    }
  }

  Future<void> _finalizeVerifiedRun(String token) async {
    final repo = ref.read(studyRepositoryProvider);
    final build = await _clientBuildNumber();
    try {
      await repo.finalizeLiveRun(token);
      // WP-507: rollout kaydı SAF TELEMETRİDİR — kullanıcının Durdur'unu
      // bekletmesi için sebep yok. `await` edildiği sürece durdurma zincirine
      // ikinci bir ağ turu daha ekliyordu (saha bulgusu: "bazen sayacı
      // kapatırken 3 sn bekliyor"). Oturum bir üstteki `finalizeLiveRun` ile
      // sunucuda zaten kapandı; bu satırın gecikmesi ya da kaybolması kaydın
      // doğruluğunu değiştirmez. Hata yolundaki aynı çağrı (aşağıda) zaten
      // ateşle-unut yazılmıştı; başarı yolu artık onunla tutarlı.
      unawaited(
        repo
            .recordVerifiedSessionRollout(
              platform: _rolloutPlatform,
              clientBuild: build,
              capability: true,
              outcome: LiveRolloutOutcome.verifiedFinalize,
            )
            .catchError((_) {}),
      );
      ref.invalidate(userSessionsProvider);
    } catch (_) {
      await repo
          .recordVerifiedSessionRollout(
            platform: _rolloutPlatform,
            clientBuild: build,
            capability: true,
            outcome: LiveRolloutOutcome.finalizeFailure,
          )
          .catchError((_) {});
      rethrow;
    }
  }

  /// Sayacı durdurur (kayıt yapmadan): timer'ı iptal et, çevrimdışına çek.
  ///
  /// WP-250: [settlingSeconds] > 0 verilirse "yerleşmeyi bekleyen kayıt" bilgisi
  /// bu geçişte state'e yazılır (pomodoro faz sonu gibi, kaydın `_finish`'ten
  /// SONRA yapıldığı yollar için). Verilmezse mevcut settling* değerleri
  /// korunur — `stop()` bunları zaten kendisi yazmıştır.
  ///
  /// 🔴 WP-613: [endedByStopRequest] koşunun **nasıl** bittiğini söyler.
  /// `true` = bir durdurma isteği (ekran/bildirim/widget düğmesi, ayna
  /// durdurma, uzak durdurma sinyali). `false` = koşu hedefine varıp kendi
  /// kendine bitti. Ayrım WP-598 kaza penceresini doğru yere bağlar: pencere
  /// "az önce DURDURDUN" iddiasıdır, doğal bitişte o iddia yalandır.
  void _finish({
    TimerEvent? lastEvent,
    int settlingSeconds = 0,
    int settlingBaseline = 0,
    DateTime? settlingDay,
    DateTime? globalTimerStoppedRemotelyAt,
    bool endedByStopRequest = true,
  }) {
    // WP-430 / V56-S04: terminal geçişin **tek** kayıt noktası. Görünen süre ile
    // yazılacak oturum süresi burada birlikte ölçülür:
    //   * `applied`         → görünen süreye karşılık bir oturum yazılıyor
    //   * `ghost_no_session`→ süre görünüyordu, karşılığında oturum YOK (hayalet)
    //   * `local_only`      → yalnız yerel yüzey kapandı (ayna projeksiyonu)
    // Bu ayrım olmadan "sekiz saat göründü, kayıt oluşmadı" iddiası kanıtlanamaz.
    final visibleSeconds = _visibleElapsedSeconds ?? 0;
    final recordingSeconds = settlingSeconds > 0
        ? settlingSeconds
        : state.settlingSeconds;
    _journalTransition(
      event: TimerJournalEvents.runTerminal,
      reason: globalTimerStoppedRemotelyAt != null
          ? TimerJournalReasons.remoteSignal
          : TimerJournalReasons.userAction,
      outcome: recordingSeconds > 0
          ? TimerJournalOutcomes.applied
          : state.isGlobalTimerMirror
          ? TimerJournalOutcomes.localOnly
          : visibleSeconds > 0
          ? TimerJournalOutcomes.ghostNoSession
          : TimerJournalOutcomes.dropped,
      origin: state.isGlobalTimerMirror
          ? TimerJournalOrigins.mirror
          : TimerJournalOrigins.app,
      runId: state.globalTimerRunId,
      runRevision: state.globalTimerRunRevision,
      elapsedSeconds: visibleSeconds,
    );
    _tick?.cancel();
    _tick = null;
    // WP-243: durdurulan çalışmanın startedAt-ms'ini hatırla. Native STOP diske
    // düşmeden gelen echo `reconcile` bu ms ile `running` okursa yeniden
    // benimsenmez (içerik-temelli durdurma yarışı koruması).
    _stoppedStartedAtMs = state.startedAt?.millisecondsSinceEpoch;
    // WP-598: koşu bu an bitti. Bundan sonraki [kAccidentalRestartCooldown]
    // içinde gelen Başlat onay ister. Bekleyen onay da düşer: her durdurma
    // kendi penceresini açar.
    //
    // 🔴 WP-613: pencereyi açan şey DURDURMA'dır, "koşunun bitmesi" değil.
    // Damga koşulsuz basılınca 25 dakikalık geri sayım kendi kendine bittikten
    // hemen sonra Başlat'a basan kullanıcıya "Az önce durdurdun; sayaç yeniden
    // başlatılmadı" deniyordu. Kullanıcı durdurmamıştı: meşru "bir tur daha"
    // akışı hem iki dokunuşa çıkıyor hem de yanlış bir sebep duyuyordu.
    // Doğal bitişte pencere açılmaz ve eski bir pencere de taşınmaz.
    _lastRunEndedAt = endedByStopRequest
        ? ref.read(studyTimerClockProvider)()
        : null;
    _restartConfirmationArmed = false;
    state = state.copyWith(
      isRunning: false,
      // WP-250: sayaç kapandı; "durduruluyor" ara durumu da bitti.
      isStopping: false,
      clearStartedAt: true,
      phase: TimerPhase.work,
      cycle: 1,
      eventSeq: lastEvent != null ? state.eventSeq + 1 : state.eventSeq,
      lastEvent: lastEvent,
      clearLiveRun: true,
      clearGlobalTimerMirror: true,
      globalTimerStoppedRemotelyAt: globalTimerStoppedRemotelyAt,
      verification: TimerVerification.idle,
      settlingSeconds: settlingSeconds > 0 ? settlingSeconds : null,
      settlingBaseline: settlingSeconds > 0 ? settlingBaseline : null,
      settlingDay: settlingSeconds > 0 ? settlingDay : null,
    );
    _clearActiveTimer();
    ref
        .read(sharedPreferencesProvider)
        .setString(TimerForegroundService.fgModeKey, 'idle');
    unawaited(_stopForegroundAndPublishGlobalTimerCommand());
    _publishPresence(status: PresenceStatus.offline, startedAt: null);
    unawaited(ref.read(timerNotificationServiceProvider).cancel());
    unawaited(_syncTimerWidget());
  }

  /// Tamamlanan bir aralığı `study_sessions`'a yazar.
  ///
  /// WP-251: [sessionId] verilirse oturum id'si olarak KULLANILIR. Native
  /// kuyruktan gelen aralıklar kendi kalıcı UUID'lerini taşır; aynı aralık
  /// tekrar işlenirse repo katmanı (`upsert(onConflict: 'id')` + id ile cache
  /// upsert) aynı satıra düşer → çift oturum oluşmaz. Verilmezse (canlı
  /// durdurma) yeni uuid üretilir.
  Future<void> _recordSession(
    DateTime start,
    DateTime end,
    String? subjectId, {
    String? sessionId,
  }) async {
    final user = ref.read(authStateProvider).value;
    if (user == null) return;

    final duration = end.difference(start).inSeconds;
    if (duration <= 0) {
      _journalTransition(
        event: TimerJournalEvents.sessionRecorded,
        reason: TimerJournalReasons.userAction,
        outcome: TimerJournalOutcomes.dropped,
        elapsedSeconds: duration,
      );
      return;
    }
    // WP-430: yazılan oturumun süresi. Terminal satırındaki `elapsed_seconds`
    // ile bu sayı arasındaki fark hayalet sürenin büyüklüğüdür.
    _journalTransition(
      event: TimerJournalEvents.sessionRecorded,
      reason: sessionId == null
          ? TimerJournalReasons.userAction
          : TimerJournalReasons.queueReplay,
      outcome: TimerJournalOutcomes.applied,
      elapsedSeconds: duration,
    );

    final record = StudySession(
      id: sessionId ?? _uuid.v4(),
      userId: user.id,
      subjectId: subjectId,
      start: start,
      end: end,
      durationSeconds: duration,
      source: StudySource.live,
    );

    // WP-542: durdurma AĞ TURUNU BEKLEMEZ. Offline-first repo yerel cache
    // yazımı biter bitmez döner; sunucuya gönderme arka planda sürer ve
    // başarısız olursa outbox'a kuyruklanır. Böylece `_finish()` (FGS
    // teardown + `_publishPresence(offline)` + widget senkronu) kötü ağda
    // dakikalarca beklemez. Bu yeteneği desteklemeyen repolarda (in-memory,
    // doğrudan Supabase) eski bloklayan yol aynen korunur.
    final repository = ref.read(studyRepositoryProvider);
    if (repository case final LocalFirstSessionWriter writer) {
      await writer.addSessionLocalFirst(record);
    } else {
      await repository.addSession(record);
    }
  }

  /// Kullanıcının canlı durumunu presence deposuna yazar (hata olursa sayacı bozmaz).
  void _publishPresence({
    required PresenceStatus status,
    required DateTime? startedAt,
  }) {
    final user = ref.read(authStateProvider).value;
    if (user == null) return;
    final presenceMode = ref.read(presenceProjectionModeProvider);
    final legacyGroupId = presenceMode == PresenceProjectionMode.projection
        ? null
        : ref.read(userGroupProvider).value?.id;

    final presence = Presence(
      userId: user.id,
      groupId: legacyGroupId,
      status: status,
      startedAt: startedAt,
      todaySeconds: ref.read(todayRecordedSecondsProvider),
      // WP-104: yerel satırda updatedAt zorunlu (cache bayatlama eşiği).
      updatedAt: DateTime.now(),
    );
    // Yangına-at-unut: presence yazımı başarısız olsa bile çalışma akışı sürmeli.
    ref
        .read(presenceRepositoryProvider)
        .setPresence(presence)
        .catchError((_) {});
  }

  void _persistActiveTimer() {
    // WP-542: her koşu geçişi buradan geçer → monotonik saat burada hizalanır.
    _syncRunClock(state);
    if (!state.isRunning || state.startedAt == null) return;
    final prefs = ref.read(sharedPreferencesProvider);
    prefs.setString(_kActiveStartedAt, state.startedAt!.toIso8601String());
    prefs.setInt(_kActiveStartedAtMs, state.startedAt!.millisecondsSinceEpoch);
    prefs.setString(_kActiveMode, state.mode.name);
    prefs.setString(_kActivePhase, state.phase.name);
    prefs.setInt(_kActiveCycle, state.cycle);
    final targetSeconds = state.phaseTargetSeconds;
    if (targetSeconds != null && targetSeconds > 0) {
      prefs.setInt(_kActiveTargetSeconds, targetSeconds);
    } else {
      prefs.remove(_kActiveTargetSeconds);
    }
    prefs.setString(_kActiveSubject, state.subjectId ?? '');
    prefs.setInt(_kActiveAccumulated, state.accumulatedSeconds);
    prefs.setInt(_kActiveCommandSeq, state.commandSeq);
    prefs.setString(
      _kActiveUpdatedAt,
      DateTime.now().toUtc().toIso8601String(),
    );
    if (state.liveRunId != null) {
      prefs.setString(_kActiveLiveRunId, state.liveRunId!);
    } else {
      prefs.remove(_kActiveLiveRunId);
    }
    if (state.liveRunToken != null) {
      prefs.setString(_kActiveLiveRunToken, state.liveRunToken!);
    } else {
      prefs.remove(_kActiveLiveRunToken);
    }
    if (state.isGlobalTimerMirror && state.globalTimerRunId != null) {
      prefs.setString(_kGlobalMirrorRunId, state.globalTimerRunId!);
      if (state.globalTimerRunRevision != null) {
        prefs.setInt(_kGlobalMirrorRunRevision, state.globalTimerRunRevision!);
      }
    } else {
      prefs.remove(_kGlobalMirrorRunId);
      prefs.remove(_kGlobalMirrorRunRevision);
    }
    prefs.setString(_kActiveStartOrigin, 'dart_app');
  }

  void _clearActiveTimer() {
    // WP-542: terminal geçişte monotonik koşu saati de bırakılır.
    _syncRunClock(state);
    final prefs = ref.read(sharedPreferencesProvider);
    prefs.remove(_kActiveStartedAt);
    prefs.remove(_kActiveStartedAtMs);
    prefs.remove(_kActiveMode);
    prefs.remove(_kActivePhase);
    prefs.remove(_kActiveCycle);
    prefs.remove(_kActiveTargetSeconds);
    prefs.remove(_kActiveSubject);
    prefs.remove(_kActiveAccumulated);
    prefs.remove(_kActiveCommandSeq);
    prefs.remove(_kActiveUpdatedAt);
    prefs.remove(_kActiveLiveRunId);
    prefs.remove(_kActiveLiveRunToken);
    prefs.remove(_kActiveStartOrigin);
    prefs.remove(_kGlobalMirrorRunId);
    prefs.remove(_kGlobalMirrorRunRevision);
  }

  Future<void> _showTimerSurfaces({bool requestPermission = false}) async {
    // WP-872: sayaç başlatma sistem penceresini yalnız hiç sorulmamışsa açar;
    // ret eden kullanıcıya her başlatmada yeniden sorulmaz (yol İzinler
    // ekranında). Açtığı pencere de "bir kez sorulan" sayılır.
    // WP-909: yalnız Android — iOS'ta bu servis pencere açmaz; bayrak
    // yazılırsa iOS otomatik sorusu ("Şimdi değil"den sonraki açılış) hiç
    // gelmezdi.
    if (requestPermission &&
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android) {
      final prefs = ref.read(sharedPreferencesProvider);
      if (!notificationAutoAskDone(prefs)) {
        await markNotificationAutoAskDone(prefs);
        await ref
            .read(timerNotificationServiceProvider)
            .requestPermissionIfNeeded();
      }
    }
    await _syncTimerSurfaces();
  }

  Future<void> _syncTimerSurfaces() async {
    if (_disposed) return;
    await Future.wait([
      _syncTimerNotification(),
      _syncTimerWidget(),
      _syncStatsWidgets(),
    ]);
  }

  void _scheduleStatsWidgetRefresh() {
    if (_disposed) return;
    _widgetRefreshDebounce?.cancel();
    _widgetRefreshDebounce = Timer(const Duration(milliseconds: 250), () {
      if (!_disposed) unawaited(_syncStatsWidgets());
    });
  }

  Future<void> _syncStatsWidgets() async {
    if (_disposed) return;
    // Android home_widget yoksa (Windows/web) projeksiyon + kanal maliyeti sıfır.
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    // WP-558: uc istatistik widget'i da yayindan dusuk
    // (`published_home_widgets.dart`). Servis katmaninda da allowlist kapisi
    // var; buradaki erken cikis ayrica grup liderlik projeksiyonunun CPU
    // maliyetini de sifirlar (250 ms debounce ile her veri degisiminde
    // kosuyordu).
    if (!_kStatsWidgets.any((widget) => widget.isPublished)) return;
    final l10n = await loadSystemLocalizations();
    final widgetService = ref.read(androidWidgetServiceProvider);
    final projection = ref.read(canonicalStatsProjectionProvider);
    final dailyGoalSeconds = ref.read(dailyGoalMinutesProvider) * 60;
    final dailyPercent = _goalPercent(
      projection.todaySeconds,
      dailyGoalSeconds,
    );
    final user = ref.read(authStateProvider).value;
    final group = ref.read(userGroupProvider).value;
    final members = ref.read(groupMembersProvider).value ?? const <Profile>[];
    final todayTotals = CanonicalGroupStatsProjection.fromDailyStats(
      ref.read(groupDailyStatsProvider).value ?? const <DailyStat>[],
    ).secondsByUser;
    final names = {for (final member in members) member.id: member.displayName};
    final rows = todayTotals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final groupGoalSeconds = (group?.dailyGoalMinutes ?? 0) * 60;
    final groupTodaySeconds = todayTotals.values.fold<int>(0, (a, b) => a + b);
    final groupPercent = _goalPercent(groupTodaySeconds, groupGoalSeconds);
    await widgetService.saveSnapshot(
      AndroidWidgetSnapshot.goals(
        l10n: l10n,
        dailyPercent: '$dailyPercent%',
        dailyDetail:
            '${_formatWidgetDuration(projection.todaySeconds, l10n)} / '
            '${_formatWidgetDuration(dailyGoalSeconds, l10n)}',
        groupPercent: group == null ? '0%' : '$groupPercent%',
        groupDetail: group == null
            ? l10n.commonBirGrubaKatil
            : groupGoalSeconds == 0
            ? l10n.commonGrupHedefiBelirlenmedi
            : '${_formatWidgetDuration(groupTodaySeconds, l10n)} / '
                  '${_formatWidgetDuration(groupGoalSeconds, l10n)}',
      ),
    );
    final ownRank = user == null
        ? l10n.commonSiralamaOlusuncaBuradaGorunur
        : _rankLabel(rows, user.id, l10n);
    await widgetService.saveSnapshot(
      AndroidWidgetSnapshot.leaderboard(
        l10n: l10n,
        rows: rows.take(3).map((entry) {
          final name = names[entry.key] ?? l10n.commonGrupUyesi;
          return '$name · ${_formatWidgetDuration(entry.value, l10n)}';
        }).toList(),
        myRank: ownRank,
      ),
    );
    final streakDays = await _readGoalStreakDays(user?.id);
    if (streakDays != null) {
      await widgetService.saveSnapshot(
        AndroidWidgetSnapshot.streak(
          l10n: l10n,
          streak:
              '${l10n.coreGunlukHedefSerisi}: '
              '${l10n.statsStreakGun('$streakDays')}',
        ),
      );
    }
    await widgetService.refresh(widgets: _kStatsWidgets);
  }

  /// WP-707: istatistik widget'indaki seri satirinin TEK kaynagi.
  ///
  /// Ekrandaki `GoalStreakBadge` ile ayni kanonik projeksiyon okunur.
  /// `currentStreak()` motoru BILEREK kullanilmaz: WP-481 iki motorun
  /// ayni degeri farkli hesaplamasini kapatti, widget'i eskisine baglamak
  /// ayrismayi ana ekrana tasirdi.
  ///
  /// Akis degil tek atislik okuma: Riverpod 3'te dinleyicisiz bir
  /// `StreamProvider` her `read`de yeniden kurulur ve `AsyncLoading`
  /// doner — deger hep `null` gelir, yani widget yine SIFIR yazardi.
  ///
  /// Okuma basarisizsa `null` doner ve seri anahtari HIC yazilmaz:
  /// cevrimdisi bir tur, ekranda duran gercek seriyi sifirla ezmemelidir.
  Future<int?> _readGoalStreakDays(String? userId) async {
    if (userId == null) return null;
    try {
      final projection = await ref
          .read(goalStreakRepositoryProvider)
          .readProjection(GoalStreakScope.personal(userId));
      return projection.currentStreak;
    } catch (_) {
      return null;
    }
  }

  int _goalPercent(int currentSeconds, int goalSeconds) {
    if (goalSeconds <= 0) return 0;
    return ((currentSeconds / goalSeconds) * 100).floor();
  }

  String _rankLabel(
    List<MapEntry<String, int>> rows,
    String userId,
    AppLocalizations l10n,
  ) {
    final index = rows.indexWhere((entry) => entry.key == userId);
    return index < 0
        ? l10n.commonSiralamaOlusuncaBuradaGorunur
        : '#${index + 1}';
  }

  String _formatWidgetDuration(int totalSeconds, AppLocalizations l10n) {
    final seconds = totalSeconds.clamp(0, 1 << 31);
    final hours = seconds ~/ 3600;
    final minutes = (seconds % 3600) ~/ 60;
    if (hours > 0) {
      return '${l10n.commonHourCount(hours)} '
          '${l10n.commonMinuteCount(minutes)}';
    }
    return l10n.commonMinuteCount(minutes);
  }

  Future<void> _syncTimerNotification() async {
    // Sayaç bildirimi artık foreground service'in TEK bildirimidir (canlı akan
    // süre + Durdur butonu; TimerForegroundService/_TimerTask yönetir, app
    // kapalıyken bile). Burada yalnız eski flutter_local_notifications
    // bildirimini (varsa) temizleriz ki çift bildirim çıkmasın.
    if (!state.isRunning || state.startedAt == null) {
      await ref.read(timerNotificationServiceProvider).cancel();
    }
  }

  Future<void> _syncTimerWidget() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    // WP-558: sayac widget'i `widgetData`yi OKUMAZ.
    //
    // `TimerWidgetProvider.onUpdate` `widgetData` parametresine hic dokunmaz;
    // sureyi/etiketi dogrudan `TimerStateStore` prefs'inden projekte eder
    // (`StudyWidgetProviders.kt`). Buraya snapshot yazmak her basla/durdur/
    // faz gecisinde 17 ayri platform kanali turuydu ve hicbir yerde
    // okunmuyordu. Geriye yalniz yeniden cizim yayini kalir.
    await ref
        .read(androidWidgetServiceProvider)
        .refresh(widgets: const [StudyHomeWidget.timer]);
  }
}

/// WP-558: istatistik boru hattinin dokundugu saglayici kumesi.
const _kStatsWidgets = <StudyHomeWidget>[
  StudyHomeWidget.stats,
  StudyHomeWidget.groupGoal,
  StudyHomeWidget.leaderboard,
];

final studyTimerProvider =
    NotifierProvider<StudyTimerNotifier, StudyTimerState>(
      StudyTimerNotifier.new,
    );

/// WP-856: "bugün toplam, süregelen koşu DAHİL" kuralının TEK yazıldığı yer.
///
/// Mağaza karesinde ölçüldü: sayaç kartı "%84 — 3sa 22dk" (kayıt + canlı koşu),
/// aynı ekrandaki günlük hedef kartı "%65 — 2sa 35dk" (yalnız kayıt) yazıyordu.
/// Kullanıcı hangisinin doğru olduğunu bilemiyordu. Artık sayaç kartı
/// (saniyelik) ve [todayLiveTotalProvider] (kaba kartlar) bu fonksiyonu
/// çağırır; iki ayrı formül yok, sürüklenemezler.
///
/// Kural `resolveTodayDisplayTotal`'ın kendisidir: yalnız ÇALIŞMA fazının canlı
/// süresi eklenir (mola hariç); durdurma başladığı an (`isStopping`) canlı akış
/// kesilir ve aradaki saniyeler WP-250 settling* alanlarıyla taşınır (ne
/// zıplama ne düşme); canlı terim gece yarısında bugüne düşen kısma kırpılır
/// (WP-561).
int todayDisplayTotalFor({
  required int recordedToday,
  required StudyTimerState timer,
  required DateTime now,
}) {
  final elapsed = (timer.isRunning && timer.startedAt != null)
      ? now.difference(timer.startedAt!).inSeconds
      : 0;
  final liveWork =
      (timer.isRunning && !timer.isStopping && timer.phase == TimerPhase.work)
      ? elapsed
      : 0;
  return resolveTodayDisplayTotal(
    recordedToday: recordedToday,
    liveWorkSeconds: liveWork,
    settlingSeconds: timer.settlingSeconds,
    settlingBaseline: timer.settlingBaseline,
    settlingDay: timer.settlingDay,
    liveStartedAt: timer.startedAt,
    nowInstant: now,
    today: dayOf(now),
  );
}

/// WP-856: kaba kartların okuduğu canlı "bugün" değeri.
///
/// - [seconds]: [todayDisplayTotalFor] sonucu — sayaç kartıyla AYNI sayı.
/// - [unrecordedSeconds]: bunun henüz oturum listesine yazılmamış kısmı
///   (canlı koşu + yerleşmeyi bekleyen kayıt). Ders dağılımında sayacın
///   seçili dersine eklenir; başlık ile satırlar ayrışmasın diye.
/// - [subjectId]: o kısmın dersi (null = derssiz/Genel).
typedef TodayLiveTotal = ({
  int seconds,
  int unrecordedSeconds,
  String? subjectId,
});

/// WP-856: günlük hedef + bugünün özeti kartlarının "bugün" kaynağı.
///
/// 🔴 WP-817: oturumlar henüz yüklenmemişse ya da akış hatadaysa `null` döner.
/// Kayıtlı kısım bilinmiyorken canlı kısmı eklemek, bilinmeyen bir toplamı
/// sahte bir sayıya çevirirdi ("0 + 47 dk"). Kartların kendi kapısı zaten önce
/// koşar; bu ikinci bir emniyettir.
///
/// Yenileme ritmi (Windows perf kuralı, bkz. `study_timer_card.dart`
/// `_syncTicker`): sağlayıcı yalnız olaylarda (başlat/durdur/duraklat/faz,
/// oturum listesi, hedef değişimi) ve sayaç ÇALIŞIRKEN kartların gösterdiği
/// şeyin değişeceği ilk saniyede ([secondsUntilTodayDisplayChange], ≤ 60 sn)
/// yeniden hesaplanır. Sayaç durmuşken hiçbir zamanlayıcı kurulmaz.
final todayLiveTotalProvider = Provider<TodayLiveTotal?>((ref) {
  if (!ref.watch(userSessionsProvider).hasValue) return null;
  final recorded = ref.watch(todayRecordedSecondsProvider);
  // 🔴 Sayaç notifier'ı buradan KURULMAZ, yalnız varsa izlenir. Kurulumu
  // platform kanalı, yaşam döngüsü dinleyicisi, heartbeat zamanlayıcısı ve grup
  // akışları demektir; bilgilendirici bir kartın bunları ayağa kaldırması hem
  // yanlış sahiplik hem de kartı tek başına çizen her yüzeyde (testler dahil)
  // yan etkidir. Sayaç sonradan kurulursa kendi `build`i bu sağlayıcıyı bir
  // kez geçersiz kılar (bkz. [StudyTimerNotifier.build]); kurulmamış sayaç
  // çalışmıyor demektir — o durumda doğru değer zaten kayıtlı toplamdır.
  if (!ref.exists(studyTimerProvider)) {
    return (seconds: recorded, unrecordedSeconds: 0, subjectId: null);
  }
  final timer = ref.watch(studyTimerProvider);
  final now = DateTime.now();
  final total = todayDisplayTotalFor(
    recordedToday: recorded,
    timer: timer,
    now: now,
  );
  final liveWorking =
      timer.isRunning &&
      !timer.isStopping &&
      timer.phase == TimerPhase.work &&
      timer.startedAt != null;
  if (liveWorking) {
    final wait = secondsUntilTodayDisplayChange(
      totalSeconds: total,
      goalSeconds: ref.watch(dailyGoalMinutesProvider) * 60,
    );
    final tick = Timer(Duration(seconds: wait), ref.invalidateSelf);
    ref.onDispose(tick.cancel);
  }
  final pending = total - recorded;
  return (
    seconds: total,
    unrecordedSeconds: pending > 0 ? pending : 0,
    subjectId: timer.subjectId,
  );
});
