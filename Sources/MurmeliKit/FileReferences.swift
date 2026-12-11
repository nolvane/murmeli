import Foundation

/// File references for AI editors (#140, D-71): in an editor whose chat attaches a file by a sign before its name,
/// the developer style's file names and paths get that sign after the rewrite ("check @main.ts"), except inside a
/// command, where the name must stay as typed ("pip install -r requirements.txt").
///
/// A fixed rule after the model, not a prompt change: the plain developer prompt and its measured results stay as
/// they are (D-47), the fixed part stays the same for every app (D-30), and a rewrite sent back has no sign, as the
/// dictation is pasted as it was.
public enum FileReferences {

    /// The editors and the sign their chat uses: `#` in VS Code (its chat attaches files with it), `@` in the others
    /// (owner's decision on #140). No terminal apps (#122).
    public static let editors: [String: Character] = [
        "com.todesktop.230313mzl4w4u92": "@",  // Cursor
        "com.exafunction.windsurf": "@",       // Windsurf, also after its rename (same bundle ID)
        "dev.zed.Zed": "@",                    // Zed
        "dev.zed.Zed-Preview": "@",
        "com.microsoft.VSCode": "#",           // VS Code
        "com.microsoft.VSCodeInsiders": "#",
    ]

    /// The sign for a rewrite into `bundleID` in `style`, or nil: only the developer style in a listed editor.
    public static func sign(bundleID: String?, style: RewriteStyle) -> Character? {
        guard style == .developer, let bundleID else { return nil }
        return editors[bundleID]
    }

    /// Extensions that make a word a file name. A word like "2.0", "example.com" or "e.g." has none of them.
    static let extensions: Set<String> = [
        "ts", "tsx", "js", "jsx", "mjs", "cjs", "py", "rb", "swift", "kt", "kts", "java", "go", "rs", "c", "h", "cc",
        "cpp", "hpp", "m", "mm", "cs", "php", "html", "htm", "css", "scss", "sass", "less", "vue", "svelte", "json",
        "yaml", "yml", "toml", "xml", "plist", "ini", "cfg", "conf", "env", "md", "mdx", "txt", "csv", "sql", "sh",
        "zsh", "bash", "fish", "lock", "gradle", "dart", "lua", "r", "ex", "exs", "erb", "proto", "graphql",
        "gql", "tf", "dockerfile", "ipynb", "xcconfig", "entitlements", "strings", "xcstrings", "log", "pdf", "png",
        "jpg", "jpeg", "svg", "gif",
    ]

    /// Names written like file names that are libraries or products in a sentence (AC4), compared in lowercase.
    static let notFiles: Set<String> = [
        "node.js", "vue.js", "next.js", "nuxt.js", "express.js", "three.js", "d3.js", "chart.js", "react.js",
        "ember.js", "backbone.js", "nest.js", "solid.js", "alpine.js", "p5.js", "socket.io", "moment.js", "day.js",
        "angular.js", "knockout.js", "require.js", "mocha.js", "bun.sh", "docs.rs",
    ]

    /// Words that start a command: a file name after one of them in the same clause belongs to the command.
    static let commands: Set<String> = [
        "npm", "npx", "pnpm", "yarn", "bun", "node", "deno", "pip", "pip3", "python", "python3", "uv", "poetry",
        "gem", "rake", "rails", "cargo", "rustc", "swiftc", "xcodebuild", "git", "gh", "docker", "kubectl", "helm",
        "terraform", "cmake", "gcc", "clang", "javac", "mvn", "gradle", "./gradlew", "dotnet", "composer", "bash",
        "sh", "zsh", "cat", "grep", "rg", "sed", "awk", "ls", "cd", "cp", "mv", "rm", "mkdir", "chmod", "chown",
        "vim", "vi", "nano", "curl", "wget", "ssh", "scp", "tar", "unzip", "brew", "sudo", "jq", "pytest", "jest",
        "vitest", "tsc", "eslint", "prettier", "ruff", "mypy", "flutter", "psql", "sqlite3",
    ]
    // Left out on purpose: words that are also prose ("go", "make", "code", "open", "find", "head", "swift"), so
    // "go through main.ts" still gets its sign.

    /// Words that end a clause, so a command before them no longer holds the file name after them.
    static let clauseBreaks: Set<String> = [
        "and", "then", "but", "or", "und", "dann", "aber", "oder", "et", "puis", "mais", "ou", "e", "poi", "ma", "o",
    ]

    /// The text with `sign` before every file name and path outside a command. Names that already have a sign, in a
    /// URL or in an email address, stay as they are.
    public static func apply(_ text: String, sign: Character) -> String {
        var result = ""
        var inCommand = false
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            if character.isWhitespace {
                // A new line ends a command.
                if character.isNewline { inCommand = false }
                result.append(character)
                index = text.index(after: index)
                continue
            }
            // One word: up to the next space.
            var end = index
            while end < text.endIndex, !text[end].isWhitespace { end = text.index(after: end) }
            let word = String(text[index..<end])
            let core = trimmed(word)
            // A script run by its path ("./build.sh") is a command.
            let runs = core.name.hasPrefix("./")
            if !inCommand, !runs, isFileName(core.name) {
                result += core.leading + String(sign) + core.name + core.trailing
            } else {
                result += word
            }
            // Command words as typed in a command, in lower case: "Python" or "Docker" in a sentence is the product.
            if runs || commands.contains(core.name) || (core.name.hasPrefix("-") && core.name.count > 1) {
                inCommand = true
            }
            if clauseBreaks.contains(core.name.lowercased()) || core.trailing.contains(where: { ",;.!?".contains($0) })
                || core.trailing.hasPrefix(":") && !core.trailing.contains(where: \.isNumber) {
                inCommand = false
            }
            index = end
        }
        return result
    }

    /// A word split into what comes before the name (punctuation, an elided article such as "l'" or "dell'"), the
    /// name, and what comes after it (punctuation, a line number such as ":42"): "(main.ts:42)," → "(", "main.ts",
    /// ":42),".
    static func trimmed(_ word: String) -> (leading: String, name: String, trailing: String) {
        let opening = "([{\"'`“‘«"
        let closing = ")]}\"'`”’»,;:!?.…"
        var name = Substring(word)
        var leading = ""
        while let first = name.first, opening.contains(first) {
            leading.append(first)
            name = name.dropFirst()
        }
        // French and Italian elision: "l'app.js", "dell'index.ts", "d’api.ts".
        if let apostrophe = name.lastIndex(where: { $0 == "'" || $0 == "’" }), apostrophe != name.startIndex,
           name[..<apostrophe].allSatisfy(\.isLetter), name[..<apostrophe].count <= 5 {
            leading += name[...apostrophe]
            name = name[name.index(after: apostrophe)...]
        }
        var trailing = ""
        while let last = name.last, closing.contains(last) {
            trailing.insert(last, at: trailing.startIndex)
            name = name.dropLast()
        }
        // A line and column after a file name: "main.ts:42", "main.ts:42:7".
        if let colon = name.firstIndex(of: ":"), colon != name.startIndex,
           name[name.index(after: colon)...].allSatisfy({ $0.isNumber || $0 == ":" }),
           name[name.index(after: colon)...].contains(where: \.isNumber) {
            trailing = String(name[colon...]) + trailing
            name = name[..<colon]
        }
        return (leading, String(name), trailing)
    }

    /// Files known by their name alone, and dotfiles: these need no extension from the list.
    static let namedFiles: Set<String> = [
        "Dockerfile", "Makefile", "Gemfile", "Podfile", "Procfile", "Rakefile", "Brewfile", "Jenkinsfile",
        ".gitignore", ".gitattributes", ".dockerignore", ".editorconfig", ".npmrc", ".nvmrc", ".eslintrc",
        ".prettierrc", ".swiftlint.yml", ".env", ".env.local", ".env.production", ".env.development", ".env.test",
    ]

    /// Whether `name` is a file name or a path ending in one: a known extension after a dot, or a file known by its
    /// name; letters, digits and `_ - . / ~` only; no sign already, no URL, no web address with a path, no email
    /// address, no abbreviation made of single letters ("d.h.", "a.m.", "i.d.R.").
    static func isFileName(_ name: String) -> Bool {
        guard let first = name.first, first != "@", first != "#", first != "-", !name.contains("://"),
              !name.contains("@"), !notFiles.contains(name.lowercased())
        else { return false }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_-./~"))
        guard name.unicodeScalars.allSatisfy(allowed.contains) else { return false }
        let parts = name.split(separator: "/", omittingEmptySubsequences: false)
        // "example.com/docs/a.md": a web address, not a path.
        if parts.count > 1, parts[0].contains("."), parts[0] != ".", parts[0] != "..", parts[0] != "~" { return false }
        let file = String(parts.last ?? "")
        if namedFiles.contains(file) { return true }
        guard let dot = file.lastIndex(of: "."), dot != file.startIndex else { return false }
        let ext = file[file.index(after: dot)...].lowercased()
        guard extensions.contains(ext) else { return false }
        let pieces = file.split(separator: ".")
        // Single letters between dots are an abbreviation.
        if pieces.allSatisfy({ $0.count == 1 }) { return false }
        return file[..<dot].contains(where: { $0.isLetter || $0.isNumber })
    }
}
