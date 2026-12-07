# Arkael Gaming AI

Modul gaming universal untuk HP Android yang sudah di-root (Magisk / KernelSU).
Modul ini membaca spek HP kamu — chipset, RAM, versi Android, governor CPU yang
tersedia — lalu menerapkan tuning CPU, GPU, RAM, dan thermal yang cocok.

AI Arkael yang menyusun profil tuningnya sesuai spek HP kamu — gratis,
tanpa token, tanpa perlu isi apa pun. Bila Arkael AI tidak terjangkau,
modul tetap jalan memakai profil bawaan.

## Fitur

- **Auto-tune per perangkat**: deteksi SoC, RAM, core CPU, governor, dan batas
  frekuensi saat instalasi, lalu tuning disesuaikan dengan HP itu.
- **AI Arkael (gratis, tanpa token)**: kirim spek perangkat ke Arkael AI, terima profil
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
- **Tanya AI**: chat dengan Arkael AI yang membaca kondisi HP saat kamu bertanya
  (hanya baca, tidak mengubah apa pun).
- **WebUI** 4 tab (Beranda, Game, Tanya AI, Setelan) dalam dua bahasa
  (Indonesia/English, tombol ID/EN di atas). Server lokal hanya di
  `127.0.0.1:8765`.
- **Aman**: hanya menulis ke path sysfs/proc yang benar-benar ada di
  perangkat; semua nilai divalidasi dulu.

## Instalasi

1. Unduh ZIP modul dari halaman Releases repo ini.
2. Flash ZIP di Magisk atau KernelSU, lalu reboot.
3. Buka WebUI modul (di daftar modul Magisk/KernelSU).
4. Pilih mode, tekan **Terapkan Sekarang**.

Tidak perlu token apa pun. Semua fitur AI memakai Arkael AI (gratis,
200rb token/hari); tidak ada kunci yang tersimpan di HP.

## Cara kerja AI

Saat tuning (boot pertama, ganti mode, atau tombol Terapkan), modul
mengirim spek perangkat + mode ke Arkael AI (model `arkael-ai`,
endpoint OpenAI-compatible, tanpa kunci — memakai gerbang gratis)
dengan instruksi membalas HANYA baris `KEY=VALUE`. Balasan disaring:

- kunci harus ada di allowlist (`cpu_governor`, `cpu_max_freq`,
  `cpu_min_freq`, `gpu_governor`, `gpu_max_freq`, `swappiness`,
  `dirty_ratio`, `read_ahead_kb`);
- nilai numerik harus dalam rentangnya;
- governor harus ada di daftar governor perangkat itu sendiri;
- baris lain (penjelasan, markdown, suntikan shell) dibuang.

Bila tidak ada jaringan, Arkael AI gagal, atau balasannya
tidak valid, modul memakai profil bawaan berdasarkan tier RAM
(<=4 GB / 6-8 GB / >=12 GB) dan mode yang dipilih.

## File di perangkat

- `/data/adb/arkael_gaming/device.json` — profil perangkat hasil deteksi
- `/data/adb/arkael_gaming/mode` — mode aktif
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
- **Arkael AI tidak dipakai**: pastikan ada koneksi internet saat tuning.
  Bila gagal, profil bawaan yang dipakai dan `tune.log` mencatat sumbernya.
- **Panas / boros setelah tuning**: pindah ke mode Seimbang atau Hemat,
  lalu tekan Terapkan Sekarang.

## Build (untuk developer)

Setiap push ke `main` menjalankan workflow GitHub Actions
(`.github/workflows/build-module.yml`) yang mengemas folder `module/`
menjadi ZIP flashable dan mengunggahnya sebagai artifact. Push tag `v*`
membuat Release GitHub dengan ZIP terlampir. Jalankan manual lewat
tombol **Run workflow** di tab Actions bila ada update.

## Privasi fitur Tanya AI

Setiap pertanyaan mengirim ringkasan kondisi HP ke Arkael AI: model
dan chipset, baterai, suhu, RAM, CPU, nama package aplikasi yang sedang di
layar, daftar game, proses teratas, dan beberapa baris log modul. Jawaban AI
hanya ditampilkan, tidak pernah dieksekusi.
