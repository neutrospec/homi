import AppKit
import InputMethodKit
import HangulCore
import InputSession

extension KeyEvent {
    /// NSEvent 에서 판단에 쓰는 것만 옮긴다.
    nonisolated init(_ event: NSEvent) {
        let flags = event.modifierFlags
        let pairs: [(NSEvent.ModifierFlags, Modifiers)] = [
            (.shift, .shift), (.control, .control), (.option, .option),
            (.command, .command), (.capsLock, .capsLock), (.function, .function),
        ]
        let modifiers = pairs.reduce(into: Modifiers()) { result, pair in
            if flags.contains(pair.0) { result.insert(pair.1) }
        }
        self.init(keyCode: event.keyCode, modifiers: modifiers)
    }
}

extension ModifierEvent {
    /// flagsChanged 당시의 방향과 활동 번호를 함께 옮긴다.
    nonisolated init(_ event: NSEvent, activity: ModifierActivity) {
        let position = ModifierPosition(keyCode: event.keyCode, flags: UInt64(event.modifierFlags.rawValue))
        self.init(keyCode: event.keyCode, modifiers: KeyEvent(event).modifiers, time: event.timestamp, activity: activity,
            isDown: position.isDown, oppositeSideDown: position.oppositeSideDown)
    }
}

/// IMK 의 client proxy 에 Session 이 정한 일을 한다.
/// replacementRange 는 NSNotFound — 문서 위치를 믿지 않는다 (AGENTS.md 결정 5).
/// 예외는 `markCommitted` — 방금 친 단어의 한자 변환과 Mail 에서 함께 넣은 음절을 다시 mark 할 때다.
nonisolated struct Client: InputClient {
    let proxy: any IMKTextInput & NSObjectProtocol
    /// app ID 를 질의한 proxy 자체다. 같은 입력칸이나 focus 를 뜻하지 않는다.
    var appIDSource: AnyObject? { proxy as AnyObject }
    weak var owner: HomiInputController?
    private let recording: InputRecording?
    private let traceOverride: ClientTrace?
    private let candidatesOverride: (() -> CandidatePresentation)?
    private let submissionOverride: CompositionSubmission?

    init(proxy: any IMKTextInput & NSObjectProtocol, owner: HomiInputController? = nil, trace: ClientTrace? = nil,
         candidates: (() -> CandidatePresentation)? = nil, submission: CompositionSubmission? = nil,
         recording: InputRecording? = nil) {
        self.proxy = proxy
        self.owner = owner
        self.recording = recording ?? owner?.recording
        self.traceOverride = trace
        self.candidatesOverride = candidates
        self.submissionOverride = submission
    }

    private var trace: ClientTrace? { traceOverride ?? owner?.clientTrace }
    private var submission: CompositionSubmission? { submissionOverride ?? owner?.compositionSubmission }
    private var candidatePresentation: CandidatePresentation? { candidatesOverride?() ?? owner.map { CandidatePresentation(owner: $0) } }

    private static let nowhere = NSRange(location: NSNotFound, length: 0)

    func apply(_ actions: [Action]) {
        if let submission { submission.withActions(actions) { applyTraced(actions) } }
        else { applyTraced(actions) }
    }

    private func applyTraced(_ actions: [Action]) {
        if let trace {
            let batch = trace.plan(actions, state: trace.snapshot.cachedState)
            trace.withBatch(batch) { apply(actions, batch: batch) }
        } else {
            apply(actions, batch: nil)
        }
    }

    private func apply(_ actions: [Action], batch: ClientTrace.Batch?) {
        // 후보와 같은 결과에 든 insert·mark 도 새 입력을 부를 수 있다. 첫 client 호출 전에 표시할 세대를 잡는다.
        let presentsCandidates = actions.contains {
            switch $0 {
            case .showCandidates, .hideCandidates: true
            default: false
            }
        }
        let presentation = presentsCandidates ? candidatePresentation : nil
        for (index, action) in actions.enumerated() {
            let planned = batch?.call(at: index)
            submission?.willApply(action)
            switch action {
            case .mark(let text):
                recording?.write("  mark", typed: "\"\(text)\"")
                let caret = NSRange(location: (text as NSString).length, length: 0)
                call("mark", planned: planned, kind: .mark) {
                    proxy.setMarkedText(text, selectionRange: caret, replacementRange: Self.nowhere)
                }
            case .markCommitted(let text, let range):
                recording?.write("  mark", typed: "\"\(text)\" over {\(range.location),\(range.length)}")
                let caret = NSRange(location: (text as NSString).length, length: 0)
                call("markCommitted", planned: planned, kind: .mark) {
                    proxy.setMarkedText(text, selectionRange: caret, replacementRange: range)
                }
            case .insert(let text):
                recording?.write("  insert", typed: "\"\(text)\"")
                // {NSNotFound, NSNotFound} 실험은 Chrome 의 실패를 해결하지 못했다. 기존 range 로 복귀한다.
                call("insert", planned: planned, kind: .insert) {
                    proxy.insertText(text, replacementRange: Self.nowhere)
                }
            case .showCandidates(let candidates, let selected):
                recording?.write("  candidates", typed: "\(selected)/\(candidates.count)")
                presentation?.show(candidates, selected: selected, below: caretLine)
            case .hideCandidates:
                record("  candidates hidden")
                presentation?.hide()
            case .layout(let id):
                record("  layout \(id)")
                call("layout", planned: planned, kind: .layout) { proxy.overrideKeyboard(withKeyboardNamed: id) }
            }
        }
    }

    /// call frame 을 올린 뒤에만 관측한다. 반환은 proxy 호출의 완료이지 renderer 확정의 증거가 아니다.
    private func call<Result>(_ name: String, planned: ClientTrace.PlannedCall? = nil,
                              kind: ClientTrace.CallKind = .query, _ body: () -> Result) -> Result {
        guard let trace else { return body() }
        var callID: UInt64?
        let invoke = {
            callID = trace.snapshot.frame?.id
            self.owner?.observeClient("client.\(name).begin")
            return body()
        }
        let result: Result
        if let planned { result = trace.withCall(planned, invoke) }
        else { result = trace.withCall(kind, invoke) }
        owner?.observeClient("client.\(name).return", returnedCall: callID)
        return result
    }
}

extension Client {
    nonisolated func bundleIdentifier() -> String? { call("bundleIdentifier") { proxy.bundleIdentifier() } }

    /// 선택 영역의 글자 — ⌥↩ 로 단어를 한자로 바꿀 때만, key 처리 도중에 묻는다. 없거나 너무 길면 nil.
    nonisolated func selectedText() -> String? { try? selectedText(while: { true }) }

    private struct InconsistentSelection: Error {}

    nonisolated func selectedText(while isCurrent: () -> Bool) throws -> String? {
        guard isCurrent() else { return nil }
        let range = call("selectedRange") { proxy.selectedRange() }
        // 현대 한글 한 음절은 분해하면 초성·중성·종성 세 단위까지 쓴다. 질의는 그만큼만 허용한다.
        let limit = 40
        guard isCurrent(), range.location != NSNotFound, range.length > 0, range.length <= limit * 3 else { return nil }
        let text = call("selectedSubstring") { proxy.attributedSubstring(from: range)?.string }
        guard isCurrent() else { return nil }
        // 선택은 있는데 원문을 신뢰할 수 없다. "선택 없음" 으로 넘기면 ⌥↩ 가 선택을 지울 수 있다.
        guard let text, text.utf16.count == range.length else { throw InconsistentSelection() }
        // 길이만 NFC 기준으로 잰다. mark 와 ESC 에는 client 가 준 UTF-16 원문이 필요하다.
        if range.length > limit, text.precomposedStringWithCanonicalMapping.utf16.count > limit { return nil }
        return text
    }

    /// 조합 중인 글자(없으면 커서) 바로 앞 글자를 key 처리 중에만 묻는다.
    /// 확정된 글자의 교체를 지원하는 client 이고 선택 영역이 없을 때만 답한다.
    nonisolated func textBefore(_ count: Int) -> (text: String, end: Int)? {
        textBefore(count, while: { true })
    }

    nonisolated func textBefore(_ count: Int, while isCurrent: () -> Bool) -> (text: String, end: Int)? {
        guard replacesLikeTextView(while: isCurrent), isCurrent() else { return nil }
        let marked = call("markedRange") { proxy.markedRange() }
        guard isCurrent() else { return nil }
        let end: Int
        if marked.location != NSNotFound, marked.length > 0 {
            end = marked.location
        } else {
            let selected = call("selectedRange") { proxy.selectedRange() }
            guard isCurrent(), selected.location != NSNotFound, selected.length == 0 else { return nil }
            end = selected.location
        }
        guard count > 0, end >= count, isCurrent() else { return nil }
        let text = call("precedingSubstring") {
            proxy.attributedSubstring(from: NSRange(location: end - count, length: count))?.string
        }
        guard isCurrent(), let text, text.utf16.count == count else { return nil }
        return (text, end)
    }

    /// 지금 marked text 의 시작 문서 위치 — Mail 처럼 음절 경계의 중간 순간에 기대는 app 에서만, key 처리 도중에 묻는다
    /// (`AppProfile.insertsWithComposing`). 함께 넣은 현재 음절을 이 위치 기준으로 다시 mark 하므로 text engine client 만 답한다.
    /// WebKit(Mail 본문 등)은 교체 범위만 알려 제외된다. marked text 가 없으면 nil.
    nonisolated func markedStart(while isCurrent: () -> Bool) -> Int? {
        guard replacesLikeTextView(while: isCurrent), isCurrent() else { return nil }
        let marked = call("markedRange") { proxy.markedRange() }
        guard isCurrent(), marked.location != NSNotFound, marked.length != NSNotFound, marked.length > 0 else { return nil }
        return marked.location
    }

    /// macOS text 엔진처럼 교체 범위와 받아쓰기 대안을 모두 지원한다고 알리는 client 에서만 재변환한다.
    /// Chromium·WebKit 은 앞의 것만 알리고, terminal 등은 아무것도 알리지 않는다 (docs/macos-input.md).
    nonisolated func replacesLikeTextView() -> Bool { replacesLikeTextView(while: { true }) }

    private nonisolated func replacesLikeTextView(while isCurrent: () -> Bool) -> Bool {
        guard isCurrent() else { return false }
        let result = call("validMarkedAttributes") { proxy.validAttributesForMarkedText() }
        guard isCurrent() else { return false }
        let attributes = Set((result ?? []).compactMap { $0 as? String })
        return attributes.isSuperset(of: ["NSTextInputReplacementRangeAttributeName", "NSTextAlternatives"])
    }

    /// 커서가 있는 줄의 사각형 (화면 좌표) — 입력기가 후보 창을 띄울 때 쓰는 IMK 의 질의. 모르는 client 는 빈 사각형.
    nonisolated func caretLine() -> NSRect {
        var line = NSRect.zero
        _ = call("caretAttributes") { proxy.attributes(forCharacterIndex: 0, lineHeightRectangle: &line) }
        return line
    }
}
