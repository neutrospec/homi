/// 실제 입력 시작의 mode 초기화. 현재 mode 는 ModeMemory 에서 읽고, 여기엔 늦은 ID 에 한 번 옮길 선택만 남긴다.
/// client 에 묻거나 호출하지 않으므로 재진입할 수 있는 작업 밖에서 짧게 사용한다.
public struct ModeActivation: Sendable {
    public private(set) var needsStart = true
    /// ID 를 모른 채 조합하거나 mode 를 바꿨을 때만, 그 선택을 늦은 ID 보정에서 이어 간다.
    private var pending: (input: FallbackInput, mode: Mode)?
    private var generation: UInt64 = 0

    /// client 질의 중 들어온 새 activation 을 이전 입력의 결과가 소비하지 않도록 시작을 식별한다.
    public struct FallbackInput: Sendable {
        fileprivate let generation: UInt64
        fileprivate let app: String
        fileprivate let revision: UInt64
    }

    public init() {}

    public mutating func activate(resumingInput: Bool) {
        guard !resumingInput else { return }
        needsStart = true
        pending = nil
        generation &+= 1
    }

    /// client 의 실제 ID(또는 그 cache)에서만 시작 규칙을 적용한다. fallback 의 기억은 reset 하지 않는다.
    public mutating func prepare(app: InputApp, profile: AppProfile, memory: inout ModeMemory) -> Mode {
        if case .client(let id) = app {
            if needsStart {
                needsStart = false
                generation &+= 1
                return memory.activate(id.bundleID, profile: profile)
            }
            if let pending {
                // 다른 app 의 현재 mode 를 다시 읽지 않는다. 같은 app 의 기억과 뒤에 일어난 전환은 그대로 둔다.
                if id.bundleID != pending.input.app, !memory.changed(id.bundleID, since: pending.input.revision) {
                    memory.remember(pending.mode, for: id.bundleID)
                }
                self.pending = nil
                generation &+= 1
            }
        }
        return memory.mode(for: app.bundleID)
    }

    /// Session 판단·client 질의 전에 시작을 잡는다. 통과하는 key 자체로는 시작 규칙을 소비하지 않는다.
    public func beginInput(app: InputApp, revision: UInt64) -> FallbackInput? {
        guard case .fallback(let id) = app else { return nil }
        return FallbackInput(generation: generation, app: id, revision: revision)
    }

    /// 판단 결과를 client 에 반영하기 전에 호출한다. composing 은 한자 후보의 조합도 포함한다.
    public mutating func inputHandled(_ input: FallbackInput?, mode: Mode, modeChanged: Bool, composing: Bool) {
        guard let input, input.generation == generation, modeChanged || composing else { return }
        // 같은 조합을 이어 친 key 는 새 선택이 아니다. 그 사이 실제 app 이 전환됐다면 그 전환이 더 늦다.
        if !modeChanged, pending?.mode == mode { return }
        needsStart = false
        pending = (input, mode)
    }
}
