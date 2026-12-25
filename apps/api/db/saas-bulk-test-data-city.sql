-- =====================================================================
-- İZMİR VE ANKARA İÇİN TOPLU TEST VERİSİ (Şehirlere göre en iyiler listesi için)
--
-- Ön koşul: saas-bulk-test-data.sql çalıştırılmış olmalı (İstanbul verisi).
-- Ilce tablosu dolu olmalı (saas-il-ilce.sql).
--
-- Eklenenler:
--   İşletme 10 (İzmir 5, Ankara 5), dükkan 10, kuaför 20, hizmet 60,
--   randevu ~800, değerlendirme (her kuaför için 3'ten fazla).
-- Tüm kayıtlar TEST olarak işaretlidir: e-posta bulk-*@test.local, şifre Test1234!
-- Silmek için: saas-bulk-test-cleanup.sql (aynı bulk-*@test.local kuralıyla bulur).
-- =====================================================================

SET NAMES utf8mb4;
SET time_zone = '+00:00';
-- Rastgele değerler satır başına bir kez üretilsin (alt sorgu birleştirilirse tekrar hesaplanır).
SET optimizer_switch = 'derived_merge=off,condition_pushdown_for_derived=off';
-- Sabit tohum: aynı dosya aynı dağılımı üretir.
SET rand_seed1 = 7373, rand_seed2 = 51611;
-- Randevular @bas gününden başlar; bugünden eskiler sonuçlanmış, yeniler bekleyen veya onaylı olur.
SET @bas = CURDATE() - INTERVAL 300 DAY;
SET @admin = (SELECT MIN(`id`) FROM `User` WHERE `rol` = 'PLATFORM_ADMIN');

-- Yardımcı sayı tablosu (0-1999); dosyanın sonunda silinir.
CREATE TABLE `_sayi` (`n` INT NOT NULL PRIMARY KEY) ENGINE=InnoDB;
INSERT INTO `_sayi` (`n`)
SELECT a.n + b.n * 10 + c.n * 100 + d.n * 1000
FROM (SELECT 0 AS n UNION ALL SELECT 1 UNION ALL SELECT 2 UNION ALL SELECT 3 UNION ALL SELECT 4 UNION ALL SELECT 5 UNION ALL SELECT 6 UNION ALL SELECT 7 UNION ALL SELECT 8 UNION ALL SELECT 9) a
CROSS JOIN (SELECT 0 AS n UNION ALL SELECT 1 UNION ALL SELECT 2 UNION ALL SELECT 3 UNION ALL SELECT 4 UNION ALL SELECT 5 UNION ALL SELECT 6 UNION ALL SELECT 7 UNION ALL SELECT 8 UNION ALL SELECT 9) b
CROSS JOIN (SELECT 0 AS n UNION ALL SELECT 1 UNION ALL SELECT 2 UNION ALL SELECT 3 UNION ALL SELECT 4 UNION ALL SELECT 5 UNION ALL SELECT 6 UNION ALL SELECT 7 UNION ALL SELECT 8 UNION ALL SELECT 9) c
CROSS JOIN (SELECT 0 AS n UNION ALL SELECT 1) d;

START TRANSACTION;

-- ---------- Plan fiyatları (admin panelinden henüz girilmediyse) ----------
UPDATE `Plan` SET `aylikUcret` = 1500 WHERE `kod` = 'GOLD' AND `aylikUcret` IS NULL;
UPDATE `Plan` SET `aylikUcret` = 800 WHERE `kod` = 'SILVER' AND `aylikUcret` IS NULL;

-- ---------- İşletme sahipleri ----------
INSERT INTO `User` (`id`, `ad`, `soyad`, `telefon`, `email`, `passwordHash`, `rol`, `sifreDegismeli`)
SELECT 10000 + n, 'Test', CONCAT('Sahip ', n), CONCAT('0551', LPAD(n, 7, '0')),
       CONCAT('bulk-sahip', n, '@test.local'),
       '$2a$12$3.nDbKIYmwyZXN2h/PMR9uGDUrLE0ddzw6ogwez/ODDiaVuVxMtdO',
       'ISLETME_SAHIBI', FALSE
FROM `_sayi` WHERE n BETWEEN 41 AND 50;

-- ---------- İşletmeler (çift n Silver, tek n Gold) ----------
INSERT INTO `Isletme` (`id`, `ad`, `sahipId`, `planKod`, `durum`, `odemeGunu`, `onayTarihi`, `onaylayanId`)
SELECT 1000 + n, CONCAT('Test İşletme ', n), 10000 + n,
       IF(n % 2 = 0, 'SILVER', 'GOLD'),
       'AKTIF', 1 + (n % 28), @bas - INTERVAL 14 DAY, @admin
FROM `_sayi` WHERE n BETWEEN 41 AND 50;

-- ---------- Dükkanlar (41-45 İzmir Bornova, 46-50 Ankara Çankaya / Keçiören) ----------
INSERT INTO `Dukkan` (`id`, `isletmeId`, `ad`, `ilId`, `ilceId`, `adres`, `telefon`, `aktif`)
SELECT 1000 + n, 1000 + n, CONCAT('Test Dükkan ', n),
       IF(n <= 45, 35, 6), CASE WHEN n <= 45 THEN 35007 WHEN n % 2 = 0 THEN 6007 ELSE 6017 END,
       CONCAT('Test Mah. Test Sk. No:', n), CONCAT('0212', LPAD(n, 7, '0')), TRUE
FROM `_sayi` WHERE n BETWEEN 41 AND 50;

-- ---------- Kuaför kullanıcıları ----------
INSERT INTO `User` (`id`, `ad`, `soyad`, `telefon`, `email`, `passwordHash`, `rol`, `sifreDegismeli`)
SELECT 19000 + x.sid, 'Test', CONCAT('Kuaför ', x.n, '-', x.k), CONCAT('0552', LPAD(x.sid, 7, '0')),
       CONCAT('bulk-kuafor', 19000 + x.sid, '@test.local'),
       '$2a$12$3.nDbKIYmwyZXN2h/PMR9uGDUrLE0ddzw6ogwez/ODDiaVuVxMtdO',
       'KUAFOR', FALSE
FROM (
  SELECT a.n, k.n AS k, 1121 + (a.n - 41) * 2 + (k.n - 1) AS sid
  FROM `_sayi` a CROSS JOIN `_sayi` k
  WHERE a.n BETWEEN 41 AND 50 AND k.n BETWEEN 1 AND 2
) x;

-- ---------- Kuaförler: id 1121-1140 ----------
INSERT INTO `Stylist` (`id`, `userId`, `dukkanId`, `bio`, `photoUrl`, `slotDakika`, `aktif`)
SELECT x.sid, 19000 + x.sid, 1000 + x.n, 'Test kuaför profili', NULL, IF(RAND() < 0.5, 30, 45), TRUE
FROM (
  SELECT a.n, 1121 + (a.n - 41) * 2 + (k.n - 1) AS sid
  FROM `_sayi` a CROSS JOIN `_sayi` k
  WHERE a.n BETWEEN 41 AND 50 AND k.n BETWEEN 1 AND 2
) x;

-- ---------- Hizmetler: kuaför başına 3 (id 1000 + (kuaför id - 1000)*3 + j) ----------
INSERT INTO `Service` (`id`, `stylistId`, `ad`, `sureDk`, `fiyat`, `aktif`)
SELECT 1000 + (s.`id` - 1000) * 3 + j.n, s.`id`,
       CASE j.n WHEN 1 THEN 'Test Saç kesim' WHEN 2 THEN 'Test Sakal' ELSE 'Test Boya' END,
       CASE j.n WHEN 1 THEN 30 WHEN 2 THEN 20 ELSE 60 END,
       150 + FLOOR(RAND() * 12) * 50, TRUE
FROM `Stylist` s
JOIN `_sayi` j ON j.n BETWEEN 1 AND 3
WHERE s.`id` BETWEEN 1121 AND 1140;

-- ---------- Çalışma saatleri: Pazartesi-Cumartesi 09:00-19:00, öğle molası 13:00-14:00 ----------
INSERT INTO `WorkingHours` (`stylistId`, `gun`, `baslangic`, `bitis`, `molaBaslangic`, `molaBitis`)
SELECT s.`id`, g.n, '09:00', '19:00', '13:00', '14:00'
FROM `Stylist` s
JOIN `_sayi` g ON g.n BETWEEN 1 AND 6
WHERE s.`id` BETWEEN 1121 AND 1140;

-- ---------- Randevular: kuaför başına 40 (9 günde bir, saat 10:00 = 07:00 UTC) ----------
INSERT INTO `Appointment` (`id`, `customerId`, `stylistId`, `serviceId`, `baslangic`, `bitis`, `status`)
SELECT b.app, b.cus, b.st, b.svc, b.ts, b.ts + INTERVAL sv.`sureDk` MINUTE,
       CASE WHEN b.ts < CURDATE()
            THEN (CASE WHEN b.r1 < 0.85 THEN 'TAMAMLANDI' WHEN b.r1 < 0.93 THEN 'IPTAL' ELSE 'GELMEDI' END)
            ELSE (CASE WHEN b.r2 < 0.7 THEN 'ONAYLANDI' ELSE 'BEKLIYOR' END)
       END
FROM (
  SELECT 100000 + (s.`id` - 1000) * 100 + j.n AS app,
         30001 + FLOOR(RAND() * 1200) AS cus,
         s.`id` AS st,
         1000 + (s.`id` - 1000) * 3 + 1 + FLOOR(RAND() * 3) AS svc,
         -- Kuaförler farklı günlere dağılsın diye başlangıç günü kuaför numarasına göre kayar.
         TIMESTAMP(@bas + INTERVAL j.n * 9 + MOD(s.`id`, 9) DAY, '07:00:00') AS ts,
         RAND() AS r1,
         RAND() AS r2
  FROM `Stylist` s
  JOIN `_sayi` j ON j.n BETWEEN 0 AND 39
  WHERE s.`id` BETWEEN 1121 AND 1140
) b
JOIN `Service` sv ON sv.`id` = b.svc;

-- ---------- Değerlendirmeler: tamamlanan randevuların ~%60'ı ----------
INSERT INTO `Review` (`id`, `appointmentId`, `userId`, `stylistId`, `puan`, `yorum`, `createdAt`)
SELECT a.`id`, a.`id`, a.`customerId`, a.`stylistId`,
       CASE WHEN a.r2 < 0.45 THEN 5 WHEN a.r2 < 0.8 THEN 4 WHEN a.r2 < 0.93 THEN 3 WHEN a.r2 < 0.97 THEN 2 ELSE 1 END,
       'Test değerlendirmesi',
       a.`baslangic` + INTERVAL 1 DAY
FROM (
  SELECT ap.`id`, ap.`customerId`, ap.`stylistId`, ap.`baslangic`, RAND() AS r1, RAND() AS r2
  FROM `Appointment` ap
  WHERE ap.`id` >= 100000 AND ap.`stylistId` BETWEEN 1121 AND 1140 AND ap.`status` = 'TAMAMLANDI'
) a
WHERE a.r1 < 0.6;

-- ---------- Ödemeler: ücretli planlarda son 12 ay (%95 ödenmiş) ----------
INSERT INTO `Odeme` (`id`, `isletmeId`, `odemeTarihi`, `tutar`, `onaylayanId`, `onaylandiAt`)
SELECT x.oid, x.isl, x.due, x.tutar, @admin, TIMESTAMP(x.due, '09:00:00')
FROM (
  SELECT 100000 + (i.`id` - 1000) * 100 + m.n AS oid,
         i.`id` AS isl,
         LEAST(LAST_DAY(CURDATE() - INTERVAL m.n + 1 MONTH) + INTERVAL i.`odemeGunu` DAY,
               LAST_DAY(CURDATE() - INTERVAL m.n MONTH)) AS due,
         p.`aylikUcret` AS tutar,
         RAND() AS r
  FROM `Isletme` i
  JOIN `Plan` p ON p.`kod` = i.`planKod`
  JOIN `_sayi` m ON m.n BETWEEN 0 AND 11
  WHERE i.`id` BETWEEN 1041 AND 1050 AND i.`planKod` <> 'UCRETSIZ'
) x
WHERE x.r < 0.95 AND x.due <= CURDATE();

COMMIT;

DROP TABLE `_sayi`;
