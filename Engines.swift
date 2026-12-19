import AppKit

struct Launch {
  let application: URL
  var arguments: [String] = []
}
struct Adapter {
  let name: String
  let matches: (URL) -> Bool
  var launch: ((URL) -> Launch?)? = nil
}

extension URL {
  func has(_ relative: String) -> Bool {
    let url = appendingPathComponent(relative)
    return (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
      && FileManager.default.isReadableFile(atPath: url.path)
  }
}

enum Engines {
  static func electron(_ root: URL) -> URL? {
    for base in [root.appendingPathComponent("resources"), root] {
      if base.has("app.asar") { return base.appendingPathComponent("app.asar") }
      if base.has("app/package.json") { return base.appendingPathComponent("app") }
    }
    return nil
  }
  static func mzContent(_ root: URL) -> URL? {
    [root.appendingPathComponent("www"), root, root.appendingPathComponent("bin/www")]
      .first { $0.has("js/rmmz_core.js") }
  }

  static func mzLaunch(_ root: URL) -> Launch? {
    guard let base = mzContent(root), base.has("index.html") else { return nil }
    return Launch(
      application: Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/Electron.app"),
      arguments: [base.path, "--rpg-mz"])
  }

  static func mvLaunch(_ root: URL) -> Launch? {
    for base in [root.appendingPathComponent("www"), root]
    where base.has("js/rpg_core.js") && base.has("index.html") {
      return Launch(
        application: Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/Electron.app"),
        arguments: [base.path, "--rpg-mv"])
    }
    return nil
  }

  static func electronLaunch(_ root: URL) -> Launch? {

    guard let file = electron(root) else { return nil }
    return Launch(
      application: Bundle.main.bundleURL.appendingPathComponent(
        "Contents/Helpers/Electron.app"), arguments: [file.path])
  }

  // Only inspect the bounded ASAR index. No game assets are extracted.
  static func tyrano(_ root: URL) -> Bool {
    guard let url = electron(root) else { return false }
    if url.pathExtension != "asar" { return url.has("tyrano/tyrano.js") && url.has("index.html") }
    guard let file = try? FileHandle(forReadingFrom: url) else { return false }
    defer { try? file.close() }
    guard let header = try? file.read(upToCount: 16), header.count == 16 else { return false }
    func word(_ pos: Int) -> Int {
      header[pos..<pos + 4].reversed().reduce(0) { ($0 << 8) | Int($1) }
    }
    let length = word(12)
    guard word(0) == 4, length > 0, length <= 8 * 1024 * 1024, word(4) >= length + 8,
      let bytes = try? file.read(upToCount: length), bytes.count == length,
      let index = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
      let members = index["files"] as? [String: Any]
    else { return false }
    return ["tyrano", "data", "index.html", "package.json"].allSatisfy { members[$0] != nil }
  }
  static func windowsUnityIL2CPP(_ root: URL) -> Bool {
    guard root.has("UnityPlayer.dll"), root.has("GameAssembly.dll"),
      let names = try? FileManager.default.contentsOfDirectory(atPath: root.path)
    else { return false }
    return names.contains { folder in
      guard folder.hasSuffix("_Data") else { return false }
      let stem = String(folder.dropLast(5))
      return !stem.isEmpty && root.has(stem + ".exe")
        && root.has(folder + "/globalgamemanagers")
        && root.has(folder + "/il2cpp_data/Metadata/global-metadata.dat")
    }
  }

  static let adapters: [Adapter] = [
    Adapter(
      name: "macOS",
      matches: { $0.pathExtension.lowercased() == "app" && Bundle(url: $0)?.executableURL != nil },
      launch: { Launch(application: $0) }),
    Adapter(name: "Unity · IL2CPP", matches: windowsUnityIL2CPP),
    Adapter(name: "TyranoScript", matches: tyrano, launch: electronLaunch),
    Adapter(
      name: "Electron", matches: { electron($0) != nil },
      launch: electronLaunch),
    Adapter(
      name: "RPG Maker MZ", matches: { mzContent($0) != nil }, launch: mzLaunch),
    Adapter(
      name: "RPG Maker MV", matches: { $0.has("www/js/rpg_core.js") || $0.has("js/rpg_core.js") },
      launch: mvLaunch),
    Adapter(
      name: "Ren’Py", matches: { $0.has("renpy/__init__.py") || $0.has("renpy/__init__.pyc") }),
    Adapter(name: "KiriKiri", matches: { $0.has("data.xp3") || $0.has("data/startup.tjs") }),
    Adapter(
      name: "万华镜系列",
      matches: {
        $0.has("GameData/data0.pack") && ($0.has("Engine_gui.u.txt") || $0.has("エンジン設定.exe"))
          && ($0.lastPathComponent.contains("万華鏡") || $0.has("美少女万華鏡.exe"))
      }),
  ]
  static func identify(_ root: URL) -> Adapter? { adapters.first { $0.matches(root) } }
  static func normalize(_ input: URL) -> URL {
    let url = input.standardizedFileURL.resolvingSymlinksInPath()
    let bin = url.lastPathComponent == "www" ? url.deletingLastPathComponent() : url
    if bin.lastPathComponent == "bin", bin.has("www/js/rmmz_core.js"),
      bin.deletingLastPathComponent().has("Game.exe") {
      return bin.deletingLastPathComponent()
    }
    if ["resources", "www"].contains(url.lastPathComponent),
      identify(url.deletingLastPathComponent()) != nil
    {
      return url.deletingLastPathComponent()
    }
    return url
  }
}

struct Game: Identifiable, Codable {
  var id = UUID()
  var path: String
  var engine: String
  var name = ""
  var category = ""
  var chineseEnabled: Bool?
  var profile: URL {
    URL.applicationSupportDirectory.appendingPathComponent("local.othergame.islands/Profiles")
      .appendingPathComponent(id.uuidString)
  }
  var translations: URL { profile.appendingPathComponent("Translations") }
  var favorite = false
  var last: Date?
  var cover: String?
  var root: URL { URL(fileURLWithPath: path) }
  var title: String {
    name.isEmpty
      ? (root.pathExtension == "app"
        ? root.deletingPathExtension().lastPathComponent : root.lastPathComponent) : name
  }
  var adapter: Adapter? { Engines.adapters.first { $0.name == engine } }
  var status: String {
    guard adapter?.matches(root) == true else { return "需重新定位" }
    if adapter?.launch?(root) != nil { return "可启动" }
    if engine == "Unity · IL2CPP", WineProfile.lookup(root) != nil { return "兼容启动" }
    return "仅收录"
  }
  var artwork: URL? {
    if let cover, FileManager.default.fileExists(atPath: cover) {
      return URL(fileURLWithPath: cover)
    }
    for stem in [
      "cover", "poster", "folder", "title", "封面", "www/img/titles1/Title", "game/gui/main_menu",
    ] {
      for ext in ["jpg", "png", "webp", "jpeg", "heic"] {
        let file = stem + "." + ext
        if root.has(file) { return root.appendingPathComponent(file) }
      }
    }
    return nil
  }
}

enum Catalog {
  static let key = "library.v1"
  static func load(_ defaults: UserDefaults) throws -> [Game] {
    if let data = defaults.data(forKey: key) {
      return try JSONDecoder().decode([Game].self, from: data).map { item in
        var g = item
        if g.engine == "Electron", Engines.tyrano(g.root) { g.engine = "TyranoScript" }
        return g
      }
    }
    return (defaults.stringArray(forKey: "games") ?? []).map { path in
      Game(path: path, engine: Engines.identify(URL(fileURLWithPath: path))?.name ?? "Electron")
    }
  }
  static func save(_ games: [Game], _ defaults: UserDefaults) throws {
    defaults.set(try JSONEncoder().encode(games), forKey: key)
  }
  static func add(_ urls: [URL], to games: inout [Game]) -> [String] {
    var failures = [String]()
    for url in urls {
      let root = Engines.normalize(url)
      guard !games.contains(where: { $0.path == root.path }) else { continue }
      guard let engine = Engines.identify(root) else {
        failures.append(root.lastPathComponent)
        continue
      }
      games.insert(Game(path: root.path, engine: engine.name), at: 0)
    }
    return failures
  }
}
