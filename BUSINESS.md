# Autoscript VPN — Business Model

> Dokumen komersial. Rencana teknis ada di `ROADMAP.md`.
> Aman dibagikan ke calon partner/kontraktor tanpa membocorkan roadmap internal.

**Model:** Red Hat murni — perangkat lunak gratis dan lengkap, pendapatan dari distribusi tersertifikasi, LTS, advisory, dan SLA.

---

## Prinsip

1. **Versi gratis tidak pernah dibuat lebih buruk.** Tidak ada fitur yang dikunci, tidak ada license key yang mematikan node. Kalau versi gratis dibatasi, repo akan di-fork dan reputasi rusak.
2. **Yang dijual adalah kepastian, bukan kode.** Signed build, LTS, patch cepat, SLA, dan sesuatu yang bisa ditandatangani perusahaan.
3. **Tidak ada phone-home.** Verifikasi lisensi hanya saat install/update/registrasi. Trafik user tidak pernah menyentuh infrastruktur kita.
4. **Lisensi expired tidak mematikan node.** Node turun ke Community — berhenti dapat update channel dan prioritas tiket. Sama seperti langganan RHEL habis.
5. **Tidak ada DRM.** Apache-2.0 tidak bisa dipaksakan dengan kunci teknis; yang menahan pelanggan adalah LTS + advisory + SLA.

---

## Unit yang dijual

**Satu node = satu VPS yang menjalankan autoscript.** Bukan per user, bukan per GB, bukan per akun.

Alasan: reseller bisa menghitungnya (5 VPS = 5 node), dan biaya support mengikuti jumlah node, bukan jumlah user di dalamnya.

---

## Tier

| | Community | Pro | Business | Enterprise |
|---|---|---|---|---|
| Source code | ✅ penuh | ✅ penuh | ✅ penuh | ✅ penuh |
| Binary prebuilt | ❌ compile sendiri | ✅ signed + SBOM | ✅ signed + SBOM | ✅ signed + SBOM |
| Channel update | `main` (rolling) | `stable` + `stable-lts` | `stable` + `stable-lts` | semua + `edge` |
| LTS backport | ❌ | ✅ 24 bulan | ✅ 24 bulan | ✅ 24 bulan + prioritas |
| Advisory CVE | setelah embargo | ✅ duluan | ✅ duluan + workaround | ✅ duluan + review privat |
| Dukungan | GitHub Issues, best-effort | S1 1×24 jam | S1 4 jam | S1 1 jam |
| Node tercakup | ∞ | 1–3 | 4–10 | 11+ |
| Health check kuartalan | ❌ | ❌ | ✅ | ✅ |
| White-label / co-marketing | ❌ | ❌ | opsional | ✅ |
| Harga indikatif / node / bulan | Gratis | Rp 200.000 | Rp 175.000 | Nego (tahunan) |

Harga adalah **anchor**, bukan keputusan final — sesuaikan setelah pre-sell. Diskon multi-node sudah tercermin di kolom Business.

**Logika penetapan harga:** biaya support per node harus jauh di bawah kerugian klien kalau node itu mati sehari. Reseller dengan 200 user aktif bisa kehilangan Rp 500.000+ per hari downtime — Rp 200.000/bulan itu murah.

---

## Add-on (one-time)

| Layanan | Harga indikatif |
|---|---|
| Instalasi + hardening node baru (EL9/EL10) | Rp 750.000 – 1.500.000 |
| Migrasi dari node lama / distro lain | Rp 1.000.000 – 2.500.000 |
| Audit keamanan + laporan | Rp 2.000.000 – 5.000.000 |
| Custom protocol / integrasi billing klien | Nego per proyek |

---

## SLA

| Severity | Definisi | Pro | Business | Enterprise |
|---|---|---|---|---|
| S1 | Node mati total, tidak bisa login/provisioning | 1×24 jam | 4 jam | 1 jam |
| S2 | Satu protokol rusak, sebagian user terdampak | 2×24 jam | 8 jam | 4 jam |
| S3 | Pertanyaan konfigurasi, bug non-kritis | best-effort | 2 hari | 1 hari |
| S4 | Feature request | — | dicatat | masuk roadmap review |

Jam layanan: 08.00–22.00 WIB. Di luar jam itu, S1 tetap direspons untuk Business dan Enterprise.

---

## Alur uang

```
Quote → kontrak (MSA + lampiran SLA) → invoice bulanan/tahunan
  → bayar (QRIS / VA / PayPal — gateway sudah ada di vpn-store)
  → entitlement diterbitkan (file lisensi Ed25519 + akses channel)
  → reminder H-30, H-7 → grace 14 hari → downgrade ke Community
```

Invoice dan penagihan menumpang gateway yang sudah berjalan. Portal baru perlu dibangun saat pelanggan lebih dari ~10 organisasi; di bawah itu invoice manual + file lisensi sudah cukup.

---

## Urutan eksekusi

1. **Pre-sell ke 4 reseller yang sudah ada** (`nadiavpn`, `farelvpn`, `FN-Rerechan02`, `sela-putri`). Tanya: "kalau saya jual support Rp X/node/bulan dengan SLA Y, kamu ambil?" Target: 3 dari 4 bilang ya sebelum menulis kode portal.
2. **Bangun yang murah dulu:** halaman harga + kontrak sederhana + kanal tiket (email/Telegram). Portal menyusul.
3. **Portal dibangun dari uang kontrak**, bukan dari tabungan.
4. **Trademark sebelum publikasi harga.** Apache-2.0 Pasal 6 tidak memberi hak merek; tanpa merek terdaftar, orang bisa jual "support Autoscript" memakai kode ini.
5. **Ekspansi segmen** setelah WireGuard jadi: kantor/CCTV/MikroTik, lalu gaming lewat `vpn-store`.

---

## KPI

| Metrik | Target 6 bulan |
|---|---|
| MRR | Rp 5–10 juta |
| Organisasi berbayar | 3–5 |
| Node tercakup | 15–25 |
| Churn bulanan | < 5% |
| Respons S1 rata-rata | < 50% dari batas SLA |
| Waktu patch CVE kritis | < 7 hari sejak embargo lepas |

---

## Yang tidak dibangun

- License server yang memanggil pulang setiap boot.
- Fitur yang dikunci di balik lisensi.
- Portal billing sebelum ada pelanggan berbayar.
- Kompetisi harga dengan fork gratis — yang dijual adalah waktu dan kepastian, bukan harga lebih murah.

---

## Catatan hukum

- Lisensi saat ini **Apache-2.0**, tidak berubah. Semua rilis yang sudah terbit (termasuk `v5.6.4`) tetap Apache-2.0 selamanya.
- Belum ada CLA; 4 kontributor eksternal memegang hak cipta atas file yang mereka ubah. CLA hanya untuk PR baru, tidak bisa retroaktif.
- Ganti lisensi (AGPL/BUSL) **tidak dianjurkan** selama modelnya Red Hat murni — bertentangan dengan prinsip #1 dan memicu kecurigaan reseller yang sudah ada.
- **Merek** adalah perlindungan yang sebenarnya, bukan lisensi.

---

## Dukungan proyek

Autoscript dikembangkan dan dipelihara secara independen.

- **Donasi / dukungan umum:** [kofi.risqinf.dev](https://kofi.risqinf.dev)
- **Pekerjaan kustom, integrasi, atau kontrak support:** [risqinf.dev](https://www.risqinf.dev)

Dukungan finansial tidak membeli pengaruh atas arah teknis, dan tidak mengubah prioritas roadmap. Untuk jaminan waktu respons, gunakan tier berbayar di atas.
