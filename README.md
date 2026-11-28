# CodePad v0.3.1 — Clone Tampilan VS Code untuk iPad

**CodePad** adalah clone tampilan VS Code untuk iPad, ditulis dari nol di **SwiftUI + Monaco Editor**.
Bukan port literal codebase VS Code — baca bagian "Jujur: apa yang di-port" di bawah sebelum berharap lebih.

> Target: iPad A16, tanpa Mac. Build lewat GitHub Actions (macOS runner), sideload lewat AltStore.

## Yang sudah jadi di v0.1

| Fitur | Status |
|---|---|
| UI mirip VS Code Dark+ | ✅ Activity Bar 48px (`#333333`), Sidebar 260px (`#252526`), background editor `#1E1E1E`, Status Bar biru `#007ACC` |
| Monaco Editor (engine yang sama dipakai VS Code) | ✅ di `WKWebView`, tema `vs-dark`, minimap aktif, deteksi bahasa dari ekstensi file, bridge Swift ↔ JS (`getValue` / `setValue` / `insertText`, `contentChanged`, cursor Ln/Col) |
| File Explorer lokal | ✅ baca/tulis folder **Documents** app via `FileManager`, tree folder, buka file ke tab, buat file/folder baru, hapus (long-press / context menu) |
| **Open Folder (v0.2 — WAJIB)** | ✅ buka folder proyek apa pun dari **Files app** (`UIDocumentPicker`, `.folder`), akses security-scoped + bookmark tersimpan — edit/save **langsung ke file asli** di folder itu. Folder aktif tampil di header Explorer + tombol **Close Folder** kembali ke Documents |
| Tabs + Save | ✅ tab editor dengan dot dirty, **Cmd+S** simpan, tutup tab (tutup tab menyimpan dulu) |
| **Auto-save (v0.3)** | ✅ **ON default** — simpan otomatis 1 detik setelah berhenti mengetik; toggle di Settings → Editor. **Dot dirty 10pt bisa di-tap** untuk menyimpan file itu; kalau sudah tersimpan dot berubah jadi **X** (tutup tab) |
| **Code Search (v0.3)** | ✅ Search + Replace lintas file di folder aktif (ikon kaca pembesar): toggle **Aa** (case sensitive), **ab** (whole word), **.\*** (regex), hasil per file + nomor baris, tap hasil = buka file + lompat ke barisnya di Monaco, Replace per match + Replace All |
| **ATS fix (v0.3.1)** | ✅ **Root cause ketemu:** v0.3 berisi `NSAllowsLocalNetworking` bersamaan dengan `NSAllowsArbitraryLoads` — sejak iOS 10, kehadiran key itu membuat sistem **mengabaikan** `NSAllowsArbitraryLoads`, dan LocalNetworking hanya mengizinkan alamat lokal (bukan IP publik `43.134.95.180`). v0.3.1 **menghapus** `NSAllowsLocalNetworking`; ATS di `Info.plist` sekarang hanya berisi `NSAllowsArbitraryLoads=true` |
| **Safe area (v0.3.1)** | ✅ `.ignoresSafeArea(.all)` di `ContentView` **dihapus** — status bar iPad tidak lagi menumpuk tab bar / header. Catatan jujur: `UIRequiresFullScreen=true` tetap ada di `Info.plist`, tapi di iPadOS 27 key itu sudah diabaikan Apple (scene bisa di-resize) — jadi yang dijamin adalah konten tidak nabrak status bar di semua ukuran window, **bukan** "pasti fullscreen" |
| **Preview gambar (v0.3.1)** | ✅ File gambar (png/jpg/jpeg/gif/webp/heic/bmp/tif) dibuka sebagai **preview gambar** (nama + dimensi + ukuran file), bukan dipaksa jadi teks. File biner lain tidak lagi membuka tab kosong — muncul error jelas "File biner, tidak bisa dibuka sebagai teks". Tab gambar tidak pernah disimpan sebagai teks |
| **Satu Monaco per tab (v0.3.1)** | ✅ `MonacoWebView` diberi `.id(tab.id)` — ganti tab me-reload Monaco, tapi isi tab **dijamin benar** (sebelumnya satu web view dipakai ulang dan konten tab baru kadang tidak ter-push, editor tampak kosong). Trade-off: ganti tab sedikit lebih lambat (ratusan ms, dari cache) |
| Command Palette | ✅ **Cmd+P** — cari file + perintah (Save, Settings, Toggle Terminal) |
| Status Bar | ✅ branch `main`, Ln/Col dari cursor Monaco, bahasa file aktif, UTF-8 |
| AI Agent panel (kanan, ikon sparkles) | ✅ chat ke **9router** via OpenAI-compatible `POST /v1/chat/completions` (non-streaming), toggle sertakan file aktif, **Apply ke editor** + Copy. **v0.3: layout ala Antigravity** — empty state sapaan, input bar di bawah, model picker nama ramah |
| **Model GPT saja (v0.3)** | ✅ picker hanya 6 model: GPT 5.6 Sol, GPT 6 Sol, GPT 6 Astra, GPT 6.1 Sol, GPT 6.2 Astra, GPT 6.2 Sol (`cx/gpt-*.` dikirim sebagai ID ke API). `GET /v1/models` di Settings hanya untuk verifikasi koneksi, picker tidak mengikuti hasilnya |
| Settings 9router | ✅ **Cmd+,** — Base URL, API Key, Model (picker GPT), tes koneksi, toggle Auto-save |
| GitHub Actions build unsigned `.ipa` | ✅ `macos-15`, Xcode 16, `CODE_SIGNING_ALLOWED=NO`, artifact `CodePad-unsigned-ipa` |

## Jujur: apa yang di-port, apa yang TIDAK

**Yang di-port (v0.1):** tampilan workbench VS Code (Activity Bar, Side Bar, tab, status bar), editor Monaco, file lokal, dan AI agent via 9router.

**Yang TIDAK di-port di v0.1 — jangan dikira ada:**

- **Extension host VS Code tidak di-port.** Tidak ada sistem extension sama sekali di v0.1. Ikon Extensions di Activity Bar sengaja abu-abu non-aktif bertuliskan **"Soon"**.
- **Terminal tidak ada di v0.1.** Panel bawah hanya bertuliskan **"Terminal — Coming Soon"**. Tidak ada terminal palsu, tidak ada SSH / code-server di v0.1.
- **Debug, LSP penuh, Git / Source Control** belum ada (Source Control di Sidebar hanya placeholder jujur). **Code Search sudah ada di v0.3** — lihat tabel di atas.
- **Monaco dimuat dari CDN** (jsdelivr) — butuh internet saat pertama buka editor. Belum ada Monaco offline/bundled.
- **AI Agent non-streaming dulu** — jawaban muncul sekaligus setelah selesai. Streaming belum dites, jangan diklaim ada.

Kenapa bukan port literal 1:1? Codebase VS Code = Electron + Node.js + 4+ proses (extension host, file watcher, dsb) yang tidak bisa dipindah mentah-mentah ke Swift/iPadOS. Yang realistis di iPad adalah clone SwiftUI + Monaco seperti ini.

## Arsitektur

```
iPad (CodePad.app, SwiftUI)
├── ActivityBar / Sidebar / EditorView / StatusBar   — tampilan VS Code Dark+
├── MonacoWebView (WKWebView + Resources/monaco.html) — editor, CDN jsdelivr
├── FileStore (FileManager → root aktif)               — file lokal, sample
│     di Documents saat pertama jalan (README.md / main.swift / app.js);
│     root bisa diganti ke folder eksternal lewat Open Folder (v0.2),
│     bookmark security-scoped di UserDefaults ("codepad.folderBookmark");
│     v0.3: Auto-save (debounce 1 detik, default ON), saveTab(), jump line
│     v0.3.1: preview gambar (FileItem.isImage, EditorTab.isImage),
│     satu Monaco per tab (.id(tab.id)), safe area dihormati
├── DocumentPicker (UIDocumentPickerViewController)     — pilih folder
│     dari Files app, formSheet (aman di iPad, tanpa popover anchor)
├── SearchService (v0.3) — search/replace lintas file, NSRegularExpression
│     (Aa / whole word / regex), skip .git & node_modules, maks 200 match
├── AIAgentPanel ──► NineRouterService ──► 9router di laptop
│     POST {baseURL}/chat/completions  (OpenAI-compatible, non-streaming)
│     GET  {baseURL}/models (hanya verifikasi koneksi di v0.3)
│     Model picker v0.3 = 6 model GPT saja (AISettings.gptModels)
└── TerminalPanel — Coming Soon (roadmap berikutnya)
```

File Swift: `CodePad/App/CodePadApp.swift` (entry + Cmd+S / Cmd+P / Cmd+,),
`CodePad/ContentView.swift` (layout), `CodePad/Models/` (`FileItem`, `EditorTab`, `AISettings`
— v0.3: `GPTModel` + daftar 6 model GPT), `CodePad/Services/` (`FileStore` — v0.3: auto-save
+ jump line, `NineRouterService`, `SearchService` — v0.3), `CodePad/Views/` (ActivityBar,
SidebarView — v0.3: panel Code Search, EditorView — v0.3.1: preview gambar + .id(tab.id), MonacoWebView
— v0.3: `revealLine`, StatusBar, AIAgentPanel — v0.3: layout Antigravity, CommandPalette,
SettingsView — v0.3: toggle Auto-save + picker GPT, TerminalPanel, `DocumentPicker` — Open Folder v0.2).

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

## Cara Open Folder (v0.2)

1. Di CodePad, buka **Explorer** (ikon folder di Activity Bar kiri).
2. Pencet tombol **Open Folder…** (ikon `folder` polos di header Explorer, di kiri tombol file/folder baru).
3. Picker Files app terbuka — pilih folder proyekmu, lalu pencet **Open** / **Buka**.
   Sumber yang bisa dipilih: **iCloud Drive, On My iPad, Working Copy, USB / drive eksternal**, atau folder di app Files lain yang terdaftar sebagai File Provider.
4. Nama folder muncul di atas tree Explorer. Semua file di dalamnya bisa dibuka ke tab, diedit di Monaco, dan **Cmd+S langsung menyimpan ke file asli** di folder itu — bukan copy ke Documents.
5. Buat file/folder baru dan hapus file juga jalan di folder yang sedang dibuka.
6. **Close Folder** (di samping nama folder) untuk kembali ke Documents. Folder terakhir yang dibuka otomatis dipulihkan saat app di-restart (bookmark security-scoped).

### Batasan Open Folder di iOS (penting, bukan bug)

- **Folder harus dipilih manual dari Files app.** iOS tidak mengizinkan app membaca filesystem sembarangan seperti VS Code desktop — tidak ada akses ke `/`, folder sistem, atau folder app lain tanpa izin pengguna.
- **Folder iCloud harus sudah ter-download.** Kalau file di iCloud cuma ada di cloud (ikon awan), buka dulu filenya di Files app sampai ter-download, baru buka di CodePad. File yang belum ter-download akan gagal dibaca (CodePad menampilkan error, tidak crash).
- **Bookmark bisa hilang** setelah app dihapus / reinstall, setelah iOS mencabut izin, atau kalau folder sumbernya dihapus / USB dicabut. Kalau terjadi, buka ulang foldernya lewat Open Folder… — data di folder tidak hilang, yang hilang cuma izin aksesnya.
- **Folder besar / sangat dalam:** tree Explorer dibatasi kedalaman 8 level dan 1000 item per folder supaya UI tidak freeze. File di luar batas itu tetap ada di disk — buka subfoldernya langsung.
- **File gambar** (png/jpg/webp/dll) dibuka sebagai preview gambar (v0.3.1). **File biner lain** (zip, dsb) tidak bisa dibuka sebagai teks — CodePad menampilkan pesan error jelas dan tidak membuka tab kosong.
- Folder Documents app tetap terlihat di Files app (`UIFileSharingEnabled` + `LSSupportsOpeningDocumentsInPlace`), jadi file sample bisa diambil dari luar.

## Cara isi 9router

9router jalan di **laptop** kamu, bukan di iPad. Pastikan laptop nyala dan 9router jalan (dashboard `http://localhost:20128`, API di port `20128`).

1. Di CodePad, buka **Settings (Cmd+,)** atau ikon gear di panel AI.
2. **Base URL:** ganti placeholder `http://100.x.x.x:20128/v1` dengan IP Tailscale laptop kamu, contoh `http://100.64.0.5:20128/v1`.
   (Cek IP Tailscale laptop di aplikasi Tailscale. Jangan expose 9router ke internet publik tanpa password/API key.)
3. **API Key:** key yang dibuat di dashboard 9router → **Endpoint & Key → Create Key**. Key disimpan di UserDefaults iPad, tidak pernah di-hardcode di repo.
4. **Model:** pilih dari picker di bawah input panel AI (atau Settings → Model) — hanya 6 model GPT: GPT 5.6 Sol, GPT 6 Sol, GPT 6 Astra, GPT 6.1 Sol, GPT 6.2 Astra, GPT 6.2 Sol. Yang dikirim ke 9router adalah ID-nya (`cx/gpt-6-sol`, dst).
5. **Tes koneksi (GET /v1/models)** di Settings hanya untuk memastikan 9router bisa dijangkau — daftar hasil fetch TIDAK mengubah picker model.
6. **Kalau Tes koneksi masih gagal setelah update ke v0.3.1: uninstall CodePad dulu, baru install ulang.** iOS kadang tidak mengganti `Info.plist` saat install timpa, jadi aturan ATS lama (yang membatalkan `NSAllowsArbitraryLoads`) tetap dipakai. Install bersih memastikan `Info.plist` baru — yang hanya berisi `NSAllowsArbitraryLoads=true` — yang dipakai.
6. Di panel AI, aktifkan **"Sertakan file aktif sebagai konteks"** kalau mau AI membaca file yang sedang dibuka.

## Cara pakai Auto-save & Code Search (v0.3)

**Auto-save (ON default):** ketik di editor, berhenti 1 detik → file tersimpan sendiri, dot di tab hilang. Matikan lewat **Settings → Editor → Auto-save**. **Cmd+S** tetap jalan kapan saja, dan **tap dot putih di tab** untuk menyimpan file itu secara manual. Kalau tab ditutup (X), isinya disimpan dulu.

**Code Search:** buka ikon **kaca pembesar** di Activity Bar kiri.
1. Ketik kata di field **Search**, tekan Enter. Toggle **Aa** = bedakan huruf besar/kecil, **ab** = kata utuh saja, **.\*** = regex (kalau regex-nya salah, muncul pesan error dan pencarian tidak jalan).
2. Hasil dikelompokkan per file: nama file + jumlah match, tiap match menampilkan nomor baris + cuplikan baris. Tap satu match → file terbuka di editor dan cursor lompat ke baris itu (tengah layar Monaco).
3. Isi field **Replace**, lalu **Replace** di samping satu match (ganti itu saja) atau **Replace All** (ganti semua match di semua file). File yang sedang terbuka di tab ikut diperbarui isinya.

Batasan Search: tidak mencari di folder `.git`, `node_modules`, `.build`, `DerivedData`, dan sejenisnya; file biner dan file > 1 MB dilewati; hasil dibatasi **200 match pertama**. Replace All memakai penggantian literal — tanda `$` di teks pengganti tidak dibaca sebagai backreference regex.

## Limitasi v0.1 (diketahui)

- Monaco butuh internet (CDN jsdelivr) — offline, editor menampilkan pesan fallback.
- AI non-streaming; jawaban besar butuh menunggu sampai selesai (timeout 120 detik).
- "Apply ke editor" di v0.1 menempelkan jawaban AI di akhir file aktif (append), bukan insert persis di posisi cursor Monaco — insert-at-cursor via bridge sudah disiapkan di `monaco.html` (`insertTextAtCursor`) dan akan dipakai penuh setelah diuji di device.
- File hanya di Documents app (sandbox) di v0.1 — **di v0.2 sudah bisa Open Folder eksternal**, lihat cara di atas. Git belum ada.
- Belum dites di device fisik / runner — lihat "Yang belum diverifikasi" di bawah.

## Roadmap

- **v0.2 — Open Folder.** ✅ SELESAI.
- **v0.3 — Auto-save + panel AI GPT + Code Search.** ✅ SELESAI.
- **v0.3.1 — Fix ATS + safe area + preview gambar + satu Monaco per tab.** ✅ SELESAI di versi ini (berdasarkan tes Yoga di iPad 28 Nov 2026).
- **Berikutnya — Terminal.** Terminal beneran (bukan palsu). Jalur yang dipertimbangkan: SSH ke laptop / code-server via Tailscale.
- **Berikutnya — Extensions.** Sistem extension CodePad sendiri (bukan extension host VS Code). Baru dirancang setelah Terminal stabil.
- Setelah itu: Git, Monaco offline/bundled, AI streaming.

## Yang belum diverifikasi (jujur)

- ❌ **Build belum pernah jalan di GitHub Actions runner** — project dibuat manual (tanpa Mac/Xcode di sini), jadi klaim "build lolos" belum bisa dibuat sampai satu run Actions hijau. Kalau run pertama merah, baca log `xcodebuild` — kemungkinan besar soal `project.pbxproj` manual / scheme / versi Xcode runner.
- ❌ **Belum dites di iPad fisik** — tampilan, Monaco di WKWebView, keyboard Cmd+S/Cmd+P, dan koneksi 9router via Tailscale baru bisa dipastikan setelah sideload.
- ✅ Yang sudah dicek di sini: struktur file lengkap, `project.pbxproj` menyebut semua 18 file Swift (termasuk `SearchService.swift` baru di v0.3), nama scheme (`CodePad`) konsisten antara `.pbxproj` ↔ `.xcscheme` ↔ workflow YAML, `monaco.html` ada dan tidak ada placeholder kosong, workflow YAML valid, `Info.plist` valid via plistlib (ATS **hanya** `NSAllowsArbitraryLoads=true`, `UIRequiresFullScreen` dari v0.1.1 tidak diubah, versi 0.3.1 / build 6), `grep ignoresSafeArea` di `CodePad/` kosong.
- ✅ **v0.3 sudah dites Yoga di iPad fisik 28 Nov 2026** (iPadOS 27.2.1, sideload via Sideloadly): Open Folder jalan (folder GTA 6 Lower Thirds terbuka), Settings + model picker GPT 6 Sol jalan — tapi ketemu 3 bug yang diperbaiki di v0.3.1 (ATS gagal lagi, status bar menumpuk tab bar, PNG tidak bisa dibaca).
- ❌ **v0.3.1 belum dites di iPad fisik / runner** — fix ATS, safe area, preview gambar, dan satu Monaco per tab baru bisa dipastikan setelah sideload v0.3.1 (idealnya install bersih, lihat catatan ATS di atas). Build GH Actions v0.3.1 juga belum jalan saat README ini ditulis.
