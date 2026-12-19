import Foundation

let fm = FileManager.default
let suite = UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
let base = fm.temporaryDirectory.appendingPathComponent(suite)
defer {
  try? fm.removeItem(at: base)
  defaults.removePersistentDomain(forName: suite)
}
func fixture(_ name: String, _ files: [String]) throws -> URL {
  let root = base.appendingPathComponent(name)
  for file in files {
    let url = root.appendingPathComponent(file)
    try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data().write(to: url)
  }
  return root
}
let root = try fixture("Demo", ["resources/app.asar", "cover.jpg"])
defaults.set([root.path], forKey: "games")
var games = try Catalog.load(defaults)
assert(games[0].engine == "Electron" && games[0].artwork?.lastPathComponent == "cover.jpg")
assert(
  games[0].adapter?.launch?(root)?.arguments == [
    root.appendingPathComponent("resources/app.asar").path
  ])
let failures = Catalog.add([root, root.appendingPathComponent("resources"), base], to: &games)
assert(games.count == 1 && failures.count == 1)
games[0].favorite = true
games[0].category = "测试"
games[0].last = Date()
try Catalog.save(games, defaults)
let saved = try Catalog.load(defaults)
assert(saved[0].favorite && saved[0].category == "测试" && saved[0].last != nil)
try fm.removeItem(at: root)
assert(saved[0].status == "需重新定位")
for (name, files) in [
  ("RPG Maker MV", ["www/js/rpg_core.js"]), ("RPG Maker MZ", ["js/rmmz_core.js"]),
  ("KiriKiri", ["data.xp3"]), ("Ren’Py", ["renpy/__init__.py"]),
  ("万华镜系列", ["美少女万華鏡.exe", "Engine_gui.u.txt", "GameData/data0.pack"]),
  ("Electron", ["resources/app/package.json"]),
] {
  let path = try fixture(name, files)
  let engine = Engines.identify(path)!
  assert(engine.name == name)
  assert((engine.launch?(path) != nil) == (name == "Electron"))
  if name == "RPG Maker MV" {
    _ = try fixture(name, ["www/index.html"])
    let www = path.appendingPathComponent("www")
    assert(engine.launch?(path)?.arguments == [www.path, "--rpg-mv"])
    assert(engine.launch?(www)?.arguments == engine.launch?(path)?.arguments)
  }
}
let nested = try fixture("Nested", ["Game.exe", "bin/www/index.html", "bin/www/js/rmmz_core.js"])
let content = nested.appendingPathComponent("bin/www")
assert(Engines.identify(nested)?.name == "RPG Maker MZ")
assert(Engines.normalize(content).path == nested.path)
assert(Engines.identify(nested)?.launch?(nested)?.arguments == [content.path, "--rpg-mz"])
let unity = try fixture("UnknownUnity", [
  "UnityPlayer.dll", "GameAssembly.dll", "UnknownUnity.exe",
  "UnknownUnity_Data/globalgamemanagers",
  "UnknownUnity_Data/il2cpp_data/Metadata/global-metadata.dat"
])
let unknownUnity = Game(path: unity.path, engine: "Unity · IL2CPP")
assert(unknownUnity.status == "仅收录" && unknownUnity.adapter?.launch == nil)
for arg in CommandLine.arguments.dropFirst() {
  let url = URL(fileURLWithPath: arg)
  print(url.lastPathComponent, Engines.identify(url)?.name ?? "?")
}
print("PASS")
