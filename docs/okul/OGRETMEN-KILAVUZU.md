# Öğretmen Kılavuzu — Odak Kampı

Bu kılavuz, sınıfınızı Odak Kampı'nda bir araya getirmeniz için adım adım yazıldı. Ekran adları uygulamadakiyle aynıdır (sürüm 1.0.89).

> **Önemli:** 30 kişilik grup **1.0.89 sürümüyle** açılır. Eski sürümde grup en fazla 8 kişi olur. Grubu açmadan önce uygulamanızın güncel olduğundan emin olun: Google Play → Odak Kampı → **Güncelle**.

---

## 1. Sınıf grubunu açın (30 kişiye kadar)

1. Uygulamayı açın, kendi hesabınızla giriş yapın.
2. Alttaki **Gruplar** sekmesine geçin. Henüz grubunuz yoksa **Grup oluştur**'a dokunun. Başka bir grubunuz varsa üstteki grup adına dokunun, açılan menüden **Grup oluştur**'u seçin.
3. **Grup adı** yazın (örneğin "9-A Ders Kampı").
4. Görünürlük olarak **Gizli**'yi seçin ("Yalnızca davet kodu olan kişiler katılabilir"). Gizli grup **30 kişiye** kadar büyür.
   - **Herkese açık**'ı seçmeyin: açık gruplar en fazla 8 kişi olur ve herkes bulup katılabilir.
5. **Grup oluştur**'a dokunun. "Grup oluşturuldu." yazısını görürsünüz. Grubu açan kişi olarak **Yönetici** siz olursunuz.

## 2. Davet kodunu öğrencilerle paylaşın

1. **Gruplar** sekmesinde sağ üstteki **Ayarlar** (dişli) simgesine dokunun.
2. **Davet kodu** burada yazar. Kodun yanındaki **Daveti paylaş** ile kodu WhatsApp vb. üzerinden gönderebilirsiniz. Giden mesajda katılma tarifi de vardır.
3. Öğrencilere ayrıca **"Nasıl katılırım"** sayfasını verin (`docs/okul/NASIL-KATILIRIM.md`). İçindeki `[DAVET KODU]` yerine kodunuzu yazın.
4. Kod istenmeyen birinin eline geçerse aynı ekrandaki **Kodu yenile** ile yeni kod üretin. Eski kod hemen çalışmaz olur. Yeni kodu sınıfla yeniden paylaşın.

## 3. İlk derste kayıtları 2–3 parti hâlinde yaptırın

Okulun Wi-Fi'ında bütün öğrenciler internete **aynı adresten** çıkar. 30 kişi aynı dakikada kayıt olmaya çalışırsa sunucu kısa bir süre "çok fazla deneme" hatası verebilir.

- Sınıfı **10'ar kişilik** gruplara ayırın. Bir grup kayıt olup davet koduyla gruba katılsın, **5 dakika** sonra sıradaki grup başlasın.
- Hata alan öğrenci birkaç dakika bekleyip tekrar denesin. İsterse kendi mobil verisiyle de kayıt olabilir (o zaman sınıra takılmaz).
- Kayıtta öğrenci **"13 yaşını doldurdum"** kutusunu işaretlemek zorundadır.
- Öğrencilere **görünen ad** olarak yalnız adlarını yazmalarını söyleyin. Soyadı ve okul numarası yazmasınlar.

## 4. Şifresini unutan öğrenci

Şu an "Şifremi unuttum" e-postası öğrencilere ulaşmıyor. Bunun yerine **geçici şifre** verilir.

**Yönetim paneli** yalnız uygulama **yöneticisi** hesabıyla açılır: https://manil-max.github.io/online-study-room/admin/
Bu yetki tüm uygulamayı kapsar. Yetkiniz yoksa öğrencinin **e-posta adresini** Anıl'a iletin, geçici şifreyi o versin.

Yetkiniz varsa:

1. Paneli açın, yönetici hesabıyla giriş yapın.
2. Soldan **Kullanıcılar**'ı seçin. Arama kutusuna (**Ad veya e-posta ara**) öğrencinin e-postasını yazın.
3. Öğrencinin satırında **Geçici şifre ver**'e basın. Kısa bir gerekçe yazın (örneğin "öğrenci şifresini unuttu").
4. Ekranda **tek bir kez** bir şifre görünür. Bunu öğrenciye yüz yüze ya da özelden iletin. Bu şifre bir daha gösterilmez.
5. Öğrenci bu şifreyle giriş yapsın, sonra **Profil → Hesabım → Şifre Değiştir**'den kendi şifresini koysun.

## 5. Sorunlu bir öğrenciyi gruptan çıkarma

1. **Gruplar** sekmesinde sağ üstteki **Ayarlar** (dişli) simgesine dokunun.
2. **Üyeler** listesinde öğrencinin satırındaki **⋮** (üç nokta) menüsüne dokunun.
3. İki seçenek var:
   - **Üyeyi çıkar**: Gruptan çıkarır. Davet koduyla tekrar katılabilir.
   - **Üyeyi yasakla**: Gruptan çıkarır. Davet koduyla bile tekrar katılamaz.
4. Önce **Üyeyi çıkar** yeterlidir. Tekrar ederse **Üyeyi yasakla** kullanın. Gerekirse ardından **Kodu yenile** ile kodu değiştirin.

Bir öğrenci rahatsız edici bir mesaj ya da ad kullanırsa, öğrencinin satırına dokunun. Açılan profilde **bildir** ve **engelle** seçenekleri de vardır.

## 6. Velileri bilgilendirin

Öğrenciler 18 yaşından küçük olduğu için velilere tek sayfalık bilgilendirmeyi (`docs/okul/VELI-BILGILENDIRME.md`) dağıtın. Bu sayfada uygulamanın ne yaptığı, hangi bilgileri tuttuğu ve verilerin nasıl sildirileceği anlatılıyor.

- Yazdırıp öğrenciyle eve gönderebilir ya da veli WhatsApp grubunda paylaşabilirsiniz.
- Okulunuzda böyle bir uygulamanın önerilmesi için idarenin onayı gerekiyorsa paylaşmadan önce alın.
- Velinin sorusu olursa uygulamadaki **Profil → Gizlilik politikası** sayfasındaki iletişim adresine yazabilir.

## Kısa kontrol listesi

- [ ] Uygulama 1.0.89'a güncellendi
- [ ] **Gizli** grup açıldı, davet kodu alındı
- [ ] "Nasıl katılırım" sayfasına kod yazıldı, öğrencilere verildi
- [ ] Veli bilgilendirmesi dağıtıldı (ve gerekiyorsa idare onayı alındı)
- [ ] İlk derste kayıt 10'ar kişilik partilerle yapıldı
