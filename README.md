# CodePad v0.1 — Clone Tampilan VS Code untuk iPad

**CodePad** adalah clone tampilan VS Code untuk iPad, ditulis dari nol di **SwiftUI + Monaco Editor**.
Bukan port literal codebase VS Code — baca bagian "Jujur: apa yang di-port" di bawah sebelum berharap lebih.

> Target: iPad A16, tanpa Mac. Build lewat GitHub Actions (macOS runner), sideload lewat AltStore.

## Yang sudah jadi di v0.1

| Fitur | Status |
|---|---|
| UI mirip VS Code Dark+ | ✅ Activity Bar 48px (`#333333`), Sidebar 260px (`#252526`), background editor `#1E1E1E`, Status Bar biru `#007ACC` |
| Monaco Editor (engine yang sama dipakai VS Code) | ✅ di `WKWebView`, tema `vs-dark`, minimap aktif, deteksi bahasa dari ekstensi file, bridge Swift ↔ JS (`getValue` / `setValue` / `insertText`, `contentChanged`, cursor Ln/Col) |
| File Explorer lokal | ✅ baca/tulis folder **Documents** app via `FileManager`, tree folder, buka file ke tab, buat file/folder baru, hapus (long-press / context menu) |
| Tabs + Save | ✅ tab editor dengan dot dirty, **Cmd+S** simpan, tutup tab |
| Command Palette | ✅ **Cmd+P** — cari file + perintah (Save, Settings, Toggle Terminal) |
| Status Bar | ✅ branch `main`, Ln/Col dari cursor Monaco, bahasa file aktif, UTF-8 |
| AI Agent panel (kanan, ikon sparkles) | ✅ chat ke **9router** via OpenAI-compatible `POST /v1/chat/completions` (non-streaming), `GET /v1/models` untuk daftar model, toggle sertakan file aktif, **Apply ke editor** + Copy |
| Settings 9router | ✅ **Cmd+,** — Base URL, API Key, Model, tes koneksi |
| GitHub Actions build unsigned `.ipa` | ✅ `macos-15`, Xcode 16, `CODE_SIGNING_ALLOWED=NO`, artifact `CodePad-unsigned-ipa` |

## Jujur: apa yang di-port, apa yang TIDAK

**Yang di-port (v0.1):** tampilan workbench VS Code (Activity Bar, Side Bar, tab, status bar), editor Monaco, file lokal, dan AI agent via 9router.

**Yang TIDAK di-port di v0.1 — jangan dikira ada:**

- **Extension host VS Code tidak di-port.** Tidak ada sistem extension sama sekali di v0.1. Ikon Extensions di Activity Bar sengaja abu-abu non-aktif bertuliskan **"Soon"**.
- **Terminal tidak ada di v0.1.** Panel bawah hanya bertuliskan **"Terminal — Coming Soon"**. Tidak ada terminal palsu, tidak ada SSH / code-server di v0.1.
- **Debug, LSP penuh, Git / Source Control, Search lintas file** belum ada (Search & Source Control di Sidebar hanya placeholder jujur).
- **Monaco dimuat dari CDN** (jsdelivr) — butuh internet saat pertama buka editor. Belum ada Monaco offline/bundled.
- **AI Agent non-streaming dulu** — jawaban muncul sekaligus setelah selesai. Streaming belum dites, jangan diklaim ada.

Kenapa bukan port literal 1:1? Codebase VS Code = Electron + Node.js + 4+ proses (extension host, file watcher, dsb) yang tidak bisa dipindah mentah-mentah ke Swift/iPadOS. Yang realistis di iPad adalah clone SwiftUI + Monaco seperti ini.

## Arsitektur

```
iPad (CodePad.app, SwiftUI)
├── ActivityBar / Sidebar / EditorView / StatusBar   — tampilan VS Code Dark+
├── MonacoWebView (WKWebView + Resources/monaco.html) — editor, CDN jsdelivr
├── FileStore (FileManager → Documents/)              — file lokal, sample
│     README.md / main.swift / app.js (dibuat saat pertama jalan)
├── AIAgentPanel ──► NineRouterService ──► 9router di laptop
│     POST {baseURL}/chat/completions  (OpenAI-compatible, non-streaming)
│     GET  {baseURL}/models
└── TerminalPanel — Coming Soon (v0.2)
```

File Swift: `CodePad/App/CodePadApp.swift` (entry + Cmd+S / Cmd+P / Cmd+,),
`CodePad/ContentView.swift` (layout), `CodePad/Models/` (`FileItem`, `EditorTab`, `AISettings`),
`CodePad/Services/` (`FileStore`, `NineRouterService`), `CodePad/Views/` (ActivityBar, SidebarView,
EditorView, MonacoWebView, StatusBar, AIAgentPanel, CommandPalette, SettingsView, TerminalPanel).

## Cara build & sideload

### 1. Push ke GitHub

```bash
cd vscode-ipad-port
git init
git add .
git commit -m "CodePad v0.1"
git branch -M main
git remote add origin https://github.com/yogaxdd/codepad.git
git push -u origin main
```

> Ganti `yogaxdd/codepad` kalau nama repo-nya beda. Jangan commit API key apa pun — key 9router diisi di dalam app, bukan di repo.

### 2. Trigger GitHub Actions

Push ke `main` otomatis menjalankan workflow **"Build unsigned IPA"** (`.github/workflows/build-ipa.yml`),
atau buka tab **Actions → Build unsigned IPA → Run workflow**.

Workflow: `macos-15` + Xcode 16 → `xcodebuild -project CodePad.xcodeproj -scheme CodePad -sdk iphoneos -configuration Release CODE_SIGNING_ALLOWED=NO` → `Payload/CodePad.app` di-zip jadi `CodePad-unsigned.ipa` → upload sebagai artifact.

### 3. Download .ipa

Di halaman run Actions yang sukses → **Artifacts → CodePad-unsigned-ipa** → download + unzip (di dalamnya ada `CodePad-unsigned.ipa`).

### 4. Sideload via AltStore (Windows)

1. Install **AltServer** di laptop Windows, hubungkan iPad (USB / Wi-Fi).
2. Install **AltStore** ke iPad dari AltServer (butuh Apple ID — akun gratis bisa).
3. Di iPad, buka AltStore → **My Apps → +** → pilih `CodePad-unsigned.ipa`.
4. Kalau diminta, login Apple ID yang sama seperti saat install AltStore.

**Batasan Apple ID gratis (penting):**

- App sideload harus di-**refresh tiap 7 hari** (AltStore bisa auto-refresh kalau iPad + laptop satu Wi-Fi dan AltServer jalan).
- Maksimal **3 app** sideload aktif per Apple ID gratis.
- Sertifikat bisa dicabut Apple sewaktu-waktu — kalau app tiba-tiba tidak bisa dibuka, install ulang dari AltStore.

## Cara isi 9router

9router jalan di **laptop** kamu, bukan di iPad. Pastikan laptop nyala dan 9router jalan (dashboard `http://localhost:20128`, API di port `20128`).

1. Di CodePad, buka **Settings (Cmd+,)** atau ikon gear di panel AI.
2. **Base URL:** ganti placeholder `http://100.x.x.x:20128/v1` dengan IP Tailscale laptop kamu, contoh `http://100.64.0.5:20128/v1`.
   (Cek IP Tailscale laptop di aplikasi Tailscale. Jangan expose 9router ke internet publik tanpa password/API key.)
3. **API Key:** key yang dibuat di dashboard 9router → **Endpoint & Key → Create Key**. Key disimpan di UserDefaults iPad, tidak pernah di-hardcode di repo.
4. **Model:** tekan **Tes koneksi (GET /v1/models)** — kalau berhasil, daftar model terisi dan bisa dipilih dari panel AI. Kalau gagal, ketik nama model manual (contoh nama combo/model yang aktif di 9router kamu).
5. Di panel AI, aktifkan **"Sertakan file aktif sebagai konteks"** kalau mau AI membaca file yang sedang dibuka.

## Limitasi v0.1 (diketahui)

- Monaco butuh internet (CDN jsdelivr) — offline, editor menampilkan pesan fallback.
- AI non-streaming; jawaban besar butuh menunggu sampai selesai (timeout 120 detik).
- "Apply ke editor" di v0.1 menempelkan jawaban AI di akhir file aktif (append), bukan insert persis di posisi cursor Monaco — insert-at-cursor via bridge sudah disiapkan di `monaco.html` (`insertTextAtCursor`) dan akan dipakai penuh setelah diuji di device.
- File hanya di Documents app (sandbox). Belum ada akses Files eksternal / iCloud / Git.
- Belum dites di device fisik / runner — lihat "Yang belum diverifikasi" di bawah.

## Roadmap

- **v0.2 — Terminal.** Terminal beneran (bukan palsu). Jalur yang dipertimbangkan: SSH ke laptop / code-server via Tailscale.
- **v0.3 — Extensions.** Sistem extension CodePad sendiri (bukan extension host VS Code). Baru dirancang setelah Terminal stabil.
- Setelah itu: Search lintas file, Git, Monaco offline/bundled, AI streaming.

## Yang belum diverifikasi (jujur)

- ❌ **Build belum pernah jalan di GitHub Actions runner** — project dibuat manual (tanpa Mac/Xcode di sini), jadi klaim "build lolos" belum bisa dibuat sampai satu run Actions hijau. Kalau run pertama merah, baca log `xcodebuild` — kemungkinan besar soal `project.pbxproj` manual / scheme / versi Xcode runner.
- ❌ **Belum dites di iPad fisik** — tampilan, Monaco di WKWebView, keyboard Cmd+S/Cmd+P, dan koneksi 9router via Tailscale baru bisa dipastikan setelah sideload.
- ✅ Yang sudah dicek di sini: struktur file lengkap, `project.pbxproj` menyebut semua 16 file Swift, nama scheme (`CodePad`) konsisten antara `.pbxproj` ↔ `.xcscheme` ↔ workflow YAML, `monaco.html` ada dan tidak ada placeholder kosong, workflow YAML valid.
