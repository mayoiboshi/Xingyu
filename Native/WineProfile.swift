import Foundation
import CryptoKit
import Darwin

struct WineProfile {
    private struct Record: Codable {
        let path: String
        let size: Int64
        let mtimeNS: Int64
        let sha256: String
    }
    private struct Config: Codable {
        let schema: Int
        let game: String
        let runtime: String
        let files: [Record]
    }
    private let config: Config
    private let configURL: URL
    private let configBytes: Data

    private static let keys = ["ReSister.exe", "GameAssembly.dll", "UnityPlayer.dll",
        "ReSister_Data/il2cpp_data/Metadata/global-metadata.dat"]
    private static let runtimeKeys = ["ReSister.command", "Quit-ReSister.command", "guard.sh",
        "QuitGuard", "env.sh", "Wine Stable.app/Contents/Resources/wine/bin/wine",
        "prefix/drive_c/Game/d3d11.dll"]

    static var defaultConfig: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/local.othergame.islands/ReSister-Wine.json")
    }

    private static func regular(_ path: String) -> stat? {
        guard path.hasPrefix("/"), URL(fileURLWithPath: path).standardizedFileURL.path == path else { return nil }
        var current = "/"
        for part in path.split(separator: "/") {
            current = (current as NSString).appendingPathComponent(String(part))
            var s = stat()
            guard lstat(current, &s) == 0, (s.st_mode & S_IFMT) != S_IFLNK else { return nil }
        }
        var s = stat()
        guard lstat(path, &s) == 0, (s.st_mode & S_IFMT) == S_IFREG else { return nil }
        return s
    }

    private static func matches(_ r: Record, hash: Bool) -> Bool {
        guard let s = regular(r.path), s.st_size == r.size,
              Int64(s.st_mtimespec.tv_sec) * 1_000_000_000 + Int64(s.st_mtimespec.tv_nsec) == r.mtimeNS else { return false }
        if !hash { return true }
        guard let file = FileHandle(forReadingAtPath: r.path) else { return false }
        defer { try? file.close() }
        var digest = SHA256()
        do {
            while let chunk = try file.read(upToCount: 1 << 20), !chunk.isEmpty { digest.update(data: chunk) }
        } catch { return false }
        return digest.finalize().map { String(format: "%02x", $0) }.joined() == r.sha256
    }

    static func lookup(_ root: URL, configURL: URL? = nil) -> WineProfile? {
        let url = configURL ?? defaultConfig
        guard let s = regular(url.path), s.st_uid == getuid(), s.st_size < 65536,
              (s.st_mode & 0o022) == 0, let data = try? Data(contentsOf: url),
              let c = try? JSONDecoder().decode(Config.self, from: data),
              c.schema == 1, root.standardizedFileURL.path == c.game,
              URL(fileURLWithPath: c.game).lastPathComponent == "ReSister",
              URL(fileURLWithPath: c.runtime).path == c.runtime else { return nil }
        let expected = Set(keys.map { c.game + "/" + $0 }
            + keys.map { c.runtime + "/prefix/drive_c/Game/" + $0 }
            + runtimeKeys.map { c.runtime + "/" + $0 })
        guard c.files.count == expected.count, Set(c.files.map(\.path)) == expected,
              c.files.allSatisfy({ matches($0, hash: false) }) else { return nil }
        return WineProfile(config: c, configURL: url, configBytes: data)
    }

    func launch() throws -> Process {
        func failure(_ message: String) -> NSError {
            NSError(domain: "ReSisterWine", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
        }
        guard Self.lookup(URL(fileURLWithPath: config.game), configURL: configURL) != nil,
              (try? Data(contentsOf: configURL)) == configBytes,
              config.files.allSatisfy({ Self.matches($0, hash: true) }) else {
            throw failure("Wine 配置或文件已变化，请重新登记。")
        }
        let folder = configURL.deletingLastPathComponent()
        let lockPath = folder.appendingPathComponent("ReSister-Wine.lock").path
        let fd = open(lockPath, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw failure("无法创建启动锁。") }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            close(fd)
            throw failure("ReSister 已在启动或运行。")
        }
        let logURL = folder.appendingPathComponent("ReSister-launch-\(UUID().uuidString).log")
        guard FileManager.default.createFile(atPath: logURL.path, contents: nil,
                                              attributes: [.posixPermissions: 0o600]),
              let log = FileHandle(forWritingAtPath: logURL.path) else {
            close(fd)
            throw failure("无法创建启动日志。")
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: config.runtime).appendingPathComponent("ReSister.command")
        process.currentDirectoryURL = URL(fileURLWithPath: config.runtime)
        process.standardOutput = log
        process.standardError = log
        process.terminationHandler = { _ in
            try? log.close()
            close(fd)
        }
        do { try process.run() }
        catch { try? log.close(); close(fd); throw error }
        return process
    }
}
