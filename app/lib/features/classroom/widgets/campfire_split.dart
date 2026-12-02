import 'dart:math' as math;

/// WP-946 — 8'den kalabalık grupta kamp ateşi birden fazla ateşe bölünür.
///
/// Sahip kararı (2026-12-02): grup 30 kişiye kadar büyüyebilir; tek ateşin
/// başına en fazla [kCampfireSeatsPerFire] kişi oturur (elle ayarlı oturma
/// düzenleri 1–8 için var, bkz. `CampfireCountLayout.saved`).
///
/// * Grup [kCampfireSeatsPerFire] kişi veya daha azsa davranış değişmez: tek
///   ateş, herkes (çevrimdışı olanlar da) başında.
/// * Daha kalabalıksa yalnız **aktif** olanlar (çalışan + molada) ateşlere
///   oturur; çevrimdışı olanlar "çadırda" sayılır.
/// * Aktifler ateşlere **dengeli** dağılır: 9 kişi 8+1 değil 5+4 oturur, kimse
///   tek başına kalmaz. 30 kişi aynı anda aktifse 4 ateş olur.
const int kCampfireSeatsPerFire = 8;

/// Sahnenin bölünmüş hâli.
class CampfireSplit<T> {
  const CampfireSplit({required this.fires, required this.inTent});

  /// Her ateşin başındakiler. Asla boş liste değildir; kimse aktif değilse
  /// tek, boş bir ateş vardır.
  final List<List<T>> fires;

  /// Ateşte olmayanlar (yalnız çoklu ateş kipinde dolar).
  final List<T> inTent;

  bool get isMultiFire => fires.length > 1 || inTent.isNotEmpty;
}

/// [members] sıralı gelir (sahne adı alfabetik sıralar); sıra korunur.
CampfireSplit<T> splitCampfires<T>(
  List<T> members, {
  required bool Function(T member) isActive,
  int seatsPerFire = kCampfireSeatsPerFire,
}) {
  if (members.length <= seatsPerFire) {
    return CampfireSplit<T>(
      fires: [List<T>.unmodifiable(members)],
      inTent: const [],
    );
  }
  final active = <T>[];
  final inTent = <T>[];
  for (final m in members) {
    (isActive(m) ? active : inTent).add(m);
  }
  return CampfireSplit<T>(
    fires: balancedChunks(active, seatsPerFire),
    inTent: List<T>.unmodifiable(inTent),
  );
}

/// [items]'ı en fazla [maxPerChunk] kişilik, boyları en fazla 1 farklı
/// parçalara böler. Boş giriş tek boş parça döndürür.
List<List<T>> balancedChunks<T>(List<T> items, int maxPerChunk) {
  assert(maxPerChunk > 0);
  if (items.isEmpty) return [List<T>.unmodifiable(const [])];
  final chunkCount = (items.length / maxPerChunk).ceil();
  final base = items.length ~/ chunkCount;
  final extra = items.length % chunkCount;
  final out = <List<T>>[];
  var start = 0;
  for (var i = 0; i < chunkCount; i++) {
    final size = base + (i < extra ? 1 : 0);
    out.add(List<T>.unmodifiable(items.sublist(start, start + size)));
    start += size;
  }
  return out;
}

/// Görüntüleyenin oturduğu ateşin sırası; ateşte değilse 0.
int campfireIndexOf<T>(CampfireSplit<T> split, bool Function(T) isViewer) {
  for (var i = 0; i < split.fires.length; i++) {
    if (split.fires[i].any(isViewer)) return i;
  }
  return 0;
}

/// Sayfa sayısı sınırı yalnız güvenlik içindir (30 / 8 → en fazla 4).
int clampFireIndex(int index, int fireCount) =>
    math.max(0, math.min(index, fireCount - 1));
