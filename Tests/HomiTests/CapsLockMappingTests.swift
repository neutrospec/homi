import Foundation
import Testing
import InputSession
@testable import homi

private final class HID {
    var mapping: CapsLockMapping.Map = []
    var succeeds = true
    var writes = 0
    var forwardedOriginal: CapsLockMapping.Map?
    init(forwardedOriginal: CapsLockMapping.Map? = nil) { self.forwardedOriginal = forwardedOriginal }
    lazy var caps = CapsLockMapping(read: { [unowned self] in self.mapping }, write: { [unowned self] in
        self.writes += 1
        guard self.succeeds else { return false }
        self.mapping = $0
        return true
    }, forwardedOriginal: forwardedOriginal, saveForwardedOriginal: { [unowned self] in self.forwardedOriginal = $0 })

    func destination(_ source: UInt64) -> UInt64? {
        mapping.first { ($0[CapsLockMapping.source] as? UInt64) == source }?[CapsLockMapping.destination] as? UInt64
    }
    func set(_ source: UInt64, to destination: UInt64) {
        mapping = mapping.filter { ($0[CapsLockMapping.source] as? UInt64) != source }
            + [[CapsLockMapping.source: source, CapsLockMapping.destination: destination]]
    }
}

@Test("mapping 설정 실패를 성공으로 cache 하지 않는다")
func mappingFailureCanRetry() {
    let hid = HID()
    hid.succeeds = false
    let failed = hid.caps.apply(true)
    #expect(!failed)
    hid.succeeds = true
    let done = hid.caps.apply(true)
    #expect(done)
    #expect(hid.destination(CapsLockMapping.capsLock) == CapsLockMapping.rightControl)
    #expect(hid.writes == 2)
}

@Test("homi 밖에서는 다른 도구의 Caps Lock mapping 을 지우지 않는다")
func unrelatedCapsMappingSurvives() {
    let hid = HID()
    hid.set(CapsLockMapping.capsLock, to: 0x7_0000_006D)
    hid.caps.apply(false)
    #expect(hid.destination(CapsLockMapping.capsLock) == 0x7_0000_006D)
}

@Test("Caps Lock remap 을 풀면 원래 mapping 을 복원하고 다른 key 를 보존한다")
func originalCapsMappingRestored() {
    let hid = HID()
    hid.set(CapsLockMapping.capsLock, to: 0x7_0000_006D)
    hid.mapping.append([CapsLockMapping.source: UInt64(7), CapsLockMapping.destination: UInt64(9)])
    hid.caps.apply(true)
    #expect(hid.destination(CapsLockMapping.capsLock) == CapsLockMapping.rightControl)
    hid.caps.apply(false)
    #expect(hid.destination(CapsLockMapping.capsLock) == 0x7_0000_006D)
    #expect(hid.destination(7) == 9)
}

@Test("다른 도구가 homi mapping 을 바꿨으면 해제 때 그 변경을 보존한다")
func replacementByOtherToolSurvives() {
    let hid = HID()
    hid.caps.apply(true)
    hid.set(CapsLockMapping.capsLock, to: 123)
    hid.caps.apply(false)
    #expect(hid.destination(CapsLockMapping.capsLock) == 123)
}

@Test("wake 뒤 재적용해도 최초의 Caps Lock mapping 을 잊지 않는다")
func wakePreservesOriginalMapping() {
    let hid = HID()
    hid.set(CapsLockMapping.capsLock, to: 123)
    hid.caps.apply(true)
    hid.mapping = []
    hid.caps.invalidate()
    hid.caps.apply(true)
    hid.caps.apply(false)
    #expect(hid.destination(CapsLockMapping.capsLock) == 123)
}

@Test("homi 와 Windows App 사이의 전환은 최초 Caps Lock mapping 과 다른 key 를 보존한다")
func windowsDestinationPreservesOriginal() {
    let hid = HID()
    hid.set(CapsLockMapping.capsLock, to: 123)
    hid.set(7, to: 9)
    hid.caps.apply(.homi)
    hid.caps.apply(.windows(.hangul))
    #expect(hid.destination(CapsLockMapping.capsLock) == CapsLockMapping.language1)
    hid.caps.apply(.homi)
    #expect(hid.destination(CapsLockMapping.capsLock) == CapsLockMapping.rightControl)
    hid.caps.apply(.system)
    #expect(hid.destination(CapsLockMapping.capsLock) == 123)
    #expect(hid.destination(7) == 9)
}

@Test("Windows mapping 실패 뒤 재시도·wake·다른 도구의 변경을 보존한다")
func windowsDestinationFailureAndReplacement() {
    let hid = HID()
    hid.caps.apply(.homi)
    hid.succeeds = false
    let failed = hid.caps.apply(.windows(.hangul))
    #expect(!failed)
    #expect(hid.destination(CapsLockMapping.capsLock) == CapsLockMapping.rightControl)
    hid.succeeds = true
    hid.caps.apply(.windows(.hangul))
    #expect(hid.destination(CapsLockMapping.capsLock) == CapsLockMapping.language1)
    hid.caps.invalidate()
    hid.caps.apply(.windows(.hangul))
    hid.set(CapsLockMapping.capsLock, to: 456)
    hid.caps.apply(.system)
    #expect(hid.destination(CapsLockMapping.capsLock) == 456)
}

@Test("새 process 는 남은 Windows mapping 을 원래 값으로 저장하지 않는다")
func windowsMappingFromPreviousProcess() {
    let hid = HID(forwardedOriginal: [])
    hid.set(CapsLockMapping.capsLock, to: CapsLockMapping.language1)
    hid.caps.apply(.homi)
    hid.caps.apply(.system)
    #expect(hid.destination(CapsLockMapping.capsLock) == nil)
    #expect(hid.forwardedOriginal == nil)
}

@Test("소유 기록 없는 LANG1 mapping 은 다른 도구의 값으로 보존한다")
func externalLanguageMappingSurvives() {
    let hid = HID()
    hid.set(CapsLockMapping.capsLock, to: CapsLockMapping.language1)
    hid.caps.apply(.system)
    #expect(hid.destination(CapsLockMapping.capsLock) == CapsLockMapping.language1)
    hid.caps.apply(.windows(.hangul))
    hid.caps.apply(.homi)
    hid.caps.apply(.system)
    #expect(hid.destination(CapsLockMapping.capsLock) == CapsLockMapping.language1)
}

@Test("Windows mapping 의 복원값은 다음 process 가 쓰며, HID 실패 뒤 해제하면 기록도 정리한다")
func windowsOwnershipRecoveryAndFailure() {
    let first = HID()
    first.set(CapsLockMapping.capsLock, to: 123)
    first.caps.apply(.windows(.hangul))
    let next = HID(forwardedOriginal: first.forwardedOriginal)
    next.mapping = first.mapping
    next.caps.apply(.system)
    #expect(next.destination(CapsLockMapping.capsLock) == 123)
    #expect(next.forwardedOriginal == nil)

    let failed = HID()
    failed.succeeds = false
    let applied = failed.caps.apply(.windows(.hangul))
    #expect(!applied)
    failed.succeeds = true
    failed.caps.apply(.system)
    #expect(failed.destination(CapsLockMapping.capsLock) == nil)
    #expect(failed.forwardedOriginal == nil)
}

@Test("Windows 목적지를 바꾸면 Caps Lock 은 오른쪽 Alt 에 해당하는 HID key 를 보낸다")
func windowsRightAltDestination() {
    let hid = HID()
    hid.set(CapsLockMapping.capsLock, to: 123)
    hid.set(7, to: 9)
    hid.caps.apply(.homi)
    hid.caps.apply(.windows(.hangul))
    #expect(hid.destination(CapsLockMapping.capsLock) == 0x7_0000_0090)
    hid.caps.apply(.windows(.rightAlt))
    #expect(hid.destination(CapsLockMapping.capsLock) == 0x7_0000_00E6)
    hid.caps.apply(.windows(.hangul))
    #expect(hid.destination(CapsLockMapping.capsLock) == 0x7_0000_0090)
    hid.caps.apply(.windows(.rightAlt))
    hid.caps.apply(.system)
    #expect(hid.destination(CapsLockMapping.capsLock) == 123)
    #expect(hid.destination(7) == 9)
}

@Test("오른쪽 Alt 목적지의 쓰기 실패·wake·homi 복귀에도 최초 mapping 을 보존한다")
func windowsRightAltFailureAndWake() {
    let hid = HID()
    hid.set(CapsLockMapping.capsLock, to: 123)
    hid.caps.apply(.windows(.hangul))
    hid.succeeds = false
    let failed = hid.caps.apply(.windows(.rightAlt))
    #expect(!failed)
    #expect(hid.destination(CapsLockMapping.capsLock) == 0x7_0000_0090)
    hid.succeeds = true
    hid.caps.apply(.windows(.rightAlt))
    #expect(hid.destination(CapsLockMapping.capsLock) == 0x7_0000_00E6)
    hid.mapping = []
    hid.caps.invalidate()
    hid.caps.apply(.windows(.rightAlt))
    #expect(hid.destination(CapsLockMapping.capsLock) == 0x7_0000_00E6)
    hid.caps.apply(.homi)
    #expect(hid.destination(CapsLockMapping.capsLock) == CapsLockMapping.rightControl)
    hid.caps.apply(.system)
    #expect(hid.destination(CapsLockMapping.capsLock) == 123)
}

@Test("새 process 는 소유한 오른쪽 Alt mapping 을 복원한다")
func windowsRightAltRestartRestoresOriginal() {
    let first = HID()
    first.set(CapsLockMapping.capsLock, to: 123)
    first.caps.apply(.windows(.rightAlt))
    let next = HID(forwardedOriginal: first.forwardedOriginal)
    next.mapping = first.mapping
    next.caps.apply(.system)
    #expect(next.destination(CapsLockMapping.capsLock) == 123)
    #expect(next.forwardedOriginal == nil)
}

@Test("소유 기록 없는 오른쪽 Alt mapping 과 외부의 새 mapping 은 보존한다")
func externalRightAltMappingSurvives() {
    let external = HID()
    external.set(CapsLockMapping.capsLock, to: 0x7_0000_00E6)
    external.caps.apply(.system)
    #expect(external.destination(CapsLockMapping.capsLock) == 0x7_0000_00E6)
    external.caps.apply(.windows(.hangul))
    external.caps.apply(.windows(.rightAlt))
    external.caps.apply(.system)
    #expect(external.destination(CapsLockMapping.capsLock) == 0x7_0000_00E6)

    let replaced = HID()
    replaced.caps.apply(.windows(.rightAlt))
    replaced.set(CapsLockMapping.capsLock, to: 456)
    replaced.caps.apply(.system)
    #expect(replaced.destination(CapsLockMapping.capsLock) == 456)
}

@Test("Emacs 에서는 Caps Lock 을 F18 로 보내며 Windows·homi·원래 mapping 을 복원한다")
func emacsCapsMappingRoundTrip() {
    let hid = HID()
    hid.set(CapsLockMapping.capsLock, to: 123)
    hid.set(7, to: 9)
    hid.caps.apply(.homi)
    hid.caps.apply(.emacs)
    #expect(hid.destination(CapsLockMapping.capsLock) == 0x7_0000_006D)
    hid.caps.apply(.windows(.rightAlt))
    #expect(hid.destination(CapsLockMapping.capsLock) == 0x7_0000_00E6)
    hid.caps.apply(.emacs)
    #expect(hid.destination(CapsLockMapping.capsLock) == 0x7_0000_006D)
    hid.caps.apply(.homi)
    #expect(hid.destination(CapsLockMapping.capsLock) == CapsLockMapping.rightControl)
    hid.caps.apply(.system)
    #expect(hid.destination(CapsLockMapping.capsLock) == 123)
    #expect(hid.destination(7) == 9)
}

@Test("Emacs mapping 의 실패 재시도·wake·새 process 복원은 최초 값을 보존한다")
func emacsCapsMappingRecovery() {
    let hid = HID()
    hid.set(CapsLockMapping.capsLock, to: 123)
    hid.succeeds = false
    let failed = hid.caps.apply(.emacs)
    #expect(!failed)
    #expect(hid.destination(CapsLockMapping.capsLock) == 123)
    hid.succeeds = true
    hid.caps.apply(.emacs)
    hid.mapping = []
    hid.caps.invalidate()
    hid.caps.apply(.emacs)
    #expect(hid.destination(CapsLockMapping.capsLock) == 0x7_0000_006D)
    let next = HID(forwardedOriginal: hid.forwardedOriginal)
    next.mapping = hid.mapping
    next.caps.apply(.system)
    #expect(next.destination(CapsLockMapping.capsLock) == 123)
    #expect(next.forwardedOriginal == nil)
}

@Test("다른 도구의 F18 mapping 은 Emacs 왕복 뒤에도 보존한다")
func externalF18MappingSurvivesEmacs() {
    let hid = HID()
    hid.set(CapsLockMapping.capsLock, to: 0x7_0000_006D)
    hid.caps.apply(.emacs)
    hid.caps.apply(.system)
    #expect(hid.destination(CapsLockMapping.capsLock) == 0x7_0000_006D)
}

// 같은 route 의 조기 반환 (docs/stability-review.md 후속 2번, 2026-11-03).
// mapping 은 keyboard service 의 수명에 묶이고 다른 도구도 바꿀 수 있다 — cache 만 믿으면 Caps Lock 전환이 다음 route 변경·wake 까지 끊긴다.

@Test("같은 route 라도 밖에서 지워진 homi mapping 을 다시 건다")
func clearedMappingReapplied() {
    let hid = HID()
    hid.set(7, to: 9)
    hid.caps.apply(.homi)
    hid.mapping = []
    let done = hid.caps.apply(.homi)
    #expect(done)
    #expect(hid.destination(CapsLockMapping.capsLock) == CapsLockMapping.rightControl)
}

@Test("같은 route 이고 mapping 이 그대로면 HID 에 다시 쓰지 않는다")
func intactMappingNotRewritten() {
    let hid = HID()
    hid.caps.apply(.homi)
    hid.caps.apply(.homi)
    #expect(hid.writes == 1)
}

@Test("다른 도구가 homi 의 Caps Lock 을 바꾸면 다시 걸고, 해제 때는 그 새 값을 복원한다")
func replacedMappingReappliedAndRestored() {
    let hid = HID()
    hid.set(CapsLockMapping.capsLock, to: 123)
    hid.caps.apply(.homi)
    hid.set(CapsLockMapping.capsLock, to: 456)
    hid.caps.apply(.homi)
    #expect(hid.destination(CapsLockMapping.capsLock) == CapsLockMapping.rightControl)
    hid.caps.apply(.system)
    #expect(hid.destination(CapsLockMapping.capsLock) == 456)
}

@Test("외부 변경 직후 wake·전달 route 변경이 와도 해제할 때 새 값을 복원한다",
    arguments: [CapsLockRoute.homi, .emacs, .windows(.rightAlt)])
func replacementBeforeRouteChange(route: CapsLockRoute) {
    let hid = HID()
    hid.set(CapsLockMapping.capsLock, to: 123)
    hid.caps.apply(.homi)
    hid.set(CapsLockMapping.capsLock, to: 456)
    if route == .homi { hid.caps.invalidate() }
    hid.caps.apply(route)
    if route != .homi {
        let next = HID(forwardedOriginal: hid.forwardedOriginal)
        next.mapping = hid.mapping
        next.caps.apply(.system)
        #expect(next.destination(CapsLockMapping.capsLock) == 456)
    }
    hid.caps.apply(.system)
    #expect(hid.destination(CapsLockMapping.capsLock) == 456)
}

@Test("전달 쓰기가 실패해도 .system 에서 새 소유 기록이 남지 않는다")
func failedForwardFromSystemDoesNotClaimMapping() {
    let hid = HID()
    hid.set(CapsLockMapping.capsLock, to: 123)
    hid.caps.apply(.system)
    hid.succeeds = false
    let done = hid.caps.apply(.emacs)
    #expect(!done && hid.forwardedOriginal == nil)
    hid.succeeds = true
    hid.caps.apply(.system)
    #expect(hid.forwardedOriginal == nil)
    hid.set(CapsLockMapping.capsLock, to: CapsLockMapping.f18)
    hid.caps.apply(.homi)
    hid.caps.apply(.system)
    #expect(hid.destination(CapsLockMapping.capsLock) == CapsLockMapping.f18)
}

@Test("전달 중 다른 도구가 고른 다른 전달 key 도 외부 값이다 — 새 route 와 같아도 복원한다")
func externalForwardingDestinationSurvives() {
    let hid = HID()
    hid.set(CapsLockMapping.capsLock, to: 123)
    hid.caps.apply(.windows(.rightAlt))
    hid.set(CapsLockMapping.capsLock, to: CapsLockMapping.f18)
    hid.caps.invalidate()
    hid.caps.apply(.emacs)
    let next = HID(forwardedOriginal: hid.forwardedOriginal)
    next.mapping = hid.mapping
    next.caps.apply(.system)
    #expect(next.destination(CapsLockMapping.capsLock) == CapsLockMapping.f18)
}

@Test("전달 중 외부 변경을 확인한 뒤 쓰기에 실패해도 재시작 때 옛 값으로 되돌리지 않는다")
func failedWriteAfterExternalForwardingChange() {
    let hid = HID()
    hid.set(CapsLockMapping.capsLock, to: 123)
    hid.caps.apply(.windows(.rightAlt))
    hid.set(CapsLockMapping.capsLock, to: CapsLockMapping.f18)
    hid.succeeds = false
    let done = hid.caps.apply(.homi)
    #expect(!done)
    let next = HID(forwardedOriginal: hid.forwardedOriginal)
    next.mapping = hid.mapping
    next.caps.apply(.system)
    #expect(next.destination(CapsLockMapping.capsLock) == CapsLockMapping.f18)
}

@Test("다시 걸기가 실패하면 성공으로 cache 하지 않고 다음 알림에 재시도한다")
func reapplyFailureRetries() {
    let hid = HID()
    hid.caps.apply(.homi)
    hid.mapping = []
    hid.succeeds = false
    let failed = hid.caps.apply(.homi)
    #expect(!failed)
    hid.succeeds = true
    let done = hid.caps.apply(.homi)
    #expect(done)
    #expect(hid.destination(CapsLockMapping.capsLock) == CapsLockMapping.rightControl)
}

@Test("homi 밖의 같은 route 는 다시 읽지 않는다 — 다른 도구의 오른쪽 Control mapping 과 다투지 않는다")
func systemRouteDoesNotFightOtherTools() {
    let hid = HID()
    hid.caps.apply(.system)
    hid.set(CapsLockMapping.capsLock, to: CapsLockMapping.rightControl)
    hid.caps.apply(.system)
    #expect(hid.destination(CapsLockMapping.capsLock) == CapsLockMapping.rightControl)
}

@Test("Emacs·Windows 전달도 지워지거나 바뀐 mapping 을 다시 걸고 복원값을 지킨다")
func forwardedMappingReapplied() {
    let emacs = HID()
    emacs.set(CapsLockMapping.capsLock, to: 123)
    emacs.caps.apply(.emacs)
    emacs.mapping = []
    emacs.caps.apply(.emacs)
    #expect(emacs.destination(CapsLockMapping.capsLock) == CapsLockMapping.f18)
    emacs.caps.apply(.system)
    #expect(emacs.destination(CapsLockMapping.capsLock) == 123)
    #expect(emacs.forwardedOriginal == nil)

    let windows = HID()
    windows.caps.apply(.windows(.hangul))
    windows.set(CapsLockMapping.capsLock, to: 456)
    windows.caps.apply(.windows(.hangul))
    #expect(windows.destination(CapsLockMapping.capsLock) == CapsLockMapping.language1)
    #expect(windows.forwardedOriginal?.count == 1)
    let next = HID(forwardedOriginal: windows.forwardedOriginal)
    next.mapping = windows.mapping
    next.caps.apply(.system)
    #expect(next.destination(CapsLockMapping.capsLock) == 456)
}

// 물리 오른쪽 Control (2026-11-03 주인). Caps Lock 을 오른쪽 Control 로 받으므로, 오른쪽 Control 이 있는 keyboard 에서는
// homi route 동안 그 key 를 왼쪽 Control 로 보내 Caps Lock 과 섞이지 않게 한다.

private let leftControl: UInt64 = 0x7_0000_00E0

@Test("homi route 에서는 물리 오른쪽 Control 을 왼쪽 Control 로 보낸다")
func homiRouteSendsRightControlAsLeft() {
    let hid = HID()
    hid.caps.apply(.homi)
    #expect(hid.destination(CapsLockMapping.capsLock) == CapsLockMapping.rightControl)
    #expect(hid.destination(CapsLockMapping.rightControl) == leftControl)
}

@Test("homi route 를 풀면 오른쪽 Control mapping 도 풀고 다른 key 를 보존한다")
func systemRouteRemovesRightControlMapping() {
    let hid = HID()
    hid.set(7, to: 9)
    hid.caps.apply(.homi)
    hid.caps.apply(.system)
    #expect(hid.destination(CapsLockMapping.rightControl) == nil)
    #expect(hid.destination(CapsLockMapping.capsLock) == nil)
    #expect(hid.destination(7) == 9)
}

@Test("다른 도구의 오른쪽 Control mapping 은 덮지도 지우지도 않는다")
func otherRightControlMappingSurvives() {
    let hid = HID()
    hid.set(CapsLockMapping.rightControl, to: 0x7_0000_00E7)
    hid.caps.apply(.homi)
    #expect(hid.destination(CapsLockMapping.rightControl) == 0x7_0000_00E7)
    hid.caps.apply(.homi)
    #expect(hid.writes == 1)
    hid.caps.apply(.system)
    #expect(hid.destination(CapsLockMapping.rightControl) == 0x7_0000_00E7)
}

@Test("Windows App·Emacs 전달에서는 오른쪽 Control 을 바꾸지 않고, homi 로 돌아오면 다시 건다")
func forwardedRoutesLeaveRightControl() {
    let hid = HID()
    hid.caps.apply(.homi)
    hid.caps.apply(.emacs)
    #expect(hid.destination(CapsLockMapping.rightControl) == nil)
    hid.caps.apply(.windows(.rightAlt))
    #expect(hid.destination(CapsLockMapping.rightControl) == nil)
    hid.caps.apply(.homi)
    #expect(hid.destination(CapsLockMapping.rightControl) == leftControl)
}

@Test("같은 route 에서 오른쪽 Control mapping 만 빠져도 다시 건다")
func missingRightControlMappingReapplied() {
    let hid = HID()
    hid.caps.apply(.homi)
    hid.mapping = hid.mapping.filter { ($0[CapsLockMapping.source] as? UInt64) != CapsLockMapping.rightControl }
    hid.caps.apply(.homi)
    #expect(hid.destination(CapsLockMapping.rightControl) == leftControl)
    #expect(hid.destination(CapsLockMapping.capsLock) == CapsLockMapping.rightControl)
}

@Test("새 process 는 이전 homi 가 남긴 오른쪽 Control mapping 도 치운다")
func staleRightControlMappingCleared() {
    let hid = HID()
    hid.set(CapsLockMapping.capsLock, to: CapsLockMapping.rightControl)
    hid.set(CapsLockMapping.rightControl, to: leftControl)
    hid.caps.apply(.system)
    #expect(hid.destination(CapsLockMapping.capsLock) == nil)
    #expect(hid.destination(CapsLockMapping.rightControl) == nil)
}

@Test("외부 변경 직후 쓰기 실패와 keyboard service 교체가 겹쳐도 마지막으로 본 값을 복원한다")
func restoreObservedMappingAfterFailedReapply() {
    let hid = HID()
    hid.set(CapsLockMapping.capsLock, to: 123)
    hid.caps.apply(.homi)
    hid.set(CapsLockMapping.capsLock, to: 456)
    hid.succeeds = false
    let failed = hid.caps.apply(.homi)
    #expect(!failed)
    hid.mapping = []
    hid.caps.invalidate()
    hid.succeeds = true
    hid.caps.apply(.homi)
    hid.caps.apply(.system)
    #expect(hid.destination(CapsLockMapping.capsLock) == 456)
    #expect(hid.forwardedOriginal == nil)
}
