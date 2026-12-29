# Calendar

| | |
|---|---|
| bundle ID | `com.apple.iCal` |
| 입력 구현 | AppKit `NSTextField` + field editor ([기준 엔진](engines/appkit.md)). 일정 제목 칸은 `CUIKSuggestionsField`(CalendarUIKit), 그 주인은 `EKUITitleGadget`(CalendarUI), 추천 창의 table 은 `CNAutocompleteResultTableView`(ContactsAutocompleteUI) |
| 확인한 version | 27.0 (3073.2.3.103) · macOS 27.2.1 (26B131) · 2026-11-23 |
| homi 규칙 | 없다 |

## 특징

- **조합 중에 제목 추천을 mouse 로 고르면 추천이 들어가지 않는다.** 조합 중이던 음절까지만 확정된 채 남고 추천 창도 그대로 떠 있다. `2026-11-23 · 주인` ✅
- **추천은 확정된 글자로만 찾는다 — homi 에서는 목록이 한 음절 늦다.** marked text 만 바뀌는 key 에는 추천 질의가 없다 (33번 중 0번), 앞 음절이 확정되는 key 에는 늘 있다 (9번 중 9번).
  그래서 첫 음절을 조합하는 동안은 추천이 뜨지 않고, 둘째 음절을 조합하는 동안의 목록은 첫 음절의 것이다 (결과 23개 — 조합이 풀린 뒤의 질의는 18개).
  Apple 두벌식은 자모마다 문서에 써서 자모마다 질의한다 — 같은 다섯 key 에 질의 6번, 결과 184 → 23 → 18 → 18 → 18. `2026-11-23 · 기록·system log` ✅
- **원인은 Calendar 가 추천을 반영하다가 제 손으로 되돌리는 것이다.** click 은 추천까지 닿는다:
  1. click → `selectedResult:` → `EKUITitleGadget suggestionSelected:` 가 추천으로 event 를 고치고 제목 칸에 다시 적는다(`setStringValue:`). `source` ✅
  2. 그 칸에 조합 중인 글자가 있으면 AppKit 이 값을 바꾸기 전에 조합을 풀며 `controlTextDidChange` 를 낸다 ([기준 엔진](engines/appkit.md)). `실험` ✅
  3. 그 알림에 `EKUITitleGadget` 은 event 의 제목을 **칸의 지금 글자**(추천 전의 것)로 덮어쓰고, `CUIKSuggestionsField` 는 추천 질의를 새로 낸다. `source` ✅
  4. click 처리가 끝나며 추천 창이 닫히지만, 3 의 질의 결과가 곧 도착해 창이 다시 뜬다 — 닫히지 않은 것처럼 보인다. `실험` ✅

  Calendar 의 실제 `CUIKSuggestionsField`·추천 창을 시험 process 에 올려 click 을 넣으면 이 순서가 그대로 나온다 (조합이 없을 때는 추천이 들어가고 창이 닫힌다).
  `EKUITitleGadget` 의 몫은 읽은 대로 흉내 낸 것이다. 재현 네 번의 system log 도 같은 순서다 — click 때 임시 저장, 새 추천 질의, 임시 저장, 약 20 ms 뒤 추천 줄 18개.
- **입력기의 응답과 무관하다.** 2번은 입력기에 알리기(`discardMarkedText`) 전에 일어난다 — 입력기가 아무것도 넣지 않아도 결과가 같다.
  Apple 두벌식으로는 click 한 번에 들어갔다. `2026-11-23 · 주인` ✅
  이때 [기준 엔진에서 본 교체 경로](engines/appkit.md)를 썼다면 추천을 고를 때 marked text 가 없으므로 2번이 생기지 않는다. 🔶
  marked text 를 쓰는 다른 입력기에서도 homi 와 같을 것이다 🔶.
- 제목 칸의 field editor 는 `CUIKTextFieldEditor` 이고, 교체 범위와 `NSTextAlternatives` 를 알린다 — 확정한 글자를 그 자리에서 고쳐 쓰는 것을 받는다. `2026-11-23 · 실험` ✅
- homi 의 기록으로는 네 번 모두 click 때 `commitComposition` 한 번과 homi 의 `insert` 한 번이 있었다. `mouseDown`·`deactivate` 는 없었다 — click 이 추천 창에 떨어지기 때문이다.
  그 `insert` 뒤에 Calendar 의 text 변경(새 질의)은 없었다 — 이미 풀린 조합이라 반영되지 않은 것으로 보인다 🔶. `2026-11-23 · 기록·system log`

## homi 의 우회

없다. click 은 homi 에 오지 않고, 조합을 푸는 것도 homi 가 듣기 전이라 지금 구조에서는 막을 자리가 없다.
남는 방법은 그 순간 marked text 가 없게 하는 것 — 이 app 에서만 조합 중인 글자를 확정해 넣고 자모마다 그 자리를 고쳐 쓰는 Apple 방식이다.
Apple 입력기의 자모 풀림이 app 을 가리지 않았다는 주인의 기억이 이 길에 반대하는 근거다 ([기록](../macos-input.md#marked-text-없이-확정하고-바꿔치기한다)).
event tap 에서 click 앞에 확정하는 길은 callback 이 client 를 기다려야 해서 택하지 않는다.

주인 판단 (2026-11-23): 두 번 click 은 불편이라 하기에 약하다 — 이것 때문에 고치지 않는다. 추천이 한 음절 늦는 것은 아쉬움으로 남긴다.
그것만 풀려면 자모마다 음절을 확정해 넣고 그 자리를 다시 mark 해야 한다 (Mail 의 `insertsWithComposing` 을 자모마다). 위치를 준 쓰기라
위치가 어긋나면 다른 글자를 덮어쓴다 — 시험하지 않았고 들이지 않았다.

쓰는 법으로 피한다 (한 번 더 click 은 system log 에서도 보인다 — 두 번째 click 에는 새 질의 없이 저장만 있다; keyboard 쪽은 예상 🔶):

- 같은 추천을 한 번 더 click 한다 — 첫 click 이 조합을 끝냈으므로 두 번째는 들어간다. click 은 mouse 아래의 줄이 아니라 **선택된 줄**을 고르고(`currentSelection`),
  창이 다시 뜨면 선택이 첫 줄로 돌아가므로 mouse 를 조금 움직인 뒤 누른다.
- 추천을 keyboard 로 고른다 — ↓ 는 조합을 먼저 확정하고 넘어가므로 Enter 때는 marked text 가 없다.

## 확인하는 법

- 새 일정의 제목에 추천이 뜨는 낱말의 앞부분을 치고, 마지막 음절이 조합 중일 때 추천을 click 한다 → 제목이 친 글자 그대로 남고 추천 창이 떠 있으면 같은 결함이다.
- 실제 code 로 다시 돌리기: `swiftc -O build/calendar-title-20261123/real.swift` — 화면 밖의 창에 `CUIKSuggestionsField` 를 올리고 조합을 `setMarkedText` 로 만들어 click 을 넣는다.
- AppKit 만의 모델: `build/calendar-title-20261123/model.swift`. 호출 순서 다시 읽기: `annotate.swift` — shared cache 의 framework 를 제 process 에 올려
  `dyld_info -disassemble` 결과의 호출 대상을 selector 이름으로 푼다 (읽기만).
- system log: `/usr/bin/log show --info --predicate 'process == "Calendar"'` 에서 `CADNaturalLanguageSuggestedEventsSearchPredicate`(추천 질의)와 `_saveDraftOfEvent`(임시 저장)의 순서를 본다.

## 기록

| 날짜 | 환경 | 내용 |
|---|---|---|
| 2026-11-23 | Calendar 27.0 · macOS 27.2.1 · homi UUID `4AE30F64-…` | 주인 보고와 key 기록(네 번 재현). CalendarUIKit `7F699577-…`·CalendarUI `65B59B29-…` 의 호출 순서, AppKit 모델, 실제 추천 칸 code 의 재현, system log 로 위 원인을 세웠다. 처음에는 "event 는 추천대로 바뀌고 제목만 되돌려진다"까지만 보았는데, 주인이 추천 창이 닫히지 않는다고 알려 새 질의가 창을 다시 띄우는 것을 찾았다. 근거는 `build/calendar-title-20261123/`. homi 는 바꾸지 않았다 |
