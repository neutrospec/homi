import HangulCore

/// 명시적 조합 종료의 방침. caller 의 판단을 나타내며 실제 client 의 확정 여부를 증명하는 값은 아니다.
public enum CompositionEnd: Sendable, Equatable {
    /// homi 가 조합을 client 에 확정한다.
    case commitToClient
    /// callback 당시까지 보낸 mark 를 client 가 확정했다고 판단한 경로.
    /// 그 뒤에 새 mark 를 보냈다면 이 확인으로 새 조합까지 지우지 않는다.
    case alreadyCommittedByClient
}

/// controller 하나의 Session 과 client 반영을 함께 맡는다. client 호출 중의 lifecycle 도 여기로 들어온다.
/// 한 thread 의 동기 경계다 — lock·timer·비동기 재시도를 쓰지 않는다.
public final class SessionDriver {
    private var session: Session
    private var depth = 0
    private var pendingDeactivation: (([Action]) -> Void)?
    private struct EndRequest {
        var confirmedRevision: UInt64?
        var needsCommit = false
        var apply: ([Action]) -> Void
    }
    private var pendingCommit: EndRequest?
    private var presentations: [() -> Void] = []
    private var finishing = false
    private var mutationDepth = 0
    /// 중첩 Session 전이의 세대. 입력이 중첩되면 그 전에 시작한 문서 질의를 취소한다.
    private var mutationRevision: UInt64 = 0
    /// 같은 event 안의 재활성화는 기존 조합을 살려도 이전 문서 응답까지 보장하지 않는다.
    private var reactivationRevision: UInt64 = 0
    /// 관측 전용 cache. callback 은 Session 대신 이것의 primitive snapshot 을 읽는다.
    public let clientTrace = ClientTrace()
    /// 적용 범위는 진단용 ClientTrace token 과 독립적이다. client adapter 가 mark 호출 직전에 갱신한다.
    public let submission = CompositionSubmission()

    public init(hanja: HanjaDictionary? = nil) { session = Session(hanja: hanja) }
    public var composing: String { session.composing }
    public var hasCandidates: Bool { session.hasCandidates }
    public var hasRecordingContext: Bool { session.hasRecordingContext }
    public var candidateRevision: UInt64 { session.candidateRevision }
    public var isHandlingEvent: Bool { depth > 0 }
    /// 명시적인 commit 은 activate 가 취소하지 않는다. 종료 flush 도 실제 입력 event 의 continuation 과 구분한다.
    public var hasExplicitEnd: Bool {
        if finishing || pendingCommit?.needsCommit == true { return true }
        // 이전 mark 의 확인만 왔고 새 mark 를 보내려는 중이면 현재 입력의 continuation 이다.
        return pendingCommit?.confirmedRevision == submission.revision && !submission.hasPendingMark
    }
    public var isMutatingSession: Bool { mutationDepth > 0 }
    private var hasPendingEnd: Bool { pendingCommit != nil || pendingDeactivation != nil }

    @discardableResult
    public func perform<Result>(_ operation: (inout Session) -> Result, apply: (Result) -> Void) -> Result {
        withEvent {
            mutationDepth += 1
            let result = operation(&session)
            mutationDepth -= 1
            mutationRevision &+= 1
            updateTraceState()
            apply(result)
            return result
        }
    }

    enum Prepared<Result> {
        case completed(Result)
        case interrupted
    }

    private enum PreparedQuery {
        case selection
        case preceding(Int)
        case markedStart
    }
    private enum PreparedAnswer<Value> {
        case unanswered
        case answered(Value?)
    }

    /// Session 값 복사본을 응답 cache 만으로 평가한다. Composer·Session 은 value type 이고 사전은 읽기 전용이다.
    /// 실제 질의는 inout 접근 밖에서 한다. 종료가 대기 중이면 같은 client 가 이미 다른 칸을 가리킬 수 있다.
    /// 옛 선택·위치에서 만든 새 제안만 버리고, 기존 조합의 종료는 event 끝의 drain 에 맡긴다.
    func performPrepared<Result>(
        _ operation: (inout Session, () -> String?, (Int) -> (text: String, end: Int)?, () -> Int?) -> Result,
        selectedText: (_ isCurrent: () -> Bool) throws -> String?,
        textBefore: (Int, _ isCurrent: () -> Bool) -> (text: String, end: Int)?,
        markedStart: (_ isCurrent: () -> Bool) -> Int? = { _ in nil },
        isContextCurrent: @escaping () -> Bool = { true }
    ) -> Prepared<Result> {
        withEvent {
            let snapshot = session
            let revision = mutationRevision
            func isCurrent() -> Bool {
                mutationRevision == revision && !hasPendingEnd && isContextCurrent()
            }
            var selection: PreparedAnswer<String> = .unanswered
            var preceding: [Int: PreparedAnswer<(text: String, end: Int)>] = [:]
            var start: PreparedAnswer<Int> = .unanswered
            while true {
                var proposal = snapshot
                var missing: PreparedQuery?
                let result = operation(&proposal, {
                    switch selection {
                    case .unanswered:
                        if missing == nil { missing = .selection }
                        return nil
                    case .answered(let text): return text
                    }
                }, { count in
                    switch preceding[count] ?? .unanswered {
                    case .unanswered:
                        if missing == nil { missing = .preceding(count) }
                        return nil
                    case .answered(let text): return text
                    }
                }, {
                    switch start {
                    case .unanswered:
                        if missing == nil { missing = .markedStart }
                        return nil
                    case .answered(let location): return location
                    }
                })
                guard isCurrent() else { return .interrupted }
                guard let missing else {
                    session = proposal
                    mutationRevision &+= 1
                    updateTraceState()
                    return .completed(result)
                }
                var activation = reactivationRevision
                switch missing {
                case .selection:
                    do {
                        let text = try selectedText(isCurrent)
                        guard isCurrent() else { return .interrupted }
                        if activation != reactivationRevision {
                            // 같은 proxy 안에서 다른 칸으로 옮겼을 수 있다. 한 번만 다시 확인한다.
                            activation = reactivationRevision
                            guard let text, let fresh = try selectedText(isCurrent),
                                fresh.utf16.elementsEqual(text.utf16)
                            else { return .interrupted }
                        }
                        selection = .answered(text)
                    } catch { return .interrupted }
                case .preceding(let count): preceding[count] = .answered(textBefore(count, isCurrent))
                case .markedStart: start = .answered(markedStart(isCurrent))
                }
                guard activation == reactivationRevision, isCurrent() else { return .interrupted }
            }
        }
    }

    /// app 판별·수식키·caret 질의도 같은 경계 안에 둔다.
    public func withEvent<Result>(_ body: () -> Result) -> Result {
        clientTrace.withEvent {
            depth += 1
            defer {
                depth -= 1
                if depth == 0 {
                    // flush 의 client 호출도 재진입할 수 있다. 그 callback 역시 다음 flush 로 모은다.
                    depth = 1
                    drain()
                    depth = 0
                    let ready = presentations
                    presentations = []
                    ready.forEach { $0() }
                }
            }
            return body()
        }
    }

    /// 한 event 안에서 명시적 commit 없이 같은 controller 가 재활성화되면 조합을 이어 간다.
    /// 실제 blur 에서 온 commitComposition 은 별개라 취소하지 않는다.
    public func activate() {
        if pendingDeactivation != nil {
            reactivationRevision &+= 1
            pendingDeactivation = nil
        }
    }

    /// UI 의 Task 도 질의·flush 가 모두 끝난 뒤에 만든다. client IPC 의 nested run loop 를 피한다.
    public func afterEvent(_ presentation: @escaping () -> Void) {
        if depth > 0 { presentations.append(presentation) }
        else { presentation() }
    }

    /// deactivate 가 빠지는 외부 process 의 source 전환도 명시적인 종료다.
    public func sourceChanged(selected: Bool, apply: @escaping ([Action]) -> Void) {
        if !selected { end(.commitToClient, apply: apply) }
    }

    public func deactivate(apply: @escaping ([Action]) -> Void) {
        if depth > 0 { pendingDeactivation = apply }
        else { end(.commitToClient, apply: apply) }
    }

    /// 외부 callback 은 반환 전에 끝내고, 재진입한 요청만 같은 event 의 반영 뒤 처리한다.
    /// 이미 확정했다는 판단은 그때까지 보낸 mark 에만 적용한다. 이후 mark 의 종료는 별개다.
    public func end(_ ending: CompositionEnd, apply: @escaping ([Action]) -> Void) {
        if depth > 0 {
            var request = pendingCommit ?? EndRequest(apply: apply)
            switch ending {
            case .commitToClient: request.needsCommit = true
            case .alreadyCommittedByClient: request.confirmedRevision = submission.revision
            }
            request.apply = apply
            pendingCommit = request
        } else {
            withEvent { finish(ending: ending, apply: apply) }
        }
    }

    private func drain() {
        while pendingCommit != nil || pendingDeactivation != nil {
            let request = pendingCommit ?? EndRequest(needsCommit: true, apply: pendingDeactivation!)
            let needsCommit = request.needsCommit || pendingDeactivation != nil
            pendingCommit = nil
            pendingDeactivation = nil
            if request.confirmedRevision == submission.revision {
                finish(ending: .alreadyCommittedByClient, apply: request.apply)
            } else if needsCommit {
                finish(ending: .commitToClient, apply: request.apply)
            }
            // 이전 mark 만 확인했고 뒤에 새 mark 를 보냈다면 새 Session 은 그대로 이어 간다.
        }
    }

    private func finish(ending: CompositionEnd, apply: ([Action]) -> Void) {
        finishing = true
        defer { finishing = false }
        mutationDepth += 1
        let committed = session.commit()
        mutationDepth -= 1
        mutationRevision &+= 1
        updateTraceState()
        let actions = committed.filter {
            if case .insert = $0 { return ending == .commitToClient }
            return true
        }
        if !actions.isEmpty { apply(actions) }
    }

    private func updateTraceState() {
        clientTrace.updateState(.init(composing: !session.composing.isEmpty, candidates: session.hasCandidates))
    }
}
