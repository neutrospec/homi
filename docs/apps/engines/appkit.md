# AppKit `NSTextView` — 기준

macOS 의 text 엔진이다. `NSTextInputClient` 의 기준 구현이라 다른 엔진을 볼 때 비교 기준이 된다.

| | |
|---|---|
| app | TextEdit, Telegram(입력칸), probe (`tools/probe`) |
| 확인한 환경 | macOS 27.0 (26A428) · 2026-09-25 |

## 특징

- **입력기에 알리는 marked text attribute** (`validAttributesForMarkedText`):
  `NSFont` `NSUnderline` `NSColor` `NSBackgroundColor` `NSUnderlineColor` `NSMarkedClauseSegment` `NSLanguage`
  `NSTextInputReplacementRangeAttributeName` `NSGlyphInfo` `NSTextAlternatives` `NSTextInsertionUndoable` `NSAttachment`
  (field editor 는 `NSGlyphInfo`·`NSAttachment` 가 빠진다).
  `macOS 27.0 · 2026-09-25 · 실험` ✅
- **교체 범위(`replacementRange`)를 문서 위치 그대로 받는다** — 확정한 글자를 marked text 로 되돌려 바꾸는 Apple 방식 한자가 맞게 된다.
  `TextEdit 1.21, Telegram 12.9 · 2026-09-25 · 주인` ✅
- **입력기가 보낸 marked text 안의 선택 `{글자 수, 0}` 이 app 에는 `{0, 글자 수}` 로 왔다** — IMK 가 중간에서 바꾼 것으로 보인다. 화면에 드러난 문제는 없다.
  `macOS 27.0 · 2026-09-25 · probe run 3` 🔶
- **Apple 두벌식으로 probe 의 NSTextView 에 입력할 때** marked text 없이 확정한 뒤 `insertText(replacementRange:)` 로 바꿔치기했다 (결정 5).
  `macOS 27.0 · 2026-09-25 · probe run 1` ✅
- **조합 중인 글자가 있는 채로 app 의 code 가 `NSTextField` 의 값을 바꾸면(`setStringValue:`·`setAttributedStringValue:`) AppKit 이 먼저 조합을 푼다.**
  field editor 의 `unmarkText` 가 조합 중이던 글자를 보통 글자로 다시 넣으며 `controlTextDidChange` 를 내고, 그 뒤에야 `discardMarkedText` 로 입력기에 알린다.
  값을 읽는 `stringValue` 와 `moveToEndOfLine:` 은 조합을 풀지 않는다. 입력기가 듣기 전의 알림이라 입력기 쪽에서 막을 수 없다 ([Calendar](../calendar.md)).
  `macOS 27.2.1 · 2026-11-23 · 실험` ✅ — 창·IMK 없이 `setMarkedText` 로 만든 조합의 모델이다 (`build/calendar-title-20261123/model.swift`).

## 분해형 한글 선택과 한자 (2026-12-27)

macOS 27.3.1 (26C91), `local.hangul.probe` 의 두 `NSTextView` 에 합성 key 를 직접 전달했다. 실제 IMK 와 설치본을 거쳤다.
검사 창 이외에 key 를 보내거나 system input source 를 바꾸지 않았다. 로컬 `build/review-20261227/smoke/` 의 `main.swift`, `before5.log`, `after*.log` 가 근거다.

- **기존 설치본** (`4AE30F64…`)에서 `X한자Z` 의 분해형 한글 5 UTF-16 단위를 선택하고 ⌥↩ 를 누르면 줄바꿈 한 글자가 선택을 대체했다. ✅
- **교정본** (`54F9FBE0…`)에서 같은 선택을 mark 한 범위는 `{1,5}` 였다. Esc 뒤 처음의 UTF-16 단위가 전부 같고, 다시 선택해 ⌥↩ → 1 뒤에는 `X漢字Z` 였다. ✅
- 교체 직후 첫 창은 첫 세 key 뒤에도 문서 길이가 0이었다. **BLOCKED** 로 남긴다. 첫 process 가 시작되는 때였고, 원인과 물리 key 의 영향은 미확인이다.
  다음 창 4개에서 각 9항목이 통과했다. `한글` 조합과 Backspace, 칸을 옮겨 앞 칸에는 확정한 `한글` 과 새 칸에는 조합 중인 `한` 만 남는지,
  ⌥↩ → ↓ → Enter 결과가 `漢` 인지도 확인했다. 새 process 의 첫 통과에서 두 입력칸의 controller ID 는 각각 /2, /3 이었다.
  이 검사는 후보 창이 실제로 그려진 시점이나 다른 app 의 controller 교체 시점을 측정하지 않는다.
- 추가 대조에서 remap 뒤의 오른쪽 Control press·release 를 자기 context 에 전달했다. 영문 전환 직후 첫 key 는 `g`, 다시 한글 전환 후에는
  첫 자음부터 조합되어 `g한` 이 됐다. 직접 실행 두 번은 context 준비 단계에서 중단했고, `open` 으로 띄운 창에서 위 9항목과 전환 2항목이 모두 통과했다
  (`roundtrip3.log`). 물리 Caps Lock 이나 wake 뒤 HID 복원을 실측한 결과는 아니다.

## Apple 두벌식 사례를 homi 로 대조 (2026-12-27)

macOS 27.3.1 (26C91), 설치본 `54F9FBE0…`, 두 NSTextView 를 가진 별도 probe 에서 실제 IMK 를 거쳤다.
이전 검사와 마찬가지로 합성 key 를 자기 창에만 직접 전달했다. 근거는 로컬 `build/apple-korean-20261227/` 의 `main.swift`, `ordinary.log`, `live2.log` 다.

- `🙂X끝` 의 X 를 선택한 뒤 `ㅂ → 배` 가 {2,1}에서 조합되고 Return 은 개행 하나를 넣었다. `셛 → 셔 → 셛` (Backspace·ㄷ) 뒤 공백, `한` 뒤 공백도 각각 하나였다.
  다음 칸에서 다시 `배` 와 Return 을 입력한 뒤 첫 칸은 `🙂배\n셛 한 끝`, 둘째 칸은 `배\n` 이었다. ✅
- **이 설치본에서는 긴 분해형 한글 선택이 지워졌다.** 사전에 있는 `청룡기쟁탈전국고등학교야구선수권대회` 를 X 와 Z 사이에서 선택했다.
  NFC 18단위에서는 ⌥↩ 뒤 mark, Esc 뒤 원문이 남았다. NFD 46단위에서는 ⌥↩ 뒤 줄바꿈 하나가 원문을 대체했다. 두 번 확인했다. ✅
  앞선 짧은 `한자` 검사로는 [길이 제한 문제](../../lessons.md#분해형-한글의-길이와-한자-변환-2026-12-27)를 확인할 수 없었다.
- 두 실행 모두 stderr 에 `IMKCFRunLoopWakeUpReliable` 오류가 한 번 기록됐다. 긴 선택의 길이 제한은 IMK 없는 별도 사본의 `longHanjaSelection` 에서도 재현했다.

## 긴 한글 선택과 한자 (2026-12-27)

macOS 27.3.1 (26C91), 로컬 `build/long-selection-20261227/`. 조합 중 원문은 UTF-16 단위로 비교하고 앞의 `🙂X` 와 뒤의 `Z끝` 을 함께 확인했다.

- **교체 전** (`54F9FBE0…`) — 두 입력칸 probe 의 실제 IMK 경로에서 위 사전 단어의 NFD 선택이 다시 줄바꿈으로 바뀌었다.
  사전에 없는 `한` 40음절의 NFD 선택도 보존되지 않았다. NFC 단어와 분해형 `한자` 는 정상이다 (`installed-before.log`).
- **수정한 Client 와 NSTextView 직접 연결** — 같은 제품 소스를 별도 process 에서 실행했다. 완성형·분해형·두 표기의 혼합 모두
  ⌥↩ 뒤 원문 전체가 mark 됐고 Esc 뒤 원문을 보존했다. 다시 선택해 ⌥↩ → 1 로 사전 첫 후보만 들어갔다.
  이 검사는 설치본과 IMK 통신을 거치지 않는다 (`local-view.log`, 별도 사본의 `appKitHanjaSelection`).
- **2026-12-28 교체 직후** (`294CF7B7…`) — **BLOCKED**. 잠금 화면에서 ABC 와 보안 입력 켜짐을 확인해 probe 를 시작하지 않았다.
- **2026-12-29 잠금 해제 뒤 실제 IMK** — 실행 중인 homi (PID 87271)의 executable 과 설치본(`294CF7B7…`)의 inode 가 일치했다.
  호미가 선택되고 보안 입력이 꺼진 상태에서 교체 전과 같은 probe 의 두 NSTextView 에만 합성 key 를 보냈다.
  두 번 모두 22개 검사가 통과했다. NFD 를 먼저 시도하고 혼합형을 추가한 세 번째 실행도 26개가 통과했다. ✅
  - 위 단어의 완성형·분해형·혼합형(UTF-16 18·46·44단위) 각각 ⌥↩ 가 선택 전체를 mark 했다. Esc 뒤 원문이 정확히 일치했고
    다시 선택해 ⌥↩ → 1 을 누르면 첫 후보가 들어갔다. 앞뒤 글자와 다른 입력칸은 그대로였다.
  - 후보가 없는 분해형 `한` 40음절(120단위)도 보존됐다. 짧은 분해형 `한자` 변환과 이후 일반 조합, Backspace·공백·Return·입력칸 이동도 통과했다.
  - 로컬 `build/long-selection-20261229/` 의 `after1.log`, `after2.log`, `mixed.log` 에 결과가 있다.
    각 실행의 stderr 에 이전과 같은 `IMKCFRunLoopWakeUpReliable` 오류가 한 번씩 남았다. 후보 창의 그림이나 물리 keyboard 입력은 검사하지 않았다.

## homi 의 우회

- 없다. 이 엔진이 기준이다.
- Apple 방식 한자는 client 가 이 엔진 수준(교체 범위 + `NSTextAlternatives`)을 알릴 때만 쓴다 (`Client.replacesLikeTextView`, `c884edd`).

## 확인하는 법

- `validAttributesForMarkedText` 목록 — Apple 방식 한자의 판별이 여기에 기댄다.
  `swift` script 로 `NSTextView` 를 만들어 `validAttributesForMarkedText()` 를 출력해 본다.
- TextEdit 에서 `나는한자` + ⌥↩ → `한자` 에만 밑줄 → 漢字.

## 기록

### source ID 판정 교정본의 probe 확인 (2026-11-01)

macOS **27.2 (26B123)**, `local.hangul.probe` 0, homi **09:18 설치본**에서 주인이 실제 keyboard로
`한` → Caps Lock → 영문 `a` → Caps Lock → `가`, 다른 app에 ⌘Tab 왕복 후 `나`를 입력해 **`한a가나`**가 정상이라고 확인했다.
근거는 주인 보고이며, 보조 기록은 `build/fade-source-20261101/probe.log`다.
대표 AppKit의 기본 조합·내부 한/영 전환·app 복귀 확인이며, TIS 조회 실패·유사 ID나 과거 source 누락 증상을 재현한 검사는 아니다.

### ID 질의·모드 표시 교정본의 probe 확인 (2026-11-01)

macOS **27.2 (26B123)**, `local.hangul.probe` 0, homi **09:02 설치본**에서 주인이 실제 keyboard로
`한글` → Backspace → `ㄹ` 복원 → Caps Lock → 영문 `a` → Caps Lock → `가`, 다른 app에 ⌘Tab 왕복 후 `나`를 정상 확인했다.
최종 **`한글a가나`**는 probe screenshot에서도 확인했고 한/A 말풍선도 정상이라고 보고했다.
근거는 주인 보고·probe screenshot이며, 보조 기록은 `build/explicit-review-20261101/probe.log`다.
이는 대표 AppKit의 기본 입력·표시 확인이며, ID 질의 재진입·Task 역순 실행·진행 중 fade나 과거 Telegram 증상 해결을 재현한 검사는 아니다.

### 중첩 key 관측본의 probe 확인 (2026-11-01)

macOS 27.2 (`26B123`), `local.hangul.probe` 0, homi 07:53 설치본에서 주인이 실제 keyboard로
`한글` → Backspace → `ㄹ` 복원 → Caps Lock → 영문 `a` → Caps Lock → `가`를 입력해 정상 보고했다.
probe log에는 Enter로 나눈 두 번의 같은 입력 순서가 있고, AX에서도 두 줄의 `한글a가`를 확인했다.
근거는 `build/key-reentry-20261101/probe.log`. 기본 조합·편집·전환의 대표 검사이며,
[중첩 관측](../../macos-input.md#client-호출-단계의-관측)의 조건이 실제로 발생하거나 기존 반례가 해결됐다는 뜻은 아니다.

### activation 경계 추출본의 probe 확인 (2026-11-01)

macOS 27.2 (`26B123`), `local.hangul.probe` 0, homi 07:42 설치본에서 주인이 실제 keyboard로
`한` 조합 → ⌘Tab 다른 app 왕복 → `글` → Caps Lock → 영문 `a` → Caps Lock → `가` → 마침표를 수행해 정상 보고했다.
최종 `한글a가.`는 AX로도 확인했다. 근거는 `build/activation-boundary-20261101/probe.log`다.
대표 AppKit의 app 복귀·기본 조합·내부 한/영 전환·문장부호 검사이며, fake로 주입한 nested layout 호출의 실제 발생을 확인한 것은 아니다.
제품 경계 검증과 중복 억제를 보류한 판단은 [안정성 검토](../../stability-review.md#4-activation의-layout-호출--제품-경계-검증정책-유지)를 따른다.

### 한자 질의 교정본의 probe 확인 (2026-11-01)

macOS 27.2 (`26B123`), `local.hangul.probe` 0, homi 07:23 설치본에서 주인이 실제 keyboard로
`한글` → Backspace → `ㄹ` 복원 → Space → `한` → ⌥Enter → ↓ → Enter를 수행해 `한글 漢`을 정상 확인했고 AX 값도 같았다.
별도로 CUA가 시험용 선택 text를 준비한 뒤 주인이 ⌥Enter로 후보를 열고 ESC로 취소, Caps Lock 영문 `a` → Caps Lock `가`를 입력해 `한자a가`를 정상 보고했고 최종 AX 값도 확인했다.
근거는 `build/imk-theory-review-20261101/prepared-probe.log`. 대표 AppKit의 정상 경로이며 다른 app·일상 사용이나 모델의 중첩 key 순서가 실제 OS에서 발생했음을 입증하지 않는다.

### 세 경계 교정본의 probe 확인 (2026-10-31)

macOS **27.2 (26B123)**, `local.hangul.probe` 0, homi **15:23 설치본**에서 주인이 실제 keyboard 로
`한글` 조합·Backspace·`ㄹ` 복원, `한`의 ⌥Enter 후보 열기·↓·Enter 선택, 조합 중 다른 app 왕복을 정상 확인했다.
최종 `한글 漢 한글`은 AX 로도 읽었다. probe controller 는 새 process `70357-C287E948-A404-4D4F-9EE9-9A667EBD83DC/3`이다.
근거: 주인 보고, probe AX, `build/remaining-boundaries-runtime-20261031.log`.
이 시험은 AppKit 의 기본 경로를 확인한다. insert 중 client 자체 확정 callback 이나 busy 중 후보 Task 의 실제 발생을 재현한 것은 아니다.

### probe 의 후보 UI 검증 (2026-10-31)

macOS **27.2 (26B123)**, `local.hangul.probe` 0, homi **14:41 설치본**에서 실제 keyboard 로 확인했다.
주인은 기본 `한글` 조합·Backspace·`ㄹ` 복원, `한`의 ⌥Enter 후보 표시·↓ 선택·Enter 확정이 정상이라고 보고했다.
후보를 연 채 ⌘Tab 으로 다른 app 에 갔다가 돌아와 이어 입력하는 시험도 정상으로 보고했다(요청한 최종값 `한글 漢 한글`).
도구가 최종 문자열 전체를 다시 확인한 것은 아니다. 내용 없는 homi trace 에서는 probe controller 의 14:44:23 deactivate 전
`composing=true,candidates=true`가 종료 뒤 둘 다 false 로 바뀌고, 14:44:25 재활성화되는 것을 확인했다.
근거: 주인 보고, `build/candidate-revision-runtime-20261031.log`. 자동 Task 순서 test 와 실제 AppKit 입력 검증은 구분한다.
다른 AppKit app 전체의 통과를 뜻하지 않는다.

### 후보 뜻의 첫 표시 누락 보고 (2026-10-31, 미해결)

같은 시험에서 주인은 **첫 목록에는 첫 후보 뒤의 한글 설명이 없었지만, 두 번째 `한` 목록에는 설명이 있었다**고 보고했다.
첫 목록도 `한` 한 글자의 후보였음을 추가 확인했다. 누락 화면은 도구로 확보하지 못했다.
`hanja.txt`의 `한` 첫 9개 후보는 모두 뜻이 있고, 설치 resource 와 repository 원본의 SHA-256 도 같다
(`b1004034589f1357daaea3534a6136f6b5ef825afa8779886b20f0b7908bbe3b`). 단어 후보의 빈 뜻으로 설명할 수 없다.
후보 데이터의 `meaning`을 label 에 넘기는 코드와 panel layout 은 이번 revision 분리에서 바꾸지 않았다. 회귀 여부·원인은 미확정이다.
주인 결정(2026-10-31): 문제가 다시 나타날 때 살펴본다. 그때 첫 show·다음 show 의 후보 데이터와 각 label 의 frame·가시성을 대조한다.
fake panel test 는 실제 AppKit rendering 을 검증하지 않는다.

| 날짜 | 환경 | 내용 |
|---|---|---|
| 2026-09-25 | macOS 27.0 | attribute 목록을 확인하고 Apple 방식 한자의 판별 기준으로 삼음 (`c884edd`) |
