// RinNotch — mục Cửa sổ (⌃⇧9): chỉnh nhanh cửa sổ của app đang dùng (nửa, góc, ⅓, ⅔, phóng to, giữa,
// sang màn hình kế bên) và xếp nhiều app cùng lúc (2 app, 3 app, 3 cột, 4 góc, xếp hết), giống menu
// "Lấp đầy & sắp xếp" ở nút xanh của macOS nhưng bấm một lần là xong, chạy cả trên macOS 14.
//
// Cách làm: quyền Trợ năng (AXUIElement) để đọc / đặt vị trí và cỡ cửa sổ. Thứ tự cửa sổ trước sau lấy từ
// CGWindowList (chỉ đọc chủ cửa sổ và khung, không đọc tên cửa sổ nên không cần quyền Ghi màn hình).
// Không gán phím cho từng kiểu: macOS 15 trở lên đã có Fn + ⌃ + mũi tên để xếp cửa sổ, tránh trùng.

import AppKit
import SwiftUI

// MARK: - Kiểu xếp

/// Chỉnh một cửa sổ (của app đang dùng).
enum WindowLayout: String, CaseIterable, Identifiable {
    case left, right, top, bottom, topLeft, topRight, bottomLeft, bottomRight
    case leftThird, centerThird, rightThird, leftTwoThirds, rightTwoThirds, maximize, center, nextScreen
    var id: String { rawValue }

    var title: String {
        switch self {
        case .left: return L("Nửa trái", "Left half")
        case .right: return L("Nửa phải", "Right half")
        case .top: return L("Nửa trên", "Top half")
        case .bottom: return L("Nửa dưới", "Bottom half")
        case .topLeft: return L("Góc trên trái", "Top left")
        case .topRight: return L("Góc trên phải", "Top right")
        case .bottomLeft: return L("Góc dưới trái", "Bottom left")
        case .bottomRight: return L("Góc dưới phải", "Bottom right")
        case .leftThird: return L("⅓ trái", "Left ⅓")
        case .centerThird: return L("⅓ giữa", "Center ⅓")
        case .rightThird: return L("⅓ phải", "Right ⅓")
        case .leftTwoThirds: return L("⅔ trái", "Left ⅔")
        case .rightTwoThirds: return L("⅔ phải", "Right ⅔")
        case .maximize: return L("Phóng to", "Maximize")
        case .center: return L("Giữa màn hình", "Center")
        case .nextScreen: return L("Sang màn hình kế bên", "Next display")
        }
    }

    /// Vùng trên màn hình, gốc ở góc trên bên trái, đơn vị 0…1.
    var unit: CGRect? {
        let t: CGFloat = 1.0 / 3
        switch self {
        case .left: return CGRect(x: 0, y: 0, width: 0.5, height: 1)
        case .right: return CGRect(x: 0.5, y: 0, width: 0.5, height: 1)
        case .top: return CGRect(x: 0, y: 0, width: 1, height: 0.5)
        case .bottom: return CGRect(x: 0, y: 0.5, width: 1, height: 0.5)
        case .topLeft: return CGRect(x: 0, y: 0, width: 0.5, height: 0.5)
        case .topRight: return CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5)
        case .bottomLeft: return CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5)
        case .bottomRight: return CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)
        case .leftThird: return CGRect(x: 0, y: 0, width: t, height: 1)
        case .centerThird: return CGRect(x: t, y: 0, width: t, height: 1)
        case .rightThird: return CGRect(x: 2 * t, y: 0, width: t, height: 1)
        case .leftTwoThirds: return CGRect(x: 0, y: 0, width: 2 * t, height: 1)
        case .rightTwoThirds: return CGRect(x: t, y: 0, width: 2 * t, height: 1)
        case .maximize: return CGRect(x: 0, y: 0, width: 1, height: 1)
        case .center: return CGRect(x: 0.15, y: 0.1, width: 0.7, height: 0.8)
        case .nextScreen: return nil
        }
    }

    static let rows: [[WindowLayout]] = [
        [.left, .right, .top, .bottom, .topLeft, .topRight, .bottomLeft, .bottomRight],
        [.leftThird, .centerThird, .rightThird, .leftTwoThirds, .rightTwoThirds, .maximize, .center, .nextScreen],
    ]
}

/// Xếp nhiều cửa sổ cùng lúc (tính theo cửa sổ, 2 cửa sổ Finder là 2). Cửa sổ dùng gần nhất vào ô đầu (trái / trên).
enum MultiLayout: String, CaseIterable, Identifiable {
    case twoSide, twoStack, threeMain, threeColumns, threeRows, fourGrid, all
    var id: String { rawValue }

    var title: String {
        switch self {
        case .twoSide: return L("2 cạnh nhau", "2 side by side")
        case .twoStack: return L("2 trên dưới", "2 stacked")
        case .threeMain: return L("1 lớn 2 nhỏ", "1 large 2 small")
        case .threeColumns: return L("3 cột dọc", "3 columns")
        case .threeRows: return L("3 hàng ngang", "3 rows")
        case .fourGrid: return L("4 góc", "4 corners")
        case .all: return L("Xếp hết", "Tile all")
        }
    }

    /// Số cửa sổ cần; nil = mọi cửa sổ đang mở trên màn hình (tối đa 9).
    var count: Int? {
        switch self {
        case .twoSide, .twoStack: return 2
        case .threeMain, .threeColumns, .threeRows: return 3
        case .fourGrid: return 4
        case .all: return nil
        }
    }

    func slots(_ n: Int) -> [CGRect] {
        let t: CGFloat = 1.0 / 3
        switch self {
        case .twoSide: return [CGRect(x: 0, y: 0, width: 0.5, height: 1), CGRect(x: 0.5, y: 0, width: 0.5, height: 1)]
        case .twoStack: return [CGRect(x: 0, y: 0, width: 1, height: 0.5), CGRect(x: 0, y: 0.5, width: 1, height: 0.5)]
        case .threeMain: return [CGRect(x: 0, y: 0, width: 0.5, height: 1), CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5),
                                 CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)]
        case .threeColumns: return [CGRect(x: 0, y: 0, width: t, height: 1), CGRect(x: t, y: 0, width: t, height: 1),
                                    CGRect(x: 2 * t, y: 0, width: t, height: 1)]
        case .threeRows: return [CGRect(x: 0, y: 0, width: 1, height: t), CGRect(x: 0, y: t, width: 1, height: t),
                                 CGRect(x: 0, y: 2 * t, width: 1, height: t)]
        case .fourGrid: return [CGRect(x: 0, y: 0, width: 0.5, height: 0.5), CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5),
                                CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5), CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)]
        case .all: return Self.grid(n)
        }
    }

    /// Lưới cho n cửa sổ: số cột ≈ căn bậc hai, hàng cuối thiếu thì các ô kéo rộng ra cho kín.
    static func grid(_ n: Int) -> [CGRect] {
        guard n > 0 else { return [] }
        let cols = Int(ceil(sqrt(Double(n))))
        let rows = Int(ceil(Double(n) / Double(cols)))
        var out: [CGRect] = []
        for r in 0..<rows {
            let inRow = r == rows - 1 ? n - cols * (rows - 1) : cols
            for c in 0..<inRow {
                out.append(CGRect(x: CGFloat(c) / CGFloat(inRow), y: CGFloat(r) / CGFloat(rows),
                                  width: 1 / CGFloat(inRow), height: 1 / CGFloat(rows)))
            }
        }
        return out
    }

    /// Hình minh hoạ (Xếp hết vẽ 6 ô).
    var glyphSlots: [CGRect] { slots(self == .all ? 6 : (count ?? 6)) }
}

// MARK: - Chỉnh cửa sổ

@MainActor
enum WindowSnap {
    /// Khung cũ của các cửa sổ vừa chỉnh (nút Trả lại). Bấm nhiều kiểu liên tiếp thì vẫn giữ khung gốc ban đầu.
    private static var undo: [(window: AXUIElement, frame: CGRect)] = []
    /// Khung RinNotch vừa đặt: cửa sổ còn đúng khung này nghĩa là người dùng chưa tự kéo lại.
    private static var applied: [(window: AXUIElement, frame: CGRect)] = []

    private struct Move {
        let window: AXUIElement
        let current: CGRect
        let target: CGRect
    }

    /// Đặt thời gian chờ chung cho mọi lệnh Trợ năng của RinNotch (cả cửa sổ con), một lần.
    private static let timeoutOnce: Void = {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.5)
    }()

    private static func ensureTrusted(_ m: NotchModel) -> Bool {
        _ = timeoutOnce
        guard Access.trusted else {
            Access.prompt()
            m.flashToolStatus(L("Cần quyền Trợ năng: Cài đặt hệ thống → Quyền riêng tư & Bảo mật → Trợ năng → RinNotch", "Needs Accessibility access: System Settings → Privacy & Security → Accessibility → RinNotch"))
            return false
        }
        return true
    }

    /// Cửa sổ đang dùng (của app đang được chọn, không phải RinNotch).
    private static func frontWindow(_ m: NotchModel) -> AXUIElement? {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid(),
              let win = focusedWindow(app.processIdentifier) else {
            m.flashToolStatus(L("Không thấy cửa sổ nào của app đang dùng", "No window found for the current app"))
            return nil
        }
        if bool(win, "AXFullScreen") {
            m.flashToolStatus(L("Cửa sổ đang toàn màn hình, thoát toàn màn hình trước nha", "The window is full screen, exit full screen first"))
            return nil
        }
        return win
    }

    static func apply(_ layout: WindowLayout, model m: NotchModel) {
        guard ensureTrusted(m), let win = frontWindow(m), let current = frame(of: win) else { return }
        var target: CGRect
        if layout == .nextScreen {
            let screens = NSScreen.screens
            guard screens.count > 1, let from = screen(for: current), let i = screens.firstIndex(of: from) else {
                m.flashToolStatus(L("Chỉ có một màn hình", "There is only one display"))
                return
            }
            let a = axVisible(from), b = axVisible(screens[(i + 1) % screens.count])
            // Giữ tỉ lệ vị trí và cỡ so với màn hình cũ.
            let rx = (current.minX - a.minX) / a.width, ry = (current.minY - a.minY) / a.height
            let w = min(current.width / a.width, 1) * b.width, h = min(current.height / a.height, 1) * b.height
            target = CGRect(x: b.minX + max(rx, 0) * b.width, y: b.minY + max(ry, 0) * b.height, width: w, height: h).integral
        } else {
            guard let unit = layout.unit, let s = screen(for: current) else { return }
            target = place(unit, in: axVisible(s))
        }
        commit([Move(window: win, current: current, target: target)])
        Diag.log("Cửa sổ: \(layout.rawValue) · \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "")")
    }

    static func arrange(_ layout: MultiLayout, model m: NotchModel) {
        guard ensureTrusted(m) else { return }
        let all = visibleWindows()
        guard let first = all.first, let s = screen(for: first.bounds) else {
            m.flashToolStatus(L("Không thấy cửa sổ nào đang mở", "No open windows found"))
            return
        }
        let limit = layout.count ?? 9
        var picked: [(AXUIElement, CGRect)] = []
        for c in all where screen(for: c.bounds) == s {
            // Tính theo cửa sổ, không theo app: 2 cửa sổ Finder là 2 ô. Cửa sổ trên cùng (dùng gần nhất) xếp trước.
            guard let ax = axWindow(pid: c.pid, bounds: c.bounds), isStandard(ax), !bool(ax, "AXFullScreen") else { continue }
            // Hai cửa sổ chồng khít nhau có thể trỏ về cùng một cửa sổ: bỏ bản trùng.
            if picked.contains(where: { CFEqual($0.0, ax) }) { continue }
            picked.append((ax, c.bounds))
            if picked.count == limit { break }
        }
        if let need = layout.count, picked.count < need {
            m.flashToolStatus(L("Cần \(need) cửa sổ đang mở trên màn hình này, đang thấy \(picked.count)", "Needs \(need) open windows on this display, found \(picked.count)"))
            return
        }
        guard picked.count >= (layout == .all ? 2 : 1) else {
            m.flashToolStatus(L("Cần ít nhất 2 cửa sổ đang mở", "Needs at least 2 open windows"))
            return
        }
        let v = axVisible(s)
        let slots = layout.slots(picked.count)
        let moves = zip(picked, slots).map { Move(window: $0.0, current: $0.1, target: place($1, in: v)) }
        commit(moves)
        // Đưa các cửa sổ vừa xếp lên trên cửa sổ khác (không đổi app đang dùng); app gần nhất lên trên cùng.
        for mv in moves.reversed() { AXUIElementPerformAction(mv.window, kAXRaiseAction as CFString) }
        Diag.log("Cửa sổ: xếp \(layout.rawValue) · \(moves.count) cửa sổ")
    }

    static func restore(model m: NotchModel) {
        guard ensureTrusted(m), !busy else { return }
        // Vừa Thu nhỏ hết thì Trả lại hiện lại đúng các cửa sổ đó trước; bấm Trả lại lần nữa mới trả khung cũ.
        if !minimizedAll.isEmpty {
            let list = minimizedAll
            minimizedAll = []
            busy = true
            DispatchQueue.global(qos: .userInitiated).async {
                var n = 0
                // Danh sách xếp từ dưới lên: cửa sổ trên cùng hiện ra sau cùng nên vẫn nằm trên cùng.
                for w in list where bool(w, kAXMinimizedAttribute as String) {
                    if AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanFalse) == .success { n += 1 }
                }
                Task { @MainActor in
                    busy = false
                    if n > 0 {
                        m.flashToolStatus(L("Đã hiện lại \(n) cửa sổ", "Brought back \(n) windows"))
                        Diag.log("Cửa sổ: hiện lại \(n) cửa sổ đã thu nhỏ")
                    } else {
                        restore(model: m)
                    }
                }
            }
            return
        }
        guard !undo.isEmpty else {
            m.flashToolStatus(L("Chưa chỉnh cửa sổ nào nên không có chỗ cũ để trả", "No window has been moved yet, nothing to restore"))
            return
        }
        for (w, f) in undo { set(w, f) }
        undo = []
        applied = []
    }

    static func minimize(model m: NotchModel) {
        guard ensureTrusted(m), let win = frontWindow(m) else { return }
        AXUIElementSetAttributeValue(win, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
    }

    /// Cửa sổ vừa bị Thu nhỏ hết, xếp từ dưới lên (nút Trả lại hiện lại đúng các cửa sổ này).
    private static var minimizedAll: [AXUIElement] = []
    /// Đang thu nhỏ / hiện lại hàng loạt (chạy ở luồng phụ): bấm thêm thì bỏ qua.
    private static var busy = false

    /// Thu nhỏ mọi cửa sổ đang mở xuống Dock: mặc định chỉ trên màn hình đang mở tai thỏ
    /// (chuột đang ở đó), `everywhere` thì mọi màn hình.
    static func minimizeAll(model m: NotchModel, everywhere: Bool = false) {
        guard ensureTrusted(m), !busy else { return }
        // Màn hình theo toạ độ Trợ năng, tính ở luồng chính (NSScreen chỉ đọc ở đây).
        let screens = NSScreen.screens.map { s in
            CGRect(x: s.frame.minX, y: primaryHeight - s.frame.maxY, width: s.frame.width, height: s.frame.height)
        }
        let notchFrame = AppDelegate.shared?.controller.geometry.screenFrame
        let here = NSScreen.screens.firstIndex { $0.frame == notchFrame }
            ?? NSScreen.screens.firstIndex { $0.frame.contains(NSEvent.mouseLocation) } ?? 0
        let onlyHere = !everywhere && screens.count > 1
        busy = true
        // Hỏi Trợ năng từng cửa sổ ở luồng phụ: app nào đang treo cũng không làm khựng tai thỏ.
        DispatchQueue.global(qos: .userInitiated).async {
            var picked: [AXUIElement] = []
            for c in visibleWindows() {
                if onlyHere {
                    // Cửa sổ thuộc màn hình chứa phần lớn nó.
                    let best = screens.indices.max { a, b in
                        screens[a].intersection(c.bounds).area < screens[b].intersection(c.bounds).area
                    }
                    if best != here { continue }
                }
                guard let ax = axWindow(pid: c.pid, bounds: c.bounds), isStandard(ax), !bool(ax, "AXFullScreen") else { continue }
                if picked.contains(where: { CFEqual($0, ax) }) { continue }
                picked.append(ax)
            }
            // Thu từ dưới lên, cửa sổ đang dùng thu sau cùng.
            var done: [AXUIElement] = []
            for w in picked.reversed() where AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanTrue) == .success {
                done.append(w)
            }
            Task { @MainActor in
                busy = false
                guard !done.isEmpty else {
                    m.flashToolStatus(onlyHere ? L("Màn hình này không có cửa sổ nào đang mở", "No open windows on this display")
                                               : L("Không thấy cửa sổ nào đang mở", "No open windows found"))
                    return
                }
                // Thu nhỏ hết nhiều lần liên tiếp thì Trả lại hiện lại tất cả (cửa sổ đã tự mở lại thì bỏ qua).
                minimizedAll.append(contentsOf: done)
                m.flashToolStatus(onlyHere
                    ? L("Đã thu nhỏ \(done.count) cửa sổ trên màn hình này · Trả lại để hiện lại", "Minimized \(done.count) windows on this display · Restore brings them back")
                    : L("Đã thu nhỏ \(done.count) cửa sổ · bấm Trả lại để hiện lại", "Minimized \(done.count) windows · Restore brings them back"))
                Diag.log("Cửa sổ: thu nhỏ hết \(done.count) cửa sổ (\(onlyHere ? "màn hình đang dùng" : "mọi màn hình"))")
            }
        }
    }

    private static func commit(_ moves: [Move]) {
        // Trả lại đưa về khung GỐC: cửa sổ nào còn đúng khung RinNotch vừa đặt (chưa bị kéo tay) thì giữ khung gốc
        // đã nhớ; cửa sổ mới hoặc đã bị kéo thì nhớ khung hiện tại. Cửa sổ của lần trước còn nguyên thì vẫn giữ.
        func untouched(_ w: AXUIElement, _ current: CGRect) -> Bool {
            applied.contains { CFEqual($0.window, w) && near($0.frame, current) }
        }
        var newUndo: [(window: AXUIElement, frame: CGRect)] = []
        for mv in moves {
            if untouched(mv.window, mv.current), let old = undo.first(where: { CFEqual($0.window, mv.window) }) {
                newUndo.append(old)
            } else {
                newUndo.append((mv.window, mv.current))
            }
        }
        for old in undo where !moves.contains(where: { CFEqual($0.window, old.window) }) {
            if let cur = frame(of: old.window), untouched(old.window, cur) { newUndo.append(old) }
        }
        undo = newUndo
        applied.removeAll { a in !undo.contains { CFEqual($0.window, a.window) } }
        for mv in moves {
            set(mv.window, mv.target)
            applied.removeAll { CFEqual($0.window, mv.window) }
            if let real = frame(of: mv.window) { applied.append((mv.window, real)) }
        }
    }

    private static func place(_ unit: CGRect, in v: CGRect) -> CGRect {
        CGRect(x: v.minX + unit.minX * v.width, y: v.minY + unit.minY * v.height,
               width: unit.width * v.width, height: unit.height * v.height).integral
    }

    private static func near(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) + abs(a.minY - b.minY) + abs(a.width - b.width) + abs(a.height - b.height) < 6
    }

    // MARK: Danh sách cửa sổ

    private struct OnScreen: Sendable {
        let pid: pid_t
        let bounds: CGRect
    }

    /// Cửa sổ thường đang hiện, từ trên xuống dưới (cửa sổ đang dùng đứng đầu).
    nonisolated private static func visibleWindows() -> [OnScreen] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return [] }
        let me = getpid()
        var out: [OnScreen] = []
        for w in list {
            guard (w[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let pid = (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value, pid != me,
                  let bd = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: bd as CFDictionary),
                  r.width >= 120, r.height >= 80 else { continue }
            if let a = (w[kCGWindowAlpha as String] as? NSNumber)?.doubleValue, a < 0.05 { continue }
            out.append(OnScreen(pid: pid, bounds: r))
        }
        return out
    }

    /// Tìm cửa sổ Trợ năng khớp khung với cửa sổ trong danh sách.
    nonisolated private static func axWindow(pid: pid_t, bounds: CGRect) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        // App đang treo thì đừng để RinNotch chờ theo (mặc định chờ tới 6 giây).
        AXUIElementSetMessagingTimeout(app, 0.5)
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &v) == .success,
              let list = v as? [AXUIElement] else { return nil }
        var best: AXUIElement?
        var bestD = CGFloat.infinity
        for w in list {
            guard let f = frame(of: w) else { continue }
            let d = abs(f.minX - bounds.minX) + abs(f.minY - bounds.minY) + abs(f.width - bounds.width) + abs(f.height - bounds.height)
            if d < bestD { bestD = d; best = w }
        }
        return bestD < 10 ? best : nil
    }

    nonisolated private static func isStandard(_ w: AXUIElement) -> Bool {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(w, kAXSubroleAttribute as CFString, &v) == .success, let s = v as? String else { return true }
        return s == (kAXStandardWindowSubrole as String)
    }

    // MARK: AX

    private static func focusedWindow(_ pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        // App đang treo thì đừng để RinNotch chờ theo (mặc định chờ tới 6 giây).
        AXUIElementSetMessagingTimeout(app, 0.5)
        for attr in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
            var v: CFTypeRef?
            if AXUIElementCopyAttributeValue(app, attr as CFString, &v) == .success, let v,
               CFGetTypeID(v) == AXUIElementGetTypeID() {
                return (v as! AXUIElement)
            }
        }
        return nil
    }

    nonisolated private static func bool(_ el: AXUIElement, _ attr: String) -> Bool {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attr as CFString, &v) == .success else { return false }
        return (v as? Bool) ?? false
    }

    /// Khung cửa sổ theo toạ độ Trợ năng (gốc góc trên trái màn hình chính, y đi xuống).
    nonisolated private static func frame(of el: AXUIElement) -> CGRect? {
        var p: CFTypeRef?, s: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &p) == .success,
              AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &s) == .success,
              let p, let s, CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero, size = CGSize.zero
        AXValueGetValue(p as! AXValue, .cgPoint, &point)
        AXValueGetValue(s as! AXValue, .cgSize, &size)
        return CGRect(origin: point, size: size)
    }

    private static func set(_ el: AXUIElement, _ r: CGRect) {
        var origin = r.origin, size = r.size
        guard let pv = AXValueCreate(.cgPoint, &origin), let sv = AXValueCreate(.cgSize, &size) else { return }
        // Vị trí trước, rồi cỡ, rồi vị trí lần nữa: có app không cho to hơn phần còn lại của màn hình
        // tính từ vị trí cũ, hoặc tự đẩy cửa sổ khi đổi cỡ.
        AXUIElementSetAttributeValue(el, kAXPositionAttribute as CFString, pv)
        AXUIElementSetAttributeValue(el, kAXSizeAttribute as CFString, sv)
        AXUIElementSetAttributeValue(el, kAXPositionAttribute as CFString, pv)
    }

    // MARK: Màn hình

    private static var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    /// Vùng dùng được của màn hình (trừ thanh menu và Dock), theo toạ độ Trợ năng.
    private static func axVisible(_ s: NSScreen) -> CGRect {
        let v = s.visibleFrame
        return CGRect(x: v.minX, y: primaryHeight - v.maxY, width: v.width, height: v.height)
    }

    /// Màn hình chứa phần lớn cửa sổ.
    private static func screen(for axFrame: CGRect) -> NSScreen? {
        let cocoa = CGRect(x: axFrame.minX, y: primaryHeight - axFrame.maxY, width: axFrame.width, height: axFrame.height)
        return NSScreen.screens.max { a, b in
            a.frame.intersection(cocoa).area < b.frame.intersection(cocoa).area
        } ?? NSScreen.main
    }
}

private extension CGRect {
    var area: CGFloat { isNull ? 0 : width * height }
}

// MARK: - Giao diện

/// Hình nhỏ: khung màn hình, các ô sáng là chỗ cửa sổ sẽ nằm (ô đầu sáng nhất).
struct TilesGlyph: View {
    let slots: [CGRect]
    var width: CGFloat = 22
    var height: CGFloat = 15
    var tint: Color = .white

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 3).strokeBorder(Color.white.opacity(0.5), lineWidth: 1.2)
            ForEach(Array(slots.enumerated()), id: \.offset) { i, u in
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(tint.opacity(i == 0 ? 0.95 : 0.5))
                    .frame(width: max(u.width * (width - 4) - 1, 2), height: max(u.height * (height - 4) - 1, 2))
                    .offset(x: 2 + u.minX * (width - 4) + 0.5, y: 2 + u.minY * (height - 4) + 0.5)
            }
        }
        .frame(width: width, height: height)
    }
}

/// Ô bấm có hiệu ứng rê chuột; nhãn tên nổi phía trên.
struct SnapTile<Label: View>: View {
    let name: String?
    let width: CGFloat
    let action: () -> Void
    @ViewBuilder var label: () -> Label
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            label()
                .frame(width: width, height: 40)
                .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(hovered ? 0.18 : 0.07)))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Tab.windows.tint.opacity(hovered ? 0.6 : 0), lineWidth: 1))
                .scaleEffect(hovered ? 1.06 : 1)
                .contentShape(RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) {
            if hovered, let name {
                HoverTag(text: name)
                    .offset(y: -28)
                    .transition(.opacity.combined(with: .scale(scale: 0.85, anchor: .bottom)))
                    .allowsHitTesting(false)
            }
        }
        .zIndex(hovered ? 2 : 0)
        .onHover { inside in withAnimation(.spring(response: 0.25, dampingFraction: 0.75)) { hovered = inside } }
    }
}

struct WindowsView: View {
    @ObservedObject var m: NotchModel
    @State private var front = NSWorkspace.shared.frontmostApplication
    @State private var trusted = Access.trusted

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if let icon = front?.icon, front?.processIdentifier != getpid() {
                    Image(nsImage: icon).resizable().frame(width: 18, height: 18)
                }
                Text(statusText)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(m.toolStatus != nil ? Color.orange : .white.opacity(0.8))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 6)
                if !trusted {
                    Button(L("Cấp quyền", "Grant")) {
                        Access.prompt()
                        AppDelegate.shared?.controller.collapse()
                        Access.openSettings()
                    }
                    .buttonStyle(PillButton(prominent: true))
                }
                Button { WindowSnap.minimize(model: m) } label: {
                    HStack(spacing: 4) { Image(systemName: "minus.rectangle"); Text(L("Thu nhỏ", "Minimize")) }
                }
                .buttonStyle(PillButton())
                .help(L("Cất cửa sổ đang dùng xuống Dock", "Minimize the current window to the Dock"))
                Button { WindowSnap.minimizeAll(model: m) } label: {
                    HStack(spacing: 4) { Image(systemName: "rectangle.stack.badge.minus"); Text(L("Thu nhỏ hết", "Minimize All")) }
                }
                .buttonStyle(PillButton())
                .help(L("Cất mọi cửa sổ trên màn hình này xuống Dock. Chuột phải để thu nhỏ trên mọi màn hình. Trả lại để hiện lại.",
                        "Minimize every window on this display. Right-click for all displays. Restore brings them back."))
                .contextMenu {
                    Button(L("Thu nhỏ hết trên màn hình này", "Minimize all on this display")) { WindowSnap.minimizeAll(model: m) }
                    Button(L("Thu nhỏ hết trên mọi màn hình", "Minimize all on every display")) { WindowSnap.minimizeAll(model: m, everywhere: true) }
                }
                Button { WindowSnap.restore(model: m) } label: {
                    HStack(spacing: 4) { Image(systemName: "arrow.uturn.backward"); Text(L("Trả lại", "Restore")) }
                }
                .buttonStyle(PillButton())
                .help(L("Đưa các cửa sổ vừa chỉnh về chỗ cũ, hoặc hiện lại các cửa sổ vừa Thu nhỏ hết", "Put the windows you just moved back, or bring back the windows you just minimized"))
            }
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    caption(L("Cửa sổ đang dùng", "Current window"))
                    ForEach(Array(WindowLayout.rows.enumerated()), id: \.offset) { _, row in
                        HStack(spacing: 5) {
                            ForEach(row) { l in
                                SnapTile(name: l.title, width: 30, action: { WindowSnap.apply(l, model: m) }) {
                                    if let u = l.unit {
                                        TilesGlyph(slots: [u], tint: Tab.windows.tint)
                                    } else {
                                        Image(systemName: "rectangle.portrait.and.arrow.right").font(.system(size: 12, weight: .semibold))
                                    }
                                }
                            }
                        }
                        .zIndex(1)
                    }
                }
                Rectangle().fill(Color.white.opacity(0.1)).frame(width: 1, height: 104)
                VStack(alignment: .leading, spacing: 6) {
                    caption(L("Xếp nhiều cửa sổ", "Arrange several windows"))
                    ForEach([Array(MultiLayout.allCases.prefix(4)), Array(MultiLayout.allCases.dropFirst(4))], id: \.first) { row in
                        HStack(spacing: 5) {
                            ForEach(row) { l in
                                SnapTile(name: nil, width: 66, action: { WindowSnap.arrange(l, model: m) }) {
                                    VStack(spacing: 3) {
                                        TilesGlyph(slots: l.glyphSlots, width: 26, height: 17, tint: Tab.windows.tint)
                                        Text(l.title).font(.system(size: 9.5, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                                            .foregroundStyle(.white.opacity(0.8))
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        .onAppear {
            front = NSWorkspace.shared.frontmostApplication
            trusted = Access.trusted
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)) { _ in
            front = NSWorkspace.shared.frontmostApplication
        }
    }

    private var statusText: String {
        if let s = m.toolStatus { return s }
        guard trusted else { return L("Cần quyền Trợ năng để chỉnh cửa sổ", "Needs Accessibility access to move windows") }
        guard let f = front, f.processIdentifier != getpid() else { return L("Bấm vào app muốn chỉnh trước", "Click the app you want to adjust first") }
        return L("Đang chỉnh: \(f.localizedName ?? "")", "Adjusting: \(f.localizedName ?? "")")
    }

    private func caption(_ s: String) -> some View {
        Text(s.uppercased())
            .font(.system(size: 9.5, weight: .bold))
            .tracking(0.6)
            .foregroundStyle(.white.opacity(0.4))
    }
}
