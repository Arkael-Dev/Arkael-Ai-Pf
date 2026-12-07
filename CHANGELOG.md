# Changelog

## v1.2.5
- Pesan tunggu tuning jujur + otomatis: "Tuning berjalan, tunggu sampai 2 menit..." dengan hitung mundur live (2:00 → 0:00) yang jalan sendiri tiap detik; bila lewat 2 menit jadi "Tuning masih berjalan...". Selama menunggu, status dicek otomatis tiap 5 detik, dan pesan berubah sendiri jadi "Tuning selesai..." begitu tune selesai.
- Tidak ada perubahan fitur lain.

## v1.2.4
- Perbaikan bug pesan "Tuning berjalan..." yang nyangkut selamanya: renderStatus tidak pernah menghapus modeMsg. Sekarang pesan berubah jadi "Tuning selesai, profil Arkael AI diterapkan." begitu last_tune berubah (berlaku juga untuk ganti mode).
- Tidak ada perubahan fitur lain.

## v1.2.3
- Perbaikan bug tuning "Server mati": status.json kini ditulis ke file sementara lalu dipindah atomik, jadi WebUI tidak pernah membaca file yang kosong/setengah tertulis saat dua tune jalan bersamaan (log HP menunjukkan dua tune 7 detik berurutan).
- Tidak ada perubahan fitur lain.

## v1.2.2
- WebUI dua bahasa (Indonesia/English): tombol ID/EN di atas, pilihan tersimpan di HP; jawaban Tanya AI ikut bahasa yang dipilih.
- Deteksi game diperbaiki dari log HP: request Arkael AI gagal karena kehabisan waktu (rute gratis lambat saat daftar aplikasi panjang). Batas request jadi 120 detik, deteksi otomatis coba 2x kalau gagal, daftar aplikasi dibatasi 200, WebUI menunggu sampai 270 detik.
- Log kini mencatat kode error request (rc + ukuran balasan) supaya penyebab gagal langsung ketahuan.

## v1.2.1
- Deteksi game diberi waktu lebih lama (tunggu sampai 120 detik, batas request AI 90 detik) karena rute gratis Arkael AI lambat saat daftar aplikasi panjang.
- Footer WebUI menampilkan versi yang benar (v1.2.1).

## v1.2.0
- Semua AI kini lewat Arkael AI (gratis, tanpa token): Tanya AI, deteksi game, profil tuning, dan profil khusus tiap game.
- Gemini dihapus total — tidak ada lagi kartu token di WebUI, tidak ada lagi kunci yang perlu diisi.
- Profil AI kini berlabel "Profil Arkael AI".

## v1.1.1
- Update otomatis: Magisk, KernelSU, dan APatch kini menawarkan versi baru langsung dari daftar modul (lewat `update.json`).
- Rilis baru kini memperbarui `update.json` secara otomatis.

## v1.1.0
- Auto Game Mode: pindah ke profil game saat game dibuka, kembali normal saat ditutup.
- Profil AI khusus tiap game dan deteksi game dengan AI.
- Thermal guard (batas CPU turun bertahap saat panas) dan hemat otomatis di baterai rendah.
- Booster: bersihkan cache RAM, tutup aplikasi latar, Jangan Ganggu.
- Monitor langsung: baterai, suhu, RAM, CPU, GPU.
- Tanya AI: chat Gemini yang membaca kondisi HP.
- WebUI 4 tab, notifikasi dengan ikon gamepad.

## v1.0.4
- Tampilan WebUI lebih ringkas.

## v1.0.3
- Token Gemini format baru (`AQ.`) diterima.
- Model Gemini diperbarui, dicoba berurutan sampai ada yang membalas.

## v1.0.2
- Logo baru, WebUI baru, notifikasi gamepad.

## v1.0.1
- Installer diganti ke standar Magisk/KernelSU sehingga modul bisa dipasang.
