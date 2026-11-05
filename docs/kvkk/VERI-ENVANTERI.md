# Veri Envanteri

Kaynak: `supabase/migrations`, `supabase/functions`, `app/lib`. Son kontrol: 2026-11-05.

| Veri | Nerede | Kim görür | Kime gider | Saklama |
|---|---|---|---|---|
| E-posta, giriş kimliği | `auth.users` | Yönetici | Supabase; seçilirse Google/Apple; rapor açıksa Resend | Hesapla |
| Görünen ad, avatar, hayvan | `profiles`, `avatars` (herkese açık bağlantı) | Ortak grup üyesi | Supabase | Hesapla |
| Çalışma, XP, başarım | `study_sessions` ve özet tablolar | Ortak grup üyesi | Supabase | Hesapla |
| Grup, durum, sohbet, dürtme | `group_members`, `presence`, `class_messages`, `nudges` | Grup üyesi | Supabase; dürtme metni FCM | Hesap veya grup silinene kadar |
| Destek | `feedback_tickets`, `feedback_ticket_messages`, iki bucket | Yönetici | Supabase | Kapanış + 90 gün |
| Şikâyet, yaptırım | `ugc_reports`, `moderation_*`, `report_attachments` | Yönetici | Supabase | İçerik 180–365 gün; kayıt takma kimlikle |
| Yönetim denetimi | `admin_audit_logs` | Süper yönetici | Supabase | En fazla 2 yıl |
| Cihaz | `push_devices` | Hiç kimse (sunucu) | Supabase, FCM | 45 gün kapanır, +90 gün silinir |
| Bildirim kayıtları | `notification_outbox`, `notification_deliveries` | Sunucu | Supabase, FCM | 90 gün |
| E-posta kuyruğu | `email_job_queue` | Sunucu | Supabase, Resend | 90 gün |
| Tanı verisi | Sentry | Geliştirici | Sentry (derlemede DSN varsa ve kullanıcı açtıysa) | Sağlayıcı ayarı |
| Yerel kayıtlar | Cihaz | Kullanıcı | Gitmez | Çıkış veya kaldırma |

İşlenmeyenler: reklam kimliği, konum, rehber, takvim, mikrofon, özel nitelikli veri.

**Dikkat:** Serbest metin alanlarına (sohbet, destek) kullanıcı özel nitelikli veri yazabilir. Bu tür içerik fark edilirse moderasyon yoluyla kaldırılır.
