// RinNotch · Kệ file tự bỏ file không còn trên máy.
// File trên kệ bị chuyển sang thư mục khác (kể cả giữ ⌘ kéo ra), bỏ vào Thùng rác hay bị xoá thì tự rời kệ.
// Đổi tên (trên kệ hay trong Finder) mà file vẫn ở thư mục cũ thì kệ đi theo tên mới. Theo dõi bằng FSEvents trên các thư mục đang chứa file của kệ:
// macOS báo khi thư mục đổi, không có timer chạy ngầm.
// File nằm trên ổ ngoài đang rút ra thì giữ lại (cắm lại là dùng tiếp).

import AppKit
import Combine
import CoreServices

@MainActor
final class ShelfWatcher {
    static let shared = ShelfWatcher()

    private weak var model: NotchModel?
    private var stream: FSEventStreamRef?
    /// Thư mục đang theo dõi (đường dẫn thật, đã bỏ symlink), so với đường dẫn FSEvents báo về.
    fileprivate var watched: Set<String> = []
    private var sub: AnyCancellable?
    private var pending: DispatchWorkItem?
    /// Mã nhận dạng file (ổ + inode) để nhận ra file vừa đổi tên trong cùng thư mục.
    private var ids: [URL: FileID] = [:]

    fileprivate struct FileID: Equatable {
        let dev: UInt64
        let ino: UInt64
        init?(_ path: String) {
            var st = stat()
            guard lstat(path, &st) == 0 else { return nil }
            dev = UInt64(bitPattern: Int64(st.st_dev))
            ino = UInt64(st.st_ino)
        }
    }

    func setup(model m: NotchModel) {
        model = m
        // $shelf báo giá trị mới trước khi gán: đợi sang vòng sau rồi mới đọc lại kệ.
        sub = m.$shelf.receive(on: DispatchQueue.main).sink { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.pruneSoon(after: 2) }
        }
        nc.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh(force: true) }
        }
        refresh()
        prune()
    }

    /// Bật / tắt theo Cài đặt và dựng lại danh sách thư mục theo dõi khi kệ đổi.
    func refresh(force: Bool = false) {
        guard let m = model, Prefs.shelfDropMissing else {
            stop()
            return
        }
        rememberIDs()
        let dirs = Set(m.shelf.map { $0.deletingLastPathComponent().resolvingSymlinksInPath().path })
            .filter { FileManager.default.fileExists(atPath: $0) }
        guard force || dirs != watched || (stream == nil && !dirs.isEmpty) else { return }
        stop()
        watched = dirs
        guard !dirs.isEmpty else { return }

        var ctx = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                       retain: nil, release: nil, copyDescription: nil)
        let flags = UInt32(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagWatchRoot | kFSEventStreamCreateFlagNoDefer)
        guard let s = FSEventStreamCreate(kCFAllocatorDefault, shelfEventsCallback, &ctx, Array(dirs) as CFArray,
                                          FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.5, FSEventStreamCreateFlags(flags)) else {
            Diag.log("Kệ file: không theo dõi được thư mục")
            return
        }
        FSEventStreamSetDispatchQueue(s, DispatchQueue.main)
        FSEventStreamStart(s)
        stream = s
    }

    private func stop() {
        if let s = stream {
            FSEventStreamStop(s)
            FSEventStreamInvalidate(s)
            FSEventStreamRelease(s)
        }
        stream = nil
        watched = []
    }

    fileprivate static func trim(_ p: String) -> String {
        p.count > 1 && p.hasSuffix("/") ? String(p.dropLast()) : p
    }

    /// Gom nhiều thay đổi liên tiếp (chuyển cả chục file) thành một lần kiểm.
    func pruneSoon(after delay: Double = 0.3) {
        pending?.cancel()
        let w = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.prune() } }
        pending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: w)
    }

    /// Bỏ khỏi kệ các file không còn ở chỗ cũ. Kiểm cả khi mở mục Kệ file, phòng khi lỡ một thông báo.
    func prune() {
        guard Prefs.shelfDropMissing, let m = model, !m.shelf.isEmpty else { return }
        // Đang kéo file ra: để kéo xong mới kiểm (bỏ file giữa chừng làm mất nguồn kéo).
        if m.draggingOut { pruneSoon(after: 1); return }
        let missing = m.shelf.filter { !Self.stillThere($0) }
        guard !missing.isEmpty else {
            rememberIDs()
            return
        }
        // File đổi tên mà vẫn nằm trong thư mục cũ: tìm theo inode, thay bằng tên mới (giữ vị trí, vùng chọn).
        var renamed = 0
        var gone: [URL] = []
        for u in missing {
            if let id = ids[u], let n = Self.find(id, in: u.deletingLastPathComponent()), !m.shelf.contains(n),
               let i = m.shelf.firstIndex(of: u) {
                m.shelf[i] = n
                if m.shelfSelection.remove(u) != nil { m.shelfSelection.insert(n) }
                if m.shelfAnchor == u { m.shelfAnchor = n }
                renamed += 1
            } else {
                gone.append(u)
            }
        }
        if renamed > 0 {
            m.saveShelfNow()
            Diag.log("Kệ file: theo tên mới \(renamed) file")
        }
        if !gone.isEmpty {
            m.removeFromShelf(gone)
            if let a = m.shelfAnchor, gone.contains(a) { m.shelfAnchor = nil }
            Diag.log("Kệ file: tự bỏ \(gone.count) file không còn ở chỗ cũ")
        }
        rememberIDs()
    }

    /// Ghi lại inode của file đang có trên kệ (vài chục lệnh stat, rất nhẹ).
    private func rememberIDs() {
        guard let m = model else { return }
        var next: [URL: FileID] = [:]
        for u in m.shelf {
            if let id = FileID(u.path) { next[u] = id } else if let old = ids[u] { next[u] = old }
        }
        ids = next
    }

    /// Tìm file có cùng inode trong thư mục (chỉ chạy khi có file trên kệ vừa mất tên cũ).
    private static func find(_ id: FileID, in dir: URL) -> URL? {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return nil }
        for name in names {
            let u = dir.appendingPathComponent(name)
            if FileID(u.path) == id { return u }
        }
        return nil
    }

    /// File còn ở chỗ cũ. File trên ổ ngoài / ổ mạng đang rút ra thì coi như vẫn còn.
    private static func stillThere(_ u: URL) -> Bool {
        let fm = FileManager.default
        if fm.fileExists(atPath: u.path) { return true }
        let parts = u.standardizedFileURL.pathComponents
        if parts.count > 2, parts[1] == "Volumes" {
            return !fm.fileExists(atPath: "/Volumes/" + parts[2])
        }
        return false
    }
}

/// Hàm C nhận báo của FSEvents (chạy trên luồng chính vì stream gắn DispatchQueue.main).
private func shelfEventsCallback(_ stream: ConstFSEventStreamRef, _ info: UnsafeMutableRawPointer?, _ count: Int,
                                 _ paths: UnsafeMutableRawPointer, _ flags: UnsafePointer<FSEventStreamEventFlags>,
                                 _ ids: UnsafePointer<FSEventStreamEventId>) {
    guard let info else { return }
    let list = (unsafeBitCast(paths, to: NSArray.self) as? [String]) ?? []
    var hit = false
    for i in 0..<count {
        let f = Int(flags[i])
        // Thư mục bị chuyển / xoá, hoặc macOS báo phải quét lại: kiểm luôn.
        if f & (kFSEventStreamEventFlagRootChanged | kFSEventStreamEventFlagMustScanSubDirs
                | kFSEventStreamEventFlagKernelDropped | kFSEventStreamEventFlagUserDropped) != 0 {
            hit = true
            break
        }
    }
    MainActor.assumeIsolated {
        let me = Unmanaged<ShelfWatcher>.fromOpaque(info).takeUnretainedValue()
        // FSEvents theo dõi cả thư mục con: chỉ kiểm khi chính thư mục chứa file của kệ đổi,
        // để thư mục lớn (thư mục nhà, Tải về) bận rộn bên trong không làm kiểm liên tục.
        if hit || list.contains(where: { me.watched.contains(ShelfWatcher.trim($0)) }) { me.pruneSoon() }
    }
}
