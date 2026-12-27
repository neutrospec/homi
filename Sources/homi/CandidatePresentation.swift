import AppKit
import HangulCore

/// 지연된 후보 표시가 읽는 controller 상태. client 질의나 입력 상태 변경은 이 경계에 없다.
nonisolated protocol CandidateOwner: AnyObject {
    var candidateRevision: UInt64 { get }
    var hasCandidates: Bool { get }
    var isHandlingEvent: Bool { get }
    func afterEvent(_ presentation: @escaping () -> Void)
}

protocol CandidateDisplaying: AnyObject {
    func show(_ candidates: [Candidate], selected: Int, below line: NSRect, owner: any CandidateOwner)
    func hide(owner: any CandidateOwner)
}

/// 후보 표시의 실행 순서만 분리한다. 위치는 Client 가 동기 event 안에서 구해 넘긴다.
nonisolated struct CandidatePresentation {
    typealias Work = @MainActor @Sendable () -> Void
    private let revision: UInt64
    private weak var owner: (any CandidateOwner)?
    private let panel: @MainActor @Sendable () -> any CandidateDisplaying
    private let isActive: @MainActor @Sendable (any CandidateOwner) -> Bool
    private let enqueue: (@escaping Work) -> Void

    init(owner: any CandidateOwner,
         panel: @escaping @MainActor @Sendable () -> any CandidateDisplaying = { CandidatePanel.shared },
         isActive: @escaping @MainActor @Sendable (any CandidateOwner) -> Bool = { ActiveInputSession.controller === $0 },
         enqueue: @escaping (@escaping Work) -> Void = { work in Task { @MainActor in work() } }) {
        revision = owner.candidateRevision
        self.owner = owner
        self.panel = panel
        self.isActive = isActive
        self.enqueue = enqueue
    }

    func show(_ candidates: [Candidate], selected: Int, below caretLine: () -> NSRect) {
        guard owner?.candidateRevision == revision else { return }
        let line = caretLine()
        let panel = panel, isActive = isActive
        whenIdle { [revision] owner in
            guard owner.candidateRevision == revision, owner.hasCandidates, isActive(owner) else { return }
            panel().show(candidates, selected: selected, below: line, owner: owner)
        }
    }

    func hide() {
        let panel = panel
        whenIdle { [revision] owner in
            guard owner.candidateRevision == revision, !owner.hasCandidates else { return }
            panel().hide(owner: owner)
        }
    }

    /// IPC 의 nested run loop 에서 Task 가 실행되면 현재 event 의 종료에 다시 연결한다.
    /// busy 동안 Session 을 읽거나 Task 를 반복 생성하지 않는다. 종료 뒤 revision·owner 를 다시 검사한다.
    private func whenIdle(_ update: @escaping @MainActor @Sendable (any CandidateOwner) -> Void) {
        guard let owner else { return }
        let presentation = Unchecked(self)
        let controller = Unchecked(owner) // 예약된 hide 가 끝날 때까지 원래 owner 를 보존한다.
        owner.afterEvent {
            enqueue {
                let owner = controller.value
                if owner.isHandlingEvent {
                    presentation.value.whenIdle(update)
                } else {
                    update(owner)
                }
            }
        }
    }
}
