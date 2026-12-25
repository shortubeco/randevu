-- =====================================================================
-- SIFIRLAMA: Randevu projesinin TÜM tablolarını siler.
-- Geri alınamaz. Canlı test verisi dahil her şey gider.
--
-- Çalıştırma sırası:
--   1) Bu dosya (bir kez).
--   2) Sonra saas-schema.sql ve saas-il-ilce.sql.
--
-- Bu dosya şema dosyasından ayrıdır. Yanlışlıkla tekrar çalışırsa
-- yeni verileri de siler; bu yüzden ayrı tutulur.
-- MariaDB'de bu işlem geri alınamaz; önce phpMyAdmin > Dışa Aktar ile yedek alın.
-- =====================================================================

-- Tablolar yabancı anahtar sırasıyla (bağımlılar önce) silinir.
DROP TABLE IF EXISTS
  `Ayar`,
  `AdminIslem`,
  `Odeme`,
  `NotificationLog`,
  `DeviceToken`,
  `Review`,
  `Appointment`,
  `TimeOff`,
  `WorkingHours`,
  `Service`,
  `Stylist`,
  `Dukkan`,
  `Isletme`,
  `Ilce`,
  `Il`,
  `RefreshToken`,
  `User`,
  `Plan`;

-- Kontrol: aşağıdaki sorgu hiç satır dönmemeli.
-- SELECT table_name FROM information_schema.tables WHERE table_schema = DATABASE();
