import Testing
@testable import MurmeliKit

@Suite("File references in AI editors (#140, D-71)")
struct FileReferencesTests {

    @Test("A file name or path in a sentence gets the sign, in every developer language (AC1)")
    func sentences() {
        #expect(FileReferences.apply("Check main.ts please.", sign: "@") == "Check @main.ts please.")
        #expect(FileReferences.apply("The bug is in src/utils/date.ts, the function parseDate returns null.", sign: "@")
                == "The bug is in @src/utils/date.ts, the function parseDate returns null.")
        #expect(FileReferences.apply("Der Fehler steht in config.yaml, der Schlüssel max_retries fehlt.", sign: "@")
                == "Der Fehler steht in @config.yaml, der Schlüssel max_retries fehlt.")
        #expect(FileReferences.apply("Le fichier se trouve dans app/models/user.rb.", sign: "@")
                == "Le fichier se trouve dans @app/models/user.rb.")
        #expect(FileReferences.apply("Ho aggiornato il file package.json, controlla la versione di React.", sign: "@")
                == "Ho aggiornato il file @package.json, controlla la versione di React.")
        #expect(FileReferences.apply("Look at (README.md) and \"App.tsx\".", sign: "#") == "Look at (#README.md) and \"#App.tsx\".")
    }

    @Test("Several file names each get the sign (AC2)")
    func several() {
        #expect(FileReferences.apply("Compare api.ts with api.test.ts and .env", sign: "@")
                == "Compare @api.ts with @api.test.ts and @.env")
    }

    @Test("A file name inside a command stays as typed; after the command the sign comes back (AC3)")
    func commands() {
        #expect(FileReferences.apply("Can you run pip install -r requirements.txt in the new environment?", sign: "@")
                == "Can you run pip install -r requirements.txt in the new environment?")
        #expect(FileReferences.apply("Puoi eseguire pip install -r requirements.txt nel nuovo ambiente?", sign: "@")
                == "Puoi eseguire pip install -r requirements.txt nel nuovo ambiente?")
        #expect(FileReferences.apply("Run python main.py and then check utils.py.", sign: "@")
                == "Run python main.py and then check @utils.py.")
        #expect(FileReferences.apply("Mach git add main.ts, dann schau dir app.tsx an.", sign: "@")
                == "Mach git add main.ts, dann schau dir @app.tsx an.")
        #expect(FileReferences.apply("Use the --config ci.yml flag", sign: "@") == "Use the --config ci.yml flag")
    }

    @Test("Words that are not file names get no sign (AC4)")
    func notFiles() {
        let text = "Bump Node.js to 22 and Vue.js to 3.4, see example.com, e.g. version 2.0, mail me@example.org, "
            + "https://example.com/a.json, getUserName, DATABASE_URL, @main.ts, #index.ts, the file. Done."
        #expect(FileReferences.apply(text, sign: "@") == text)
    }

    @Test("Abbreviations, web addresses and products in a sentence are no file names; more forms that are (fresh reader)")
    func edgeCases() {
        for text in ["Das heisst d.h. morgen um 10 a.m. und i.d.R. später.", "See docs.rs and bun.sh.",
                     "Open example.com/docs/guide.md first.", "Zahl 3.14 und Version 2.0.1."] {
            #expect(FileReferences.apply(text, sign: "@") == text)
        }
        #expect(FileReferences.apply("The Python script main.py and Docker reads compose.yaml.", sign: "@")
                == "The Python script @main.py and Docker reads @compose.yaml.")
        #expect(FileReferences.apply("Controlla l'app.js e dell'index.ts.", sign: "@")
                == "Controlla l'@app.js e dell'@index.ts.")
        #expect(FileReferences.apply("Error in `main.ts:42`, see .gitignore, .env.local and the Dockerfile.", sign: "@")
                == "Error in `@main.ts:42`, see @.gitignore, @.env.local and the @Dockerfile.")
        #expect(FileReferences.apply("Run ./build.sh then check main.ts", sign: "@") == "Run ./build.sh then check @main.ts")
        #expect(FileReferences.apply("pip install -r requirements.txt\ncheck setup.py", sign: "@")
                == "pip install -r requirements.txt\ncheck @setup.py")
        #expect(FileReferences.apply("Multiple  spaces\tand tabs keep main.ts", sign: "@") == "Multiple  spaces\tand tabs keep @main.ts")
    }

    @Test("Only the developer style in a listed editor gets a sign; VS Code gets # (AC5, AC6, AC8)")
    func which() {
        #expect(FileReferences.sign(bundleID: "com.microsoft.VSCode", style: .developer) == "#")
        #expect(FileReferences.sign(bundleID: "dev.zed.Zed", style: .developer) == "@")
        #expect(FileReferences.sign(bundleID: "com.todesktop.230313mzl4w4u92", style: .developer) == "@")
        #expect(FileReferences.sign(bundleID: "com.exafunction.windsurf", style: .developer) == "@")
        #expect(FileReferences.sign(bundleID: "com.apple.Terminal", style: .developer) == nil)
        #expect(FileReferences.sign(bundleID: "com.apple.Safari", style: .developer) == nil)
        #expect(FileReferences.sign(bundleID: nil, style: .developer) == nil)
        for style in RewriteStyle.allCases where style != .developer {
            #expect(FileReferences.sign(bundleID: "dev.zed.Zed", style: style) == nil)
        }
    }

    @Test("Every worked example of the developer style comes out right: files with the sign, commands without")
    func workedExamples() {
        let expected: [String: [String]] = [
            "en": ["Can you run npm install and then npm run build --watch in the frontend folder?",
                   "The bug is in @src/utils/date.ts, the function parseDate returns null.",
                   "Please rename the variable itemCount to totalItems in @cart.js and merge the branch feature-login after the tests pass.",
                   "Careful, only bump Django to version 5 if the variable maxRetries is set in all three configs."],
            "de": ["Kannst du bitte git pull --rebase machen, bevor du pushst?",
                   "Der Fehler steht in @config.yaml, der Schlüssel max_retries fehlt.",
                   "Wir sollten useEffect in @app.tsx nur einmal aufrufen, sonst rendert die Komponente zweimal.",
                   "Bevor wir auf Node 22 gehen, prüf bitte, ob Express noch läuft."],
            "fr": ["Tu peux lancer docker compose up -d sur le serveur de test ?",
                   "Le fichier se trouve dans @app/models/user.rb.",
                   "Il faut appeler la fonction getUserById dans @api.ts avant de mettre à jour le cache.",
                   "Avec Vue 3, il faut appeler createApp au lieu de new Vue, et définir la variable APP_MODE."],
            "it": ["Puoi eseguire pip install -r requirements.txt nel nuovo ambiente?",
                   "La variabile d'ambiente DATABASE_URL non è impostata nel file @settings.py in produzione.",
                   "Ho aggiornato il file @package.json, controlla la versione di React.",
                   "Dopo il passaggio a Kotlin 2.0 la funzione loadSettings non compila più."],
        ]
        for (language, rewrites) in expected {
            let examples = RewritePrompt.developerExamples[language] ?? []
            #expect(examples.map { FileReferences.apply($0.rewrite, sign: "@") } == rewrites)
        }
    }
}
