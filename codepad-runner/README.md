# CodePad Runner (v1.2)

Server kecil di VPS yang menjalankan perintah untuk CodePad di iPad.
Ditulis dengan **Python 3 standard library saja** — tanpa `pip install` apa pun.

## Apa ini?

CodePad di iPad tidak bisa menjalankan `node` atau `python` sendiri, jadi
perintah dikirim lewat HTTP ke server ini di VPS. Alurnya:

```
CodePad (iPad)  ──HTTP──▶  runner.py (VPS, port 20129)  ──▶  node / python3 di VPS
                ◀──JSON──  stdout, stderr, exitCode
```

Server ini hanya menjalankan perintah **sebagai user yang menjalankannya di
VPS**. Tidak ada sandbox antar-user, jadi ini alat untuk VPS pribadi, bukan
untuk dipakai ramai-ramai.

## Cara menjalankan

```bash
cd codepad-runner
CODEPAD_TOKEN=<token-kuat> python3 runner.py
```

Ganti `<token-kuat>` dengan token acak yang panjang, contoh:

```
CODEPAD_TOKEN='X7fK9qP2mR8vT4wZ6bN1cD3hJ5sL0aE'
```

(Jangan pakai token contoh ini — buat tokenmu sendiri. Dan **jangan pernah**
pakai token lemah seperti `123456`.)

Opsi lain:

```bash
# port dan host lain
CODEPAD_TOKEN='<token-kuat>' python3 runner.py --host 127.0.0.1 --port 20129
```

## Cek apakah jalan

Tanpa token (endpoint `/health` memang sengaja tidak butuh token, supaya
CodePad bisa cek server online atau tidak):

```bash
curl http://localhost:20129/health
# {"ok": true, "node": "v24.22.1", "python": "Python 3.12.3"}
```

Kalau `node` atau `python` bernilai `null`, berarti program itu belum
terinstall di VPS — lihat bagian di bawah.

Jalankan perintah shell (butuh token):

```bash
curl -X POST http://localhost:20129/run \
  -H 'Content-Type: application/json' \
  -H 'X-CodePad-Token: <token-kuat>' \
  -d '{"command": "echo hello"}'
# {"stdout": "hello\n", "stderr": "", "exitCode": 0, "cwd": "/home/yoga"}
```

Jalankan file Python:

```bash
curl -X POST http://localhost:20129/run-file \
  -H 'Content-Type: application/json' \
  -H 'X-CodePad-Token: <token-kuat>' \
  -d '{"filename": "main.py", "language": "python", "code": "print(1+1)"}'
# {"stdout": "2\n", "stderr": "", "exitCode": 0}
```

## Cek node / python terinstall atau belum

```bash
node --version
python3 --version
```

Kalau salah satu tidak ada, install di Ubuntu:

```bash
sudo apt update
sudo apt install nodejs python3
```

(Cek lagi dengan `node --version` dan `python3 --version` sesudah install.
Kalau `node` masih tidak ketemu, coba `sudo apt install nodejs npm`.)

## Menjalankan otomatis dengan systemd (biar jalan terus)

1. Copy folder ini ke VPS, misalnya ke `/opt/codepad-runner`:

   ```bash
   sudo mkdir -p /opt/codepad-runner
   sudo cp runner.py codepad-runner.service /opt/codepad-runner/
   ```

2. Copy unit systemd-nya:

   ```bash
   sudo cp /opt/codepad-runner/codepad-runner.service /etc/systemd/system/
   ```

3. Edit token dan username di file service-nya:

   ```bash
   sudo nano /etc/systemd/system/codepad-runner.service
   ```

   Isi `Environment=CODEPAD_TOKEN=...` dengan token kuatmu, dan
   `User=yoga` dengan username VPS kamu.

4. Aktifkan dan jalankan:

   ```bash
   sudo systemctl daemon-reload
   sudo systemctl enable codepad-runner
   sudo systemctl start codepad-runner
   sudo systemctl status codepad-runner
   ```

5. Cek log kalau ada masalah:

   ```bash
   sudo journalctl -u codepad-runner -f
   ```

## Cara isi di CodePad (iPad)

Buka **Settings → Terminal / Runner**, lalu isi:

- **Runner URL:** alamat VPS kamu, contoh `http://100.x.x.x:20129`
- **Token:** token yang sama dengan `CODEPAD_TOKEN` di VPS

**Pakai IP Tailscale VPS** (yang bentuknya `100.x.x.x`) — ini lebih aman
karena hanya perangkat di tailnet kamu yang bisa menjangkau server ini.

IP publik VPS (`http://43.134.95.180:20129`) juga bisa dipakai, tapi **hanya**
kalau tokenmu kuat dan port 20129 tidak dibuka sembarangan di firewall.
Kalau ragu, pakai IP Tailscale saja.

## Endpoint

| Endpoint | Method | Token? | Fungsi |
|---|---|---|---|
| `/health` | GET | Tidak | Cek server hidup + versi node/python |
| `/run` | POST | Ya | Jalankan perintah shell (`/bin/sh -c`), body `{"command": "..."}` |
| `/run-file` | POST | Ya | Jalankan satu file, body `{"filename": "...", "language": "node"\|"python", "code": "..."}` |

Perintah `cd` di `/run` (`cd`, `cd ~`, `cd /path`, `cd dir`, `cd ..`)
diubah langsung oleh server, jadi **cwd dipertahankan antar request** —
`cd /tmp` di satu request, lalu `pwd` di request berikutnya akan
mengembalikan `/tmp`.

## Batasan (jujur)

- Perintah jalan **sebagai user yang menjalankan runner** di VPS, dengan
  semua akses file user itu. Tidak ada sandbox antar-user.
- **Jangan expose port 20129 ke internet tanpa token kuat** (dan idealnya
  firewall yang membatasi siapa yang boleh connect).
- Timeout perintah: **55 detik**. Perintah yang lebih lama akan dihentikan.
- Output stdout dan stderr masing-masing dibatasi **200 KB** — sisanya
  dipotong dengan penanda `[output dipotong, maks 200KB]`.
- Body request maksimal **1 MB** (lebih dari itu ditolak 413).
- Token tidak pernah ditulis ke log. Log server hanya berisi satu baris per
  request: method, path, dan status — tanpa token dan tanpa isi body.
