import SwiftUI
import UniformTypeIdentifiers

@main struct Islands: App {
  var body: some Scene {
    Window("星屿游戏库", id: "shelf") { Library() }.defaultSize(width: 1060, height: 720).windowStyle(
      .hiddenTitleBar)
  }
}

let lilac = Color(red: 0.74, green: 0.68, blue: 1)
enum SectionKey: Equatable {
  case all, recent, favorites
  case engine(String)
  case category(String)
  var title: String {
    switch self {
    case .all: return "全部游戏"
    case .recent: return "最近启动"
    case .favorites: return "我的收藏"
    case .engine(let name), .category(let name): return name
    }
  }
  func includes(_ g: Game) -> Bool {
    switch self {
    case .all: return true
    case .recent: return g.last != nil
    case .favorites: return g.favorite
    case .engine(let e): return g.engine == e
    case .category(let c): return g.category == c
    }
  }
}
struct Library: View {
  static let dusk =
    Bundle.main.url(forResource: "Dusk", withExtension: "png").flatMap { NSImage(contentsOf: $0) }
    ?? NSImage()

  @State private var games: [Game] = []
  @State private var section = SectionKey.all
  @State private var search = ""
  @State private var message = ""
  @State private var editing: Game?
  @State private var removing: Game?
  @State private var ready = false
  @State private var selected: UUID?
  @State private var launching: Set<UUID> = []
  @AppStorage("grid") private var grid = false
  @AppStorage("sort") private var order = 0
  @FocusState private var focused: Bool
  var visible: [Game] {
    let items = games.filter { g in
      section.includes(g)
        && (search.isEmpty
          || [g.title, g.category, g.engine, g.root.lastPathComponent].contains {
            $0.localizedCaseInsensitiveContains(search)
          })
    }
    if section == .recent || order == 1 {
      return items.sorted { ($0.last ?? .distantPast) > ($1.last ?? .distantPast) }
    }
    if order == 2 {
      return items.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }
    return items
  }
  func save(_ list: [Game]) {
    guard ready else { return }
    do {
      try Catalog.save(list, .standard)
      games = list
      switch section {
      case .engine, .category: if !games.contains(where: section.includes) { section = .all }
      default: break
      }
    } catch { message = error.localizedDescription }
  }
  func update(_ game: Game) { save(games.map { $0.id == game.id ? game : $0 }) }
  func add(_ urls: [URL]) {
    var next = games
    let failed = Catalog.add(urls, to: &next)
    save(next)
    section = .all
    search = ""
    selected = nil
    if !failed.isEmpty {
      message = "未识别以下目录，请选择游戏根目录或 macOS 应用。\n" + failed.joined(separator: "\n")
    } else if urls.count == 1 {
      selected = games.first { $0.path == Engines.normalize(urls[0]).path }?.id
    }
  }
  func choose(_ replace: Game? = nil) {
    let p = NSOpenPanel()
    p.canChooseDirectories = true
    p.canChooseFiles = true
    p.allowedContentTypes = [.folder, .applicationBundle]
    p.allowsMultipleSelection = replace == nil
    p.prompt = replace == nil ? "导入" : "重新定位"
    p.message = "选择游戏根目录或 .app，仅启动来源可信的游戏。"
    guard p.runModal() == .OK else { return }
    if var g = replace, let url = p.url {
      let root = Engines.normalize(url)
      guard let engine = Engines.identify(root),
        !games.contains(where: { $0.path == root.path && $0.id != g.id })
      else {
        message = "无法识别此目录，或它已在库中。"
        return
      }
      g.engine = engine.name
      g.path = root.path
      update(g)
    } else {
      add(p.urls)
    }
  }
  func start(_ game: Game) {
    guard !launching.contains(game.id) else { return }
    if game.status == "兼容启动" {
      launching.insert(game.id)
      DispatchQueue.global(qos: .userInitiated).async {
        let result = Result { () throws -> Process in
          guard let profile = WineProfile.lookup(game.root) else {
            throw NSError(domain: "WineProfile", code: 1, userInfo: [
              NSLocalizedDescriptionKey: "兼容启动配置已失效，请检查运行环境。"
            ])
          }
          return try profile.launch()
        }
        DispatchQueue.main.async {
          launching.remove(game.id)
          switch result {
          case .failure(let error): message = "兼容启动失败：" + error.localizedDescription
          case .success:
            if var current = games.first(where: { $0.id == game.id }) {
              current.last = Date()
              update(current)
              selected = current.id
            }
          }
        }
      }
      return
    }
    guard game.status == "可启动", let plan = game.adapter?.launch?(game.root) else {
      message = "请检查游戏目录和运行环境。"
      return
    }
    let config = NSWorkspace.OpenConfiguration()
    config.arguments = plan.arguments
    if ["TyranoScript", "RPG Maker MV", "RPG Maker MZ"].contains(game.engine) {
      guard let host = Bundle.main.url(forResource: "Tyrano", withExtension: "cjs") else {
        message = "缺少网页游戏运行模块"
        return
      }
      config.arguments.insert(host.path, at: 0)
      let profile = game.profile
      if game.engine == "TyranoScript", game.chineseEnabled == true {
        config.arguments.append("--islands-zh")
      }
      do {
        try FileManager.default.createDirectory(at: profile, withIntermediateDirectories: true)
      } catch {
        message = error.localizedDescription
        return
      }
      config.arguments.append("--user-data-dir=" + profile.path)
    }
    config.createsNewApplicationInstance = !plan.arguments.isEmpty
    NSWorkspace.shared.openApplication(at: plan.application, configuration: config) { _, error in
      DispatchQueue.main.async {
        if let error {
          message = error.localizedDescription
        } else if var g = games.first(where: { $0.id == game.id }) {
          g.last = Date()
          update(g)
          selected = g.id
        }
      }
    }
  }
  func nav(_ key: SectionKey, _ symbol: String) -> some View {
    Button {
      section = key
      search = ""
      selected = nil
    } label: {
      HStack(spacing: 10) {
        Image(systemName: symbol).frame(width: 19)
        Text(key.title).lineLimit(1)
        Spacer()
        Text(String(games.filter(key.includes).count)).font(.caption.monospacedDigit()).opacity(0.7)
      }.padding(.horizontal, 12).frame(height: 38).background(
        section == key ? lilac.opacity(0.17) : .clear, in: RoundedRectangle(cornerRadius: 10)
      ).contentShape(Rectangle())
    }.foregroundStyle(section == key ? lilac : .white.opacity(0.78))
  }
  var sidebar: some View {
    VStack(alignment: .leading, spacing: 5) {
      HStack(spacing: 8) {
        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 46, height: 46)
        Text("星屿").font(.system(size: 22, weight: .bold)).tracking(3)
      }.padding(.bottom, 20)
      ScrollView {
        VStack(alignment: .leading, spacing: 4) {
          nav(.all, "square.grid.2x2.fill")
          nav(.recent, "clock")
          nav(.favorites, "heart")
          let categories = Set(games.map(\.category)).subtracting([""]).sorted()
          if !categories.isEmpty {
            caption("分类")
            ForEach(categories, id: \.self) { nav(.category($0), "folder") }
          }
          if !games.isEmpty {
            caption("游戏引擎")
            ForEach(Set(games.map(\.engine)).sorted(), id: \.self) {
              nav(.engine($0), "shippingbox")
            }
          }
        }
      }
      Divider()
      Button {
        choose()
      } label: {
        Label("导入游戏", systemImage: "plus.circle.fill").font(.headline).frame(maxWidth: .infinity)
          .frame(height: 38).background(lilac.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
      }.foregroundStyle(lilac).keyboardShortcut("o")
    }.padding(.horizontal, 15).padding(.top, 18).padding(.bottom, 20).frame(width: 202).background(
      .white.opacity(0.035))
  }
  func caption(_ title: String) -> some View {
    Text(title).font(.caption.bold()).foregroundStyle(.secondary).padding(.leading, 12).padding(
      .top, 24
    ).padding(.bottom, 6)
  }
  func heart(_ g: Game) -> some View {
    Button {
      var copy = g
      copy.favorite.toggle()
      update(copy)
    } label: {
      Image(systemName: g.favorite ? "heart.fill" : "heart").foregroundStyle(
        g.favorite ? Color.pink : .white.opacity(0.75)
      ).frame(width: 28, height: 28)
    }.help(g.favorite ? "取消收藏" : "收藏")
  }
  func prepareLanguagePack(_ g: Game) throws {
    let fm = FileManager.default
    try fm.createDirectory(at: g.translations, withIntermediateDirectories: true)
    let file = g.translations.appendingPathComponent("zh-CN.json")
    if !fm.fileExists(atPath: file.path) {
      let template = #"{"version":1,"font":"original","entries":[]}"#
      try Data(template.utf8).write(to: file, options: .withoutOverwriting)
    }
    if let guide = Bundle.main.url(forResource: "汉化说明", withExtension: "md"),
      !g.translations.has("汉化说明.md") {
      try fm.copyItem(at: guide, to: g.translations.appendingPathComponent("汉化说明.md"))
    }
  }
  @ViewBuilder func actions(_ g: Game) -> some View {
    if g.engine == "TyranoScript" {
      Menu("语言（下次启动生效）") {
        Button(g.chineseEnabled == true ? "原文" : "✓ 原文") {
          var copy = g
          copy.chineseEnabled = false
          update(copy)
        }
        Button(g.chineseEnabled == true ? "✓ 简体中文（外挂）" : "简体中文（外挂）") {
          do {
            try prepareLanguagePack(g)
            var copy = g
            copy.chineseEnabled = true
            update(copy)
          } catch { message = error.localizedDescription }
        }
        Divider()
        Button("打开语言包目录…") {
          do {
            try prepareLanguagePack(g)
            NSWorkspace.shared.open(g.translations)
          } catch { message = error.localizedDescription }
        }
      }
    }
    Button("编辑资料与封面") { editing = g }
    Button("重新定位…") { choose(g) }
    Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([g.root]) }
    Divider()
    Button("从库中移除", role: .destructive) { removing = g }
  }
  func more(_ g: Game) -> some View {
    Menu {
      actions(g)
    } label: {
      Image(systemName: "ellipsis").frame(width: 26, height: 28)
    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("管理游戏")
  }
  func play(_ g: Game, large: Bool = false) -> some View {
    let status = launching.contains(g.id) ? "启动中" : g.status
    return Button {
      if status == "需重新定位" { choose(g) } else { start(g) }
    } label: {
      HStack(spacing: 7) {
        if status == "可启动" || status == "兼容启动" { Image(systemName: "play.fill").font(.caption) }
        Text(status == "可启动" ? (large ? "启动游戏" : "启动") : status).font(.headline)
      }.padding(.horizontal, large ? 21 : 13).frame(height: large ? 38 : 30).foregroundStyle(
        large ? Color.black : lilac
      ).background(large ? lilac : lilac.opacity(0.12), in: Capsule())
    }.disabled(status == "仅收录" || status == "启动中").help(status == "仅收录" ? "已识别，尚未接入运行环境" : status)
  }
  func hero(_ g: Game?) -> some View {
    ZStack(alignment: .leading) {
      GeometryReader { geo in
        Image(nsImage: Self.dusk).resizable().scaledToFill().frame(
          width: geo.size.width, height: geo.size.height
        ).clipped()
      }
      LinearGradient(
        colors: [.black.opacity(0.60), .clear], startPoint: .leading, endPoint: .trailing)
      VStack(alignment: .leading, spacing: 13) {
        if let g {
          Label(
            g.last == nil
              ? "已收录  ·  " + g.engine
              : "上次启动  ·  " + g.last!.formatted(date: .abbreviated, time: .shortened),
            systemImage: "sparkles"
          ).foregroundStyle(lilac).font(.subheadline.bold())
          Text(g.title).font(.system(size: 34, weight: .bold)).lineLimit(2).minimumScaleFactor(0.65)
            .shadow(radius: 4)
          HStack(spacing: 12) {
            play(g, large: true)
            heart(g)
            more(g)
          }
        } else {
          Text("星屿游戏库").font(.largeTitle.bold())
          Text("导入本地游戏目录或 macOS 应用").foregroundStyle(.secondary)
          Button("选择目录…") { choose() }.buttonStyle(.borderedProminent)
        }
      }.padding(30).frame(maxWidth: 470, alignment: .leading)
    }.frame(height: 220).clipShape(RoundedRectangle(cornerRadius: 20))
  }
  func card(_ g: Game) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      if grid { Cover(game: g).frame(height: 132) }
      HStack(spacing: 14) {
        if !grid { Cover(game: g).frame(width: 108, height: 66) }
        VStack(alignment: .leading, spacing: 6) {
          Text(g.title).font(.system(size: 15, weight: .semibold)).lineLimit(1).help(g.title)
          Text([g.engine, g.category].filter { !$0.isEmpty }.joined(separator: "   ·   "))
            .foregroundStyle(.secondary).lineLimit(1)
        }
        Spacer()
        if !grid {
          heart(g)
          play(g)
          more(g)
        }
      }
      if grid {
        HStack {
          play(g)
          Spacer()
          heart(g)
          more(g)
        }
      }
    }.padding(12).background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 15))
      .contentShape(Rectangle()).onTapGesture { selected = g.id }.contextMenu { actions(g) }
  }
  var toolbar: some View {
    HStack(spacing: 12) {
      Text(section.title).lineLimit(1).font(.title.bold())
      Spacer()
      HStack {
        Image(systemName: "magnifyingglass")
        TextField("搜索游戏、分类或引擎", text: $search).textFieldStyle(.plain).focused($focused)
        if !search.isEmpty {
          Button {
            search = ""
          } label: {
            Image(systemName: "xmark.circle.fill")
          }
        }
      }.padding(9).frame(width: 215).background(.white.opacity(0.075), in: Capsule())
      Button {
        choose()
      } label: {
        Label("导入", systemImage: "plus").padding(.horizontal, 13).frame(height: 32).background(
          lilac, in: Capsule()
        ).foregroundStyle(.black)
      }
    }
  }
  var body: some View {
    HStack(spacing: 0) {
      sidebar
      VStack(spacing: 20) {
        toolbar
        ScrollView {
          let items = visible
          VStack(spacing: 20) {
            if games.isEmpty || !items.isEmpty {
              hero(items.first { $0.id == selected } ?? items.first)
            }
            if !games.isEmpty {
              HStack {
                Text("游戏  ·  " + String(items.count)).font(.headline)
                Spacer()
                if section != .recent {
                  Menu {
                    Picker("排序", selection: $order) {
                      Text("最近导入").tag(0)
                      Text("最近启动").tag(1)
                      Text("游戏名称").tag(2)
                    }
                  } label: {
                    Text(["最近导入", "最近启动", "游戏名称"][order])
                  }.menuStyle(.borderlessButton).fixedSize()
                }
                ForEach([false, true], id: \.self) { flag in
                  Button {
                    grid = flag
                  } label: {
                    Image(systemName: flag ? "square.grid.2x2" : "list.bullet").frame(
                      width: 26, height: 24
                    ).foregroundStyle(flag == grid ? lilac : .secondary)
                  }.help(flag ? "封面视图" : "列表视图")
                }
              }
              if items.isEmpty {
                ContentUnavailableView(
                  search.isEmpty ? "这里还没有游戏" : "没有匹配的游戏", systemImage: "books.vertical")
              }
              LazyVGrid(
                columns: grid
                  ? [GridItem(.adaptive(minimum: 215), spacing: 15)] : [GridItem(.flexible())],
                spacing: 14
              ) {
                ForEach(items) { card($0) }
              }
            }
          }.padding(.bottom, 20)
        }
      }.padding(.horizontal, 28).padding(.top, 20)
    }.frame(minWidth: 860, minHeight: 580).background(Color(red: 0.061, green: 0.066, blue: 0.113))
      .preferredColorScheme(.dark).buttonStyle(.plain).tint(lilac)
      .background(Button("") { focused = true }.keyboardShortcut("f").hidden())
      .onAppear {
        guard !ready else { return }
        do {
          games = try Catalog.load(.standard)
          ready = true
          save(games)
          let inputs = CommandLine.arguments.dropFirst().filter { $0.hasPrefix("/") }.map {
            URL(fileURLWithPath: $0)
          }
          if !inputs.isEmpty { add(inputs) }
        } catch { message = "游戏库读取失败，已保留原数据。" + error.localizedDescription }
      }
      .sheet(item: $editing) { g in Editor(game: g) { update($0) } }
      .alert(
        "星屿游戏库", isPresented: Binding(get: { !message.isEmpty }, set: { if !$0 { message = "" } })
      ) {
        Button("好") { message = "" }
      } message: {
        Text(message)
      }
      .confirmationDialog(
        "移除游戏", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
        presenting: removing
      ) { g in
        Button("从库中移除", role: .destructive) { save(games.filter { $0.id != g.id }) }
      } message: { g in
        Text("移除「" + g.title + "」？游戏文件与存档会保留。")
      }
  }
}
struct Cover: View {
  let game: Game
  var body: some View {
    GeometryReader { geo in
      if let file = game.artwork, let image = NSImage(contentsOf: file) {
        Image(nsImage: image).resizable().scaledToFill().frame(
          width: geo.size.width, height: geo.size.height
        ).clipped()
      } else if game.engine == "macOS" {
        Image(nsImage: NSWorkspace.shared.icon(forFile: game.path)).resizable().scaledToFit().frame(
          maxWidth: .infinity)
      } else {
        let hue = Double(game.title.utf8.reduce(0) { $0 + Int($1) } % 120 + 190) / 360
        ZStack {
          LinearGradient(
            colors: [
              Color(hue: hue, saturation: 0.65, brightness: 0.42),
              Color(hue: hue + 0.08, saturation: 0.52, brightness: 0.95),
            ], startPoint: .bottomLeading, endPoint: .topTrailing)
          Circle().stroke(.white.opacity(0.23), lineWidth: 1).scaleEffect(1.4)
          Image(systemName: "sparkle").offset(x: geo.size.width * 0.27, y: -geo.size.height * 0.25)
          Text(String(game.title.prefix(1))).font(
            .system(size: geo.size.height * 0.46, weight: .medium, design: .serif))
        }
      }
    }.clipShape(RoundedRectangle(cornerRadius: 10))
  }
}
struct Editor: View {
  @State var game: Game
  let commit: (Game) -> Void
  @Environment(\.dismiss) var dismiss
  @State private var invalid = false
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text("编辑游戏").font(.title2.bold())
      Cover(game: game).frame(height: 170)
      HStack {
        Button("选择封面…") {
          let p = NSOpenPanel()
          p.allowedContentTypes = [.image]
          if p.runModal() == .OK, let file = p.url {
            if NSImage(contentsOf: file) != nil {
              game.cover = file.path
              invalid = false
            } else {
              invalid = true
            }
          }
        }
        Button("自动匹配") {
          game.cover = nil
          invalid = false
        }
      }.buttonStyle(.bordered)
      if invalid { Text("无法读取此图片").foregroundStyle(.red) }
      Text("封面引用本地文件，移动图片后需重新选择。").font(.caption).foregroundStyle(.secondary)
      Form {
        TextField("名称", text: $game.name, prompt: Text(game.root.lastPathComponent))
        TextField("分类", text: $game.category, prompt: Text("例如：养成模拟"))
        LabeledContent("引擎", value: game.engine)
      }.textFieldStyle(.roundedBorder)
      Text(game.path).foregroundStyle(.secondary).textSelection(.enabled)
      HStack {
        Spacer()
        Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("保存") {
          game.name = game.name.trimmingCharacters(in: .whitespacesAndNewlines)
          game.category = game.category.trimmingCharacters(in: .whitespacesAndNewlines)
          commit(game)
          dismiss()
        }.keyboardShortcut(.defaultAction)
      }.buttonStyle(.bordered)
    }.padding(24).frame(width: 430)
  }
}
