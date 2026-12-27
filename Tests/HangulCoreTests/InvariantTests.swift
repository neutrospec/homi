import Foundation
import Testing

@testable import HangulCore

/// Unicode 표준 분해와 별도 두벌식 표로 조합 한 칸에 들어갈 수 있는 모든 key 열을 만든다.
/// 제품의 초·중·종성 순서, 겹자모 결합표, 완성형 계산식은 쓰지 않는다.
private func syllablesByKeys() -> [String: String] {
    let initial = "rRseEfaqQtTdwWczxvg".map(String.init)
    let medial = ["k", "o", "i", "O", "j", "p", "u", "P", "h", "hk", "ho", "hl", "y", "n", "nj", "np", "nl", "b", "m", "ml", "l"]
    let final = ["", "r", "R", "rt", "s", "sw", "sg", "e", "f", "fr", "fa", "fq", "ft", "fx", "fv",
                 "fg", "a", "q", "qt", "t", "T", "d", "w", "c", "z", "x", "v", "g"]
    var table = ["": ""]
    for (keys, text) in zip(initial, "ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ") { table[keys] = String(text) }
    for (keys, text) in zip(medial, "ㅏㅐㅑㅒㅓㅔㅕㅖㅗㅘㅙㅚㅛㅜㅝㅞㅟㅠㅡㅢㅣ") { table[keys] = String(text) }
    for code in 0xAC00...0xD7A3 {
        let syllable = String(Unicode.Scalar(code)!)
        let parts = syllable.decomposedStringWithCanonicalMapping.unicodeScalars.map { Int($0.value) }
        let keys = initial[parts[0] - 0x1100] + medial[parts[1] - 0x1161]
        let tail = parts.count == 3 ? final[parts[2] - 0x11A7] : ""
        table[keys + tail] = syllable
    }
    return table
}

@Test("두벌식의 모든 조합에서 다음 자모 33개·Backspace·반복 확정을 대조한다")
func exhaustiveDubeolsik() throws {
    let table = syllablesByKeys()
    let keys = table.keys.filter { $0.count == 1 }.sorted().map { ($0, qwertyJamo($0.first!)) }
    try #require(table.count == 11_213 && keys.count == 33)

    for prefix in table.keys.sorted() {
        let text = table[prefix]!
        let hasFinal = text.decomposedStringWithCanonicalMapping.unicodeScalars.count == 3
        var original = Composer()
        for key in prefix {
            guard original.type(qwertyJamo(key)).isEmpty else {
                Issue.record("음절 안에서 확정됨 — \(prefix)")
                return
            }
        }
        var copy = original
        guard copy.flush().utf16.elementsEqual(text.utf16), copy.flush().isEmpty else {
            Issue.record("확정 결과가 다름 — \(prefix), 기대한 글자 \(text)")
            return
        }
        for (key, jamo) in keys {
            let expected: (String, String)
            if let joined = table[prefix + key] {
                expected = ("", joined)
            } else if hasFinal, let moved = table[String(prefix.suffix(1)) + key] {
                // 받침의 마지막 자음과 새 모음으로 다음 음절이 된다.
                expected = (table[String(prefix.dropLast())]!, moved)
            } else {
                expected = (text, table[key]!)
            }
            var next = original
            let committed = next.type(jamo)
            let composing = next.composing
            guard committed.utf16.elementsEqual(expected.0.utf16), composing.utf16.elementsEqual(expected.1.utf16) else {
                Issue.record("\(prefix) + \(key) → \(committed)｜\(composing), 기대한 결과 \(expected.0)｜\(expected.1)")
                return
            }
        }
        var remaining = prefix
        while !remaining.isEmpty {
            remaining.removeLast()
            guard original.backspace(), original.composing.utf16.elementsEqual(table[remaining]!.utf16) else {
                Issue.record("\(prefix)에서 Backspace 뒤 \(remaining)이 남아야 한다")
                return
            }
        }
        guard !original.backspace() else {
            Issue.record("빈 조합에서 Backspace 가 처리됨 — \(prefix)")
            return
        }
    }
}

/// seed 가 같으면 늘 같은 수열 — 실패를 다시 볼 수 있어야 한다.
struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// 조합 결과로 나올 수 있는 문자: 완성형 음절과 호환 자모뿐.
func isHangul(_ scalar: Unicode.Scalar) -> Bool {
    (0xAC00...0xD7A3).contains(scalar.value) || (0x3131...0x3163).contains(scalar.value)
}

@Test("아무렇게나 쳐도 규칙이 지켜진다", arguments: 0..<200 as Range<UInt64>)
func randomTyping(seed: UInt64) {
    var random = SplitMix64(state: seed)
    let keys = Dubeolsik.keyCodes.flatMap { code in
        [false, true].compactMap { Dubeolsik.jamo(keyCode: code, shift: $0) }
    }
    var composer = Composer()
    var committed = ""
    for _ in 0..<60 {
        if Int.random(in: 0..<8, using: &random) == 0 {
            if !composer.backspace() { committed = String(committed.dropLast()) }
        } else {
            committed += composer.type(keys.randomElement(using: &random)!)
        }
        // 조합 중인 것은 많아야 한 글자다.
        #expect(composer.composing.count <= 1)
        #expect(composer.composing.unicodeScalars.allSatisfy(isHangul))
    }
    committed += composer.flush()
    #expect(committed.unicodeScalars.allSatisfy(isHangul))
    #expect(composer.composing.isEmpty)
}

@Test("친 key 를 모두 Backspace 하면 조합이 빈다 — 확정이 없었다면", arguments: [
    "ㄷㅏㄹㄱ", "ㄱㅜㅔ", "ㅗㅏ", "ㄱㅏㅆ", "ㅂㅓㄹㅂ",
])
func backspaceUndoesEverything(keys: String) {
    var composer = Composer()
    for key in keys {
        let committed = composer.type(Jamo(key)!)
        #expect(committed.isEmpty)
    }
    for _ in keys {
        let undone = composer.backspace()
        #expect(undone)
    }
    #expect(composer.composing.isEmpty)
    let undoneMore = composer.backspace()
    #expect(!undoneMore)
}
