# Arkael Gaming AI

Modul gaming universal untuk HP Android yang sudah di-root (Magisk / KernelSU).
Modul ini membaca spek HP kamu — chipset, RAM, versi Android, governor CPU yang
tersedia — lalu menerapkan tuning CPU, GPU, RAM, dan thermal yang cocok.

Bila kamu mengisi token Gemini, AI Gemini yang menyusun profil tuningnya
sesuai spek HP kamu. Tanpa token pun modul tetap jalan memakai profil bawaan.

## Fitur

- **Auto-tune per perangkat**: deteksi SoC, RAM, core CPU, governor, dan batas
  frekuensi saat instalasi, lalu tuning disesuaikan dengan HP itu.
- **AI Gemini (opsional)**: kirim spek perangkat ke Gemini, terima profil
  `KEY=VALUE`, terapkan hanya yang lolos validasi. Output AI tidak pernah
  dieksekusi — hanya nilai yang masuk allowlist dan rentang aman yang dipakai.
- **Tiga mode**: Seimbang (default), Performa, Hemat.
- **Auto Game Mode**: daftarkan game (atau minta AI mendeteksi game yang
  terpasang). Saat game dibuka, modul pindah ke profil game dan kembali normal
  saat game ditutup. Tiap game bisa punya profil AI sendiri.
- **Booster**: saat game dibuka bisa membersihkan cache RAM, menutup aplikasi
  latar, dan menyalakan Jangan Ganggu (semua bisa dimatikan).
- **Thermal guard**: bila suhu baterai melewati batas, batas CPU diturunkan
  bertahap (3 level) lalu dipulihkan setelah dingin. Baterai 15% ke bawah
  otomatis ke mode Hemat.
- **Monitor langsung**: baterai, suhu, RAM, beban dan frekuensi CPU, GPU.
- **Tanya AI**: chat dengan Gemini yang membaca kondisi HP saat kamu bertanya
  (hanya baca, tidak mengubah apa pun).
- **WebUI** 4 tab (Beranda, Game, Tanya AI, Setelan). Server lokal hanya di
  `127.0.0.1:8765`.
- **Aman**: hanya menulis ke path sysfs/proc yang benar-benar ada di
  perangkat; semua nilai divalidasi dulu.

## Instalasi

1. Unduh ZIP modul dari halaman Releases repo ini.
2. Flash ZIP di Magisk atau KernelSU, lalu reboot.
3. Buka WebUI modul (di daftar modul Magisk/KernelSU).
4. Tempel token Gemini kamu, pilih mode, tekan **Terapkan Sekarang**.

Token Gemini gratis bisa dibuat di Google AI Studio. Token hanya tersimpan
di HP kamu (`/data/adb/arkael_gaming/gemini_key`, hak akses 600) dan hanya
dikirim ke API Gemini Google (`generativelanguage.googleapis.com`).

## Cara kerja AI

Saat tuning (boot pertama, ganti mode, atau tombol Terapkan), bila token
tersedia modul mengirim spek perangkat + mode ke model Gemini terbaru (dicoba berurutan: `gemini-3.8-flash`, `gemini-3.6-flash`, `gemini-3.5-flash-lite`, `gemini-2.5-flash`; bisa dipaksa lewat file `/data/adb/arkael_gaming/gemini_model`)
dengan instruksi membalas HANYA baris `KEY=VALUE`. Balasan disaring:

- kunci harus ada di allowlist (`cpu_governor`, `cpu_max_freq`,
  `cpu_min_freq`, `gpu_governor`, `gpu_max_freq`, `swappiness`,
  `dirty_ratio`, `read_ahead_kb`);
- nilai numerik harus dalam rentangnya;
- governor harus ada di daftar governor perangkat itu sendiri;
- baris lain (penjelasan, markdown, suntikan shell) dibuang.

Bila token tidak ada, tidak ada jaringan, Gemini gagal, atau balasannya
tidak valid, modul memakai profil bawaan berdasarkan tier RAM
(<=4 GB / 6-8 GB / >=12 GB) dan mode yang dipilih.

## File di perangkat

- `/data/adb/arkael_gaming/device.json` — profil perangkat hasil deteksi
- `/data/adb/arkael_gaming/mode` — mode aktif
- `/data/adb/arkael_gaming/gemini_key` — token Gemini (600, tidak di-log)
- `/data/adb/arkael_gaming/profile_<mode>` — profil tuning terakhir per mode
- `/data/adb/arkael_gaming/tune.log` — log setiap tuning
- `/data/adb/arkael_gaming/service.log` — log boot + server WebUI

## Uninstall

Hapus modul dari Magisk/KernelSU seperti biasa. Data di
`/data/adb/arkael_gaming/` ikut terhapus. Tweak sysfs tidak bertahan setelah
reboot bila modul sudah tidak ada.

## Troubleshooting

- **WebUI tidak terbuka / status tidak termuat**: pastikan modul aktif dan HP
  sudah di-reboot sekali setelah instalasi. Cek `service.log`.
- **Tuning tidak berubah**: cek `tune.log` — bila path sysfs tidak ada di
  perangkatmu, baris itu dilewati dengan aman.
- **Gemini tidak dipakai**: pastikan token tersimpan (kartu Token menampilkan
  "Tersimpan") dan ada koneksi internet saat tuning. Bila gagal, profil
  bawaan yang dipakai dan `tune.log` mencatat sumbernya.
- **Panas / boros setelah tuning**: pindah ke mode Seimbang atau Hemat,
  lalu tekan Terapkan Sekarang.

## Build (untuk developer)

Setiap push ke `main` menjalankan workflow GitHub Actions
(`.github/workflows/build-module.yml`) yang mengemas folder `module/`
menjadi ZIP flashable dan mengunggahnya sebagai artifact. Push tag `v*`
membuat Release GitHub dengan ZIP terlampir. Jalankan manual lewat
tombol **Run workflow** di tab Actions bila ada update.

## Privasi fitur Tanya AI

Setiap pertanyaan mengirim ringkasan kondisi HP ke API Gemini Google: model
dan chipset, baterai, suhu, RAM, CPU, nama package aplikasi yang sedang di
layar, daftar game, proses teratas, dan beberapa baris log modul. Token tidak
pernah dikirim sebagai konten dan tidak pernah dicatat di log. Jawaban AI
hanya ditampilkan, tidak pernah dieksekusi.
