# CodePad v1.9.0 — Clone Tampilan VS Code untuk iPad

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
| **AI Diff View (v0.4)** | ✅ Perubahan AI tampil sebagai **diff merah/hijau** (merah = baris lama yang dihapus, hijau = baris baru dari AI) di sheet **DiffView**, dengan tombol **Accept** (terapkan ke file aktif) dan **Revert** (buang perubahan, file lama tetap utuh) + Copy hasil baru. Diff dihitung dengan LCS baris-per-baris (`DiffService`, tanpa library luar). Tombol **Lihat Diff** muncul di bawah jawaban AI kalau jawaban mengandung blok kode ```; blok yang dipakai adalah **blok kode terbesar** di jawaban (kemungkinan besar file lengkap) |
| **Model GPT saja (v0.3)** | ✅ picker hanya 6 model: GPT 5.6 Sol, GPT 6 Sol, GPT 6 Astra, GPT 6.1 Sol, GPT 6.2 Astra, GPT 6.2 Sol (`cx/gpt-*.` dikirim sebagai ID ke API). `GET /v1/models` di Settings hanya untuk verifikasi koneksi, picker tidak mengikuti hasilnya |
| Settings 9router | ✅ **Cmd+,** — Base URL, API Key, Model (picker GPT), tes koneksi, toggle Auto-save |
| **Find in file (v1.0)** | ✅ **Cmd+F** / tombol kaca pembesar di tab bar — cari di file aktif, Prev/Next, hitungan "n dari N", toggle Aa (case sensitive), lompat ke baris match di Monaco |
| **Editor settings (v1.0)** | ✅ Word Wrap toggle, Minimap toggle, ukuran font 12/14/16/18, tema editor (Dark / Light / Monokai / Solarized Dark) — di Settings → Editor, tersimpan di UserDefaults, diterapkan langsung ke Monaco |
| **Breadcrumbs (v1.0, bisa diklik di v1.9)** | ✅ Bar path di atas tab: `root › subfolder › file` — **v1.9: tap segmen folder = buka folder itu di Explorer** (rantai folder di-expand + highlight biru 2,5 detik; Sidebar pindah ke tab Explorer kalau sedang di tab lain). Path tetap disalin ke clipboard seperti dulu. Tap segmen file = tidak ada aksi. Pilihan implementasi (jujur): expand + highlight di tree yang sudah ada — BUKAN ganti root sementara (itu berisiko merusak FileStore) dan bukan buka di Files app |
| **Split editor (v1.0)** | ❌ **SKIP sengaja** — dua WKWebView untuk tab yang sama berisiko saling menimpa konten (Monaco `setValue()` me-reset undo stack + kursor di pane lain, keystroke bisa tertimpa saat Swift mem-push teks). Tanpa tes di device, split dua arah yang aman tidak bisa diklaim. Tidak ada split read-only palsu |
| **Explorer lengkap (v1.0)** | ✅ Context menu: **Rename** (tab terbuka ikut pindah nama), **Duplicate** (`<nama> copy`, `copy 2`…), **Copy Path**, Hapus. **Open File…** — buka satu file dari Files, edit + save kembali ke lokasi aslinya (fallback: simpan copy ke folder aktif kalau akses habis). **Open Recent** — 5 folder terakhir di bawah banner Explorer. **Session restore** — tab yang terbuka dipulihkan otomatis saat app di-restart |
| **New File from Template (v1.0)** | ✅ Saat buat file baru pilih template: Kosong, Swift, JavaScript, Python, HTML, Markdown, JSON — masing-masing starter yang valid |
| **Extensions bawaan (v1.0)** | ✅ Panel Extensions (ikon kotak di Activity Bar) — **BUKAN Marketplace VS Code**, tapi 4 extension yang benar-benar jalan: **Theme Pack** (4 tema), **Snippet Pack** (16 snippet Swift/JS/Python/HTML/Markdown/JSON — tap = copy + sisipkan ke editor), **Word Count** (kata/baris/karakter di Status Bar), **TODO Highlighter** (daftar TODO/FIXME di folder aktif, tap = buka file di barisnya). Masing-masing bisa di-Enable/Disable |
| **AI chat history + streaming + @-mention (v1.0)** | ✅ Riwayat chat tersimpan (maks 50 pesan, tetap ada setelah restart), tombol **New Chat**. Jawaban AI di-**streaming** (SSE, `stream: true`) dengan fallback otomatis ke non-streaming kalau 9router tidak mendukung stream. Tombol **+** di composer membuka picker file untuk **@-mention** (maks 3 file dilampirkan sebagai konteks, chip bisa dihapus dengan X); `@nama-file` yang diketik di input juga ikut disertakan kalau cocok |
| **Share / Export (v1.0)** | ✅ Tombol Share di Status Bar — share sheet sistem (Files, AirDrop, dll.) untuk file aktif (teks maupun gambar) |
| **Status Bar lengkap (v1.0)** | ✅ Ukuran file, jumlah baris, kata + karakter (kalau Word Count aktif), Ln/Col, bahasa, UTF-8, **Saved / Unsaved** (check hijau / dot oranye). Di layar sempit, item nice-to-have disembunyikan supaya tidak meluber |
| **Command Palette (v1.0)** | ✅ **Cmd+P** — cari file + 9 perintah nyata: Go to Line (`:12`), Toggle Word Wrap, Toggle Minimap, Change Theme, New File, Open Folder, Toggle AI Panel, Simpan, Buka Settings. Ketik `>` untuk mode perintah saja |
| **Live Server (v1.1)** | ✅ **Go Live** — server HTTP lokal beneran (`NWListener`, Network framework) di `http://localhost:8080` (otomatis coba 8081–8085 kalau 8080 terpakai), melayani file statis dari folder yang dibuka. Tombol **Go Live** di tab bar saat file aktif `.html/.htm`, panel **preview kanan** (WKWebView) yang **reload otomatis saat file disimpan** (auto-save / Cmd+S / tap dot — berlaku juga untuk css/js/gambar di bawah root), toolbar preview (Refresh, Buka di Safari, Stop), indikator **● Live :8080** di Status Bar, perintah **Go Live / Stop Live Server** di Command Palette + menu Run (Cmd+Shift+L). File di luar root (Open File single) di-serve dari folder induk file itu. iOS akan minta izin **Local Network** saat pertama start — izinkan, kalau tidak server tetap jalan di localhost tapi Safari/perangkat lain mungkin tidak bisa terhubung |
| **Terminal (v1.2)** | ✅ Panel bawah ala VS Code (ikon terminal di Status Bar / Command Palette / menu Run) — **dua lapis, jujur**: **Lokal (JS)** = JavaScript murni via JavaScriptCore di iPad (`console.log`, `print()`, hasil ekspresi ditampilkan; BUKAN Node — tanpa require/fs/npm, `.py` tidak jalan). **Remote (VPS)** = perintah shell + file `.js`/`.py` dikirim ke **codepad-runner** di VPS/laptop (folder `codepad-runner/` di repo, Python stdlib, port 20129, token `CODEPAD_TOKEN`), Node/Python beneran yang jalan di sana, output balik ke panel. Tombol **▶ Run** di tab bar untuk file `.js`/`.py` (Cmd+Shift+R), riwayat perintah (↑/↓, maks 50), `cd` dipertahankan server antar perintah, status runner (node/python) di header terminal, perintah `help`/`clear` bawaan. Settings → Terminal / Runner: mode, Runner URL (isi IP Tailscale VPS), Token, Tes runner |
| **Python lokal + Node-shim (v1.3)** | ✅ **Tanpa VPS, lokal di iPad.** **Lokal (Python)** = Python BENERAN via **Pyodide v0.26.4** (CPython di-compile ke WebAssembly, jalan di WKWebView tersembunyi, `pyodide.html` di bundle; runtime di-load dari CDN jsDelivr — butuh internet pertama kali, lalu di-cache; `print`, loop, fungsi, `import` modul stdlib murni Python jalan; tanpa pip install package native, tanpa `open()`/`input()` file lokal). Tombol **▶ Run** untuk file `.py` kini jalan lokal (mode dialihkan otomatis ke Lokal (Python) kalau sebelumnya di mode JS). **Node-shim (v1.3)** untuk JS lokal: `setTimeout`/`clearTimeout`/`setInterval`/`clearInterval` (ditunggu maks 5 detik), `process` (`argv`/`env`/`version: "local-js"`/`exit(n)`), `Buffer.from` + `.toString()` dasar (utf8/base64), `__dirname`/`__filename`; `require('x')` melempar Error jelas ("pakai Remote Runner untuk npm/require"), `fetch` TIDAK ada. Terminal kini 3 mode: Lokal (JS) / Lokal (Python) / Remote (VPS), prompt `js>` / `py>` / `$`, status Pyodide di header terminal |
| **Markdown Preview (v1.4)** | ✅ Tombol mata di tab bar saat file aktif `.md/.markdown` — panel preview kanan (seperti Live Preview) me-render Markdown lewat **marked.js v15.0.12** (CDN jsDelivr, `markdown-preview.html` di bundle, CSS gelap ala VS Code). Auto-update saat file disimpan (auto-save 1 detik tercakup) dan saat ganti tab; tombol Refresh manual. Kalau marked.js gagal load (offline), preview menampilkan pesan jelas, bukan halaman kosong |
| **Format Document (v1.4)** | ✅ Tombol kuas di tab bar / menu Edit **Cmd+Shift+F** / Command Palette — formatter bawaan Monaco (`editor.action.formatDocument`). Jalan untuk JS/JSON/HTML/CSS; bahasa tanpa formatter (mis. Swift, Python, Markdown) menampilkan pesan jujur "Tidak ada formatter untuk bahasa ini", bukan klaim berhasil. Hasil format mengalir lewat `contentChanged` seperti ketikan biasa |
| **Outline (v1.4)** | ✅ Ikon `list.bullet` di Activity Bar — daftar simbol file aktif dari `OutlineService` (regex per baris): Swift (func/class/struct/enum/protocol/extension/actor), JS/TS (function/class/const arrow/function-expression), Python (def/class), Markdown (# heading), HTML (h1–h6). Tap simbol → lompat ke barisnya. Update saat ganti tab + saat save. Bahasa lain → list kosong, tanpa ngarang simbol |
| **Riwayat File (v1.4)** | ✅ Menutup lubang v0.4 (Accept Diff tidak bisa di-undo): FileStore menyimpan snapshot isi file **sebelum Diff Accept dan Apply AI** — tombol jam di tab bar / Command Palette "Lihat Riwayat File" membuka sheet daftar snapshot (waktu + sumber + panjang konten), tap **Pulihkan** mengganti isi file dengan snapshot (snapshot saat ini ikut tersimpan dulu sebagai "Sebelum pulihkan"). Maks 10 snapshot per file, maks 100KB per snapshot. **Hanya di memori — hilang saat app ditutup** |
| **Zen Mode + cabang git asli (v1.4)** | ✅ **Zen Mode** — Command Palette / tombol di Status Bar / menu View: menyembunyikan Activity Bar + Sidebar + Status Bar, editor fullscreen; keluar lewat tombol "Keluar Zen" di pojok kanan atas editor. **Cabang git** di Status Bar kini dibaca dari `.git/HEAD` di folder aktif (`ref: refs/heads/<nama>` → nama cabang; detached → "detached"; tidak ada .git → "main" seperti dulu) |
| **Split Editor (v1.5)** | ✅ **HEADLINE v1.5** — tombol `sidebar.squares.right` di tab bar / Command Palette "Split Editor Right": kolom kanan dengan tab bar mini sendiri. Aturan keamanan (jebakan v1.0 dihindari): kolom kanan **HANYA menampilkan tab yang BERBEDA dari tab aktif kiri** — dua WKWebView tidak pernah berbagi tab yang sama, jadi tidak bisa saling menimpa konten. Tap tab kiri di tab bar mini → ditolak + pesan "File ini sudah terbuka di kiri". Kalau tab kanan ditutup / tab kiri pindah ke file yang sama, kanan otomatis pindah ke tab terbuka lain (atau state kosong + tombol "Buka File…" kalau tidak ada). Gambar tidak di-split (pesan jujur). Jalan juga di Zen Mode |
| **Go to Line (v1.5)** | ✅ Sheet "Go to Line…" — Command Palette / menu Edit **Cmd+G**: ketik nomor baris, Enter / tombol Go = lompat + kursor di baris itu + editor fokus. Nomor di-clamp 1..jumlah baris (ketik 9999 di file 100 baris = lompat ke 100). Jumlah baris ditampilkan di sheet ("dari 1–N baris"). Mode lama `:N` di Command Palette tetap jalan sebagai alternatif |
| **Format on Save + riwayat terminal (v1.5)** | ✅ **Format on Save** — toggle di Settings → Editor (default OFF): tiap save (auto-save / Cmd+S) memformat tab aktif dulu, tulis ditunda ~0,7 detik; bahasa tanpa formatter tetap tersimpan normal (tidak pernah diblokir). Close tab selalu menulis langsung (tulis tertunda akan kehilangan tab). **Riwayat terminal** — perintah terminal (maks 50) sudah tersimpan di UserDefaults `codepad.terminal.history` sejak `TerminalSettings` dibuat, jadi ↑/↓ tetap ada setelah app di-restart (hanya perintah, bukan output) |
| **Welcome page (v1.6)** | ✅ **HEADLINE v1.6** — empty state ala VS Code / Antigravity (`WelcomeView`): logo CodePad + tombol **Open Folder** / **New File** (Untitled.swift) / **Open File…** + **Recent Folders** (maks 5, tap = buka folder itu beneran, gagal → DocumentPicker) + daftar shortcut yang benar-benar ada di CodePad. Tampil saat first launch (ContentView TIDAK lagi auto-buka README) maupun saat tab terakhir ditutup. **Batasan:** tombol Open Folder mem-post `.openFolderPicker` yang didengar SidebarView — saat Zen Mode aktif (Sidebar disembunyikan), DocumentPicker tidak muncul; keluar Zen dulu |
| **Close Tab — Cmd+W (v1.6)** | ✅ Menu File **Cmd+W** + Command Palette "Close Tab" — menutup tab aktif. **Bug LuminaCode yang dibawa ke sini:** "udah ku close semua kok masih kebuka kode" — di CodePad alur `closeTab` sudah benar (`activeTabID = openTabs.last?.id` → nil saat tab terakhir ditutup; EditorView/Outline/StatusBar semuanya membaca `activeTab`, dan MonacoWebView di-key `.id(tab.id)` sehingga ikut terhapus saat `activeTab` nil — diverifikasi dengan membaca alur, bukan ditebak). Yang ditambahkan v1.6: shortcut Cmd+W-nya, Welcome page sebagai pengganti placeholder basi "CodePad v1.3.1", dan split ikut tertutup saat tab terakhir hilang (`.onChange(openTabs.isEmpty)` di ContentView). Tab dirty disimpan dulu (best-effort, tanpa dialog) — sama seperti tombol X, tidak ada ketikan yang dibuang diam-diam baik auto-save ON maupun OFF. **Risiko:** Cmd+W di iPadOS bisa direbut sistem untuk menutup window di beberapa versi — kalau tidak bereaksi, pakai Command Palette "Close Tab" |
| **Ikon + warna file (v1.6)** | ✅ `FileIcon.swift` — SF Symbol + warna per tipe file (Swift oranye, JS kuning, TS biru, Python biru, HTML oranye-merah, CSS biru, JSON kuning, Markdown abu-putih, + 20 ekstensi lain: go/rs/java/kt/php/sql/sh/xml/yaml/gambar/audio/video/pdf/zip/lock/.gitignore/.env/Dockerfile/Makefile — hanya symbol yang benar-benar ada di iOS 17+, mapping sengaja konservatif). Diterapkan di: Explorer, tab editor, hasil Search, Command Palette, tab bar mini Split Editor, @-mention AI Agent. `FileItem.iconName`/`iconColor` didelegasikan ke FileIcon (satu sumber) |
| **Go to Symbol (v1.6)** | ✅ Command Palette "Go to Symbol… (Ctrl+Shift+O)" / menu Edit **Ctrl+Shift+O** — sheet `GoToSymbolView`: daftar simbol file aktif dari `OutlineService` (Swift/JS/TS/Python/Markdown/HTML), ketik untuk filter, tap / Enter = lompat ke barisnya (`openFileAtLine` + `pendingJumpLine`, sama seperti Outline). File tanpa simbol / bahasa tak didukung → pesan jujur "Tidak ada simbol di file ini" + penjelasan, bukan list kosong. Daftar ekstensi yang didukung dipindah dari OutlineView ke `OutlineService.supportedExtensions` (satu sumber) |
| **Auto-apply AI (v1.7)** | ✅ **HEADLINE v1.7** — toggle di panel AI + Settings → AI Agent (default OFF, `codepad.ai.autoApply`): jawaban AI yang berisi blok kode file utuh LANGSUNG diterapkan ke file aktif tanpa buka sheet Diff, plus banner "AI mengubah `<file>` · +N −M — Urungkan" (10 detik / sampai user mengetik / tombol X) dan garis hijau inline di Monaco (`deltaDecorations`, baris yang ditambah AI). Urungkan = restore snapshot File History v1.4 (dibuat sebelum apply). **Pengaman:** tab tujuan ditangkap saat pesan dikirim — kalau user pindah tab atau mengedit file saat AI membalas, auto-apply DIBATALKAN dengan pesan jujur (pakai "Lihat Diff" manual). System prompt ditambah kalimat "MODE AUTO-APPLY AKTIF: kirim HANYA satu blok kode" saat toggle ON. Toggle OFF = perilaku lama (Lihat Diff → Accept/Revert manual). Baris yang DIHAPUS tidak tampil inline (sudah tidak ada di file baru) — jumlahnya hanya di banner |
| **Riwayat Chat sebagai sesi (v1.7)** | ✅ `ChatSession` — percakapan AI disimpan sebagai SESI (bukan lagi satu percakapan datar v1.0 yang hilang begitu New Chat ditekan): sheet "Riwayat Chat" dari panel AI — pilih sesi, **Rename** (alert + TextField), **Pin** (selalu di atas daftar), **Hapus** (konfirmasi). Judul otomatis dari pesan user pertama (maks 40 karakter). Maks 20 sesi, maks 50 pesan per sesi. Migrasi otomatis sekali dari riwayat datar lama (`codepad.ai.history` → satu sesi, key lama dihapus). New Chat = sesi baru, sesi lama tetap tersimpan |
| **Tema full UI + 2 tema baru (v1.7)** | ✅ Tema sekarang mengubah Monaco DAN seluruh UI SwiftUI (`UITheme.swift` — satu sumber palet): Activity Bar, Sidebar, tab bar, Status Bar, panel AI, Command Palette, Terminal, Welcome page, Split Editor. **Dark Modern** (ala vscode.dev — editor #1F1F1F, sidebar #181818) = **default baru untuk user baru**; **One Dark Pro** (editor #282C34). Total 6 tema (Dark, Light, Monokai, Solarized Dark, Dark Modern, One Dark Pro). User lama yang sudah pernah memilih tema TIDAK dipaksa pindah (tema tersimpan dihormati). **Light tetap Monaco-only** — chrome tetap gelap supaya teks putih tetap terbaca |
| **Model picker + animasi mengetik (v1.7)** | ✅ Model picker sudah di bawah dekat input sejak v0.3 — v1.7 menambah label "Model" supaya model aktif jelas. Saat AI membalas, ProgressView polos diganti animasi mengetik (tiga titik berdenyut via `TimelineView`, tanpa Timer manual). Logika kirim / streaming tidak diubah |
| **IntelliSense + toggle (v1.8)** | ✅ **HEADLINE v1.8** — saran kode otomatis Monaco (`quickSuggestions` + `suggestOnTriggerCharacters`, `EditorSettings.intelliSense`, default ON) — jalan untuk JS/TS/JSON/HTML/CSS (language service bawaan Monaco dari CDN). Toggle di Settings → Editor / menu Edit / Command Palette. Bahasa tanpa language service (Swift, Python) tetap tidak punya saran — toggle tidak mengubah itu. Command Palette "Trigger Suggest" memaksa popup muncul di kursor |
| **Zoom font (v1.8)** | ✅ **Cmd+=** / **Cmd+-** / **Cmd+0** (menu View + Command Palette) — naik/turun 1pt dalam 12...18, reset ke 14. Satu sumber dengan picker ukuran font di Settings (`EditorSettings.fontSize`, clamp di `didSet`) — nilainya selalu sinkron |
| **Save All + Rename + Recent (v1.8)** | ✅ **Save All (Cmd+Shift+S)** — semua tab teks yang dirty ditulis langsung (tanpa tunda format; format hanya untuk tab aktif); tab gambar/video dilewati. **Rename File (F2)** — sheet ganti nama file aktif (`FileStore.renameItem` yang sudah ada: tab terbuka ikut pindah URL, isi + dirty dipertahankan, nama yang sudah ada ditolak). **Recent (Ctrl+R / Cmd+R)** — sheet "Recent": 10 file terakhir + 5 folder terakhir (UserDefaults, tap = buka); seksi Recent juga muncul di Command Palette saat query kosong |
| **Problems panel (v1.8)** | ✅ **Panel bawah beneran** (bukan placeholder): diagnostics Monaco (`monaco.editor.getModelMarkers`, `onDidChangeMarkers` + lapor ulang 800ms setelah siap) + marker **TODO/FIXME/XXX/HACK** dari isi file (berlaku semua bahasa). Tap baris = lompat ke barisnya (`pendingJumpLine`). Tombol di tab bar (badge jumlah, merah kalau ada error) + Command Palette + menu View. Angka error/warning ikut tampil di Status Bar kiri (`ProblemsStore`, bukan lagi "0" hardcoded). Bahasa tanpa language service (Swift, Python) = diagnostics kosong, dilaporkan jujur sebagai "Tidak ada masalah" (bukan error) |
| **Drag & drop ke AI + sapaan + perintah / (v1.8)** | ✅ **Drag file dari Explorer ke panel AI** (`.onDrag` di `ExplorerRow` + `.onDrop` di `AIAgentPanel`) — file teks jadi lampiran @-mention (maks 3, duplikat diabaikan); folder/gambar/video ditolak dengan pesan jujur. **Sapaan AI** berdasarkan jam ("Selamat pagi/siang/sore/malam, Yoga"). **Perintah /** — ketik `/` di composer: `/fix`, `/explain`, `/test`, `/doc`, `/refactor`, `/optimize` (tap/Enter = kirim prompt lengkap; teks setelah perintah ikut ditambahkan) |
| **Video preview + menu lengkap (v1.8)** | ✅ **Video preview** — file MP4/MOV/M4V dibuka sebagai preview AVPlayer (nama + durasi + ukuran, autoplay, kontrol bawaan), bukan dipaksa jadi teks; tab video tidak pernah disimpan sebagai teks (sama seperti tab gambar). **WebM TIDAK didukung** (AVPlayer iOS tidak bisa memutar WebM) — file .webm tetap dibuka sebagai teks/biner. **Menu lengkap** — File (New File, Open Folder…, Open Recent…, Save, Save All, Rename, Close Tab), Edit (Find Cmd+F, Format, Go to Line, Go to Symbol, Toggle IntelliSense), Run, **Terminal** (menu baru), View (Command Palette, Settings, AI Panel, Terminal, Problems, Split, Zoom, Zen), Help (Tentang CodePad) |
| **Agent Mode ala opencode (v1.9)** | ✅ **HEADLINE v1.9** — port LuminaCode v2.7. Toggle di panel AI + Settings → AI Agent (default OFF, `codepad.ai.agentMode`): **(a) Konteks folder otomatis** — tiap pesan AI disertai struktur folder project (nama + path relatif, maks 200 entri, skip `.git`/`node_modules`; folder yang belum di-expand di Explorer belum terlihat — best-effort). **(b) `[READ: path]`** — AI minta baca file: panel membaca file itu (maks 100 ribu karakter/file, maks 5 file/ronde, path relatif di dalam root — `..`/absolut/`~` ditolak) dan mengirim isinya ke model sebagai pesan lanjutan otomatis; chip log \"AI membaca `<path>`\" tampil di chat. **(c) `[RUN: perintah]`** — AI minta jalankan perintah: perintah **baca saja** (`ls`/`dir`/`pwd`/`cat`/`type`/`cd`) **auto-jalan tanpa persetujuan** (dieksekusi sebagai operasi FileManager langsung di `AgentMode.swift` — BUKAN shell iOS, iOS tidak punya shell; `cd` hanya memvalidasi folder, posisi tidak disimpan antar perintah); perintah Python (`python3 ...`/`python ...`/`py ...`) → Pyodide lokal; kode JS (`node ...`/`console.`/`let`/`const`/`var`/`function`/`print(`) → JavaScriptCore lokal; sisanya → Remote Runner (VPS) kalau terkonfigurasi, kalau tidak → ditolak dengan pesan jujur. Perintah Python/JS/Remote menampilkan **kartu persetujuan Izinkan/Tolak** di chat SEBELUM dijalankan — output dikirim balik ke model, loop lanjut otomatis setelah kartu terakhir diputuskan. **Keamanan:** perintah shell yang mengandung token `rm`/`del`/`format`/`mkfs`/`dd`/`curl`/`wget`/`ssh`/`scp`/`chmod`/`sudo`/… atau URL **DITOLAK mentah** tanpa kartu persetujuan (daftar blokir hanya untuk perintah shell — kode Python/JS jalan di sandbox runner tanpa akses file/sistem). **Cap anti-bengkak token:** maks 3 ronde per pesan, maks 3 perintah RUN per ronde, konteks total maks 200 ribu karakter (isi READ dipotong kalau lewat). Follow-up ke model memakai `chat()` non-streaming (jawaban lanjutan pendek, lebih mudah di-retry). Toggle OFF = chat biasa v1.7/v1.8 (auto-apply + diff manual tidak berubah). **Logika di `AgentMode.swift`** (baru, tanpa SwiftUI); runner (LocalJSRunner/LocalPythonRunner/RemoteRunner) tidak diubah |
| **Terminal: ganti mode cepat + Clear (v1.9)** | ✅ **SUDAH ADA — tidak perlu dibuat ulang.** Ganti mode cepat (Lokal JS / Lokal Python / Remote VPS) sudah ada sejak v1.2/v1.3 sebagai Picker segmented di header Terminal (tanpa buka Settings), dan tombol Clear (ikon trash) di header yang sama membersihkan output terminal aktif saja (bukan riwayat perintah — riwayat tetap tersimpan di UserDefaults). v1.9 hanya mendokumentasikannya di sini |
| GitHub Actions build unsigned `.ipa` | ✅ `macos-15`, Xcode 16, `CODE_SIGNING_ALLOWED=NO`, artifact `CodePad-unsigned-ipa` |

## Jujur: apa yang di-port, apa yang TIDAK

**Yang di-port (v0.1):** tampilan workbench VS Code (Activity Bar, Side Bar, tab, status bar), editor Monaco, file lokal, dan AI agent via 9router.

**Yang TIDAK di-port di v0.1 — jangan dikira ada:**

- **Extension host VS Code tidak di-port.** v1.0 punya **4 extension bawaan** (Theme Pack, Snippet Pack, Word Count, TODO Highlighter) — semuanya jalan, tapi **bukan Marketplace VS Code**: tidak ada install/download extension dari luar, tidak ada extension host JS/Node.
- **Terminal ada di v1.2 (dua lapis, jujur), Python lokal di v1.3.** v1.2: Lokal = JS murni di iPad; Remote = Node/Python beneran di VPS via codepad-runner. v1.3: **Python lokal via Pyodide** (WASM, butuh internet pertama kali) + **Node-shim** untuk JS lokal (setTimeout/process/Buffer; `require` tetap butuh Remote). Node.js ASLI dan CPython native tetap tidak bisa jalan di dalam app iPad — iOS sandbox melarang eksekusi proses. Lihat tabel v1.3 di atas dan seksi "Python lokal + Node-shim (v1.3)" di bawah.
- **Debug, LSP penuh, Git / Source Control** belum ada (Source Control di Sidebar hanya placeholder jujur). **Code Search sudah ada di v0.3** — lihat tabel di atas. **Split editor sengaja tidak ada di v1.0** (alasan di tabel).
- **Monaco dimuat dari CDN** (jsdelivr) — butuh internet saat pertama buka editor. Belum ada Monaco offline/bundled.
- **AI Agent streaming di v1.0** — jawaban di-streaming (SSE) dengan fallback otomatis ke non-streaming kalau 9router tidak mendukung stream. Streaming belum dites ke 9router asli — lihat "Yang belum diverifikasi".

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
├── DiffService (v0.4) — diff LCS baris-per-baris old vs new (merah/hijau),
│     + ambil blok kode ``` terbesar dari jawaban AI; DiffView (v0.4) —
│     sheet diff dengan Accept / Revert / Copy hasil baru
├── AIAgentPanel ──► NineRouterService ──► 9router di laptop
│     POST {baseURL}/chat/completions  (OpenAI-compatible; v1.0 streaming SSE
│     dengan fallback non-streaming, riwayat chat di UserDefaults, @-mention file)
│     GET  {baseURL}/models (hanya verifikasi koneksi di v0.3)
│     Model picker v0.3 = 6 model GPT saja (AISettings.gptModels)
├── EditorSettings / ExtensionSettings (v1.0) — UserDefaults: word wrap,
│     minimap, font size, tema; toggle 4 extension bawaan
├── SnippetService (v1.0) — 16 snippet; ExtensionsView + TodoView (v1.0)
├── LiveServer (v1.1) — NWListener TCP, port 8080–8085, MIME types,
│     directory listing + index.html, tolak path traversal (..),
│     Cache-Control: no-cache (untuk live reload)
├── LivePreviewView (v1.1) — WKWebView preview kanan, reload otomatis
│     saat FileStore.lastSavedAt berubah, toolbar Refresh/Safari/Stop
├── TerminalPanel (v1.2) — panel bawah: mode Lokal (JS via JavaScriptCore) + Remote (codepad-runner di VPS, Node/Python)
├── TerminalSettings (v1.2) — mode, Runner URL, token, riwayat perintah
├── LocalJSRunner (v1.2, Node-shim v1.3) — JavaScriptCore, console.log ditangkap; v1.3: setTimeout/process/Buffer/__dirname, require error jelas
├── LocalPythonRunner (v1.3) — Pyodide v0.26.4 di WKWebView tersembunyi (pyodide.html di Resources)
└── RemoteRunner (v1.2) — client HTTP ke runner (/health, /run, /run-file)
```

File Swift: `CodePad/App/CodePadApp.swift` (entry + Cmd+S / Cmd+P / Cmd+,),
`CodePad/ContentView.swift` (layout), `CodePad/Models/` (`FileItem`, `EditorTab`, `AISettings`
— v0.3: `GPTModel` + daftar 6 model GPT), `CodePad/Services/` (`FileStore` — v0.3: auto-save
+ jump line, v0.4: `applyDiffResult()`, `NineRouterService`, `SearchService` — v0.3,
`DiffService` — v0.4: LCS + blok kode terbesar), `CodePad/Views/` (ActivityBar,
SidebarView — v0.3: panel Code Search, EditorView — v0.3.1: preview gambar + .id(tab.id), MonacoWebView
— v0.3: `revealLine`, StatusBar, AIAgentPanel — v0.3: layout Antigravity, v0.4: tombol Lihat Diff,
`DiffView` — v0.4: sheet diff merah/hijau, CommandPalette,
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

## Cara pakai AI Diff (v0.4)

1. Buka file yang mau diubah di editor, lalu tanya AI di panel kanan — misal *"perbaiki bug di file ini"* atau *"tambahkan fungsi sorting"*.
2. System prompt CodePad sudah menginstruksikan AI: kalau diminta mengubah file, AI **harus** mengembalikan **seluruh isi file baru dalam SATU blok kode ```** (lengkap, dari baris pertama sampai terakhir), dengan ringkasan singkat boleh sebelum blok itu. Kalau user cuma minta penjelasan, AI jawab biasa dengan Markdown.
3. Di bawah jawaban AI muncul tombol **Lihat Diff** (di samping **Apply ke editor** / **Copy**). Tap → sheet Diff terbuka: baris **merah** (`−`, background `#3D1A1A`) = baris lama yang dihapus, baris **hijau** (`+`, background `#1A3D1A`) = baris baru dari AI, baris abu-abu = tidak berubah. Header menampilkan nama file + jumlah `+N` / `−N`.
4. **Accept** (hijau) → isi tab aktif diganti dengan hasil AI, tab ditandai dirty, auto-save (kalau ON) menyimpan 1 detik kemudian. **Revert** → sheet ditutup, **file lama tetap utuh, tidak ada perubahan sama sekali**. **Copy hasil baru** menyalin isi baru ke clipboard tanpa mengubah file.
5. **Apply ke editor** (yang lama) **tetap ada** sebagai fallback — tapi jalurnya beda: ia **menempelkan (append) jawaban AI di akhir file aktif**, bukan mengganti isi file. Pakai **Lihat Diff → Accept** untuk perubahan file; pakai **Apply ke editor** hanya kalau kamu memang mau menempelkan potongan kode di akhir file.

### Batasan AI Diff (jujur — baca ini)

- **Diff hanya akurat kalau AI mengembalikan file lengkap dalam satu blok ```.** Kalau AI malah mengembalikan potongan/snippet (misal cuma fungsi yang diubah), diff akan membandingkan potongan itu dengan file lengkap — hasilnya menyesatkan: hampir semua baris file lama tampak "dihapus" (merah) dan potongan tampak "ditambah" (hijau). Kalau diff terlihat seperti itu, **jangan tekan Accept** — minta AI lagi dengan kata-kata *"kembalikan SELURUH isi file lengkap dalam satu blok kode"*.
- **Blok yang dipakai adalah blok kode terbesar** di jawaban AI. Kalau AI memberi 2 blok (contoh kecil + file lengkap), yang terbesar dipakai — biasanya benar, tapi periksa dulu isi diff sebelum Accept.
- **Diff dibatasi 1500 baris per sisi.** File yang lebih besar dipotong dan sheet menampilkan peringatan — periksa ujung file secara manual sebelum Accept.
- **Accept tidak bisa di-undo dari sheet.** Setelah Accept, perubahan ada di tab (dirty) — kalau auto-save ON, file di disk ikut berubah 1 detik kemudian. Kalau ragu, tekan **Revert** dan minta AI mengulang.
- Tombol **Lihat Diff** disembunyikan kalau jawaban AI tidak mengandung blok kode ```, dan disabled kalau tidak ada file aktif (muncul keterangan *"Buka file dulu untuk melihat diff"*). Tab gambar tidak bisa di-diff.

## Limitasi v0.1 (diketahui)

- Monaco butuh internet (CDN jsdelivr) — offline, editor menampilkan pesan fallback.
- AI streaming di v1.0; kalau 9router tidak mendukung stream, fallback otomatis ke non-streaming (timeout 120 detik).
- "Apply ke editor" di v0.1 menempelkan jawaban AI di akhir file aktif (append), bukan insert persis di posisi cursor Monaco — insert-at-cursor via bridge sudah disiapkan di `monaco.html` (`insertTextAtCursor`) dan akan dipakai penuh setelah diuji di device.
- File hanya di Documents app (sandbox) di v0.1 — **di v0.2 sudah bisa Open Folder eksternal**, lihat cara di atas. Git belum ada.
- Belum dites di device fisik / runner — lihat "Yang belum diverifikasi" di bawah.

## Roadmap

- **v0.2 — Open Folder.** ✅ SELESAI.
- **v0.3 — Auto-save + panel AI GPT + Code Search.** ✅ SELESAI.
- **v0.3.1 — Fix ATS + safe area + preview gambar + satu Monaco per tab.** ✅ SELESAI (berdasarkan tes Yoga di iPad 28 Nov 2026).
- **v0.3.2 — Render Markdown jawaban AI.** ✅ SELESAI (jawaban AI tidak lagi tampil mentah dengan tanda `**` dan `` ` ``).
- **v0.4 — AI Diff View (Accept / Revert).** ✅ SELESAI di versi ini (atas permintaan Yoga 28 Nov 2026: diff merah/hijau + Accept/Revert).
- **v1.0 — Fitur besar-besaran.** ✅ SELESAI: Find in file, editor settings (wrap/minimap/font/tema), breadcrumbs, Explorer lengkap (Rename/Duplicate/Open File/Open Recent/session restore), template file, Extensions bawaan (4), AI chat history + streaming + @-mention, Share, Status Bar lengkap, Command Palette 9 perintah. Split editor sengaja di-skip (risiko sync dua WKWebView).
- **v1.1 — Live Server / Run HTML.** ✅ SELESAI di versi ini (atas permintaan Yoga 30 Nov 2026): Go Live + preview kanan + live reload saat save. Lihat tabel di atas.
- **v1.2 — Terminal + Run Node/Python.** ✅ SELESAI di versi ini (atas permintaan Yoga 30 Nov 2026): panel terminal bawah, mode Lokal (JS via JavaScriptCore) + Remote (codepad-runner di VPS, Node/Python beneran), tombol ▶ Run untuk .js/.py.
- **v1.3 — Python & Node lokal TANPA VPS.** ✅ SELESAI di versi ini (atas permintaan Yoga 30 Nov 2026, "Tanpa VPS lah, lokal"): Python lokal via Pyodide v0.26.4 (WASM) + Node-shim untuk JS lokal, terminal 3 mode, tombol ▶ Run auto-switch mode.
- **v1.4 — "1 day 1 update".** ✅ SELESAI di versi ini (atas permintaan Yoga 3 Des 2026, "lanjut kasih apa kek, 1 day 1 update"): Markdown Preview (marked.js), Format Document (formatter bawaan Monaco), Outline, Riwayat File (undo perubahan AI), Zen Mode, cabang git asli dari .git/HEAD.
- **v1.5 — "1 day 1 update" hari ke-2.** ✅ SELESAI di versi ini (Jum 4 Des 2026): Split Editor (kolom kanan, hanya tab yang berbeda dari kiri), Go to Line (sheet / Cmd+G), Format on Save (toggle, default OFF), riwayat terminal tersimpan antar restart.
- **v1.6 — "1 day 1 update" hari ke-3.** ✅ SELESAI di versi ini (Sab 5 Des 2026, atas permintaan Yoga di LuminaCode 5 Des 09:29 WIB — Ctrl+W + bug "udah ku close semua kok masih kebuka kode" + empty state ala Antigravity): Welcome page, Close Tab (Cmd+W), ikon + warna file per tipe, Go to Symbol (Ctrl+Shift+O).
- **v1.7 — "1 day 1 update" hari ke-4.** ✅ SELESAI di versi ini (Sab 5 Des 2026 malam, atas pertanyaan Yoga "ngikutin kaya luminacode kuat ga tu wkwk buanyak yg udah di update di situ" — LuminaCode sudah v2.8.1): Auto-apply AI + garis hijau/merah inline + banner Urungkan, Riwayat Chat sebagai sesi (Rename/Pin/Hapus), tema full UI + Dark Modern & One Dark Pro, model picker + animasi mengetik. Yang TIDAK di-port dari LuminaCode (lihat seksi di bawah): Discord RPC, git stage/unstage, Marketplace extension.
- **v1.8 — "1 day 1 update" hari ke-5.** ✅ SELESAI di versi ini (Sel 8 Des 2026): IntelliSense + toggle, zoom font (Cmd+=/-/0), Save All (Cmd+Shift+S), Rename File (F2), Recent (Ctrl+R), Problems panel beneran (diagnostics Monaco + TODO/FIXME), drag & drop file ke chat AI, menu lengkap (File/Edit/Run/Terminal/View/Help), sapaan AI + perintah / (/fix, /explain, /test, /doc, /refactor, /optimize), video preview (MP4/MOV/M4V). Yang TIDAK di-port dari LuminaCode (lihat seksi di bawah): Discord RPC, git stage/unstage, Marketplace, MCP, New Window.
- **v1.9 — "1 day 1 update" lanjut lagi.** ✅ SELESAI di versi ini (Sab 12 Des 2026, atas pertanyaan Yoga \"kok gada updatean lagi ini?\" — jeda 4 hari karena dia sibuk LuminaCode + SideStore + Colab): Agent Mode ala opencode (port LuminaCode v2.7 — konteks folder otomatis, [READ:] baca file, [RUN:] perintah terminal dengan Izinkan/Tolak, perintah baca saja auto-jalan, perintah berbahaya ditolak), breadcrumb bisa diklik (tap folder = buka di Explorer), terminal ganti mode cepat + Clear ternyata sudah ada sejak v1.2/v1.3.
- Setelah itu: Git, Monaco offline/bundled.

## Yang belum diverifikasi (jujur)

- ❌ **Build belum pernah jalan di GitHub Actions runner** — project dibuat manual (tanpa Mac/Xcode di sini), jadi klaim "build lolos" belum bisa dibuat sampai satu run Actions hijau. Kalau run pertama merah, baca log `xcodebuild` — kemungkinan besar soal `project.pbxproj` manual / scheme / versi Xcode runner.
- ❌ **Belum dites di iPad fisik** — tampilan, Monaco di WKWebView, keyboard Cmd+S/Cmd+P, dan koneksi 9router via Tailscale baru bisa dipastikan setelah sideload.
- ✅ Yang sudah dicek di sini: struktur file lengkap, `project.pbxproj` menyebut semua **32 file Swift** (termasuk 1 baru di v1.3: `LocalPythonRunner`) + `pyodide.html` di Copy Bundle Resources, semua ID pbxproj unik (72 definisi), nama scheme (`CodePad`) konsisten antara `.pbxproj` ↔ `.xcscheme` ↔ workflow YAML, `monaco.html` + `pyodide.html` ada dan tidak ada placeholder kosong, workflow YAML valid, `Info.plist` valid via plistlib (ATS **hanya** `NSAllowsArbitraryLoads=true`, `NSLocalNetworkUsageDescription` ada dan bukan key ATS, `UIRequiresFullScreen` dari v0.1.1 tidak diubah, versi 1.3.0 / build 14), `grep ignoresSafeArea` di `CodePad/` kosong, semua file Swift seimbang kurungnya (scanner string/comment-aware), `grep TODO` kosong (kecuali kata TODO di fitur TODO Highlighter itu sendiri).
- ✅ **v0.3 sudah dites Yoga di iPad fisik 28 Nov 2026** (iPadOS 27.2.1, sideload via Sideloadly): Open Folder jalan (folder GTA 6 Lower Thirds terbuka), Settings + model picker GPT 6 Sol jalan — tapi ketemu 3 bug yang diperbaiki di v0.3.1 (ATS gagal lagi, status bar menumpuk tab bar, PNG tidak bisa dibaca).
- ❌ **v1.0.0 belum dites di iPad fisik / runner** — Find in file, tema Monokai/Solarized, Rename/Duplicate, Open File single, session restore, Extensions, streaming AI ke 9router asli, ShareLink untuk file eksternal, dan Command Palette baru bisa dipastikan setelah sideload v1.0.0. Build GH Actions v1.0.0 juga belum jalan saat README ini ditulis.
- ❌ **v1.1.0 belum dites di iPad fisik / runner** — apakah `NWListener` di port 8080 jalan di iPad fisik, apakah Safari bisa buka `http://localhost:8080`, apakah prompt izin Local Network muncul dan apa yang terjadi kalau ditolak, apakah live reload benar-benar jalan saat auto-save, dan apakah panel preview kanan tidak menyempitkan editor terlalu jauh di iPad. Build GH Actions v1.1.0 juga belum jalan saat README ini ditulis.
- ❌ **v1.2.0 belum dites di iPad fisik / runner / VPS** — runner.py belum dites di VPS asli Yoga, terminal remote belum dites end-to-end (CodePad → runner → node/python → output), JavaScriptCore console capture belum dites di device. Build GH Actions v1.2.0 juga belum jalan saat README ini ditulis.
- ❌ **v1.3.0 belum dites di iPad fisik / runner** — apakah Pyodide v0.26.4 benar-benar load di WKWebView iPad (CDN jsDelivr terjangkau dari WKWebView `loadFileURL`?), apakah base64 round-trip kode Python aman untuk kode ber-unicode, apakah setTimeout/process.exit/Buffer shim tidak crash, apakah WKWebView tersembunyi tetap jalan saat panel terminal ditutup (atau load ulang tiap buka panel), apakah auto-switch mode di tombol ▶ Run terasa benar. Build GH Actions v1.3.0 juga belum jalan saat README ini ditulis.
- ❌ **v1.4.0 belum dites di iPad fisik / runner** — apakah marked.js v15.0.12 benar-benar load di WKWebView iPad dari `loadFileURL` (URL CDN sudah diverifikasi ada isinya, tapi belum dites di device), apakah Format Document jalan untuk JS/JSON/HTML di Monaco 0.52.2 (formatter bawaan ada atau `no-formatter`?), apakah regex Outline tidak salah tangkap simbol di dalam string/komentar (komentar blok `/* … */` tidak dilacak), apakah snapshot Riwayat benar-benar dibuat sebelum Diff Accept/Apply AI dan restore-nya tidak menimpa file yang salah. Build GH Actions v1.4.0 juga belum jalan saat README ini ditulis.
- ❌ **v1.5.0 belum dites di iPad fisik / runner** — apakah dua kolom split benar-benar tidak saling menimpa isi saat mengetik cepat di kedua kolom bergantian, apakah Go to Line fokusnya jalan di device (kursor pindah + keyboard tetap aktif), apakah Format on Save tidak bikin save dobel / race dengan auto-save 1 detik (tulis tertunda vs jadwal auto-save), apakah sheet "Buka File" dari state kosong split muncul saat Zen Mode aktif. Build GH Actions v1.5.0 juga belum jalan saat README ini ditulis.
- ❌ **v1.6.0 belum dites di iPad fisik / runner** — apakah Welcome page benar-benar tampil saat tab terakhir ditutup (bukan Monaco lama), apakah Cmd+W tidak direbut sistem iPadOS untuk menutup window (kalau direbut, Command Palette "Close Tab" tetap jalan), apakah semua SF Symbol ikon file benar-benar tampil di device (symbol yang tidak ada tampil sebagai kotak kosong — mapping sengaja konservatif, tapi belum dites satu per satu), apakah Go to Symbol filter + Enter jalan dengan keyboard eksternal, apakah tombol Open Folder di Welcome page memang tidak muncul saat Zen Mode aktif. Build GH Actions v1.6.0 juga belum jalan saat README ini ditulis.
- ❌ **v1.7.0 belum dites di iPad fisik / runner** — apakah auto-apply benar-benar tidak menimpa file yang salah saat user pindah tab di tengah AI membalas (pengaman ada di kode, tapi belum dites di device), apakah decoration hijau muncul di baris yang benar dan hilang saat mengetik / ganti tab, apakah Urungkan benar-benar mengembalikan isi sebelum apply (snapshot dari File History), apakah tema full UI tidak bikin teks tidak terbaca di satu panel (semua palet gelap, tapi belum dilihat satu per satu), apakah rename/pin riwayat tersimpan setelah app ditutup (UserDefaults), apakah migrasi riwayat lama ke sesi jalan tanpa duplikasi. Build GH Actions v1.7.0 juga belum jalan saat README ini ditulis.
- ❌ **v1.9.0 belum dites di iPad fisik / runner** — apakah [READ:] benar-benar membaca file yang benar dan tidak bocor isi file di luar root (pengaman `resolveReadPath` ada di kode, tapi belum dites di device — coba `[READ: ../../etc/passwd]` dan pastikan ditolak); apakah kartu Izinkan/Tolak [RUN:] muncul SEBELUM eksekusi dan perintah baca saja (`ls`, `cat`) benar-benar auto-jalan tanpa kartu; apakah output RUN kembali ke model dan AI melanjutkan jawabannya dengan benar (loop maks 3 ronde); apakah Agent Mode tidak membuat token membengkak tanpa batas (cap: tree 200 entri, 5 file × 100 ribu karakter, 3 perintah/ronde, konteks 200 ribu karakter — belum diukur ke 9router asli); apakah breadcrumb tap folder benar-benar meng-expand + highlight folder yang benar di Explorer; apakah toggle Agent Mode di Settings dan di panel AI sinkron (satu sumber `AISettings.agentMode`). Build GH Actions v1.9.0 juga belum jalan saat README ini ditulis.

## Batasan Live Server (v1.1, jujur)

- **Server lokal di perangkat (localhost) — BUKAN hosting publik.** Perangkat lain di WiFi yang sama *mungkin* bisa mengakses lewat IP iPad `:8080`, tapi itu **belum terverifikasi** — jangan diandalkan; iOS / firewall bisa memblokirnya. Yang dijamin adalah preview di perangkat sendiri (`localhost`).
- **Hanya file statis (HTML/CSS/JS client-side).** Tidak ada backend / Node / PHP: file `.php`/`.py` tidak dieksekusi, hanya di-serve sebagai teks. JavaScript di halaman berjalan di WKWebView/Safari seperti biasa (fetch relatif ke server jalan, karena halamannya di-serve lewat http, bukan `file://`).
- **Live reload** hanya saat file tersimpan (auto-save 1 detik / Cmd+S / tap dot) dan hanya untuk file di bawah root server. Perubahan di file yang tidak di-load halaman (mis. file lain yang tidak di-`<link>`/`<script>`) tidak memicu apa-apa. Reload me-load ulang seluruh halaman — scroll / state JS di halaman ikut ter-reset.
- **Port:** 8080 dulu, otomatis naik ke 8081–8085 kalau terpakai. Tidak ada setting port manual di v1.1.
- **Server berhenti saat app ditutup / di-background terlalu lama** — iOS bisa mematikan background task; buka lagi CodePad dan pencet Go Live kalau preview mati.
- **ATS 9router tidak terganggu:** `Info.plist` ATS tetap hanya `NSAllowsArbitraryLoads=true`. Key baru `NSLocalNetworkUsageDescription` **bukan** key ATS — kehadirannya tidak membuat sistem mengabaikan `NSAllowsArbitraryLoads` (aturan itu hanya berlaku untuk `NSAllowsLocalNetworking` / `NSAllowsArbitraryLoadsInWebContent` / `ForMedia`, ketiganya TIDAK ada di v1.1).

## Terminal (v1.2, jujur)

**Kenapa tidak bisa Node/Python langsung di iPad:** iOS sandbox melarang app mengeksekusi proses lain — tidak ada Node, Python, atau shell di dalam app. Terminal CodePad karena itu dua lapis:

1. **Lokal (JS)** — JavaScript murni via JavaScriptCore (sudah ada di iOS). `console.log`, `print()`, ekspresi seperti `[1,2,3].map(x => x*2)` jalan, hasilnya tampil di panel. Bukan Node: tanpa `require`, `fs`, `process`, `npm`. File `.py` tidak bisa jalan di mode ini — terminal akan bilang begitu, bukan diam.
2. **Remote (VPS)** — CodePad kirim perintah/kode lewat HTTP ke **codepad-runner** (folder `codepad-runner/` di repo, Python 3 stdlib saja, port 20129, token `CODEPAD_TOKEN`). Runner yang menjalankan `node`/`python3` beneran di VPS, output balik ke panel. `cd` dipertahankan server antar perintah. Detail setup VPS ada di `codepad-runner/README.md` (systemd unit disertakan).

**Cara pakai:** buka terminal dari ikon terminal di Status Bar / Command Palette / menu Run. Pilih mode di header terminal. Tombol **▶ Run** di tab bar untuk file `.js`/`.py` (Cmd+Shift+R) — panel terminal otomatis terbuka. Isi Runner URL + Token di Settings → Terminal / Runner (URL = IP Tailscale VPS, mis. `http://100.x.x.x:20129`; token JANGAN 123456). Tes koneksi: tombol "Tes runner" di Settings, atau status di header terminal.

**Batasan:** JSContext tidak punya API timeout — kode JS yang infinite loop akan menggantung thread background; jangan jalankan kode tak dipercaya. Runner: timeout 55 detik, output dibatasi 200 KB/stream, body maks 1 MB, perintah jalan sebagai user yang menjalankan runner di VPS (tanpa sandbox antar-user) — jangan expose port 20129 ke internet tanpa token kuat; pakai Tailscale.

## Python lokal + Node-shim (v1.3, jujur)

**Kenapa Node/Python asli tidak bisa di iPad:** sama seperti v1.2 — iOS sandbox melarang app mengeksekusi proses lain, dan tidak ada runtime Node/CPython di iPad. v1.3 memakai dua jalan pintas yang jujur:

1. **Python lokal via Pyodide v0.26.4** — CPython 3.12 yang di-compile ke WebAssembly, jalan di dalam WKWebView tersembunyi (`CodePad/Resources/pyodide.html`, runtime dari CDN jsDelivr, versi di-pin). Ini Python BENERAN: `print`, loop, fungsi, `import math/random/json` dan modul stdlib murni Python lain jalan. **Cara pakai:** pilih mode **Lokal (Python)** di header terminal, lalu ketik satu statement Python per Enter, atau pencet **▶ Run** di file `.py` (mode dialihkan otomatis). Status Pyodide tampil di header terminal (Memuat… / Siap — Python 3.12 / Gagal). Kalau Run ditekan saat Pyodide masih loading, perintah di-queue dan jalan otomatis begitu siap.
2. **Node-shim untuk JS lokal** — `setTimeout`/`clearTimeout`/`setInterval`/`clearInterval` (ditunggu maks 5 detik setelah kode selesai), `process` (`argv: []`, `env: {}`, `version: "local-js"`, `exit(n)` menghentikan eksekusi + menulis `[process.exit(n)]`), `Buffer.from(str)` / `Buffer.from(str, 'base64')` + `.toString()` (utf8/base64) + `.length`, `__dirname`/`__filename` dari file yang di-run. `require('nama')` melempar Error jelas ("pakai Remote Runner untuk npm/require") — bukan crash diam-diam.

**Batasan v1.3 (jujur):** Pyodide **butuh internet saat pertama load** (download runtime, lalu di-cache browser — load berikutnya lebih cepat); **tanpa pip install** package native (package pure-Python via `micropip` tidak diintegrasikan di v1.3); **tanpa akses file iPad** — `open()` ke file lokal dan `input()` tidak didukung di WebView; timeout 30 detik per run (infinite loop Python tidak bisa di-interrupt — ganti mode lalu kembali untuk me-reset); `fetch` tidak ada di JS lokal; timer `setInterval` yang tidak di-clear dibatalkan setelah 5 detik. Kalau butuh Node/npm beneran atau `pip install`, tetap pakai mode **Remote (VPS)**.

## Fitur v1.4 (jujur)

**Markdown Preview:** `markdown-preview.html` di bundle me-load marked.js **v15.0.12** (di-pin, URL CDN sudah diverifikasi ada — `https://cdn.jsdelivr.net/npm/marked@15.0.12/marked.min.js`). Isi file dikirim base64 ke `window.renderMarkdown()`. **Butuh internet** — tanpa internet, preview menampilkan pesan "butuh internet untuk marked.js", bukan halaman kosong. HTML mentah di dalam Markdown ikut di-render (marked default) — itu file kamu sendiri, bukan dari internet.

**Format Document:** memakai `editor.action.formatDocument` bawaan Monaco 0.52.2. Formatter bawaan tersedia untuk JS/TS/JSON/HTML/CSS; Swift/Python/Markdown/dll tidak punya formatter di Monaco standalone → pesan jujur "Tidak ada formatter untuk bahasa ini". Format tidak menimpa isi secara manual — Monaco mengubah modelnya sendiri dan perubahan mengalir lewat `contentChanged` (jadi auto-save dan dot dirty tetap jalan normal).

**Outline:** regex per baris, bukan parser bahasa. Yang dihindari: baris komentar satu baris (`//`, `#` di Python). Yang TIDAK dihindari: simbol di dalam komentar blok `/* … */` dan di dalam string — bisa ikut muncul di daftar. Daftar flat (tanpa nesting indentasi Python/Swift), maks 500 simbol / 5000 baris.

**Riwayat File:** snapshot HANYA di memori — tutup app = riwayat hilang. Snapshot dibuat sebelum Diff Accept dan Apply AI (append); snapshot juga dibuat sebelum "Pulihkan" supaya restore tidak menghilangkan apa pun. Snapshot >100KB di-skip diam-diam (file besar tidak punya riwayat).

**Zen Mode:** hanya menyembunyikan Activity Bar + Sidebar + Status Bar di layout SwiftUI — bukan mode fullscreen sistem iPadOS (window iPad tetap diatur sistem, lihat catatan fullscreen v1.3.1). **Cabang git:** hanya membaca `.git/HEAD` — bukan Git beneran (tanpa commit/pull/status).

## Fitur v1.5 (jujur)

**Split Editor:** dua kolom = dua WKWebView, masing-masing untuk tab yang BERBEDA — tidak pernah tab yang sama, jadi jebakan clobber v1.0 tidak terjadi secara desain. Kolom kanan tidak punya Find / Format / Go to Line sendiri (fitur itu hanya di kolom kiri / tab aktif); kolom kanan murni edit + auto-save. Gambar tidak bisa di-split (ImagePreviewView milik EditorView). State kosong "Buka File…" membuka SingleFilePicker yang sama seperti Explorer — sheet-nya dipasang di ContentView supaya tetap muncul saat Zen Mode menyembunyikan Sidebar.

**Go to Line:** `window.goToLine(n)` di monaco.html me-clamp ke 1..lineCount, `revealLineInCenter` + `setPosition` + `focus()`. Jalur Swift memakai token (seperti formatDocument v1.4) supaya tidak double. Jumlah baris di sheet dihitung Swift dari `tab.content` (bukan dari JS).

**Format on Save:** default OFF. Saat ON, `saveTab` menunda tulis 0,7 detik dan mem-post `.formatBeforeSave`; EditorView memformat tab aktif. Perangkap yang sudah dicegah: (1) tulis tertunda memakai `writeTabNow` (tulis langsung) — kalau memakai `saveTabByID` → `saveTab`, save masuk jalur tunda lagi dan tidak pernah terjadi (loop tiap 0,7 detik); (2) closeTab selalu menulis langsung karena tab dihapus sebelum tulis tertunda sempat jalan. Skenario yang masih mungkin: tulis tertunda jalan SEBELUM hasil format kembali (format async) → file sempat tertulis pra-format, lalu isi yang sudah diformat memicu auto-save lagi dan tertulis benar — hasil akhir benar, tapi ada tulis ekstra. Bahasa tanpa formatter: format mengembalikan "no-formatter", save tetap jalan.

**Riwayat terminal:** sudah persisten sejak `TerminalSettings` dibuat — `history` punya `didSet` yang menulis ke UserDefaults `codepad.terminal.history` dan `init` memuatnya lagi. v1.5 tidak mengubah apa pun di sini; hanya didokumentasikan (brief v1.5 mengira belum ada). Yang disimpan hanya perintah (maks 50, skip kosong/duplikat berurutan), bukan output.

## Fitur v1.6 (jujur)

**Welcome page:** `WelcomeView` tampil kalau `fileStore.activeTab == nil` — first launch maupun setelah tab terakhir ditutup. Tombol-tombol memanggil fungsi yang sudah ada: Open Folder (`.openFolderPicker` → DocumentPicker Sidebar), New File (`FileStore.createUntitledFile()` — logika yang sama sebelumnya di CommandPalette), Open File… (`.openSingleFilePicker` → sheet ContentView), Recent (`fileStore.openRecentFolder` — gagal → DocumentPicker, sama seperti Sidebar). Shortcut yang ditampilkan hanya yang benar-benar ada di CodePad — Cmd+Shift+F di sini Format Document, bukan Search (beda dari VS Code desktop).

**Close Tab (Cmd+W):** menu File `keyboardShortcut("w", .command)` + Command Palette. Perilaku dirty: `closeTab` menyimpan dulu (best-effort) — tidak ada dialog "Simpan dulu?" karena perilaku tombol X yang sudah ada juga begitu; jangan dikira ada konfirmasi. Akar bug LuminaCode ("tab terakhir ditutup tapi kode masih nempel") di CodePad sudah benar secara desain: `activeTabID` jadi nil, semua view (Editor/Outline/StatusBar/breadcrumbs) membaca `activeTab`, MonacoWebView di-key `.id(tab.id)` dan terhapus dari hierarki — diverifikasi dengan membaca alur `closeTab` + `EditorView`, bukan dari tes device. Split ikut tertutup via `.onChange(of: fileStore.openTabs.isEmpty)` di ContentView supaya Welcome page dapat lebar penuh.

**Ikon file:** `FileIcon` hanya memakai SF Symbol yang umum di iOS 17+ (`doc`, `doc.text`, `doc.plaintext`, `doc.richtext`, `curlybraces`, `curlybraces.square`, `terminal`, `photo`, `film`, `music.note`, `archivebox`, `lock`, `eye.slash`, `key`, `hammer`, `shippingbox`, `tablecells`, `swift`, `paintbrush`, `chevron.left.forwardslash.chevron.right`, `folder.fill`). Kalau ada symbol yang ternyata tidak ada di iPadOS 27, ikonnya tampil kotak kosong — laporkan nama file-nya supaya mapping diperbaiki. Warna: Swift oranye, JS/JSON kuning, TS biru, Python biru, HTML oranye-merah custom, CSS biru, Markdown abu-putih.

**Go to Symbol:** memakai `OutlineService` yang sama seperti panel Outline (regex per baris, bukan parser) — batasan yang sama berlaku: simbol di dalam string / komentar blok `/* … */` bisa ikut muncul, daftar flat tanpa nesting. Sheet menghitung simbol sekali saat dibuka (dari `tab.content` saat itu); kalau file diedit saat sheet terbuka, daftar tidak ikut berubah — tutup dan buka lagi.

## Fitur v1.7 (jujur)

**Auto-apply AI:** satu jalur apply untuk auto-apply dan Diff Accept manual — `FileStore.applyAIContent(newContent:source:)` (snapshot dulu, baru timpa isi, lalu `scheduleAutoSave`). Pengaman tab-salah ada di `AIAgentPanel.maybeAutoApply` (tab ID + URL + isi file ditangkap saat kirim; apply hanya kalau ketiganya masih sama saat AI selesai). Perangkap echo: apply memicu `contentChanged` dari Monaco — `EditorView` mengabaikan SATU echo pertama (`suppressDecorationClearOnce`) supaya banner tidak langsung hilang; ketikan berikutnya menghapus banner + decoration. Decoration hijau memakai `editor.deltaDecorations` (`isWholeLine` + `linesDecorationsClassName`, CSS `.ai-added-line` / `.ai-added-gutter` di monaco.html) — nomor baris dihitung `DiffService` (LCS yang sama seperti DiffView), bukan hitung ulang. Baris yang dihapus TIDAK tampil inline (tidak ada di file baru) — hanya jumlahnya di banner. Decoration hilang saat: user mengetik, ganti tab, tutup banner, atau Urungkan. Banner hilang sendiri setelah 10 detik.

**Riwayat Chat sebagai sesi:** `ChatSession` (id/title/isPinned/updatedAt/messages) di UserDefaults key baru `codepad.ai.sessions` (maks 20 sesi, 50 pesan per sesi). Judul sesi otomatis dari pesan user pertama saat sesi masih berjudul "Percakapan baru". Sesi kosong yang bukan sesi aktif dibuang saat save (supaya New Chat yang tidak jadi dipakai tidak menumpuk). Migrasi dari `codepad.ai.history` (v1.0, flat) jalan sekali — key lama dihapus setelah migrasi. Archive/Copy/Fork (yang ada di LuminaCode) TIDAK dibuat di v1.7 — cukup Rename + Pin + Hapus.

**Tema full UI:** `UITheme.swift` satu sumber palet; `EditorSettings.uiTheme` dihitung dari `themeId`. View chrome membaca `EditorSettings.shared` lewat `@ObservedObject` supaya ganti tema me-render ulang (tanpa ini tema tidak berubah sampai restart). Panel/sheet sekunder (DiffView, HistoryView, LivePreview, MarkdownPreview, GoToLine/GoToSymbol, Settings Form) TIDAK ikut di-tema-kan — tetap gelap Dark+; yang di-tema-kan hanya chrome utama (Activity Bar, Sidebar, tab bar, breadcrumbs, Find bar, Status Bar, panel AI, Command Palette, Terminal, Welcome, Split). Light ("vs") sengaja memakai palet Dark untuk chrome — kalau chrome ikut terang, semua teks `.white` di codebase jadi tidak terbaca; itu refactor besar yang tidak diambil di v1.7.

**Model picker + animasi mengetik:** picker sudah di bawah dekat input sejak v0.3 — v1.7 hanya menambah label "Model". Animasi mengetik memakai `TimelineView(.periodic)` — tanpa Timer, tanpa state manual.

## Fitur v1.8 (jujur)

**IntelliSense:** Monaco bawaan dari CDN — `quickSuggestions` + `suggestOnTriggerCharacters` di `window.setEditorOptions` (diteruskan dari `EditorSettings.intelliSense`, default ON). Saran muncul otomatis saat mengetik; `window.triggerSuggest()` memaksa popup (Command Palette "Trigger Suggest" — token pattern yang sama seperti Format). Yang jujur: saran hanya untuk bahasa dengan language service bawaan Monaco (JS/TS/JSON/HTML/CSS) — Swift/Python tidak punya saran di Monaco, dan itu bukan bug toggle. Belum dites di iPad fisik (apakah popup saran muncul + tidak menutupi keyboard).

**Zoom font:** `EditorSettings.zoomIn/zoomOut/resetZoom` mengubah `fontSize` yang sama dengan picker Settings — clamp 12...18 ada di `didSet fontSize`, jadi zoom tidak bisa keluar rentang. Cmd+= / Cmd+- / Cmd+0 di menu View + Command Palette. StatusBar tidak menampilkan angka zoom (sengaja — picker Settings sudah menunjukkan nilainya).

**Save All:** `FileStore.saveAllTabs()` — loop tab dirty, `saveTab(tab, allowFormatDelay: false)` (tulis langsung; jalur tunda format hanya untuk tab aktif karena hanya tab aktif yang punya Monaco untuk diformat). Tab gambar/video dilewati oleh guard di `saveTab`.

**Rename File (F2):** `.onKeyPress(.f2)` di EditorView (iOS 17+, deployment target 17.0) + menu File + Command Palette — semuanya mem-post `.showRenameFile` → sheet `RenameFileView` → `FileStore.renameItem` (sudah ada sejak v1.0: tab terbuka ikut pindah URL dengan id baru, isi + dirty dipertahankan; nama yang sudah ada ditolak lewat `lastError`). F2 tidak bisa jadi `.keyboardShortcut` SwiftUI (KeyEquivalent tidak punya F2) — itu sebabnya jalurnya `.onKeyPress`.

**Recent (Ctrl+R):** `FileStore.recentFiles` (maks 10, UserDefaults `codepad.recentFiles`) dicatat di `openFile` — termasuk saat file yang sudah terbuka diaktifkan lagi (supaya urutan "terakhir dibuka" benar). Sheet `RecentFilesView` (file + folder, tombol "Bersihkan" menghapus keduanya) dibuka Cmd+R / menu File / Command Palette. Seksi Recent juga ada di Command Palette saat query kosong (maks 5). Catatan: Recent menyimpan path string saja (bukan bookmark) — file di luar root yang akses security-scoped-nya sudah habis akan gagal dibuka dan menampilkan error dari `openFile` (jujur, bukan tab kosong).

**Problems panel:** dua sumber — (1) diagnostics Monaco: `monaco.editor.getModelMarkers` dilaporkan ke Swift lewat postMessage `markersChanged` (dipicu `onDidChangeMarkers` + sekali 800ms setelah editor siap, karena TS service butuh waktu); (2) marker TODO/FIXME/XXX/HACK dihitung EditorView dari isi file (case-insensitive, per baris). Panel di bawah editor (tinggi 160), tap baris = lompat ke baris (`pendingJumpLine` + cursor). `ProblemsStore` (singleton) meneruskan jumlah error/warning ke StatusBar. Ganti tab = markers lama dibersihkan, tab baru melaporkan ulang. Batasan jujur: diagnostics hanya untuk JS/TS/JSON/HTML/CSS; Swift/Python hanya dapat marker TODO.

**Drag & drop ke AI:** `.onDrag` di `ExplorerRow` (hanya file, bukan folder — `NSItemProvider(object: url as NSURL)`) + `.onDrop(of: [.fileURL])` di `AIAgentPanel` → `attachDroppedFile` (cari di tree Explorer dulu, kalau tidak ada buat `FileItem` dari URL; tolak folder/gambar/video dengan pesan). Maks 3 lampiran, sama seperti tombol + / @-mention. Batasan: drag antar-app dari Files app diterima kalau URL-nya file teks — file biner dari Files app ditolak diam-diam oleh `readTextContent` saat dikirim (bukan crash).

**Sapaan + perintah /:** sapaan dihitung dari jam device (`Calendar.current`, 04–11 pagi, 11–15 siang, 15–19 sore, sisanya malam). Perintah `/` muncul saat input diawali `/` (filter per ketikan); Enter/tap = `runSlashCommand` (prompt lengkap + sisa ketikan) lalu `send()` — pola yang sama seperti tombol saran ("Jelaskan file ini" dll: `input = s; send()`).

**Video preview:** `VideoPreviewView` (AVKit `VideoPlayer`) untuk MP4/MOV/M4V — `FileItem.isVideo` + `EditorTab.isVideo`, cabang di `openFile` (seperti gambar), `saveTab` menolak tab video, `persistOpenTabs`/`restoreOpenTabs` melewati video, kolom split menampilkan placeholder (sama seperti gambar). WebM TIDAK didukung AVPlayer — file .webm tetap dibuka sebagai teks/biner seperti sebelumnya. Autoplay saat tab dibuka; pause saat tab ditutup (`.onDisappear`).

**Menu lengkap:** `CodePadApp.commands` kini punya File / Edit / Run / Terminal (baru) / View / Help. Catatan: Cmd+N sengaja TIDAK dipakai untuk New File (bisa direbut sistem untuk buka window baru — WindowGroup); New File tetap ada di menu tanpa shortcut. Cmd+R = Open Recent (bebas — Cmd+Shift+R tetap Run File). F2 di menu ditulis "(F2)" karena SwiftUI tidak punya shortcut F2.

## Yang tidak bisa di-port dari LuminaCode (jujur)

LuminaCode (Tauri 2 + Rust, Windows) sudah v2.8.1 saat v1.7 dibuat. Yang di-port: auto-apply AI, tema full UI, riwayat chat (Rename/Pin — LuminaCode punya Rename/Pin/Archive/Copy/Fork), model picker bawah + animasi mengetik, drag & drop file dari Explorer ke chat AI (v1.8 — dalam app, bukan dari Finder; drag dari Files app ke panel AI diterima kalau URL-nya file teks). Yang TIDAK BISA di-port ke iPad, dan tidak dipaksakan:

- **Discord RPC** — butuh Discord desktop + koneksi IPC lokal; tidak ada Discord desktop di iPad, tidak ada API RPC yang bisa dipakai dari app iOS.
- **Git stage/unstage/discard** — butuh git CLI / libgit2; iOS tidak mengizinkan app mengeksekusi git, dan tidak ada library git yang di-bundle. Yang ada di CodePad: baca cabang dari `.git/HEAD` saja (v1.4) — bukan Git beneran.
- **Marketplace extension (open-vsx.org)** — butuh extension host (Node) untuk menjalankan extension VSIX; CodePad tidak punya extension host (SwiftUI + Monaco saja). Yang ada: 4 extension bawaan (v1.0).
- **Terminal beneran (cmd/PowerShell)** — iOS sandbox melarang eksekusi proses; yang ada: JS lokal (JavaScriptCore), Python lokal (Pyodide WASM), Remote Runner di VPS (v1.2–v1.3).
- **Monaco offline / language server full** — Monaco di CodePad masih dari CDN (butuh internet pertama kali); language server butuh proses Node yang tidak ada di iOS.
