-- =====================================================================
-- SaaS veri modeli
-- Hedef: MariaDB 11.4 (cPanel). Aralık 2026'da PostgreSQL'den taşındı.
-- Kaynak kararlar: PROJE_PLANI.md, "SaaS Dönüşümü" bölümü.
--
-- Hiyerarşi:
--   Isletme (abonelik sahibi hesap, planı var)
--     └─ Dukkan (1 veya sınırsız, plana göre)
--          └─ Stylist (kuaför, tek dükkana bağlı)
--               ├─ Service (hizmet, kuaföre bağlı)
--               ├─ WorkingHours
--               └─ TimeOff
--
-- Plan limitleri (Plan tablosu) uygulama katmanında, Isletme satırı
-- SELECT ... FOR UPDATE ile kilitlenerek kontrol edilir (dükkan/kuaför/hizmet eklerken).
-- Bu yüzden veritabanında plan limiti için trigger yok.
--
-- Kurallar:
-- - Tablo adları büyük harfle başlar ve sunucuda (Linux) büyük/küçük harf duyarlıdır.
-- - DATETIME kolonları UTC tutar. Ekranda gösterilecek saat uygulamada İstanbul saatine çevrilir.
-- - Metinler Türkçe sıralama ile (utf8mb4_turkish_ci), kodlar ve e-posta birebir (utf8mb4_bin) karşılaştırılır.
-- - Tarih kolonlarının varsayılanı UTC olsun diye dosyanın başında oturum saat dilimi ayarlanır.
--
-- Uygulama: boş veritabanında phpMyAdmin > İçe Aktar ile. Dolu veritabanında önce saas-reset.sql.
-- =====================================================================

SET NAMES utf8mb4;
SET time_zone = '+00:00';

-- ---------- Plan (limitler sabit; fiyat admin panelinden belirlenir) ----------
-- Limitler NULL = sınırsız.
-- aylikUcret NULL = henüz belirlenmedi (admin panelinden girilir).
CREATE TABLE `Plan` (
  `kod`             VARCHAR(20) COLLATE utf8mb4_bin NOT NULL PRIMARY KEY,
  `ad`              VARCHAR(60) NOT NULL,
  `siralama`        INT NOT NULL,          -- ilçe listesi: küçük önce (Gold=1, Silver=2, Ücretsiz=3)
  `maxDukkan`       INT,                   -- işletme başına dükkan
  `maxKuaforDukkan` INT,                   -- dükkan başına kuaför
  `maxHizmetKuafor` INT,                   -- kuaför başına hizmet
  `aylikUcret`      DECIMAL(10,2),
  CONSTRAINT `Plan_kod_check` CHECK (`kod` IN ('UCRETSIZ', 'SILVER', 'GOLD')),
  CONSTRAINT `Plan_ucret_check` CHECK (`aylikUcret` >= 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_turkish_ci;

INSERT INTO `Plan` (`kod`, `ad`, `siralama`, `maxDukkan`, `maxKuaforDukkan`, `maxHizmetKuafor`, `aylikUcret`) VALUES
  ('GOLD',     'Gold',     1, NULL, NULL, NULL, NULL),
  ('SILVER',   'Silver',   2, 1,    NULL, NULL, NULL),
  ('UCRETSIZ', 'Ücretsiz', 3, 1,    1,    4,    0);

-- ---------- Türkiye il / ilçe ----------
CREATE TABLE `Il` (
  `id` INT NOT NULL AUTO_INCREMENT PRIMARY KEY,
  `ad` VARCHAR(60) NOT NULL,
  UNIQUE KEY `Il_ad_key` (`ad`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_turkish_ci;

CREATE TABLE `Ilce` (
  `id`    INT NOT NULL AUTO_INCREMENT PRIMARY KEY,
  `ilId`  INT NOT NULL,
  `ad`    VARCHAR(60) NOT NULL,
  UNIQUE KEY `Ilce_ilId_ad_key` (`ilId`, `ad`),
  -- Dukkan tablosunun ilçenin gerçekten bu ile ait olduğunu zorlamak için
  UNIQUE KEY `Ilce_id_ilId_key` (`id`, `ilId`),
  CONSTRAINT `Ilce_ilId_fkey` FOREIGN KEY (`ilId`) REFERENCES `Il` (`id`) ON DELETE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_turkish_ci;

-- ---------- Kullanıcı (giriş yapan herkes) ----------
-- rol: PLATFORM_ADMIN | ISLETME_SAHIBI | KUAFOR | MUSTERI
-- Pasiflik kullanıcıda değil, işletmede tutulur (Isletme.durum).
-- email her zaman küçük harfle yazılır (uygulama çevirir, CHECK zorlar).
CREATE TABLE `User` (
  `id`             INT NOT NULL AUTO_INCREMENT PRIMARY KEY,
  `ad`             VARCHAR(60) NOT NULL,
  `soyad`          VARCHAR(60) NOT NULL,
  `telefon`        VARCHAR(30) NOT NULL,
  `email`          VARCHAR(254) COLLATE utf8mb4_bin NOT NULL,
  `passwordHash`   VARCHAR(100) COLLATE utf8mb4_bin NOT NULL,
  `rol`            VARCHAR(20) COLLATE utf8mb4_bin NOT NULL,
  -- Kuaför ilk girişte geçici şifresini değiştirmek zorunda
  `sifreDegismeli` BOOLEAN NOT NULL DEFAULT FALSE,
  `createdAt`      DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  `updatedAt`      DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  `deletedAt`      DATETIME(3),
  UNIQUE KEY `User_email_key` (`email`),
  CONSTRAINT `User_email_check` CHECK (`email` = LOWER(`email`)),
  CONSTRAINT `User_rol_check` CHECK (`rol` IN ('PLATFORM_ADMIN', 'ISLETME_SAHIBI', 'KUAFOR', 'MUSTERI'))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_turkish_ci;

-- ---------- İşletme (abonelik hesabı) ----------
-- durum: ONAY_BEKLIYOR (kayıt sonrası, admin onayı yok)
--        AKTIF         (onaylı ve ödemesi güncel)
--        PASIF         (admin elle pasife aldı veya ödeme yapılmadı)
-- odemeGunu: ayın günü (1-31), admin belirler. Ücretsiz planda boş kalır.
-- Plan ve ödeme günü dışında hiçbir alan otomatik değişmez.
CREATE TABLE `Isletme` (
  `id`          INT NOT NULL AUTO_INCREMENT PRIMARY KEY,
  `ad`          VARCHAR(120) NOT NULL,
  `sahipId`     INT NOT NULL,
  `planKod`     VARCHAR(20) COLLATE utf8mb4_bin NOT NULL,
  `durum`       VARCHAR(20) COLLATE utf8mb4_bin NOT NULL DEFAULT 'ONAY_BEKLIYOR',
  `odemeGunu`   SMALLINT,
  `onayTarihi`  DATETIME(3),
  `onaylayanId` INT,
  `createdAt`   DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  `updatedAt`   DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  UNIQUE KEY `Isletme_sahipId_key` (`sahipId`),
  CONSTRAINT `Isletme_sahipId_fkey` FOREIGN KEY (`sahipId`) REFERENCES `User` (`id`) ON DELETE RESTRICT,
  CONSTRAINT `Isletme_planKod_fkey` FOREIGN KEY (`planKod`) REFERENCES `Plan` (`kod`) ON DELETE RESTRICT,
  CONSTRAINT `Isletme_onaylayanId_fkey` FOREIGN KEY (`onaylayanId`) REFERENCES `User` (`id`) ON DELETE SET NULL,
  CONSTRAINT `Isletme_durum_check` CHECK (`durum` IN ('ONAY_BEKLIYOR', 'AKTIF', 'PASIF')),
  CONSTRAINT `Isletme_odemeGunu_check` CHECK (`odemeGunu` BETWEEN 1 AND 31),
  -- Ücretli plan aktif edilirken ödeme günü zorunlu. Ücretsiz plan için gerekmez.
  CONSTRAINT `Isletme_aktif_odeme_gunu` CHECK (
    `durum` <> 'AKTIF' OR `planKod` = 'UCRETSIZ' OR `odemeGunu` IS NOT NULL
  )
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_turkish_ci;

-- ---------- Dükkan ----------
CREATE TABLE `Dukkan` (
  `id`         INT NOT NULL AUTO_INCREMENT PRIMARY KEY,
  `isletmeId`  INT NOT NULL,
  `ad`         VARCHAR(120) NOT NULL,
  `ilId`       INT NOT NULL,
  `ilceId`     INT NOT NULL,
  `adres`      VARCHAR(255),
  `telefon`    VARCHAR(30),
  `aktif`      BOOLEAN NOT NULL DEFAULT TRUE,
  `createdAt`  DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  `updatedAt`  DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  `deletedAt`  DATETIME(3),
  KEY `Dukkan_isletmeId_idx` (`isletmeId`),
  KEY `Dukkan_ilceId_idx` (`ilceId`, `ilId`),
  CONSTRAINT `Dukkan_isletmeId_fkey` FOREIGN KEY (`isletmeId`) REFERENCES `Isletme` (`id`) ON DELETE RESTRICT,
  CONSTRAINT `Dukkan_ilId_fkey` FOREIGN KEY (`ilId`) REFERENCES `Il` (`id`) ON DELETE RESTRICT,
  CONSTRAINT `Dukkan_ilceId_ilId_fkey` FOREIGN KEY (`ilceId`, `ilId`) REFERENCES `Ilce` (`id`, `ilId`) ON DELETE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_turkish_ci;

-- ---------- Kuaför ----------
-- Her kuaför tek dükkanda çalışır (dukkanId tek kolon).
CREATE TABLE `Stylist` (
  `id`          INT NOT NULL AUTO_INCREMENT PRIMARY KEY,
  `userId`      INT NOT NULL,
  `dukkanId`    INT NOT NULL,
  `bio`         VARCHAR(500),
  `photoUrl`    VARCHAR(500),
  `slotDakika`  INT NOT NULL DEFAULT 30,
  `aktif`       BOOLEAN NOT NULL DEFAULT TRUE,
  `createdAt`   DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  `updatedAt`   DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  `deletedAt`   DATETIME(3),
  UNIQUE KEY `Stylist_userId_key` (`userId`),
  KEY `Stylist_dukkanId_idx` (`dukkanId`),
  CONSTRAINT `Stylist_userId_fkey` FOREIGN KEY (`userId`) REFERENCES `User` (`id`) ON DELETE RESTRICT,
  CONSTRAINT `Stylist_dukkanId_fkey` FOREIGN KEY (`dukkanId`) REFERENCES `Dukkan` (`id`) ON DELETE RESTRICT,
  CONSTRAINT `Stylist_slotDakika_check` CHECK (`slotDakika` > 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_turkish_ci;

-- ---------- Hizmet (kuaföre bağlı) ----------
CREATE TABLE `Service` (
  `id`         INT NOT NULL AUTO_INCREMENT PRIMARY KEY,
  `stylistId`  INT NOT NULL,
  `ad`         VARCHAR(120) NOT NULL,
  `sureDk`     INT NOT NULL,
  `fiyat`      DECIMAL(10,2) NOT NULL,
  `aktif`      BOOLEAN NOT NULL DEFAULT TRUE,
  `createdAt`  DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  `updatedAt`  DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  `deletedAt`  DATETIME(3),
  KEY `Service_stylistId_idx` (`stylistId`),
  CONSTRAINT `Service_stylistId_fkey` FOREIGN KEY (`stylistId`) REFERENCES `Stylist` (`id`) ON DELETE RESTRICT,
  CONSTRAINT `Service_sureDk_check` CHECK (`sureDk` > 0),
  CONSTRAINT `Service_fiyat_check` CHECK (`fiyat` >= 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_turkish_ci;

-- ---------- Çalışma saatleri (gün başına birden fazla satır olabilir) ----------
CREATE TABLE `WorkingHours` (
  `id`            INT NOT NULL AUTO_INCREMENT PRIMARY KEY,
  `stylistId`     INT NOT NULL,
  `gun`           SMALLINT NOT NULL,       -- 0=Pazar..6=Cumartesi
  `baslangic`     VARCHAR(5) NOT NULL,     -- HH:mm
  `bitis`         VARCHAR(5) NOT NULL,
  `molaBaslangic` VARCHAR(5),
  `molaBitis`     VARCHAR(5),
  KEY `WorkingHours_stylistId_gun_idx` (`stylistId`, `gun`),
  CONSTRAINT `WorkingHours_stylistId_fkey` FOREIGN KEY (`stylistId`) REFERENCES `Stylist` (`id`) ON DELETE RESTRICT,
  CONSTRAINT `WorkingHours_gun_check` CHECK (`gun` BETWEEN 0 AND 6)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_turkish_ci;

-- ---------- İzin ----------
CREATE TABLE `TimeOff` (
  `id`         INT NOT NULL AUTO_INCREMENT PRIMARY KEY,
  `stylistId`  INT NOT NULL,
  `baslangic`  DATETIME(3) NOT NULL,
  `bitis`      DATETIME(3) NOT NULL,
  `sebep`      VARCHAR(255),
  KEY `TimeOff_stylistId_baslangic_idx` (`stylistId`, `baslangic`),
  CONSTRAINT `TimeOff_stylistId_fkey` FOREIGN KEY (`stylistId`) REFERENCES `Stylist` (`id`) ON DELETE RESTRICT,
  CONSTRAINT `TimeOff_aralik_check` CHECK (`bitis` > `baslangic`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_turkish_ci;

-- ---------- Randevu ----------
-- Pasif işletmenin randevuları silinmez; yeni randevu alınamaz (uygulama kontrolü).
CREATE TABLE `Appointment` (
  `id`          INT NOT NULL AUTO_INCREMENT PRIMARY KEY,
  `customerId`  INT NOT NULL,
  `stylistId`   INT NOT NULL,
  `serviceId`   INT NOT NULL,
  `baslangic`   DATETIME(3) NOT NULL,
  `bitis`       DATETIME(3) NOT NULL,
  `status`      VARCHAR(20) COLLATE utf8mb4_bin NOT NULL DEFAULT 'BEKLIYOR',
  `iptalEdenId` INT,
  `notu`        TEXT,
  `createdAt`   DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  `updatedAt`   DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  `deletedAt`   DATETIME(3),
  KEY `Appointment_stylistId_baslangic_idx` (`stylistId`, `baslangic`),
  KEY `Appointment_customerId_idx` (`customerId`),
  CONSTRAINT `Appointment_customerId_fkey` FOREIGN KEY (`customerId`) REFERENCES `User` (`id`) ON DELETE RESTRICT,
  CONSTRAINT `Appointment_stylistId_fkey` FOREIGN KEY (`stylistId`) REFERENCES `Stylist` (`id`) ON DELETE RESTRICT,
  CONSTRAINT `Appointment_serviceId_fkey` FOREIGN KEY (`serviceId`) REFERENCES `Service` (`id`) ON DELETE RESTRICT,
  CONSTRAINT `Appointment_iptalEdenId_fkey` FOREIGN KEY (`iptalEdenId`) REFERENCES `User` (`id`) ON DELETE SET NULL,
  CONSTRAINT `Appointment_status_check` CHECK (`status` IN ('BEKLIYOR', 'ONAYLANDI', 'IPTAL', 'TAMAMLANDI', 'GELMEDI')),
  CONSTRAINT `Appointment_aralik_check` CHECK (`bitis` > `baslangic`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_turkish_ci;

-- ---------- Değerlendirme (kuaför bazında) ----------
CREATE TABLE `Review` (
  `id`            INT NOT NULL AUTO_INCREMENT PRIMARY KEY,
  `appointmentId` INT NOT NULL,
  `userId`        INT NOT NULL,
  `stylistId`     INT NOT NULL,
  `puan`          INT NOT NULL,
  `yorum`         VARCHAR(500),
  `createdAt`     DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  UNIQUE KEY `Review_appointmentId_key` (`appointmentId`),
  KEY `Review_stylistId_idx` (`stylistId`),
  CONSTRAINT `Review_appointmentId_fkey` FOREIGN KEY (`appointmentId`) REFERENCES `Appointment` (`id`) ON DELETE RESTRICT,
  CONSTRAINT `Review_userId_fkey` FOREIGN KEY (`userId`) REFERENCES `User` (`id`) ON DELETE RESTRICT,
  CONSTRAINT `Review_stylistId_fkey` FOREIGN KEY (`stylistId`) REFERENCES `Stylist` (`id`) ON DELETE RESTRICT,
  CONSTRAINT `Review_puan_check` CHECK (`puan` BETWEEN 1 AND 5)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_turkish_ci;

-- ---------- Cihaz ve bildirim ----------
CREATE TABLE `DeviceToken` (
  `id`            INT NOT NULL AUTO_INCREMENT PRIMARY KEY,
  `userId`        INT NOT NULL,
  `expoPushToken` VARCHAR(255) COLLATE utf8mb4_bin NOT NULL,
  `createdAt`     DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  UNIQUE KEY `DeviceToken_expoPushToken_key` (`expoPushToken`),
  CONSTRAINT `DeviceToken_userId_fkey` FOREIGN KEY (`userId`) REFERENCES `User` (`id`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_turkish_ci;

CREATE TABLE `NotificationLog` (
  `id`          INT NOT NULL AUTO_INCREMENT PRIMARY KEY,
  `userId`      INT NOT NULL,
  `randevuId`   INT,
  `tip`         VARCHAR(40) COLLATE utf8mb4_bin NOT NULL,
  `icerik`      TEXT NOT NULL,
  `gonderildi`  BOOLEAN NOT NULL DEFAULT FALSE,
  `okundu`      BOOLEAN NOT NULL DEFAULT FALSE,
  `createdAt`   DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  KEY `NotificationLog_userId_okundu_idx` (`userId`, `okundu`),
  CONSTRAINT `NotificationLog_userId_fkey` FOREIGN KEY (`userId`) REFERENCES `User` (`id`) ON DELETE CASCADE,
  CONSTRAINT `NotificationLog_randevuId_fkey` FOREIGN KEY (`randevuId`) REFERENCES `Appointment` (`id`) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_turkish_ci;

-- ---------- Oturum (refresh token, yalnızca hash) ----------
CREATE TABLE `RefreshToken` (
  `id`         INT NOT NULL AUTO_INCREMENT PRIMARY KEY,
  `userId`     INT NOT NULL,
  `tokenHash`  CHAR(64) COLLATE utf8mb4_bin NOT NULL,
  `expiresAt`  DATETIME(3) NOT NULL,
  `revokedAt`  DATETIME(3),
  `createdAt`  DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  UNIQUE KEY `RefreshToken_tokenHash_key` (`tokenHash`),
  KEY `RefreshToken_userId_idx` (`userId`),
  CONSTRAINT `RefreshToken_userId_fkey` FOREIGN KEY (`userId`) REFERENCES `User` (`id`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_turkish_ci;

-- ---------- Ödeme kaydı (admin onayı sonrası oluşur) ----------
-- Her işletme için her ödeme tarihi tek kayıt. UNIQUE, çift onayı engeller.
-- Aktif/pasif durumu bu tabloda tutulmaz; Isletme.durum değişir.
CREATE TABLE `Odeme` (
  `id`          INT NOT NULL AUTO_INCREMENT PRIMARY KEY,
  `isletmeId`   INT NOT NULL,
  `odemeTarihi` DATE NOT NULL,             -- ödemenin ait olduğu tarih (ör. 2026-11-06)
  `tutar`       DECIMAL(10,2) NOT NULL,    -- onay anındaki plan fiyatı (snapshot)
  `onaylayanId` INT NOT NULL,
  `onaylandiAt` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  UNIQUE KEY `Odeme_isletmeId_odemeTarihi_key` (`isletmeId`, `odemeTarihi`),
  KEY `Odeme_odemeTarihi_idx` (`odemeTarihi`),
  CONSTRAINT `Odeme_isletmeId_fkey` FOREIGN KEY (`isletmeId`) REFERENCES `Isletme` (`id`) ON DELETE RESTRICT,
  CONSTRAINT `Odeme_onaylayanId_fkey` FOREIGN KEY (`onaylayanId`) REFERENCES `User` (`id`) ON DELETE RESTRICT,
  CONSTRAINT `Odeme_tutar_check` CHECK (`tutar` >= 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_turkish_ci;

-- ---------- Admin denetim kaydı ----------
-- Admin'in onay, aktif/pasif, ödeme günü, plan fiyatı değişiklikleri.
-- islem örnekleri: ISLETME_ONAY, ISLETME_AKTIF, ISLETME_PASIF, ISLETME_ODEME_GUNU,
--                  ODEME_ONAY, PLAN_FIYAT
CREATE TABLE `AdminIslem` (
  `id`          INT NOT NULL AUTO_INCREMENT PRIMARY KEY,
  `adminId`     INT NOT NULL,
  `islem`       VARCHAR(40) COLLATE utf8mb4_bin NOT NULL,
  `hedefTablo`  VARCHAR(40) COLLATE utf8mb4_bin NOT NULL,   -- Isletme, Odeme, Plan
  `hedefId`     VARCHAR(40) COLLATE utf8mb4_bin NOT NULL,   -- satır id'si (Plan için kod)
  `oncekiDeger` JSON,
  `yeniDeger`   JSON,
  `createdAt`   DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  KEY `AdminIslem_hedef_idx` (`hedefTablo`, `hedefId`),
  KEY `AdminIslem_createdAt_idx` (`createdAt`),
  CONSTRAINT `AdminIslem_adminId_fkey` FOREIGN KEY (`adminId`) REFERENCES `User` (`id`) ON DELETE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_turkish_ci;

-- ---------- Sistem ayarları (anahtar-değer) ----------
-- anahtar örnekleri: 'havale' -> {"banka": "...", "alici": "...", "iban": "..."}
-- Admin panelinden yönetilir. Kayıt yoksa ödeme ekranında havale bilgisi boş gösterilir.
CREATE TABLE `Ayar` (
  `anahtar`   VARCHAR(60) COLLATE utf8mb4_bin NOT NULL PRIMARY KEY,
  `deger`     JSON NOT NULL,
  `updatedAt` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_turkish_ci;
