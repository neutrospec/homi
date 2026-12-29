import AppKit
import InputMethodKit
import HangulCore
import InputSession
import Testing

@testable import homi

/// 문서 위치를 지정하지 않는 proxy 호출을 검사한다. 실제 app 의 조합 종료 여부는 별도 확인한다.
nonisolated final class TextProxy: NSObject, IMKTextInput {
    var insertedRange: NSRange?
    var markedReplacement: NSRange?
    var markedSelection: NSRange?
    var text = ""
    var marked = ""
    var queryCount = 0
    var onInsert: (() -> Void)?
    var onMark: (() -> Void)?
    var onSelectionQuery: (() -> Void)?
    var onMarkedQuery: (() -> Void)?
    var onAttributesQuery: (() -> Void)?
    var onSubstringQuery: (() -> Void)?
    var selectionAnswer = NSRange(location: NSNotFound, length: NSNotFound)
    var markedAnswer = NSRange(location: NSNotFound, length: NSNotFound)
    var attributeAnswer: [Any] = []
    var substringAnswer: String?
    var queries: [String] = []
    var appID: String? = "homi.tests"
    var onBundleQuery: (() -> Void)?
    var onCaretQuery: (() -> Void)?
    var onOverrideKeyboard: ((String?) -> Void)?
    var keyboardOverrides: [String?] = []

    func insertText(_ string: Any?, replacementRange: NSRange) {
        insertedRange = replacementRange
        text += string as? String ?? ""
        marked = ""
        let callback = onInsert
        onInsert = nil
        callback?()
    }
    func setMarkedText(_ string: Any?, selectionRange: NSRange, replacementRange: NSRange) {
        markedSelection = selectionRange
        markedReplacement = replacementRange
        marked = string as? String ?? ""
        let callback = onMark
        onMark = nil
        callback?()
    }
    func selectedRange() -> NSRange {
        queryCount += 1
        queries.append("selected")
        let callback = onSelectionQuery
        onSelectionQuery = nil
        callback?()
        return selectionAnswer
    }
    func markedRange() -> NSRange {
        queryCount += 1
        queries.append("marked")
        onMarkedQuery?()
        return markedAnswer
    }
    func attributedSubstring(from range: NSRange) -> NSAttributedString? {
        queryCount += 1
        queries.append("substring")
        onSubstringQuery?()
        return substringAnswer.map { NSAttributedString(string: $0) }
    }
    func length() -> Int { NSNotFound }
    func characterIndex(for point: NSPoint, tracking: IMKLocationToOffsetMappingMode,
                        inMarkedRange: UnsafeMutablePointer<ObjCBool>?) -> Int { NSNotFound }
    func attributes(forCharacterIndex index: Int,
                    lineHeightRectangle: UnsafeMutablePointer<NSRect>?) -> [AnyHashable: Any]? {
        queryCount += 1
        let callback = onCaretQuery
        onCaretQuery = nil
        callback?()
        lineHeightRectangle?.pointee = NSRect(x: 10, y: 20, width: 0, height: 18)
        return nil
    }
    func validAttributesForMarkedText() -> [Any]? {
        queryCount += 1
        queries.append("attributes")
        onAttributesQuery?()
        return attributeAnswer
    }
    func overrideKeyboard(withKeyboardNamed keyboard: String?) {
        keyboardOverrides.append(keyboard)
        onOverrideKeyboard?(keyboard)
    }
    func selectMode(_ mode: String?) {}
    func supportsUnicode() -> Bool { true }
    func bundleIdentifier() -> String? {
        let callback = onBundleQuery
        onBundleQuery = nil
        callback?()
        return appID
    }
    func windowLevel() -> CGWindowLevel { 0 }
    func supportsProperty(_ property: TSMDocumentPropertyTag) -> Bool { false }
    func uniqueClientIdentifierString() -> String? { "homi.tests.client" }
    func string(from range: NSRange, actualRange: NSRangePointer?) -> String? { nil }
    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect { .zero }
}

@Test("확정은 문서 위치를 지정하지 않고 기존 호환 range 로 보낸다")
func insertionDoesNotSpecifyDocumentPosition() {
    let proxy = TextProxy()
    Client(proxy: proxy).apply([.insert("한")])
    #expect(proxy.insertedRange == NSRange(location: NSNotFound, length: 0))
}

@Test("marked text 는 문서 위치를 지정하지 않고 UTF-16 끝에 caret 을 둔다")
func markedTextUsesUTF16Caret() {
    let proxy = TextProxy()
    Client(proxy: proxy).apply([.mark("한🙂")])
    #expect(proxy.markedReplacement?.location == NSNotFound)
    #expect(proxy.markedSelection == NSRange(location: 3, length: 0))
}

@Test("검증한 한자 재변환의 교체 범위는 그대로 client 에 보낸다")
func reconversionKeepsReplacementRange() {
    let proxy = TextProxy()
    let range = NSRange(location: 7, length: 2)
    Client(proxy: proxy).apply([.markCommitted("한자", range: range)])
    #expect(proxy.markedReplacement == range)
}

@Test("client trace: insert callback 은 다음 mark 계획과 이전 mark 반환을 구분한다")
func clientBatchIsPlannedBeforeInsert() throws {
    let proxy = TextProxy()
    let trace = ClientTrace(state: .init(composing: true, candidates: false))
    let client = Client(proxy: proxy, trace: trace)
    client.apply([.mark("한")])
    let old = try #require(trace.snapshot.lastMarkCallReturn)
    var observed: ClientTrace.Snapshot?
    proxy.onInsert = { observed = trace.snapshot }
    client.apply([.insert("한"), .mark("ㄱ")])
    let callback = try #require(observed)
    #expect(callback.frame?.kind == .insert)
    #expect(callback.localMarkPlan != old)
    #expect(callback.lastMarkCallReturn == old)
    #expect(trace.snapshot.lastMarkCallReturn == callback.localMarkPlan)
    #expect(proxy.text == "한")
    #expect(proxy.marked == "ㄱ")
    #expect(proxy.queryCount == 0)
}

@Test("client trace: mark 의 callback 은 호출 중과 정상 반환 뒤를 구분한다")
func clientMarkCallbackBeforeReturn() throws {
    let proxy = TextProxy()
    let trace = ClientTrace(state: .init(composing: true, candidates: false))
    let client = Client(proxy: proxy, trace: trace)
    client.apply([.mark("ㅎ")])
    let old = try #require(trace.snapshot.lastMarkCallReturn)
    var observed: ClientTrace.Snapshot?
    proxy.onMark = { observed = trace.snapshot }
    client.apply([.mark("하")])
    let callback = try #require(observed)
    #expect(callback.frame?.kind == .mark)
    #expect(callback.lastMarkCallAttempt == callback.localMarkPlan)
    #expect(callback.lastMarkCallReturn == old)
    #expect(trace.snapshot.lastMarkCallReturn == callback.localMarkPlan)
    #expect(trace.snapshot.frame == nil)
    #expect(proxy.queryCount == 0)
}

@Test("client trace: 문서 질의의 snapshot 은 client 에 추가로 묻지 않는다")
func clientQueryDoesNotQueryAgainForTrace() throws {
    let proxy = TextProxy()
    let trace = ClientTrace()
    let client = Client(proxy: proxy, trace: trace)
    var observed: ClientTrace.Snapshot?
    proxy.onSelectionQuery = { observed = trace.snapshot }
    #expect(client.selectedText() == nil)
    let callback = try #require(observed)
    #expect(callback.frame?.kind == .query)
    #expect(proxy.queryCount == 1)
    #expect(trace.snapshot.frame == nil)
}

private nonisolated final class ClientTestModes: ModeStore {
    var memory = ModeMemory(modes: ["homi.tests": .korean, "fallback": .korean])
    func withMemory<Result: Sendable>(_ operation: (inout ModeMemory) -> Result) -> Result { operation(&memory) }
    func save(_ snapshot: ModeMemory) {}
}

@Test("coordinator·Client: 실제 adapter 의 ID 질의 재진입도 늦은 ID 의 조합을 보존한다")
func coordinatorClientIdentityReentry() {
    let modes = ClientTestModes()
    let coordinator = InputCoordinator(modes: modes, profile: { _ in AppProfile(startsInEnglish: true) },
        fallbackApp: { "fallback" })
    let proxy = TextProxy()
    proxy.appID = nil
    let client = Client(proxy: proxy, trace: coordinator.driver.clientTrace, submission: coordinator.driver.submission)
    coordinator.keyDown(KeyEvent(keyCode: 5), client: client) // ㅎ
    proxy.appID = "homi.tests"
    var queried = false
    proxy.onBundleQuery = {
        queried = true
        let snapshot = coordinator.driver.clientTrace.snapshot
        #expect(snapshot.frame?.kind == .query)
        #expect(snapshot.eventID != nil)
        coordinator.driver.deactivate(apply: client.apply)
        _ = coordinator.activate()
    }
    coordinator.keyDown(KeyEvent(keyCode: 40), client: client) // ㅏ
    #expect(queried)
    #expect(proxy.text.isEmpty)
    #expect(proxy.marked == "하")
    #expect(proxy.markedReplacement?.location == NSNotFound)
    #expect(modes.memory.mode(for: "homi.tests") == .korean)
    #expect(proxy.queryCount == 0) // 일반 조합은 문서 위치를 묻지 않는다.
}

@Test("coordinator·Client: insert callback 뒤 다음 mark 를 같은 mode 와 range 규칙으로 반영한다")
func coordinatorClientInsertReentry() {
    let modes = ClientTestModes()
    let coordinator = InputCoordinator(modes: modes, profile: { _ in AppProfile(startsInEnglish: true) },
        fallbackApp: { "fallback" })
    let proxy = TextProxy()
    let client = Client(proxy: proxy, trace: coordinator.driver.clientTrace, submission: coordinator.driver.submission)
    coordinator.modifiersChanged(client: client, action: { _, _ in .toggle })
    for code: UInt16 in [5, 40, 1] { coordinator.keyDown(KeyEvent(keyCode: code), client: client) } // 한
    var reentered = false
    proxy.onInsert = {
        reentered = true
        #expect(coordinator.driver.clientTrace.snapshot.frame?.kind == .insert)
        coordinator.driver.deactivate(apply: client.apply)
        let activation = coordinator.activate()
        #expect(activation.resuming)
    }
    for code: UInt16 in [15, 40] { coordinator.keyDown(KeyEvent(keyCode: code), client: client) } // 가
    #expect(reentered)
    #expect(proxy.text == "한")
    #expect(proxy.marked == "가")
    #expect(proxy.insertedRange == NSRange(location: NSNotFound, length: 0))
    #expect(proxy.markedReplacement?.location == NSNotFound)
    #expect(modes.memory.mode(for: "homi.tests") == .korean)
    #expect(proxy.queryCount == 0)
}

@Test("coordinator·Client: 확정 callback 은 그때까지 보낸 mark 에만 적용한다", arguments: ["insert", "insertActivate", "mark"])
func coordinatorClientConfirmationScope(callback: String) {
    let coordinator = InputCoordinator(modes: ClientTestModes(), profile: { _ in AppProfile(startsInEnglish: true) }, fallbackApp: { "fallback" })
    let proxy = TextProxy()
    let driver = coordinator.driver
    let client = Client(proxy: proxy, trace: driver.clientTrace, submission: driver.submission)
    coordinator.modifiersChanged(client: client, action: { _, _ in .toggle })
    for code: UInt16 in [5, 40, 1] { coordinator.keyDown(KeyEvent(keyCode: code), client: client) }
    let confirmed = {
        driver.end(.alreadyCommittedByClient, apply: client.apply)
        if callback == "insertActivate" {
            let activation = coordinator.activate()
            #expect(activation.resuming)
        }
        if callback == "mark" {
            proxy.text += proxy.marked
            proxy.marked = ""
        }
    }
    if callback != "mark" { proxy.onInsert = confirmed }
    else { proxy.onMark = confirmed }
    coordinator.keyDown(KeyEvent(keyCode: 15), client: client)
    #expect(driver.composing == (callback != "mark" ? "ㄱ" : ""))
    #expect(proxy.marked == driver.composing)
    if callback != "mark" {
        for code: UInt16 in [46, 3] { coordinator.keyDown(KeyEvent(keyCode: code), client: client) }
    }
    driver.end(.commitToClient, apply: client.apply)
    #expect(proxy.text == (callback != "mark" ? "한글" : "한ㄱ"))
    #expect(proxy.marked.isEmpty)
    #expect(proxy.queryCount == 0)
}

@Test("선택 질의 중 새 입력이 오면 이후 질의와 응답을 버린다", arguments: ["selected", "substring"])
func selectedQueryCancellation(stage: String) throws {
    let proxy = TextProxy()
    proxy.selectionAnswer = NSRange(location: 4, length: 2)
    proxy.substringAnswer = "한자"
    var current = true
    if stage == "selected" { proxy.onSelectionQuery = { current = false } }
    else { proxy.onSubstringQuery = { current = false } }
    let result = try Client(proxy: proxy).selectedText(while: { current })
    #expect(result == nil)
    #expect(proxy.queries == (stage == "selected" ? ["selected"] : ["selected", "substring"]))
}

@Test("이전 글자 질의 중 새 입력이 오면 이후 질의와 응답을 버린다", arguments: ["attributes", "marked", "selected", "substring"])
func precedingQueryCancellation(stage: String) {
    let proxy = TextProxy()
    proxy.attributeAnswer = ["NSTextInputReplacementRangeAttributeName", "NSTextAlternatives"]
    proxy.selectionAnswer = NSRange(location: 5, length: 0)
    proxy.substringAnswer = "한자"
    var current = true
    let cancel = { current = false }
    switch stage {
    case "attributes": proxy.onAttributesQuery = cancel
    case "marked": proxy.onMarkedQuery = cancel
    case "selected": proxy.onSelectionQuery = cancel
    default: proxy.onSubstringQuery = cancel
    }
    let result = Client(proxy: proxy).textBefore(2, while: { current })
    let expected = ["attributes", "marked", "selected", "substring"]
    #expect(result == nil)
    #expect(proxy.queries == Array(expected.prefix(expected.firstIndex(of: stage)! + 1)))
}

@Test("문서 질의 정상 경로는 기존 질의 순서와 답을 보존한다")
func cancellableQueriesNormal() throws {
    let proxy = TextProxy()
    proxy.attributeAnswer = ["NSTextInputReplacementRangeAttributeName", "NSTextAlternatives"]
    proxy.selectionAnswer = NSRange(location: 5, length: 0)
    proxy.substringAnswer = "한자"
    let client = Client(proxy: proxy)
    let before = client.textBefore(2, while: { true })
    #expect(before?.text == "한자")
    #expect(before?.end == 5)
    #expect(proxy.queries == ["attributes", "marked", "selected", "substring"])
    proxy.queries = []
    proxy.selectionAnswer = NSRange(location: 3, length: 2)
    #expect(try client.selectedText(while: { true }) == "한자")
    #expect(proxy.queries == ["selected", "substring"])
}

@Test("이미 취소된 문서 질의는 client 를 호출하지 않는다")
func cancelledQueryDoesNotCallClient() throws {
    let proxy = TextProxy()
    let client = Client(proxy: proxy)
    #expect(try client.selectedText(while: { false }) == nil)
    #expect(client.textBefore(2, while: { false }) == nil)
    #expect(proxy.queryCount == 0)
}

@Test("조합 범위 앞의 질의는 선택을 묻지 않으며 기존 호출도 같은 답을 준다")
func precedingMarkedQueryNormal() {
    let proxy = TextProxy()
    proxy.attributeAnswer = ["NSTextInputReplacementRangeAttributeName", "NSTextAlternatives"]
    proxy.markedAnswer = NSRange(location: 5, length: 1)
    proxy.substringAnswer = "한자"
    let client = Client(proxy: proxy)
    let result = client.textBefore(2)
    #expect(result?.text == "한자")
    #expect(result?.end == 5)
    #expect(proxy.queries == ["attributes", "marked", "substring"])
}

private let clientBridgeDictionary = try! HanjaDictionary(contentsOf: URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appending(path: "Sources/homi/Bundle/Resources/hanja.txt"))

/// 실제 coordinator 와 adapter 의 질의에 재진입을 주입한다. 실제 OS 에서 일어났다는 뜻은 아니다.
private final class HanjaClientBridge {
    let driver = SessionDriver(hanja: clientBridgeDictionary)
    let proxy = TextProxy()
    let coordinator: InputCoordinator
    let client: Client
    let recording: InputRecording?

    init(recording: InputRecording? = nil) {
        self.recording = recording
        coordinator = InputCoordinator(driver: driver, modes: ClientTestModes(), profile: { _ in AppProfile() },
                                       fallbackApp: { "homi.tests" })
        client = Client(proxy: proxy, trace: driver.clientTrace, submission: driver.submission, recording: recording)
    }

    @discardableResult func key(_ code: UInt16, modifiers: Modifiers = []) -> Outcome {
        recording?.beginEvent(in: driver)
        let key = KeyEvent(keyCode: code, modifiers: modifiers)
        return coordinator.keyDown(key, client: client, before: { self.recording?.write("key", typed: "\(key)") })
    }
}

// WebKit 314517·314586과 Chromium의 두벌식 사례. app 이 넘겨받은 key 의 반영은 실제 AppKit 에서 따로 확인한다.
@Test("일상 조합은 문서 위치를 묻지 않고 음절만 한 번 확정해 Space·Return 을 넘긴다")
func ordinaryCompositionAndDelimiters() {
    let host = HanjaClientBridge()
    let proxy = host.proxy
    // client 가 교체를 지원해도 위치나 앞 글자에 기대지 않는다.
    proxy.attributeAnswer = textEngineAttributes
    proxy.selectionAnswer = NSRange(location: 0, length: 0)
    proxy.substringAnswer = "X"
    func compose(_ code: UInt16, _ expected: String) {
        let result = host.key(code)
        #expect(result.handled && !result.resend)
        #expect(proxy.marked == expected)
        #expect(proxy.markedReplacement?.location == NSNotFound)
    }
    func finish(_ code: UInt16, _ expected: String) {
        let result = host.key(code)
        #expect(!result.handled && !result.resend)
        #expect(proxy.marked.isEmpty && host.driver.composing.isEmpty)
        #expect(proxy.insertedRange?.location == NSNotFound)
        #expect(proxy.text == expected)
    }
    compose(12, "ㅂ")
    compose(31, "배")
    finish(KeyCode.returnKey, "배")
    compose(17, "ㅅ")
    compose(32, "셔")
    compose(14, "셛")
    compose(KeyCode.delete, "셔")
    compose(14, "셛")
    finish(KeyCode.space, "배셛")
    compose(5, "ㅎ")
    compose(40, "하")
    compose(1, "한")
    finish(KeyCode.space, "배셛한")
    #expect(proxy.queryCount == 0)
}

@Test("한자 선택은 NFC 기준 40단위, 원문 질의는 최대 120단위까지만 허용한다")
func selectedTextLimit() throws {
    let proxy = TextProxy()
    let client = Client(proxy: proxy)
    for text in [String(repeating: "한", count: 40), String(repeating: "한", count: 40).decomposedStringWithCanonicalMapping] {
        proxy.selectionAnswer = NSRange(location: 1, length: text.utf16.count)
        proxy.substringAnswer = text
        let answer = try client.selectedText(while: { true })
        #expect(answer?.utf16.elementsEqual(text.utf16) == true)
    }
    for text in [String(repeating: "한", count: 41), String(repeating: "a", count: 41), String(repeating: "a", count: 120)] {
        proxy.selectionAnswer = NSRange(location: 1, length: text.utf16.count)
        proxy.substringAnswer = text
        #expect(try client.selectedText(while: { true }) == nil)
    }
    proxy.queries = []
    proxy.selectionAnswer = NSRange(location: 1, length: 121)
    #expect(try client.selectedText(while: { true }) == nil)
    #expect(proxy.queries == ["selected"])
}

@Test("사전의 긴 단어도 NFC·NFD 모두 후보를 열고 ESC 는 원문의 UTF-16 을 지킨다", arguments: [false, true])
func longHanjaSelection(decomposed: Bool) {
    let word = "청룡기쟁탈전국고등학교야구선수권대회"
    let selected = decomposed ? word.decomposedStringWithCanonicalMapping : word
    let host = HanjaClientBridge()
    host.proxy.selectionAnswer = NSRange(location: 1, length: selected.utf16.count)
    host.proxy.substringAnswer = selected
    let result = host.key(KeyCode.returnKey, modifiers: .option)
    #expect(result.handled && host.driver.hasCandidates)
    #expect(host.proxy.marked.utf16.elementsEqual(selected.utf16))
    #expect(host.proxy.markedSelection == NSRange(location: selected.utf16.count, length: 0))
    #expect(host.proxy.markedReplacement?.location == NSNotFound)
    host.key(KeyCode.escape)
    #expect(host.proxy.text.utf16.elementsEqual(selected.utf16))
}

@Test("coordinator·Client: 선택 범위 질의 중 새 key 는 옛 선택과 후보를 버린다", arguments: [false, true])
func coordinatorClientSelectedQueryInterrupted(modifier: Bool) {
    let host = HanjaClientBridge()
    host.proxy.selectionAnswer = NSRange(location: 2, length: 2)
    host.proxy.substringAnswer = "한자"
    var called = false
    host.proxy.onSelectionQuery = {
        called = true
        #expect(!host.driver.isMutatingSession)
        host.key(5) // ㅎ
    }
    if modifier {
        host.coordinator.modifiersChanged(client: host.client, action: { _, _ in .hanja })
    } else {
        let outcome = host.key(KeyCode.returnKey, modifiers: .option)
        #expect(outcome.handled)
    }
    #expect(called)
    #expect(host.proxy.queries == ["selected"])
    #expect(host.driver.composing == "ㅎ")
    #expect(host.proxy.marked == "ㅎ")
    #expect(!host.driver.hasCandidates)
}

@Test("coordinator·Client: 이전 글자 질의 중 새 key 는 옛 질의를 중단한다", arguments: ["attributes", "marked"])
func coordinatorClientPrecedingQueryInterrupted(stage: String) {
    let host = HanjaClientBridge()
    for code: UInt16 in [5, 40, 1, 15, 40] { host.key(code) } // 한가
    #expect(host.proxy.text == "한" && host.proxy.marked == "가")
    host.proxy.attributeAnswer = ["NSTextInputReplacementRangeAttributeName", "NSTextAlternatives"]
    host.proxy.markedAnswer = NSRange(location: 1, length: 1)
    host.proxy.substringAnswer = "한"
    var called = false
    let nested = {
        called = true
        #expect(!host.driver.isMutatingSession)
        host.key(1) // 간
    }
    if stage == "attributes" { host.proxy.onAttributesQuery = nested }
    else { host.proxy.onMarkedQuery = nested }
    let outcome = host.key(KeyCode.returnKey, modifiers: .option)
    #expect(outcome.handled)
    #expect(called)
    #expect(host.proxy.queries == (stage == "attributes" ? ["attributes"] : ["attributes", "marked"]))
    #expect(host.proxy.text == "한" && host.proxy.marked == "간")
    #expect(host.driver.composing == "간")
    #expect(!host.driver.hasCandidates)
}

private let textEngineAttributes: [Any] = ["NSTextInputReplacementRangeAttributeName", "NSTextAlternatives"]

@Test("marked 시작 위치: text engine 이고 marked text 가 있을 때만 답한다")
func markedStartAnswersForTextEngine() {
    let proxy = TextProxy()
    proxy.attributeAnswer = textEngineAttributes
    proxy.markedAnswer = NSRange(location: 4, length: 1)
    #expect(Client(proxy: proxy).markedStart(while: { true }) == 4)
    #expect(proxy.queries == ["attributes", "marked"])
}

@Test("marked 시작 위치: text engine 이 아니거나 marked text 가 없으면 nil — 아니면 위치를 묻지도 않는다",
    arguments: ["webKit", "noMark", "emptyMark"])
func markedStartNegative(scenario: String) {
    let proxy = TextProxy()
    proxy.attributeAnswer = scenario == "webKit" ? ["NSTextInputReplacementRangeAttributeName"] : textEngineAttributes
    switch scenario {
    case "noMark": proxy.markedAnswer = NSRange(location: NSNotFound, length: 0)
    case "emptyMark": proxy.markedAnswer = NSRange(location: 3, length: 0)
    default: proxy.markedAnswer = NSRange(location: 3, length: 1)
    }
    #expect(Client(proxy: proxy).markedStart(while: { true }) == nil)
    #expect(proxy.queries == (scenario == "webKit" ? ["attributes"] : ["attributes", "marked"]))
}

@Test("marked 시작 위치: 질의 중 새 입력이 오면 이후 질의와 응답을 버린다", arguments: ["attributes", "marked"])
func markedStartCancellation(stage: String) {
    let proxy = TextProxy()
    proxy.attributeAnswer = textEngineAttributes
    proxy.markedAnswer = NSRange(location: 4, length: 1)
    var current = true
    if stage == "attributes" { proxy.onAttributesQuery = { current = false } }
    else { proxy.onMarkedQuery = { current = false } }
    #expect(Client(proxy: proxy).markedStart(while: { current }) == nil)
    #expect(proxy.queries == (stage == "attributes" ? ["attributes"] : ["attributes", "marked"]))
}

@Test("함께 넣기: 위치 없이 두 음절을 넣은 뒤 현재 음절만 그 자리에 mark 한다")
func joinedInsertCalls() {
    let proxy = TextProxy()
    Client(proxy: proxy).apply([.insert("최효"), .markCommitted("효", range: NSRange(location: 1, length: 1))])
    #expect(proxy.insertedRange == NSRange(location: NSNotFound, length: 0))
    #expect(proxy.text == "최효" && proxy.marked == "효")
    #expect(proxy.markedReplacement == NSRange(location: 1, length: 1))
    #expect(proxy.markedSelection == NSRange(location: 1, length: 0))
}

@Test("선택한 글자 질의 중 focus가 바뀐 뒤 옛 선택을 새 입력칸에 쓰지 않는다", arguments: ["commit", "deactivate", "source", "confirmed"])
func hanjaSelectionInvalidatedByFocusChange(ending: String) {
    let host = HanjaClientBridge()
    host.proxy.selectionAnswer = NSRange(location: 0, length: 1)
    host.proxy.substringAnswer = "한"
    var secondField = false
    host.proxy.onSubstringQuery = {
        switch ending {
        case "commit": host.driver.end(.commitToClient, apply: host.client.apply)
        case "deactivate": host.driver.deactivate(apply: host.client.apply)
        case "source": host.driver.sourceChanged(selected: false, apply: host.client.apply)
        default: host.driver.end(.alreadyCommittedByClient, apply: host.client.apply)
        }
        secondField = true
        host.proxy.selectionAnswer = NSRange(location: 0, length: 0)
        host.proxy.text = ""
    }
    let outcome = host.key(KeyCode.returnKey, modifiers: .option)
    #expect(secondField)
    #expect(outcome.handled)
    #expect(host.proxy.text.isEmpty && host.proxy.marked.isEmpty)
    #expect(!host.driver.hasCandidates)
}

@Test("한자 또는 취소 뒤 Mail 위치를 실제 Client와 확인", arguments: ["가가", "가나"])
func clientMailHanjaMarkedRange(word: String) {
    let driver = SessionDriver(hanja: clientBridgeDictionary)
    let proxy = TextProxy()
    let coordinator = InputCoordinator(driver: driver, modes: ClientTestModes(), profile: { _ in AppRules.profile(for: "com.apple.mail") }, fallbackApp: { "homi.tests" })
    let client = Client(proxy: proxy, trace: driver.clientTrace, submission: driver.submission)
    proxy.attributeAnswer = textEngineAttributes
    proxy.markedAnswer = NSRange(location: 0, length: 1)
    for code: UInt16 in [15, 40, word == "가가" ? 15 : 1, 40] { coordinator.keyDown(KeyEvent(keyCode: code), client: client) }
    #expect(proxy.markedReplacement == NSRange(location: 1, length: 1))
    proxy.markedAnswer = NSRange(location: 2, length: 1)
    proxy.substringAnswer = word == "가가" ? "가" : "나"
    coordinator.keyDown(KeyEvent(keyCode: KeyCode.returnKey, modifiers: .option), client: client)
    if word == "가가" {
        #expect(proxy.markedReplacement != NSRange(location: 1, length: 2))
    } else {
        coordinator.keyDown(KeyEvent(keyCode: KeyCode.escape), client: client)
        for code: UInt16 in [14, 40] { coordinator.keyDown(KeyEvent(keyCode: code), client: client) }
        #expect(proxy.markedReplacement == NSRange(location: 2, length: 1))
    }
}

@Test("한자 질의는 요청한 범위와 다른 UTF-16 길이의 응답을 쓰지 않는다", arguments: ["한", "한자".decomposedStringWithCanonicalMapping])
func rejectsPartialClientText(answer: String) {
    let proxy = TextProxy()
    proxy.selectionAnswer = NSRange(location: 0, length: 2)
    proxy.attributeAnswer = textEngineAttributes
    proxy.substringAnswer = answer
    let client = Client(proxy: proxy)
    #expect(client.selectedText() == nil)
    proxy.markedAnswer = NSRange(location: 2, length: 1)
    #expect(client.textBefore(2) == nil)
}

/// 실제 보안 입력을 바꾸지 않고 controller 마다 별도 memory 에서 검사한다.
private final class RecordingFixture {
    var secure = false
    var observed = false
    private var buffer = Recorder(capacity: 80)
    var lines: [String] { buffer.entries.map(\.event) }
    lazy var recording = InputRecording(secure: { [unowned self] in self.secure },
        append: { [unowned self] in self.buffer.record($0) }, onSecure: { [unowned self] in self.observed = true })
    lazy var host = HanjaClientBridge(recording: recording)
}

@Test("보안 입력이 끝나도 같은 조합·도깨비불·한자에서 나온 글자는 memory 에 남지 않는다",
    arguments: ["space", "commit", "carry", "cancel", "confirm", "recent"])
func recordingProtectsDerivedText(ending: String) {
    let fixture = RecordingFixture()
    let host = fixture.host
    fixture.secure = true
    if ["cancel", "confirm", "recent"].contains(ending) {
        for code: UInt16 in [5, 40, 1, 13, 40] { host.key(code) } // 한자
        if ending == "recent" {
            host.key(KeyCode.delete)
            host.key(KeyCode.delete)
            #expect(host.driver.composing.isEmpty)
            host.proxy.selectionAnswer = NSRange(location: 1, length: 0)
        } else {
            host.proxy.markedAnswer = NSRange(location: 1, length: 1)
        }
        host.proxy.attributeAnswer = textEngineAttributes
        host.proxy.substringAnswer = "한"
        fixture.secure = false
        host.key(KeyCode.returnKey, modifiers: .option)
        #expect(host.driver.hasCandidates)
        host.key(KeyCode.down)
        #expect(fixture.lines.filter { $0 == "  candidates (secure input)" }.count == 2)
        host.key(ending == "confirm" ? KeyCode.returnKey : KeyCode.escape)
        #expect(!host.driver.hasCandidates)
        if host.driver.hasRecordingContext { host.key(KeyCode.space) }
    } else {
        host.key(15)
        host.key(40)
        if ending == "carry" { host.key(1) } // 간
        fixture.secure = false
        if ending == "carry" { host.key(40) } // 가나
        if ending == "commit" { host.driver.end(.commitToClient, apply: host.client.apply) }
        else { host.key(KeyCode.space) }
        #expect(host.proxy.text == (ending == "carry" ? "가나" : "가"))
    }
    #expect(fixture.lines.contains("  insert (secure input)"))
    #expect(fixture.lines.allSatisfy { $0.hasSuffix("(secure input)") })
    host.key(15)
    #expect(fixture.lines.last == "  mark \"ㄱ\"")
}

@Test("입력 진입과 줄 생성 사이 보안 입력이 어느 쪽으로 바뀌어도 내용은 남지 않는다", arguments: [false, true])
func recordingSamplesBothBoundaries(initial: Bool) {
    let fixture = RecordingFixture()
    fixture.secure = initial
    fixture.host.proxy.onBundleQuery = { fixture.secure = !initial }
    fixture.host.key(15)
    fixture.secure = false
    fixture.host.key(40)
    fixture.host.key(KeyCode.space)
    #expect(fixture.host.proxy.text == "가")
    #expect(fixture.observed)
    #expect(fixture.lines.first == "key (secure input)")
    #expect(fixture.lines.allSatisfy { $0.hasSuffix("(secure input)") })
}

@Test("중첩 event 는 외부 입력의 보호를 풀지 않는다. 독립된 controller 의 기록은 유지한다")
func recordingIsLocalAndLazy() {
    let fixture = RecordingFixture(), other = RecordingFixture()
    let driver = fixture.host.driver
    fixture.secure = true
    fixture.recording.beginEvent(in: driver)
    #expect(fixture.observed)
    fixture.secure = false
    var rendered = false
    func sensitive() -> String { rendered = true; return "kc=54" }
    driver.withEvent {
        fixture.recording.beginEvent(in: driver)
        fixture.recording.write("modifier", typed: sensitive())
        other.host.key(15)
    }
    #expect(!rendered)
    #expect(fixture.lines == ["modifier (secure input)"])
    #expect(other.lines.last == "  mark \"ㄱ\"")
    fixture.host.key(15)
    #expect(fixture.lines.last == "  mark \"ㄱ\"")
}

@Test("선택은 있는데 응답이 불완전하면 ⌥↩ 로 원문을 바꾸거나 key 를 app 에 넘기지 않는다",
    arguments: [2, 46], [nil, "한", "한자".decomposedStringWithCanonicalMapping] as [String?])
func inconsistentSelectionPreservesOriginal(length: Int, answer: String?) {
    let host = HanjaClientBridge()
    host.proxy.selectionAnswer = NSRange(location: 1, length: length)
    host.proxy.substringAnswer = answer
    let result = host.key(KeyCode.returnKey, modifiers: .option)
    #expect(result.handled && result.actions.isEmpty)
    #expect(!host.driver.hasCandidates)
    #expect(host.proxy.queries == ["selected", "substring"])
}

@Test("보안 입력에서 누른 수식키는 보안 입력 밖에서 떼어도 누른 key 가 남지 않는다")
func recordingProtectedModifierRelease() {
    let fixture = RecordingFixture()
    let driver = fixture.host.driver
    fixture.secure = true
    fixture.recording.beginEvent(in: driver)
    fixture.secure = false
    fixture.recording.beginEvent(in: driver, continuingModifier: true)
    fixture.recording.write("modifier", typed: "kc=54 → toggle")
    #expect(fixture.lines == ["modifier (secure input)"])
    fixture.host.key(15)
    #expect(fixture.lines.last == "  mark \"ㄱ\"")
}
