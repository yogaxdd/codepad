import Foundation
import JavaScriptCore

/// Runner JavaScript lokal (v1.2, Node-shim di v1.3) — JavaScriptCore yang
/// sudah ada di iOS. Ini JavaScript MURNI, BUKAN Node: tanpa npm dan tanpa
/// akses file/sistem. v1.3 menambahkan shim Node secukupnya supaya kode
/// yang biasa ditulis untuk Node tidak langsung mati:
/// - `setTimeout`/`clearTimeout`/`setInterval`/`clearInterval` (jalan,
///   ditunggu maks 5 detik setelah kode selesai)
/// - `process` ({argv: [], env: {}, version: "local-js", exit(n)})
/// - `Buffer.from(str)` / `Buffer.from(str, 'base64')` + `.toString()`
///   dasar (utf8/base64) + `.length`
/// - `__dirname` / `__filename` (dari file yang di-run, atau "(terminal)")
/// - `require('nama')` — TIDAK bisa load modul Node/npm: melempar Error
///   yang jelas ("pakai Remote Runner untuk npm/require"), bukan crash
///   diam-diam. `fetch` TIDAK ada (JavaScriptCore tidak punya fetch;
///   jangan dibuat palsu).
///
/// Batasan jujur: JSContext tidak punya API timeout — infinite loop di
/// kode sinkron menggantung thread background sampai app dimatikan.
/// Semua akses JSContext lewat SATU serial queue (JSContext tidak
/// thread-safe; callback timer juga dipanggil lewat queue yang sama).
struct LocalJSRunner {
    enum LogKind {
        case stdout   // console.log / console.info / hasil ekspresi
        case stderr   // console.error / exception
        case warn     // console.warn
    }

    struct LogLine {
        let kind: LogKind
        let text: String
    }

    /// Jalankan `code`, kembalikan semua baris log + hasil ekspresi terakhir
    /// (kalau bukan undefined). `filePath` = path file aktif kalau kode
    /// berasal dari tombol Run (untuk __dirname/__filename); nil = terminal.
    /// Dipanggil dari thread background.
    static func run(_ code: String, filePath: String? = nil) -> [LogLine] {
        // Semua state ditulis/dibaca hanya lewat queue ini.
        let queue = DispatchQueue(label: "codepad.jscontext")
        var lines: [LogLine] = []
        var exited = false
        var nextTimerId = 1
        // setTimeout: id -> work item. setInterval: id -> timer source.
        var timeouts: [Int: DispatchWorkItem] = [:]
        var intervals: [Int: DispatchSourceTimer] = [:]
        // Menunggu timer selesai setelah kode sinkron selesai (maks 5 dtk).
        let timerGroup = DispatchGroup()

        queue.sync {
            let context = JSContext()!

            context.exceptionHandler = { _, exception in
                let message = exception?.toString() ?? "Unknown JavaScript error"
                // process.exit() memakai marker ini — jangan tampilkan
                // sebagai error (sudah ada baris "[process.exit(n)]").
                if message.contains("__CODEPAD_EXIT__") { return }
                lines.append(LogLine(kind: .stderr, text: message))
            }

            // MARK: - console / print

            // Objek JS di-stringify seadanya (JSON.stringify kalau bisa,
            // kalau tidak "[object Object]").
            let makeLogger: (LogKind) -> @convention(block) (JSValue) -> Void = { kind in
                { value in
                    lines.append(LogLine(kind: kind, text: stringify(value, in: context)))
                }
            }
            let console = JSValue(newObjectIn: context)
            console?.setValue(makeLogger(.stdout), forProperty: "log")
            console?.setValue(makeLogger(.stdout), forProperty: "info")
            console?.setValue(makeLogger(.warn), forProperty: "warn")
            console?.setValue(makeLogger(.stderr), forProperty: "error")
            context.setObject(console, forKeyedSubscript: "console" as NSString)
            // print() = alias console.log (nyaman untuk yang biasa Python).
            context.setObject(makeLogger(.stdout), forKeyedSubscript: "print" as NSString)

            // MARK: - Timers (v1.3)

            let setTimeout: @convention(block) (JSValue, Double) -> Int = { callback, ms in
                let id = nextTimerId
                nextTimerId += 1
                timerGroup.enter()
                let item = DispatchWorkItem {
                    timeouts.removeValue(forKey: id)
                    queue.async {
                        _ = callback.call(withArguments: [])
                        timerGroup.leave()
                    }
                }
                timeouts[id] = item
                queue.asyncAfter(deadline: .now() + max(0, ms) / 1000, execute: item)
                return id
            }
            let clearTimeout: @convention(block) (Int) -> Void = { id in
                if let item = timeouts.removeValue(forKey: id) {
                    item.cancel()
                    timerGroup.leave()
                }
            }
            let setInterval: @convention(block) (JSValue, Double) -> Int = { callback, ms in
                let id = nextTimerId
                nextTimerId += 1
                timerGroup.enter()
                let timer = DispatchSource.makeTimerSource(queue: queue)
                timer.schedule(deadline: .now() + max(0, ms) / 1000,
                               repeating: max(0, ms) / 1000)
                timer.setEventHandler {
                    _ = callback.call(withArguments: [])
                }
                intervals[id] = timer
                timer.resume()
                return id
            }
            let clearInterval: @convention(block) (Int) -> Void = { id in
                if let timer = intervals.removeValue(forKey: id) {
                    timer.cancel()
                    timerGroup.leave()
                }
            }
            context.setObject(setTimeout, forKeyedSubscript: "setTimeout" as NSString)
            context.setObject(clearTimeout, forKeyedSubscript: "clearTimeout" as NSString)
            context.setObject(setInterval, forKeyedSubscript: "setInterval" as NSString)
            context.setObject(clearInterval, forKeyedSubscript: "clearInterval" as NSString)

            // MARK: - process (v1.3)

            let process = JSValue(newObjectIn: context)
            process?.setValue([String](), forProperty: "argv")
            process?.setValue([String: String](), forProperty: "env")
            process?.setValue("local-js", forProperty: "version")
            let exitBlock: @convention(block) (Double) -> Void = { code in
                let n = Int(code)
                lines.append(LogLine(kind: .stdout, text: "[process.exit(\(n))]"))
                exited = true
                // Lempar exception bermarker supaya eksekusi berhenti di
                // sini; exceptionHandler mengabaikan marker ini.
                context.exception = JSValue(
                    newErrorFromMessage: "__CODEPAD_EXIT__:\(n)", in: context)
            }
            process?.setValue(exitBlock, forProperty: "exit")
            context.setObject(process, forKeyedSubscript: "process" as NSString)

            // MARK: - Buffer (v1.3, minimal)

            let bufferFrom: @convention(block) (String, String?) -> JSValue = { str, encoding in
                let data: Data?
                if encoding == "base64" {
                    data = Data(base64Encoded: str)
                } else {
                    data = str.data(using: .utf8)
                }
                let captured = data ?? Data()
                let obj = JSValue(newObjectIn: context)!
                obj.setValue(captured.count, forProperty: "length")
                let toString: @convention(block) (String?) -> String = { enc in
                    if enc == "base64" { return captured.base64EncodedString() }
                    return String(data: captured, encoding: .utf8) ?? ""
                }
                obj.setValue(toString, forProperty: "toString")
                return obj
            }
            let bufferObj = JSValue(newObjectIn: context)
            bufferObj?.setValue(bufferFrom, forProperty: "from")
            context.setObject(bufferObj, forKeyedSubscript: "Buffer" as NSString)

            // MARK: - require (v1.3): selalu error yang jelas

            let requireBlock: @convention(block) (String) -> JSValue? = { name in
                context.exception = JSValue(
                    newErrorFromMessage: "Modul '\(name)' tidak tersedia di mode lokal — pakai Remote Runner (VPS) untuk npm/require",
                    in: context)
                return nil
            }
            context.setObject(requireBlock, forKeyedSubscript: "require" as NSString)

            // MARK: - __dirname / __filename (v1.3)

            let fileName = filePath ?? "(terminal)"
            let dirName = filePath.map { ($0 as NSString).deletingLastPathComponent } ?? "(terminal)"
            context.setObject(fileName, forKeyedSubscript: "__filename" as NSString)
            context.setObject(dirName, forKeyedSubscript: "__dirname" as NSString)

            // MARK: - Jalankan kode

            let result = context.evaluateScript(code)
            // Hasil ekspresi terakhir (mis. ketik "1+1" di terminal) ikut
            // ditampilkan, kecuali undefined / void / null dari statement,
            // dan kecuali process.exit() sudah dipanggil.
            if !exited, let result, !result.isUndefined, !result.isNull {
                let text = stringify(result, in: context)
                if !text.isEmpty, text != "undefined" {
                    lines.append(LogLine(kind: .stdout, text: text))
                }
            }
        }

        // Tunggu timer (setTimeout/setInterval) selesai, maks 5 detik —
        // supaya console.log di dalam setTimeout sempat tampil. Interval
        // yang tidak pernah di-clear akan dibatalkan setelah 5 detik.
        _ = timerGroup.wait(timeout: .now() + 5)
        queue.sync {
            for (_, item) in timeouts { item.cancel() }
            timeouts.removeAll()
            for (_, timer) in intervals { timer.cancel() }
            intervals.removeAll()
        }
        // timerGroup bisa masih berisi enter yang dibatalkan di atas —
        // tidak ditunggu lagi; run selesai di sini.
        return lines
    }

    private static func stringify(_ value: JSValue, in context: JSContext) -> String {
        if value.isUndefined { return "undefined" }
        if value.isNull { return "null" }
        if value.isBoolean || value.isNumber || value.isString {
            return value.toString() ?? ""
        }
        // Objek/array: coba JSON.stringify.
        if let json = context.evaluateScript("JSON.stringify")?
            .call(withArguments: [value])?.toString(), json != "undefined" {
            return json
        }
        return value.toString() ?? "[object]"
    }
}
