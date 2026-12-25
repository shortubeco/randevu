# Randevu – Canlıya kurulum (cPanel)

Adres: **https://randevu.hakanegne.xyz** — site, panel ve API aynı adreste çalışır (API: `/api/v1`).

Gerekli dosyalar `deploy/cikti/` klasöründedir (`node deploy/paketle.mjs` üretir):

| Dosya | Ne işe yarar |
|---|---|
| `randevu-app.zip` | Uygulamanın kendisi |
| `1-kurulum.sql` | Tablolar + 81 il ve 973 ilçe |
| `2-ornek-veri.sql` | Örnek işletmeler, kuaförler, randevular, yorumlar |

`deploy/ortam-degiskenleri.txt` (git'e girmez) 4. adımda kopyalanacak gizli değerleri içerir.

## 1. Önce kontrol: "Setup Node.js App" var mı?

cPanel ana sayfasındaki arama kutusuna `node` yazın. **Setup Node.js App** çıkmalı. Çıkmıyorsa durun: bu hosting paketi uygulamayı çalıştıramaz.

## 2. Veritabanı

1. cPanel → **MySQL Databases** → *Create New Database*: ad `randevu` → **Create Database**.
2. Aynı sayfada *Add New User*: ad `randevu`, şifre **yalnızca harf ve rakam** (en az 16 karakter). `@ : / # %` gibi işaretler bağlantı adresini bozar.
3. *Add User To Database*: kullanıcıyı ve veritabanını seçin → **Add** → **ALL PRIVILEGES** → **Make Changes**.
4. cPanel ikisinin de başına hesap adınızı ekler (ör. `hesap_randevu`). Tam hâllerini not edin.
5. cPanel → **phpMyAdmin** → soldan bu veritabanını seçin → **İçe Aktar**:
   - Önce `1-kurulum.sql`, bitince `2-ornek-veri.sql`.
   - "Kısmi içe aktarma" (kesilmeye izin ver) kutusunun işareti **kaldırılmalı**.

Her dosya bir kez yüklenir.

## 3. Dosyalar

1. cPanel → **File Manager** → ev klasörü (`public_html` değil, bir üstü).
2. `randevu-app.zip` dosyasını yükleyin → sağ tık → **Extract**. `randevu-app` klasörü oluşur; içinde `dist`, `web` ve `package.json` görünmeli.
3. Zip dosyasını silin.

## 4. Uygulama

cPanel → **Setup Node.js App** → **Create Application**:

| Alan | Değer |
|---|---|
| Node.js version | 20 (yoksa 22) |
| Application mode | Production |
| Application root | `randevu-app` |
| Application URL | `randevu.hakanegne.xyz` (yanındaki kutu boş) |
| Application startup file | `dist/main.js` |

*Environment variables* bölümünde **Add Variable** ile üç değişken ekleyin. Adları ve değerleri `deploy/ortam-degiskenleri.txt` içindedir; `DATABASE_URL` satırında kullanıcı, şifre ve veritabanı adını kendinizinkiyle değiştirin.

Sonra sırayla: **Create** → sayfa yenilenince **Run NPM Install** (1–2 dakika) → **Restart**.

## 5. Kontrol

- `https://randevu.hakanegne.xyz/api/v1/health` → `{"status":"ok","database":"ok"}` yazmalı.
- `https://randevu.hakanegne.xyz` → tanıtım sayfası açılmalı.

| Görünen | Nedeni |
|---|---|
| `"database":"error"` | `DATABASE_URL` yanlış. Düzeltip **Restart**. Doğru olduğundan eminseniz `localhost` yerine `127.0.0.1` deneyin. |
| "Service Unavailable" (503) ve `stderr.log` içinde `Invalid URL` | `DATABASE_URL` yazımı hatalı: `mysql://` eksik, tırnak/boşluk var ya da şifrede `? # /` var. En kolayı: yalnızca harf-rakam şifre verip değişkeni silip yeniden eklemek. |
| "Index of /" | Application URL yanlış seçilmiş ya da uygulama başlamamış. |
| Hata sayfası (503 vb.) | `randevu-app/stderr.log` dosyasının son satırlarına bakın. |

Alan adının kökü `randevu-app` klasörüyse dosyalar dışarıdan açılabilir. File Manager > Settings > *Show Hidden Files* ile `randevu-app/.htaccess` dosyasını açıp **en alta** ekleyin:

```
RedirectMatch 404 ^/(dist|web|tmp|node_modules|stderr\.log|package.*\.json)
```

Sonra `https://randevu.hakanegne.xyz/stderr.log` açılmamalı.

## 6. İlk iş: örnek hesapların şifresi

Örnek hesapların ortak şifresi herkese açık GitHub deposunda yazıyor. **Site açılır açılmaz** `admin@test.local` ile girip `https://randevu.hakanegne.xyz/sifre-degistir` sayfasından yönetici şifresini değiştirin. Diğer örnek hesaplar yalnızca kendi örnek kayıtlarını görür.

Gerçek kullanıma geçerken phpMyAdmin'de `apps/api/db/saas-cleanup-keep-admin.sql` çalıştırılır: yönetici, planlar, havale ayarı ve il/ilçe dışında **her şeyi kalıcı olarak siler** (önce Dışa Aktar ile yedek alın).

## 7. Randevu hatırlatmaları (cron)

cPanel → **Cron Jobs** → *Once Per Fifteen Minutes* → komut `deploy/ortam-degiskenleri.txt` içinde hazırdır.

## Güncelleme

1. Bilgisayarda `apps/api` ve `apps/web` içinde `npm run build`, sonra `node deploy/paketle.mjs`.
2. File Manager'da `randevu-app` içindeki `dist` ve `web` klasörlerini silin, yeni zip'i ev klasöründe açın.
3. Setup Node.js App → **Restart** (bağımlılık değiştiyse önce **Run NPM Install**). SQL dosyaları tekrar yüklenmez.
