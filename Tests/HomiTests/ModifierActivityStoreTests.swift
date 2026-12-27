import InputSession
import Testing
@testable import homi

private let press = ModifierCapture(keyCode: 62, time: 10, isDown: true, gesture: 1, activity: .events(epoch: 0, serial: 1))

@Test("IMK 가 읽을 때 다음 입력이 추가돼도 과거 release 의 snapshot 을 유지한다")
func storedEventDoesNotBecomeCurrentActivity() {
    let store = ModifierActivityStore(capacity: 2)
    store.publish(.init(keyCode: 62, time: 10, isDown: true, epoch: 0, serial: 1, gesture: 1), index: 0)
    store.publish(.init(keyCode: 62, time: 10.1, isDown: false, epoch: 0, serial: 1, gesture: 1), index: 1)
    store.publishHold(.init(keyCode: 62, time: 0, isDown: false, epoch: 0, serial: 3))
    #expect(store.release(for: press)?.activity == .events(epoch: 0, serial: 1))
    #expect(store.hold().pressedAt == nil)
    store.invalidate(epoch: 1)
    #expect(store.release(for: press) == nil)
    #expect(store.hold().activity == .missing)
}

@Test("buffer 에서 밀렸거나 중복된 release 를 다른 gesture 로 추측하지 않는다")
func boundedStoreDoesNotReuseAnotherGesture() {
    let store = ModifierActivityStore(capacity: 2)
    store.publish(.init(keyCode: 62, time: 10.1, isDown: false, epoch: 0, serial: 1, gesture: 1), index: 0)
    store.publish(.init(keyCode: 62, time: 20.1, isDown: false, epoch: 0, serial: 3, gesture: 3), index: 2)
    #expect(store.release(for: press) == nil)
    store.publish(.init(keyCode: 62, time: 10.1, isDown: false, epoch: 0, serial: 1, gesture: 1), index: 0)
    store.publish(.init(keyCode: 62, time: 10.2, isDown: false, epoch: 0, serial: 2, gesture: 1), index: 1)
    #expect(store.release(for: press) == nil)
}

@Test("관찰 thread 와 IMK 의 읽기가 겹쳐도 서로 다른 event 의 field 를 섞지 않는다")
func concurrentSnapshotFieldsStayTogether() async {
    let store = ModifierActivityStore(capacity: 1)
    let expectedPress = press
    await withTaskGroup(of: Void.self) { group in
        group.addTask {
            for serial in UInt64(1)...20_000 {
                store.publish(.init(keyCode: 62, time: Double(serial), isDown: false, epoch: 0,
                    serial: serial, gesture: 1), index: 0)
            }
        }
        group.addTask {
            for _ in 0..<20_000 {
                if let captured = store.release(for: expectedPress) {
                    #expect(captured.activity == .events(epoch: 0, serial: UInt64(captured.time)))
                    #expect(captured.keyCode == 62 && !captured.isDown && captured.gesture == 1)
                }
            }
        }
    }
    #expect(store.release(for: press)?.activity == .events(epoch: 0, serial: 20_000))
}

@Test("미처리 physical press 가 유일할 때만 연결하며 밀린 여러 gesture 를 하나로 합치지 않는다")
func uniquePendingGestureOnly() {
    let store = ModifierActivityStore(capacity: 4)
    store.publish(.init(keyCode: 62, time: 10, isDown: true, epoch: 0, serial: 1, gesture: 1), index: 0)
    let first = store.pending(keyCode: 62, after: nil)
    #expect(first.capture?.gesture == 1)
    store.publish(.init(keyCode: 62, time: 10.1, isDown: false, epoch: 0, serial: 1, gesture: 1), index: 1)
    #expect(store.release(for: first.capture!)?.time == 10.1)
    store.publish(.init(keyCode: 62, time: 11, isDown: true, epoch: 0, serial: 3, gesture: 3), index: 2)
    #expect(store.pending(keyCode: 62, after: nil).capture == nil)
    #expect(store.pending(keyCode: 62, after: first.latest).capture?.gesture == 3)
}

@Test("다른 수식키의 buffer 초과를 Caps Lock 의 미처리 press 로 세지 않는다")
func overflowIsPerModifier() {
    let store = ModifierActivityStore(capacity: 2)
    store.publish(.init(keyCode: 54, time: 10, isDown: true, epoch: 0, serial: 1, gesture: 1), index: 0)
    store.publish(.init(keyCode: 62, time: 11, isDown: true, epoch: 0, serial: 3, gesture: 3), index: 0)
    #expect(store.pending(keyCode: 62, after: nil).capture?.gesture == 3)
    store.publish(.init(keyCode: 62, time: 12, isDown: true, epoch: 0, serial: 5, gesture: 5), index: 0)
    let overflow = store.pending(keyCode: 62, after: nil)
    #expect(overflow.capture == nil)
    store.publish(.init(keyCode: 62, time: 13, isDown: true, epoch: 0, serial: 7, gesture: 7), index: 1)
    #expect(store.pending(keyCode: 62, after: overflow.latest).capture?.gesture == 7)
}

@Test("source·app context 가 바뀐 직후에는 관찰 thread 가 아직 따라오지 않아도 옛 기록을 쓰지 않는다")
func pendingContextChangeRejectsOldCapture() {
    let store = ModifierActivityStore()
    store.publish(.init(keyCode: 62, time: 10, isDown: true, epoch: 0, serial: 1, gesture: 1), index: 0)
    let press = store.pending(keyCode: 62, after: nil).capture!
    store.publish(.init(keyCode: 62, time: 10.1, isDown: false, epoch: 0, serial: 1, gesture: 1), index: 1)
    store.contextGeneration.store(1, ordering: .sequentiallyConsistent)
    #expect(store.pending(keyCode: 62, after: nil).capture == nil)
    #expect(store.release(for: press) == nil)
}

@Test("보안 입력 중 IMK 에만 온 ⌘ 조합을 지난 tap 으로, 새 tap 을 지난 조합으로 판정하지 않는다",
    arguments: [true, false])
func secureInputRejectsStaleModifier(oldChord: Bool) {
    let store = ModifierActivityStore()
    let observer = ModifierActivityObserver(store: store, secureInput: { true })
    observer.setContext(app: "test")
    store.invalidate(epoch: 1, context: store.contextGeneration.load(ordering: .sequentiallyConsistent))
    store.available.store(true, ordering: .releasing)
    store.publish(.init(keyCode: 54, time: 10, isDown: true, epoch: 1, serial: 1, gesture: 1), index: 0)
    store.publish(.init(keyCode: 54, time: 10.1, isDown: false, epoch: 1, serial: oldChord ? 2 : 1, gesture: 1), index: 1)
    var binding = ModifierEventBinding()
    var keys = ModifierKeys()
    let down = ModifierEvent(keyCode: 54, modifiers: .command, time: 30, activity: .counter([0]), isDown: true)
    let up = ModifierEvent(keyCode: 54, modifiers: [], time: 30.1, activity: .counter([oldChord ? 0 : 1]), isDown: false)
    for event in [down, up] {
        let translated = binding.translate(event,
            claim: { observer.claim(keyCode: 54, app: "test") }, release: { observer.release(for: $0, app: "test") })
        #expect(translated == event)
        let result = keys.changed(translated, profile: AppProfile())
        #expect(result.action == (!event.isDown && oldChord ? .toggle : nil))
    }
    #expect(store.pending(keyCode: 54, after: nil).capture == nil)
    // 관찰이 재개되면 새 press 만 남는다.
    store.invalidate(epoch: 2, context: store.contextGeneration.load(ordering: .sequentiallyConsistent))
    store.publish(.init(keyCode: 54, time: 40, isDown: true, epoch: 2, serial: 4, gesture: 4), index: 2)
    #expect(store.pending(keyCode: 54, after: nil).capture?.time == 40)
}

@Test("이미 연결한 press 도 보안 입력이 켜지면 release 를 추측하지 않는다")
func secureInputAfterCapturedPress() {
    let store = ModifierActivityStore()
    let observer = ModifierActivityObserver(store: store, secureInput: { true })
    observer.setContext(app: "test")
    store.invalidate(epoch: 0, context: store.contextGeneration.load(ordering: .sequentiallyConsistent))
    store.available.store(true, ordering: .releasing)
    store.publish(.init(keyCode: 62, time: 10.1, isDown: false, epoch: 0, serial: 1, gesture: 1), index: 0)
    #expect(observer.release(for: press, app: "test") == nil)
    #expect(store.release(for: press) == nil)
}

@Test("timer 또는 다른 key 처리에서 보안 입력을 봐도 옛 hold 를 버린다", arguments: [true, false])
func secureInputInvalidatesHold(timer: Bool) {
    let store = ModifierActivityStore()
    let observer = ModifierActivityObserver(store: store, secureInput: { timer })
    store.available.store(true, ordering: .releasing)
    store.publishHold(.init(keyCode: 62, time: 10, isDown: true, epoch: 0, serial: 1))
    #expect(store.hold().pressedAt == 10)
    if timer {
        let evidence = observer.hold(for: 10, captured: true)
        #expect(evidence.pressedAt == nil && evidence.activity == .missing)
    } else {
        observer.secureInputObserved()
    }
    #expect(store.hold().activity == .missing)
}
