import Foundation
import JavaScriptCore

/// Runner JavaScript lokal (v1.2) — JavaScriptCore yang sudah ada di iOS.
/// Ini JavaScript MURNI, BUKAN Node: tanpa require, fs, process, npm.
/// `console.log/info/warn/error` + `print()` ditangkap ke array output.
/// Batasan jujur: JSContext tidak punya API timeout — kode yang infinite
/// loop akan menggantung thread background sampai app dimatikan; jangan
/// jalankan kode yang tidak dipercaya. Setiap run memakai JSContext baru
/// di thread background supaya UI tidak terblok.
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
    /// (kalau bukan undefined). Dipanggil dari thread background.
    static func run(_ code: String) -> [LogLine] {
        var lines: [LogLine] = []
        let context = JSContext()!

        context.exceptionHandler = { _, exception in
            let message = exception?.toString() ?? "Unknown JavaScript error"
            // Baris error JSContext biasanya "TypeError: ... @ line N".
            lines.append(LogLine(kind: .stderr, text: message))
        }

        // console.log/info/warn/error -> tangkap argumen sebagai string.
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

        let result = context.evaluateScript(code)
        // Hasil ekspresi terakhir (mis. ketik "1+1" di terminal) ikut
        // ditampilkan, kecuali undefined / void / null dari statement.
        if let result, !result.isUndefined, !result.isNull {
            let text = stringify(result, in: context)
            // evaluateScript mengembalikan nilai statement terakhir; untuk
            // kode yang sudah console.log, hasilnya biasanya undefined dan
            // tidak ditampilkan dua kali.
            if !text.isEmpty, text != "undefined" {
                lines.append(LogLine(kind: .stdout, text: text))
            }
        }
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
