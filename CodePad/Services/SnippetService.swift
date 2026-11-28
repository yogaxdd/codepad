import Foundation

/// Snippet Pack (v1.0) — 16 snippet siap pakai, sintaks valid, tanpa Lorem.
/// Dipakai ExtensionsView (daftar + tap untuk copy/insert).
/// BUKAN Marketplace VS Code: snippet bawaan yang ditulis tangan.
struct Snippet: Identifiable, Hashable {
    let id = UUID()
    let name: String
    let language: String
    let code: String

    /// Satu baris pertama kode, untuk preview di daftar.
    var preview: String {
        code.components(separatedBy: "\n").first?
            .trimmingCharacters(in: .whitespaces) ?? ""
    }
}

enum SnippetService {
    static let all: [Snippet] = [
        // MARK: Swift
        Snippet(name: "For Loop", language: "Swift", code: #"""
        for i in 0..<10 {
            print(i)
        }
        """#),
        Snippet(name: "Function", language: "Swift", code: #"""
        func greet(name: String) -> String {
            return "Halo, \(name)!"
        }
        """#),
        Snippet(name: "Struct", language: "Swift", code: #"""
        struct Player {
            var name: String
            var score: Int = 0

            mutating func addPoints(_ points: Int) {
                score += points
            }
        }
        """#),
        Snippet(name: "If Let", language: "Swift", code: #"""
        if let value = optionalValue {
            print(value)
        }
        """#),
        Snippet(name: "Guard Let", language: "Swift", code: #"""
        guard let value = optionalValue else {
            return
        }
        print(value)
        """#),
        Snippet(name: "Do / Try / Catch", language: "Swift", code: #"""
        do {
            let result = try riskyOperation()
            print(result)
        } catch {
            print("Gagal: \(error)")
        }
        """#),
        // MARK: JavaScript
        Snippet(name: "Function", language: "JavaScript", code: #"""
        function greet(name) {
          return `Halo, ${name}!`;
        }
        """#),
        Snippet(name: "Arrow Function", language: "JavaScript", code: #"""
        const greet = (name) => {
          return `Halo, ${name}!`;
        };
        """#),
        Snippet(name: "For Loop", language: "JavaScript", code: #"""
        for (let i = 0; i < 10; i++) {
          console.log(i);
        }
        """#),
        Snippet(name: "Fetch (async/await)", language: "JavaScript", code: #"""
        async function fetchData(url) {
          const response = await fetch(url);
          if (!response.ok) {
            throw new Error(`HTTP ${response.status}`);
          }
          return response.json();
        }
        """#),
        // MARK: Python
        Snippet(name: "For Loop", language: "Python", code: #"""
        for i in range(10):
            print(i)
        """#),
        Snippet(name: "Function", language: "Python", code: #"""
        def greet(name: str) -> str:
            return f"Halo, {name}!"
        """#),
        Snippet(name: "Class", language: "Python", code: #"""
        class Player:
            def __init__(self, name: str):
                self.name = name
                self.score = 0

            def add_points(self, points: int):
                self.score += points
        """#),
        // MARK: Markup / data
        Snippet(name: "HTML Boilerplate", language: "HTML", code: #"""
        <!DOCTYPE html>
        <html lang="id">
        <head>
          <meta charset="UTF-8">
          <meta name="viewport" content="width=device-width, initial-scale=1.0">
          <title>Judul Halaman</title>
        </head>
        <body>
          <h1>Halo, dunia!</h1>
        </body>
        </html>
        """#),
        Snippet(name: "Heading + List", language: "Markdown", code: #"""
        # Judul Utama

        ## Subjudul

        - Item pertama
        - Item kedua
        - Item ketiga

        1. Langkah satu
        2. Langkah dua
        """#),
        Snippet(name: "JSON Object", language: "JSON", code: #"""
        {
          "name": "CodePad",
          "version": "1.0.0",
          "enabled": true,
          "tags": ["editor", "ipad"]
        }
        """#),
    ]

    /// Snippet per bahasa, urut sesuai `all`.
    static func snippets(for language: String) -> [Snippet] {
        all.filter { $0.language == language }
    }
}
