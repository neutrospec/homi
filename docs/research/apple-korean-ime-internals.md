# Apple 한국어 입력기와 InputMethodKit (2026-12-27)

**입력기가 조합 중이라는 사실과 app 이 marked text 를 받는지는 서로 다른 상태다.** Apple 한국어 입력기(KIM)가 안쪽에
`setMarkedText` 를 보내도 InputMethodKit(IMK)이 바깥에는 `insertText` 로 쓸 수 있다. 첫 글자를 쓴 직후 client 의 응답이 어긋나면
IMK 가 cache 를 비우고 다음 쓰기 방식을 바꾸는 것을 확인했다. [homi 의 적용 판단](../stability-review.md#apple-두벌식과의-대조-2026-12-27)은 따로 둔다.

- **정적 확인**은 이 Mac 의 macOS 27.3.1 (26C91), KoreanIM 1.0 (133), `KIM_Extension` 104,
  arm64e UUID `E1D8FD62-8755-3BC3-B3A2-C6C05331D44F` 기준이다. 주소는 실행 전 VM 주소다.
  `dyld_info -arch arm64e -disassemble` 과 `otool -tvV` 로 대조했다. IMK 는 dyld shared cache 의 selector stub 을 따라갔다.
- **격리 실험**은 이 OS 의 실제 IMK 와 합성 client 를 연결했다. KIM 자체를 실행하거나 system input source 를 바꾸지 않았다.
  실제 Apple 두벌식의 app 쪽 쓰기는 [기존 NSTextView 관측](../macos-input.md#apple-한국어-입력기가-하는-일)과 [NSTokenField 대조](../apps/mail.md#첫-음절의-실제-apple-대조-2026-11-01-1138-kst) 범위다.
- **이력**은 11월 2~3일 macOS 27.2 조사와 `~/.t3/projects/apple-im` 의 `docs/special-behaviours.md`, `docs/framework-notes.md` (12월 재검토 시 `36593eb`)다.
  아래 정정은 현재 image 에 한한다. 27.2 binary 와의 변경 시점은 판정하지 않았다.

## 조합과 쓰기를 나눈 두 층

1. `KIMController.inputEngine` (0x100006DC4)은 controller 의 ivar 에 `KIMEngine` 을 만들고 재사용한다.
   mode 사전·현재 mode·입력 buffer 도 engine 의 ivar 다. [IMKInputController](https://developer.apple.com/documentation/inputmethodkit/imkinputcontroller)는 input session 단위다.
   입력칸 하나가 늘 고유 session 을 갖는다고 전제할 수는 없다.
2. `KIMInputMode.activate:` 가 keyboard layout 을 지정하고 `_handleEvent:client:` 가 event 의 `characters` 를 읽는다.
   homi 는 물리 `keyCode` 로 두벌식을 결정하고 [한/영을 내부에서 전환한다](../../AGENTS.md#핵심-설계-결정).
3. `activateServer:` 가 두 adaptor 를 연결한다. `updateShouldForceInline` (0x10000578C)은 **안쪽** `showsInline` 을 YES 로 둔다.
   `updateContentsWithInline` 의 `setMarkedText` (0x10000671C)는 `IMKTextInputTextDocumentAdaptor` 로 가서 문서 모델의 조합을 갱신한다.
4. 같은 활성화에서 **바깥쪽** `IMKTextDocumentTextInputAdaptor` 에는 `setShowsComposingTextAsMarkedText:NO` (0x100005960)를 보낸다.
   한자 후보를 열 때 YES, 닫을 때 NO 가 된다. `commitChanges` (0x258FADA7C)에서 실제 출력은 강제 표시·조합 표시 요청·문서 신뢰 판정·client 속성에 따라
   `setMarkedText` 또는 `insertText` 로 갈린다. app 에 insert 가 보인다는 이유로 안쪽 `showsInline == NO` 를 추론했던 11월 해석을 정정한다.
5. `handleEvent:client:` 의 `beginEdit` → key 처리 → `endEdit` 사이에도 안쪽 `selectedRange`·`attributedSubstringFromRange:` 는
   대기 중인 변경을 먼저 반영할 수 있다. 두 호출을 app 에 원자적으로 보내는 보장은 없다. [Mail 수신자](../apps/mail.md)의 insert 와 다음 mark 사이도 이 전제에서 검토한다.

## 어느 때 조합을 잊는가

- **현재 근거가 강한 경로**는 IMK 의 `_insertText:replacementRange:` 다. 위치 없는 삽입 전후의 선택 위치와, 명시적 교체 뒤 실제 문자열을
  별개로 검사한다. 어긋나면 `invalidateCache` (0x258FAE90C 또는 0x258FAE768)가 callback 을 부른다.
  KIM 이 등록한 `didInvalidateCacheBlock` (0x100005B4C)은 내부 buffer 를 비우고 `resetEngine` 을 부른다.
  아래에서 실측한 끝은 callback 까지다. 이때 실제 KIM 이 다음 모음을 낱자로 보냈는지는 미확인이다.
- **종전 가설의 한계**도 확인했다. `inlineInconsistent` (0x100006AD0)는 buffer 가 비었거나, 선택이 없고 커서 앞 글자도 비었으면 거짓이다.
  그 밖에는 앞 글자와 buffer 를 비교한다. `convertHangul:client:` 의 reset 은 불일치와 `showsInline == NO` 가 동시에 필요하다 (0x100007774).
  정상 활성화 직후의 위 설정에서는 이 분기로 설명하기 어렵다. 커서가 0으로 늦게 왔다는 사실 하나만으로 이 reset 을 예측할 수 없다.
- KIM 의 별도 검사 flag `shouldCheckForInsertionError` 도 재확인했다. 활성화 (0x100005A68)에서는 **YES**, 두 후속 쓰기 (0x100006160·0x100006560)는 **NO** 다.
  11월의 ‘세 곳 모두 NO’는 현재 image 와 다르다. flag 만으로 해당 검사 실행이나 `modelessUnsupportedApps` 사용을 단정하지 않는다.

## 실제 IMK 와 합성 client

[실험 코드](../../tools/adaptor-probe/main.m)는 독립 process 에서만 비공개 class 를 쓴다. SwiftPM·제품 의존성이 없다.
OS 가 바뀌면 `DIFF` 는 당시 관측과의 차이이고 `BLOCKED` 는 실행 불가다.

```sh
mkdir -p build
xcrun clang -fobjc-arc -fblocks -framework InputMethodKit -framework AppKit tools/adaptor-probe/main.m -o build/adaptor-probe
build/adaptor-probe
```

한 줄마다 새 client 와 두 adaptor 를 만든다. 바깥에 mark 표시 요청을 끄고 안쪽에 `ㅂ` → `배` 를 각각 mark 로 준다. 두 번째 교체를 볼 때만 `백` 을 이어서 준다.
`I` 는 위치 없는 insert, `R` 은 {0,1} 교체, `M` 은 내용 있는 mark, `!` 는 cache 무효화 callback 이다.
기본 client 는 TSM Document Access (`dapy`)를 지원한다. **app 이름은 가짜 client 가 돌려준 bundle ID** 다.

| 주입한 조건 | 바깥쪽 호출 | 같은 process 의 정상 client 를 새로 만든 결과 |
|---|---|---|
| 정상 | IR | 다른 ID 에서도 IR |
| 첫 insert 직후 위치를 한 번만 0으로 답함 | I!M | 같은 ID 는 MM, 다른 ID 는 IR |
| 첫 insert 직후 한 번만 NSNotFound | I!M | — |
| 첫 교체(`ㅂ → 배`)를 무시함 | IR! | 같은 ID 는 MM |
| 첫 교체는 반영하고 둘째 교체(`배 → 백`)만 무시함 | IRR, 문서에 `배` 가 남음 | 같은 ID 는 IR |
| `dapy` 미지원, 또는 Chrome ID, 또는 Terminal ID 와 강제 표시 | MM | — |
| Safari ID 로 위치 지연 | I!M | 같은 ID 는 MM |
| Calendar ID 로 위치 지연 | I!M | 같은 ID 는 IR |

16개 조건을 process 를 새로 띄워 세 번 대조했다. 첫 교체가 성공하면 다음 교체의 무시를 이 검사에서 잡지 못했다.
`_insertText:replacementRange:` 의 검사 여부는 adaptor 의 `textInputReliabilityChecked` 두 필드에 나뉜다. 동일 ID 라도 모든 쓰기를 매번 검증하지 않는다.

`appsWithUnreliableTextInputImplementation` 집합 외에 **고정 분기도 있다**. 초기화 (0x258FAAC30 부근)에서 Chrome 은 별도로 취급하고,
`com.apple.` 로 시작하는 ID 중 Safari 이외에는 이 집합 조회를 건너뛴다. Terminal 은 KIM 도 강제 표시를 지정한다.
전역으로 하나의 조합기가 망가졌다는 증거는 얻지 못했다. 한 app 의 오답으로 모든 app 에서 계속 풀리는 현상은 이 실험으로 설명되지 않는다.
두 번째 mark 는 실험자가 고정한 입력이다. callback 뒤 음절 유지·유실, 실제 app 의 속성 응답, 추천 목록·click 은 이 실험의 관측 대상 밖이다.

## client 개발자가 고친 사례

- [WebKit 313286](https://github.com/WebKit/WebKit/commit/4951276cc765d82514a1a3d7d6ef10e363ea7d18)은 keydown 처리까지 보류한 insert 때문에
  질의에 이전 커서를 답하던 문제를 고쳤다. 대기 중인 변경을 위치에 반영하고 교체 범위를 보존했다.
- [WebKit 314517](https://github.com/WebKit/WebKit/commit/c50efa2edcdd289ea73b44b0a9ebd1390ad74f01)은 Mail **본문**에서 예측 입력이 외부 mark 를 넣을 때
  조합 시작 위치가 없는 상태로 커서를 계산하던 경로를 고쳤다. 개발자 보고는 `셛 → 셔ㄷ`, test 가 단언한 것은 두 번째와 세 번째 입력 뒤의 커서 {1,0}이다.
  두 사례의 IME 전환 설명은 개발자의 분석이다. Mail 수신자 자동완성이나 주인의 여러 app 에 걸친 보고와 원인을 동일시하지 않는다.
- [WebKit 314586](https://github.com/WebKit/WebKit/commit/d8b72b35b624b81715d501836c8e06d69bcea221)은 `한` 확정 때 공백이 빠진 문제를 고쳤다.
  [Chromium 140 두벌식 test](https://github.com/chromium/chromium/blob/140.0.7339.16/ui/views/cocoa/bridged_native_widget_unittest.mm#L1597-L1661)는
  `ㅂ → 배 → Return` 에서 같은 자리를 거듭 교체한 뒤 최종 글자와 Return 전달을 확인한다. 호출 횟수와 최종 문자열을 구분해야 한다.

## 11월에 대조한 관측의 한계

- 음절 경계 `한` + ㄱ 에서 둘째 insert 는 `ㄱ` 하나였고 Return 은 확정 뒤 app 에 전달됐다. 일반 조합에서 선택은 교체 범위에 합쳐질 수 있다.
  [probe 가 놓치는 문서 질의](../macos-input.md#probe-에-닿지-않는-입력기의-질의-2026-11-03)가 있어 질의가 기록되지 않은 것을 생략의 증거로 쓰지 않는다.
- [명시적 위치 뒤 markedRange](../macos-input.md#위치를-준-mark-뒤의-markedrange-응답-2026-11-03)는 일반 NSTextView 에서도 한 음절 밀렸다.
  app 쪽 IMK 다리 내부의 산술과 hilite 배열은 미확인이다. KIM 이 부르는 `isIncrementalSearchInputContext` 는 비공개다.
  자동완성 칸을 식별할 공개 계약도 확인하지 못했다.
- Telegram 의 초성 유실, focus·source 전환 직후 첫 key, Calendar 의 추천 click 은 별도 증상이다. 개별 app 에서 어느 쓰기 경로를 거쳤는지 따로 확인해야 한다.
