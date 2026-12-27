import Foundation
import InputSession

/// HID 의 mapping 읽기·쓰기를 주입한다. test 는 실제 keyboard 를 건드리지 않는다.
final class CapsLockMapping {
    typealias Map = [[String: Any]]
    static let capsLock: UInt64 = 0x7_0000_0039
    static let rightControl: UInt64 = 0x7_0000_00E4
    /// homi route 동안 물리 오른쪽 Control 을 보내는 곳 — Caps Lock 과 섞이지 않게 (2026-11-03 주인).
    static let leftControl: UInt64 = 0x7_0000_00E0
    /// Emacs 의 toggle-input-method 에 연결하는 F18.
    static let f18: UInt64 = 0x7_0000_006D
    /// Windows App 이 오른쪽 Alt 로 바꾸는 Mac 오른쪽 Option.
    static let rightOption: UInt64 = 0x7_0000_00E6
    /// Apple 의 LANG1 — Korean keyboard 의 한/영 key 이며, Japanese keyboard 의 Kana key 에도 해당한다.
    static let language1: UInt64 = 0x7_0000_0090
    static let source = "HIDKeyboardModifierMappingSrc"
    static let destination = "HIDKeyboardModifierMappingDst"

    private let read: () -> Map
    private let write: (Map) -> Bool
    private var applied: CapsLockRoute?
    /// homi 가 덮기 전 Caps Lock mapping. wake 뒤에도 원래 값을 잊지 않는다.
    private var original: Map?
    /// app 에 전달하는 mapping 은 소유 기록으로 복원한다. 기록 없는 F18·LANG1·오른쪽 Option 은 지우지 않는다.
    private var ownsForwardedMapping: Bool
    private let saveForwardedOriginal: (Map?) -> Void

    init(
        read: @escaping () -> Map, write: @escaping (Map) -> Bool,
        forwardedOriginal: Map? = nil, saveForwardedOriginal: @escaping (Map?) -> Void = { _ in }
    ) {
        self.read = read
        self.write = write
        self.original = forwardedOriginal
        self.ownsForwardedMapping = forwardedOriginal != nil
        self.saveForwardedOriginal = saveForwardedOriginal
    }

    /// wake 때 cache 로 읽기를 생략하는 .system 만 다시 검사한다.
    /// 다른 route 는 매번 읽되, 마지막에 쓴 목적지는 외부 변경을 가려내려고 기억한다.
    func invalidate() {
        if applied == .system { applied = nil }
    }

    @discardableResult
    func apply(_ on: Bool) -> Bool {
        apply(on ? .homi : .system)
    }

    @discardableResult
    func apply(_ route: CapsLockRoute) -> Bool {
        // homi 밖에서는 다른 도구와 다투지 않는다. 그 외에는 route 변경·wake 여부와 무관하게 현재 값을 확인한다.
        if route == .system && applied == .system { return true }
        let current = read()
        let caps = current.filter(Self.isCaps)
        let replaced = caps.filter { !isOurs($0) }
        // keyboard service 교체 등으로 지워졌으면 기존 복원값을 지킨다.
        let previous = replaced.isEmpty ? original ?? [] : replaced
        var mapping: Map
        var acquiring = false
        if let destination = Self.destination(for: route) {
            let rightControlReady = destination != Self.rightControl || current.contains(where: Self.isRightControlSource)
            if applied == route, caps.count == 1, (caps[0][Self.destination] as? UInt64) == destination, rightControlReady { return true }
            mapping = current.filter { !Self.isCaps($0) && !Self.isOurRightControl($0) }
            mapping.append([Self.source: Self.capsLock, Self.destination: destination])
            // Caps Lock 을 오른쪽 Control 로 받는 동안 물리 오른쪽 Control 은 왼쪽 Control 로 보낸다 — 단축키는 그대로, 혼자 눌러도 전환되지 않게.
            // 다른 도구가 오른쪽 Control 을 바꿨으면 이미 Caps Lock 과 구별되므로 그대로 둔다 (2026-11-03 주인).
            if destination == Self.rightControl, !mapping.contains(where: Self.isRightControlSource) {
                mapping.append([Self.source: Self.rightControl, Self.destination: Self.leftControl])
            }
            let forwardsKey: Bool = switch route {
            case .windows, .emacs: true
            case .system, .homi: false
            }
            if !replaced.isEmpty {
                // 외부 변경은 이번 쓰기가 실패해도 유효하다. 재시작 때 옛 값으로 지우지 않는다.
                original = replaced
                if ownsForwardedMapping { saveForwardedOriginal(replaced) }
            }
            acquiring = forwardsKey && !ownsForwardedMapping
        } else {
            // 다른 도구가 바꾼 Caps Lock 은 그대로 둔다. 우리 값이 남았을 때만 치운다.
            mapping = current.filter { !isOurs($0) && !Self.isOurRightControl($0) }
            if current.contains(where: isOurs), !mapping.contains(where: Self.isCaps) {
                mapping += original ?? []
            }
        }
        // HID 쓰기 전에 복원값을 먼저 남긴다. 이번에 새로 소유하려다 실패한 기록만 거둔다.
        if acquiring { saveForwardedOriginal(previous) }
        let done = (current as NSArray).isEqual(to: mapping) || write(mapping)
        guard done else {
            if acquiring { saveForwardedOriginal(nil) }
            return false
        }
        applied = route
        original = route == .system ? nil : previous
        if acquiring { ownsForwardedMapping = true }
        if route == .system, ownsForwardedMapping {
            saveForwardedOriginal(nil)
            ownsForwardedMapping = false
        }
        return true
    }

    private static func isCaps(_ entry: [String: Any]) -> Bool {
        (entry[source] as? UInt64) == capsLock
    }
    private static func isRightControlSource(_ entry: [String: Any]) -> Bool {
        (entry[source] as? UInt64) == rightControl
    }
    /// homi 가 거는 값과 같은 오른쪽 Control → 왼쪽 Control 은 homi 의 것으로 본다 — 이전 process 가 남긴 것도 치울 수 있게.
    private static func isOurRightControl(_ entry: [String: Any]) -> Bool {
        isRightControlSource(entry) && (entry[destination] as? UInt64) == leftControl
    }
    private func isOurs(_ entry: [String: Any]) -> Bool {
        guard Self.isCaps(entry), let target = entry[Self.destination] as? UInt64 else { return false }
        if let applied { return target == Self.destination(for: applied) }
        // 새 process 에는 이전 목적지가 없으므로 기존 소유 기록을 따른다.
        return target == Self.rightControl
            || (ownsForwardedMapping && (target == Self.language1 || target == Self.rightOption || target == Self.f18))
    }

    private static func destination(for route: CapsLockRoute) -> UInt64? {
        switch route {
        case .system: nil
        case .homi: rightControl
        case .windows(.hangul): language1
        case .windows(.rightAlt): rightOption
        case .emacs: f18
        }
    }
}
