import ObjectiveC
import UIKit

// Temporary, read-only probe: finds where Spotify keeps the Liked Songs count, the downloads size and
// a shuffle-play entry point, so Eevee Home can show them. It never calls into Spotify's classes; it
// only lists names from the runtime, sizes folders and reads on-screen labels. Output goes to
// tmp/eevee_probe.txt in the app container (read from Linux with ifuse). Remove once wired up.
enum DataProbe {
    private static let queue = DispatchQueue(label: "eevee.probe", qos: .utility)
    private static let path = (NSTemporaryDirectory() as NSString).appendingPathComponent("eevee_probe.txt")
    private static var seenLabels = Set<String>()
    private static var labelTicks = 0

    static func start() {
        try? "=== probe \(Date()) Spotify \(EeveeSpotify.spotifyVersion) ===\n".write(toFile: path, atomically: true, encoding: .utf8)
        queue.asyncAfter(deadline: .now() + 10) {
            scanClasses()
            scanDisk()
        }
        // On-screen labels such as "109 songs" or "Spotify downloads | 910 MB": where they render.
        let timer = Timer(timeInterval: 4, repeats: true) { timer in
            labelTicks += 1
            if labelTicks > 75 { timer.invalidate(); return }  // about five minutes
            scanLabels()
        }
        RunLoop.main.add(timer, forMode: .common)
    }

    private static func write(_ line: String) {
        queue.async {
            guard let handle = FileHandle(forWritingAtPath: path) else { return }
            handle.seekToEndOfFile()
            handle.write(Data((line + "\n").utf8))
            handle.closeFile()
        }
    }

    // MARK: Runtime names

    private static let classPatterns = ["likedsongscount", "likedsongs", "collectionplatform", "offlinestorage",
                                        "storagebreakdown", "downloadssize", "cachesize", "shuffle", "collectionstate",
                                        "downloadmanager", "offlinemanager"]
    private static let methodPatterns = ["count", "size", "bytes", "mib", "shuffle", "play", "liked", "download"]

    private static func scanClasses() {
        var count: UInt32 = 0
        guard let list = objc_copyClassList(&count) else { return }
        defer { free(UnsafeMutableRawPointer(list)) }
        var matches = 0
        for index in 0..<Int(count) {
            let cls: AnyClass = list[index]
            let name = String(cString: class_getName(cls))
            let lower = name.lowercased()
            guard classPatterns.contains(where: lower.contains) else { continue }
            matches += 1
            guard matches <= 160 else { continue }
            var methods: [String] = []
            for target in [cls, object_getClass(cls)].compactMap({ $0 }) {
                var methodCount: UInt32 = 0
                if let methodList = class_copyMethodList(target, &methodCount) {
                    for m in 0..<Int(methodCount) {
                        let selector = NSStringFromSelector(method_getName(methodList[m]))
                        if methodPatterns.contains(where: selector.lowercased().contains) {
                            methods.append((target === cls ? "-" : "+") + selector)
                        }
                    }
                    free(methodList)
                }
            }
            var ivars: [String] = []
            var ivarCount: UInt32 = 0
            if let ivarList = class_copyIvarList(cls, &ivarCount) {
                for i in 0..<Int(ivarCount) {
                    if let raw = ivar_getName(ivarList[i]) { ivars.append(String(cString: raw)) }
                }
                free(ivarList)
            }
            let superName = class_getSuperclass(cls).map { String(cString: class_getName($0)) } ?? "-"
            write("CLASS \(name) : \(superName)\n  methods: \(methods.prefix(40).joined(separator: " "))\n  ivars: \(ivars.prefix(30).joined(separator: " "))")
        }
        write("classes matched: \(matches) of \(count)")
    }

    // MARK: Disk

    private static func scanDisk() {
        let home = NSHomeDirectory()
        let fm = FileManager.default
        var rows: [(String, Int64)] = []
        for top in ["Library/Caches", "Library/Application Support", "Documents", "Library", "tmp"] {
            let base = (home as NSString).appendingPathComponent(top)
            guard let children = try? fm.contentsOfDirectory(atPath: base) else { continue }
            for child in children {
                let full = (base as NSString).appendingPathComponent(child)
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: full, isDirectory: &isDir), isDir.boolValue else { continue }
                if top == "Library", ["Caches", "Application Support"].contains(child) { continue }
                rows.append(("\(top)/\(child)", size(of: full)))
            }
        }
        for (name, bytes) in rows.sorted(by: { $0.1 > $1.1 }).prefix(30) {
            write(String(format: "DISK %8.1f MB  %@", Double(bytes) / 1_048_576, name))
        }
    }

    private static func size(of folder: String) -> Int64 {
        let url = URL(fileURLWithPath: folder)
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .isRegularFileKey]
        guard let walker = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in walker {
            guard let values = try? file.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
            total += Int64(values.totalFileAllocatedSize ?? 0)
        }
        return total
    }

    // MARK: Labels

    private static func scanLabels() {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        for window in windows { visit(window) }
    }

    private static func visit(_ view: UIView) {
        if let label = view as? UILabel, let text = label.text ?? label.attributedText?.string, interesting(text), seenLabels.insert(text).inserted {
            var chain: [String] = []
            var current: UIView? = label
            while let node = current, chain.count < 12 {
                chain.append(NSStringFromClass(type(of: node)))
                current = node.superview
            }
            var responder: UIResponder? = label
            while let next = responder?.next, !(next is UIViewController) { responder = next }
            let controller = responder?.next.map { NSStringFromClass(type(of: $0)) } ?? "-"
            write("LABEL \"\(text)\" vc=\(controller)\n  chain: \(chain.joined(separator: " < "))")
        }
        view.subviews.forEach(visit)
    }

    private static func interesting(_ text: String) -> Bool {
        let lower = text.lowercased()
        return lower.range(of: #"^\d[\d,.]* (songs|tracks)$"#, options: .regularExpression) != nil
            || lower.contains("spotify downloads") || lower.contains("spotify cache")
    }
}
