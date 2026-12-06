// WP-973 — uygulama on plana donunce (`resumed`) canli akislar REST ile
// aninda tazelenir.
//
// `supabase_flutter` 2.15 arka planda soketi kapatir, donuste `forceRejoin`
// yapar; ama kacan degisiklikler akisa her zaman dusmez. `resilientRealtimeStream`
// `resumed` gorunce kisa debounce sonrasi mevcut REST `refresh()` yolunu
// calistirir; kanali yeniden kurmaz (rejoin paketin isi).
//
// Olculenler: resume'da refresh; debounce; arka plan durumlarinda cagri yok;
// iptal sonrasi dinleyici kalmaz; gercek binding gozlemcisiyle uctan uca.

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';

import 'package:online_study_room/data/repositories/supabase/resilient_stream.dart';

class _Harness {
  _Harness() {
    sub = resilientRealtimeStream<int>(
      realtime: () {
        final c = StreamController<int>();
        live.add(c);
        return c.stream;
      },
      fetch: () async => ++fetches,
      appLifecycle: lifecycle.stream,
    ).listen(seen.add);
  }

  final lifecycle = StreamController<AppLifecycleState>.broadcast();
  final live = <StreamController<int>>[];
  final seen = <int>[];
  var fetches = 0;
  late final StreamSubscription<int> sub;
}

void main() {
  group('WP-973 on plana donuste tazeleme', () {
    test('resumed -> debounce sonrasi REST refresh cagrilir, kanal yeniden '
        'kurulmaz', () {
      fakeAsync((async) {
        final h = _Harness();
        async.flushMicrotasks();
        expect(h.fetches, 1, reason: 'ilk dinlemede REST cekimi');
        expect(h.live.length, 1);

        h.lifecycle.add(AppLifecycleState.resumed);
        async.elapse(const Duration(milliseconds: 499));
        expect(h.fetches, 1, reason: 'debounce dolmadan cagri yok');
        async.elapse(const Duration(milliseconds: 1));
        expect(h.fetches, 2);
        expect(h.seen, [1, 2]);
        expect(h.live.length, 1, reason: 'rejoin pakete birakilir');

        h.sub.cancel();
        async.flushMicrotasks();
      });
    });

    test('art arda resume tek cekime iner (debounce)', () {
      fakeAsync((async) {
        final h = _Harness();
        async.flushMicrotasks();

        for (var i = 0; i < 5; i++) {
          h.lifecycle.add(AppLifecycleState.resumed);
          async.elapse(const Duration(milliseconds: 200));
        }
        expect(h.fetches, 1, reason: 'her resume zamanlayiciyi yeniler');
        async.elapse(const Duration(milliseconds: 300));
        expect(h.fetches, 2);
        async.elapse(const Duration(seconds: 5));
        expect(h.fetches, 2, reason: 'fazladan cekim yok');

        h.sub.cancel();
        async.flushMicrotasks();
      });
    });

    test('paused/inactive/hidden/detached cagri yapmaz; bekleyen tazeleme '
        'arka plana geciste iptal olur', () {
      fakeAsync((async) {
        final h = _Harness();
        async.flushMicrotasks();

        for (final s in [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
          AppLifecycleState.detached,
        ]) {
          h.lifecycle.add(s);
        }
        async.elapse(const Duration(seconds: 2));
        expect(h.fetches, 1);

        // Resume ardindan 500 ms dolmadan tekrar arka plana gidildi.
        h.lifecycle.add(AppLifecycleState.resumed);
        async.elapse(const Duration(milliseconds: 300));
        h.lifecycle.add(AppLifecycleState.inactive);
        h.lifecycle.add(AppLifecycleState.paused);
        async.elapse(const Duration(seconds: 2));
        expect(h.fetches, 1, reason: 'arka planda hicbir sey cagrilmaz');

        h.sub.cancel();
        async.flushMicrotasks();
      });
    });

    test('iptal sonrasi yasam dongusu dinleyicisi ve zamanlayici kalmaz', () {
      fakeAsync((async) {
        final h = _Harness();
        async.flushMicrotasks();
        expect(h.lifecycle.hasListener, isTrue);

        h.lifecycle.add(AppLifecycleState.resumed);
        async.elapse(const Duration(milliseconds: 100));
        h.sub.cancel();
        async.flushMicrotasks();

        expect(h.lifecycle.hasListener, isFalse);
        expect(async.pendingTimers, isEmpty);
        async.elapse(const Duration(seconds: 2));
        expect(h.fetches, 1, reason: 'iptalden sonra bekleyen cekim yok');
      });
    });
  });

  group('WP-973 gercek binding gozlemcisi', () {
    testWidgets('binding resumed bildirince tazeler, iptalden sonra tazelemez', (
      tester,
    ) async {
      var fetches = 0;
      final live = StreamController<int>();
      final seen = <int>[];
      final sub = resilientRealtimeStream<int>(
        realtime: () => live.stream,
        fetch: () async => ++fetches,
      ).listen(seen.add);
      await tester.pump();
      expect(fetches, 1);

      final binding = tester.binding;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 1));
      expect(fetches, 1, reason: 'arka planda cagri yok');

      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(kResilientResumeDebounce);
      await tester.pump();
      expect(fetches, 2);
      expect(seen, [1, 2]);

      // Iptal future'i beklenmez (sahte saat icinde root zone'a bagli
      // olabilir); temizlik `cancel()` cagrisinda senkron yapilir.
      unawaited(sub.cancel());
      await tester.pump();
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 1));
      expect(fetches, 2, reason: 'iptal edilen akis gozlemciden cikmis olmali');
    });
  });
}
