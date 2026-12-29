# macOS 입력 구조 — 배운 것

주인이 이 프로젝트로 배우는 macOS text input 의 구조. 확인된 사실과 추정을 구분하고 확인 방법을 붙인다.
app 하나에만 딸린 사실은 app 원장(`docs/apps/`)에, 고친 결함의 경과는 `docs/lessons.md` 에 있다.

- ✅ 확인 — 실험(`tis`·`probe` log, homi 기록, crash report)이나 source 로 봤다
- 🔶 추정 — 근거는 있으나 아직 확인하지 않았다

## key 하나가 글자가 되는 길

```mermaid
sequenceDiagram
    participant App as app (client view)
    participant Ctx as NSTextInputContext (app 안)
    participant IM as input method (별도 process)
    App->>Ctx: keyDown → handleEvent(event)
    Ctx->>IM: event (IMK, mach port)
    IM-->>App: insertText / setMarkedText / 질문 (NSTextInputClient)
    Ctx-->>App: handled? — 아니면 app 이 직접 처리 (예: insertNewline:)
```

- input method 는 app 과 **다른 process** 다. app 안의 IMK 가 mach port 로 대화한다. ✅ (probe 의 IMK error message)
  새 source·새 client 와 처음 주고받을 때마다 `error messaging the mach port for IMKCFRunLoopWakeUpReliable` 이 나왔고, 매번 무해했다. ✅
- 입력기의 호출(`insertText`·질문)은 app 의 `handleEvent` **안에서** 온다 — app 은 입력기가 답할 때까지 기다린다. 한 key 에 11–33ms (probe 의 log 비용 포함). ✅
- 예외: input source 가 바뀔 때의 확정은 key 처리 **밖에서** 비동기로 온다. ✅ (아래 Caps Lock)
- 입력기가 NO(안 먹었다)를 돌려주면 client 가 이어 처리한다. probe 의 native text client 에서는 keyboard layout 으로 만든 문자가 `insertText` 로, Return·Delete 는 `doCommand` 로 갔다. 다른 client 의 처리는 아래 [app 별 판정](#app-은-입력기가-key-를-먹었다-를-제각각-판정한다)을 따른다. ✅
- `NSTextInputContext` 는 **생성되자마자** client 에게 `validAttributesForMarkedText` 를 묻는다. ✅ (probe crash report — 이 질문을 기록하려다 무한 재귀)
- TSM(Text Services Manager, HIToolbox)은 daemon 이 아니라 **app process 안의 library** 다 — Caps Lock LED 를 조절하는 TSM 의 log 가 app 의 stderr 에 찍힌다. ✅

macOS 27.2 SDK 의 공개 계약과 homi 대조는 [별도 조사](research/apple-input-sdk-27.md)에 둔다.

### 부분 insert와 남은 mark (2026-11-01)

macOS 27.2 SDK의 `IMKTextInput`은 명시적 replacement range를 문서 기준으로 설명하지만, 일부를 insert한 뒤 나머지 mark가 유지된다는 보장은 없다.
`IMKInputController.updateComposition`은 composed string을 하나의 `setMarkedText`로 보내며, `NSMarkedClauseSegment`는 mark 안의 clause를 나타낸다.
조사한 공개 IMK 계약에서는 prefix 확정과 suffix mark를 한 번에 반영해 중간 상태의 변경 알림을 막는 API를 찾지 못했다.
이는 공개 계약의 조사 범위이며 모든 구현 방법이 불가능하다는 증명은 아니다. ✅ SDK header·[Apple updateComposition 문서](https://developer.apple.com/documentation/inputmethodkit/imkinputcontroller/updatecomposition())

자체 `NSTextView`의 `가나` 전체 mark에 `insertText("가", replacementRange: {0,1})`를 직접 호출하면 text는 `가나`지만 mark가 전부 풀렸다.
이어 sentinel range로 `나`를 mark하면 `가나나`가 됐다. mark 끝 caret·전체 선택·서로 다른 clause attribute의 세 조건에서 같았다.
IMK proxy나 Mail을 거치지 않은 AppKit 직접 호출 관측이며 다른 client에 일반화하지 않는다. ✅ 합성 probe

SDK 계약·legacy TSM의 부분 확정 신호와 32-bit 제한·실행 source는 `build/mail-common-20261101/partial-commit-contract.md`·`partial-insert-model.*`에 있다.
이를 출발점으로 한 [전체 단어 mark 후보와 한계](apps/mail.md#공통-mark-확장-후보의-격리-실험-2026-11-01-제품-적용-보류)는 Mail 원장에 둔다.

## input source 와 keyboard layout

- System Settings 의 "입력 소스" 목록 항목이 TIS input source 다. ✅ (`tis list`)
  - **keyboard layout** — key → 문자 표. 조합 없음. `com.apple.keylayout.ABC`
  - **input method** — 조합하는 program. 그 안의 **mode** 가 실제로 선택되는 단위다. `com.apple.inputmethod.Korean` 안의 `….Korean.2SetKorean`
- **input method 아래에도 keyboard layout 이 따로 깔린다** ✅ (`tis current`). Apple 두벌식 아래는 숨은 layout `com.apple.keylayout.2SetHangul`
  (key 마다 자모 하나를 낸다), homi 아래는 ABC. 입력기는 IMK 의 `overrideKeyboardWithKeyboardNamed:` 로 자기 아래 layout 을 고른다 —
  homi 는 activate 때 ABC 로 둔다 (Remote Desktop 의 한글 모드만 `2SetHangul`, 아래). 고를 layout 이 입력 소스 목록에 켜져 있을 필요는 없다. ✅
- `NSEvent.characters` 는 이 layout 이 정한다 — 같은 `kc=5` 가 ABC 에서 `"g"`, 두벌식에서 `"ㅎ"`. 그래서 homi 는 `keyCode`(물리 위치)로 판단한다. ✅ (probe)
- ASCII 입력 가능(ASCII-capable)한 것은 `ABC` 뿐이다. system 은 "가장 최근의 ASCII-capable source" 를 따로 기억한다 — 그 쓰임새(비밀번호 칸 등)는 🔶.
- `NSTextInputContext.keyboardInputSources`는 그 context에서 이용 가능한 source이고 TIS의 enabled 전체 목록과 다르다. 선택 여부·enabled·context별 availability는 별개다. ✅ ([SDK 조사](research/apple-input-sdk-27.md))
- TIS API 는 main thread 에서만 부른다 — 병렬 test 가 여러 thread 에서 `TISCreateInputSourceList` 를 부르자 process 가 abort(signal 6)했다. ✅
- **등록**: `TISRegisterInputSource` 뒤 parent 에 `TISEnableInputSource` 가 성공(0)을 돌려주고도 parent 는 꺼진 채였고 mode 만 켜졌다
  (조사의 qingjian#209 와 같은 증상). menu 에서 homi 를 고른 뒤에는 parent 도 켜졌다. ✅ / 이유 🔶
- system 은 입력기를 **고르는 순간** 띄운다 (부모 process = launchd). 입력칸이 바뀔 때마다 `activateServer`·`deactivateServer` 가 오고,
  같은 app 안에서도 3ms 안에 deactivate → activate → deactivate 가 몰려오는 일이 있다. ✅

### 문서별 input source 복원 재확인 (2026-10-31)

주인은 homi 를 골라도 다른 창에서는 ABC 로 돌아가 있어 다시 선택하는 일이 종종 있다고 보고했다.
homi 내부의 한/영 mode 와 **macOS 의 ABC ↔ homi 선택은 별도 상태**다. 내부 전환에 TIS 를 쓰지 않는 설계는
macOS 가 focus 전환 때 다른 source 를 복원하는 경로까지 없애지는 않는다.

- 02:47 KST, `com.apple.HIToolbox`의 `AppleGlobalTextInputProperties.TextInputGlobalPropertyPerContextInput`이 true 였다.
  이어 System Settings → Keyboard → Input Sources 의 **Automatically switch to a document’s input source**도 켜짐(`1`)으로 확인했다.
  2026-09-25 에 껐다는 기록과 달랐다. 언제·누가 바꿨는지, OS update 가 관여했는지는 확인하지 않았다. ✅ 현재 저장값·UI
- [Apple 설명](https://support.apple.com/en-gb/guide/mac-help/mchl84525d76/mac)에 따르면 이 옵션은 문서를 닫기 전까지
  그 문서에서 고른 input source 를 다시 사용한다. 주인이 보고한 창별 ABC 복귀와 일치하는 기능이다.
- 주인이 **끄고 비교하기**를 승인했다. UI 에서 해당 옵션만 해제했고 02:53 KST 이후 저장값 false 를 두 번 확인했다.
  전환 후 UI 조회 중 sheet·System Settings 가 닫혀 꺼짐 표시 자체는 재확인하지 못했다. 현재 TIS 는 homi 선택·하위 ABC layout 이며,
  homi PID `85292`와 Caps Lock·Windows 오른쪽 Alt·Emacs 전달 설정은 유지됐다. 제품 코드·설치본은 바꾸지 않았다.
- 창별 source 자동 복원을 제거한 **비교 시작점**이다. [Telegram 의 첫 key 영문·초성 누락](apps/telegram.md)과
  [T3 의 menu 항목 누락](apps/t3-code.md)이 해결됐다는 증거는 아직 없다. 특히 이 설정만으로 menu 항목이 사라졌다고 설명하지 않는다.
- 이후 [Telegram 의 첫 초성 누락이 재발](apps/telegram.md#자동-복원-해제-뒤-재발-2026-10-31)했고, 조사 때 저장값도 false 였다.
  자동 복원 해제만으로 누락을 해결하지 못했다. 첫 key 영문·T3 menu 누락의 해제 후 경과는 별도 확인이 필요하다.

환경 설정 기록은 확인 시점의 사실이다. 재발 조사에서는 예전의 꺼짐 기록으로 현재 source 전환 가능성을 배제하지 않고 현재값부터 재확인한다.

### system source 전환 UI 와 homi 표시 (2026-10-31)

- `⌃Space`의 source 전환과 homi 내부 한/영 전환은 별도 경로다. 현재 homi 설정은 Caps Lock 이며,
  `Session`은 Control 을 포함한 일반 key 를 app·system 으로 넘긴다. ✅ 현재 설정·코드
- [Apple 의 system text cursor 문서](https://developer.apple.com/documentation/appkit/adopting-the-system-text-cursor-in-custom-text-views)는
  커서 옆에 현재 input source 를 표시하고 언어 선택 UI 를 펼치는 accessory 를 설명한다. ✅ 문서
  homi 의 `ModeHUD`도 내부 mode 가 바뀌면 `한/A`를 커서 옆에 그린다. 따라서 **표시 위치만으로 어느 전환인지 구별하지 않는다.**
  [ChatGPT 보고](apps/chatgpt.md#복귀-뒤-source-전환-지연-보고-2026-10-31-미해결)는 사용 key·실제 source·UI 를 대응시켜야 한다.
- [Apple Developer Forums 의 사용자 재현 보고](https://developer.apple.com/forums/thread/841799)는 macOS **26.5.2**에서
  Control·Space 를 거의 동시에 뗄 때 source 가 바뀌었다가 되돌아오는 경우를 제시한다. 작성자는 합성 event 와 TIS 관찰을 비교했다.
  **Apple 의 확인·공식 원인 설명이 아니며, 현재 macOS 27.2·homi 에서 재현한 결과도 아니다.**
  `⌃Space` 후 선택 유지 실패를 조사할 별도 후보로 두고, menu 누락·focus 문제·Caps Lock 결함 전체와 합치지 않는다.

### input source 가 homi 에서 벗어나는 구간 (2026-11-03)

> 2026-11-05: 이 구간을 만드는 기전은 [보안 입력 중의 문서 활성화](#보안-입력이-켜진-동안-문서-활성화는-homi-대신-abc-를-고른다-2026-11-05-확인)로 확인했다.
> 이날 Telegram 쪽의 보안 입력 상태·켠 app 은 미관측이다.

주인 보고: Telegram 에서 Caps Lock 이 한/영 전환이 아니라 caps lock 이 되어 보니 소스가 ABC·Apple 두벌식으로 가 있었고, 커서 옆 HUD 목록에 homi 가 없었다.
조금 뒤 Orca 에서도 같았다. 주인은 그때 ⌃Space 를 눌렀지만 **그것은 돌아오려는 조작이고, 먼저 homi 가 아닌 상태가 되어 있었다**. 아래는 그 전제로 맞춘 기록이다
(`build/availability-20261103-telegram/`).

| 시각 | homi 가 아니게 된 첫 흔적 | 그 직전 |
|---|---|---|
| 15:33:58 | ABC 선택 (TextInputSwitcher 의 큰 창 + 기본 ASCII layout 읽기) | 15:33:20–36 Caps Lock 네 번이 homi 에 도착해 한→영→한→영 |
| 15:35:34.95 | Telegram 에서 전환 시작 | 15:35:32.75 Telegram 새 context 활성화 → :34.38 homi 가 첫 key 를 받음 |
| 15:52:30.57 | Telegram 에서 전환 시작 → Apple 두벌식에 멈춤 | 15:52:29.35 Telegram 새 context 활성화, TIS=homi. 그 1.2초 사이 homi 에 온 key·수식키 없음 |

- 세 번 모두 **Telegram 이 앞이고 그 text context 가 새로 시작된 직후 0–2초**였다. homi process 는 살아서 알림마다 응답했고 remap 도 걸려 있었다 ✅.
- 빠진 동안 그 app 에서 homi 를 고르려는 시도는 ABC·Apple 두벌식 사이만 돌았다(15:34:28–44 네 번). **회복은 두 번 다 그 app 이 homi 의 IMK endpoint 를 새로 받은 직후**였다
  (Orca 15:35:19 재요청 → :21 선택, Telegram 15:57:07.9 재요청 → :09 선택) ✅.
- 전환의 서명: 앞 app process 의 `TUINSCursorUIController showTextInputMenuHUD: → move → commit → hide` 와 TextInputSwitcher 의 `order window: 3000`.
  menu bar 에서 mouse 로 고른 전환(16:10)에는 이 HUD 가 없고, ⌃Space 에는 있다 ✅. 즉 keyboard 단축키 경로 또는 system 이 스스로 넘긴 전환이다 — 어느 쪽인지 log 로는 못 가른다 🔶.
- 지운 것 ✅: 보안 입력 꺼짐(단 회복 50초 뒤의 값이라 당시를 말하지 않는다 — 11-05 에 바로 이것이 기전으로 확인됐다), 문서별 자동 전환 0, system 의 Caps Lock 전환 꺼짐(ABC 에서 Caps 를 눌러도 아무 일 없음), Telegram 13.1.0 은 input source 를 고르거나 제한하는 API 를 참조하지 않음,
  Telegram 이 쓴 TSM pasteboard 는 앞 process 의 반영 기록, HID mapping 은 event service 모두에 걸려 있었음(device 수준 객체에는 원래 없다), keyboard 재연결 기록 없음, RunningBoard 의 homi 중단 없음.
- **homi 를 3초 멈춰도 빠지지 않았다** ✅ (17:16:46–49, 주인 승인 실험): 선택 변화·HUD·endpoint 요청 없음. 풀리는 순간 Telegram 이 `commitComposition` 을 보내 조합만 확정됐다.
  "응답 없음 → 제외" 는 적어도 3초 규모에서는 아니다.
- **LaunchServices 에 homi 가 둘 등록돼 있었다** — [교훈](lessons.md#launchservices-에-homi-가-둘-등록돼-있었다-2026-11-03). 지운 뒤에도 아래 거부 log 는 남았다.
- **imklaunchagent 의 `Refusing connection name for bundle: unrecognized 'InputMethodConnectionName' value`** 는 오늘 69번, 지난 30일에는 0번이다. homi 를 처음 쓰는 app 마다
  이 줄 → LaunchServices 에서 `homi.app` 경로 조회 → endpoint 전달의 순서로 성공했고, homi 가 꺼져 있던 16:48:01 에는 "NO Endpoint, Bail" 뒤 CoreServicesUIAgent 로 homi 를 띄웠다.
  첫 발생은 05:46:43 이다. 거부가 제외의 원인이라는 증거는 없고, Apple 두벌식을 뺀 뒤(19:47)에도 11-05 07:02 의 TextEdit 새 process 에서 같은 줄 → `homi.app` 경로 조회 → endpoint 전달 →
  `activate com.apple.TextEdit` 로 성공했다 ✅. Apple 두벌식과 무관하고 해롭지 않은 log 로 둔다.
- Telegram 에서 채팅방을 1분간 바꾸는 재현(17:19–17:21)에서는 새 context 15개가 생겼지만 빠지지 않았다.
- 진단의 한계: info 급 system log 는 1시간 안에 사라지고, homi 의 ring buffer 는 1000줄 ≈ 12분이라 사건 20분 뒤의 저장에 남지 않았다 → 8000줄로 늘렸다(16:47 설치).
  `tis snapshot` 은 회복 50초 뒤였다. 다음에는 **전환 조작 전에** menu bar menu 로 homi 를 고르고 기록을 저장하며, `tis watch`(enabled 변화 포함)와 homi debug 를 받는 관찰기를 먼저 켠다.
  keystroke 를 모으는 관찰은 두지 않는다.

### 보안 입력이 켜진 동안 문서 활성화는 homi 대신 ABC 를 고른다 (2026-11-05, 확인)

Secure Event Input(보안 입력)은 비밀번호 칸·잠금 화면·terminal 의 Secure Keyboard Entry 같은 곳이 `EnableSecureEventInput()` 으로 켜는 **session 전역** 상태다.
켜져 있는 동안 TSM 은 text context(문서)를 활성화할 때 homi 를 고르지 않고 ASCII-capable source(ABC)를 고른다 — 어느 process 가 켰든, 그 process 가 앞 app 이 아니어도.
꺼진 뒤에는 **다음 문서 활성화**(app·입력칸 이동)에서 homi 가 돌아온다 — 주인 확인 ✅. 활성화가 없으면 그때까지 ABC 다 (아래 실험).
단 강제된 문서에서 key 로 되돌리려 한 뒤에는 돌아오지 않았다 ([15:50 의 사례](#강제된-문서에서-key-전환을-시도한-뒤에는-다른-app-의-활성화도-abc-였다-2026-11-05-1550-🔶)).
이 절과 아래 절들이 근거로 드는 저장 기록(`~/Library/Logs/homi/record-2026-11-05T….txt`)은 분석을 마치고 2026-11-16 에 지웠다 — 친 key 와 글자가 든 file 이다.

> **2026-11-13**: 이 절의 관측은 그대로다. 다만 밀려나는 것은 "외부 입력기"가 아니라 **secure 가 아닌 source** 이고, 그것을 가르는 것은 설치 위치다 —
> [보안 입력 문서의 secure source 와 입력기의 설치 위치](#보안-입력-문서의-secure-source-와-입력기의-설치-위치-2026-11-13-확인). 아래의 "대응은 homi 밖" 은 그래서 틀렸다.

실험 (`tis watch`·homi lifecycle·imklaunchagent, `build/availability-20261103-telegram/trap*.log`):

| | 보안 입력 | TextEdit 을 새로 열었을 때 (문서 활성화) |
|---|---|---|
| A 07:02:13 | 꺼짐 | homi endpoint 요청 → `activate com.apple.TextEdit` → homi 선택 유지 |
| B 07:02:24 | background CLI 가 07:02:22 부터 12초 켬 | endpoint 요청은 같았지만 activateServer 없이 **ABC 선택** (`homi selected: no`). TextEdit 을 닫고 앞 app 으로 돌아가도 ABC |
| 07:02:34 | 끔 | 활성화가 없는 28초 동안 선택은 ABC 그대로. 같은 CLI 가 곧바로 부른 `TISSelectInputSource(homi)` 는 noErr 이지만 전역에 반영되지 않았고, 새 process 의 `tis select` 는 반영됐다 |

- 켜진 동안에도 TIS 의 enabled 목록·`AppleInputSourcesInUIOrderPasteboard`(⌃Space 가 도는 공유 목록)·`TISCopyCurrentKeyboardInputSource` 는 바뀌지 않았다 ✅.
  "homi 가 빠졌다"는 등록·enabled 의 문제가 아니라 **문서 활성화 때의 선택 정책**이다. 그동안 HUD·input menu 가 homi 를 어떻게 보이는지는 주인이 본다 (아래 확인법).
- IORegistry root 의 `IOConsoleUsers` → `kCGSSessionSecureInputPID` 는 **켠 process 가 아니라 그때의 앞 app** 이다 ✅ — background CLI(07:02, 앞 app Calendar 가 적힘)와
  WindowServer 연결을 가진 background accessory app(10:52:00, 자기 pid 44610 대신 앞 app Safari 1317 이 적힘) 둘 다로 확인했다. `tis secure`·`watch` 는 그래서 `front` 로 적는다.
  unified log 에는 켜고 끄는 기록이 없다 (11-05 06:00–06:50·11-03 두 구간 검색 ✅). 켠 쪽은 켜진 구간과 조용한 구간에 살아 있는 process 의 log 를 대조해 찾는다
  ([켠 process](#켠-process-는-다른-agent-의-playwright-headless-chromium-2026-11-05-확인)).
  → `tis watch` 가 0.25초마다 `IsSecureEventInputEnabled()` 를 읽어 변화만 적고, 선택 알림 줄에도 그때의 값을 붙인다. 0.25초보다 짧은 켜짐은 놓친다.
- `IsSecureEventInputEnabled()` 는 켠 process 가 끄기 전까지만 true 다. 회복 뒤 읽은 false(10-30 T3 Code·10-31 Orca·11-03 Telegram)는 사건 당시의 값이 아니다.

**2026-11-05 06:06:54 의 실제 사례** (주인 보고 "t3 에서 비슷한 현상", 기록 저장 06:45:50 → `~/Library/Logs/homi/record-2026-11-05T064550.txt`):

| 시각 | 일어난 일 |
|---|---|
| 06:06:52.36 | Safari 의 새 context 가 homi 를 활성화 (english). 06:06:53.45–54.80 일반 key 8개가 homi 를 지나감 |
| 06:06:54.86 | Safari 의 TSM 이 ABC 를 선택 (`AppleKeyboardInputMethodsPasteboard` 기록). Safari 의 HUD 기록은 없고, TextInputSwitcher 는 52.4 에 창 하나를 다루다 56.3 에 숨겼다 (내용 비공개) 🔶 |
| 06:06:56.58 | Safari 가 homi 를 다시 활성화 → 2 ms 안에 ABC (선택 기록 둘) |
| 06:08:01 Mail · 06:08:06 t3 · 06:08:25 Ghostty · 06:08:47 t3 · 06:15:07 LaunchBar | app 을 옮길 때마다 그 문서가 homi 를 활성화하고 6–88 ms 뒤 ABC 로 돌아감 — 실험 B 와 같은 모양 |
| 06:45:08 | t3 의 활성화에서 homi 가 돌아옴. 그 전에 보안 입력이 꺼진 것으로 본다 🔶 |

Safari 에서 보안 입력을 켜는 것은 보통 비밀번호 칸이다 🔶 — 주인에게 그때 무엇을 하고 있었는지 물어 확정한다.
11-03 의 [벗어나는 구간](#input-source-가-homi-에서-벗어나는-구간-2026-11-03)도 같은 모양이다: 새 context 직후의 전환, 되돌리려는 ⌃Space 가 ABC·Apple 두벌식만 도는 것
(Apple 입력기는 `/System/` 아래라 secure 다 — [11-13](#보안-입력-문서의-secure-source-와-입력기의-설치-위치-2026-11-13-확인) ✅), 그 뒤 문서 활성화로 회복. 다만 그때의 보안 입력 상태와 켠 app 은 관측하지 못했다.

**주인 확인 (07:2x)**: Terminal.app 의 menu "Terminal > Secure Keyboard Entry" 를 켜자 Terminal 자신은 homi 그대로였고(이미 활성화된 문서), Orca 로 옮기니 목록에 ABC 만 남고 homi 가 없었다.
그 상태에서는 homi 를 고를 수 없었다. Terminal 에서 끄고 돌아오니 저절로 homi 로 돌아왔다 ✅ — 주인이 보던 "목록에 없음" 의 재현이다.

`tis watch` 는 같은 실험을 이렇게 적었다 (`secure` 줄은 0.25초 polling, `secure=` 는 선택 알림 때 읽은 값):

| 시각 | 기록 | 뜻 |
|---|---|---|
| 07:16:20.7 | `secure on pid 92539 Terminal` | Terminal 에서 Secure Keyboard Entry 를 켬 |
| 07:16:29.1 / .2 | `selected homi` · `secure off` | 다른 app 으로 가자 Terminal 이 보안 입력을 끔 — **Terminal.app 은 앞에 있을 때만 켠다** ✅. 이 활성화는 homi 유지 |
| 07:16:32.5 | `secure on … Terminal` | Terminal 로 돌아옴 |
| 07:16:40.8 / 41.0 | `selected ABC` ×3 · `secure off` | Orca 로 옮김. Orca 의 문서 활성화가 Terminal 의 해제보다 먼저라 ABC 로 강제됨 |
| 07:16:41–07:19:56 | (보안 입력 꺼짐) | 주인: Orca 에서 homi 를 고를 수 없었다 — **강제된 문서는 보안 입력이 꺼진 뒤에도 다시 활성화될 때까지 ABC** |
| 07:19:56.5 / .7 | `selected ABC` · `secure on … Terminal` | Terminal 로 돌아감 (이번엔 Terminal 의 문서도 ABC) |
| 07:20:02.3 / .5 | `selected homi` · `secure off` | Terminal 에서 끄자 그 자리에서 homi 로 돌아옴. 07:20:04 Orca 로 돌아와도 homi |

그래서 겉모양이 때마다 다르다: 활성화와 해제의 순서(수십 ms 차이)에 따라 강제되기도 안 되기도 하고, 강제된 문서는 다시 활성화돼야 돌아온다. 기전은 하나다.
같은 log 의 다른 두 구간 — **07:13:12–07:13:49 에 Orca 가 앞에 있는 동안 보안 입력이 12번 켜졌다 꺼졌다** (처음엔 5초 간격으로 0.25초씩, 뒤에는 1–2.75초씩)
와 07:25:00–10 의 10초 켜짐(Safari 앞)은 둘 다 다른 agent 의 Playwright 실행이었다 ([켠 process](#켠-process-는-다른-agent-의-playwright-headless-chromium-2026-11-05-확인)) — Orca·Safari 는 그때의 앞 app 일 뿐이다.
평소의 "갑자기 빠짐" 은 이런 켜짐 중에 다른 app 의 문서가 활성화될 때 생긴다.

#### 강제된 문서에서 key 전환을 시도한 뒤에는 다른 app 의 활성화도 ABC 였다 (2026-11-05 15:50 🔶)

주인 보고 "Telegram 에서 homi 가 풀려 있었고, 다시 선택해도 Caps Lock 은 Caps Lock 으로 동작했고, 반복됐다" (기록 저장 15:51:12 → `record-2026-11-05T155112.txt`).
`tis watch`·poller·IMK 의 Activate/Deactivate log·WindowServer 의 Caps Lock 상태 log 로 맞춘 순서:

| 시각 | 일어난 일 |
|---|---|
| 15:49:43–15:50:20 | 다른 agent 의 `A.spec` 실행 (36초 안무, Telegram 앞) |
| 15:50:01.30 | 주인이 Safari 로 → homi 유지 (그 순간은 꺼짐) |
| 15:50:02.30–05.05 | 켜짐. 그 안의 15:50:02.96 에 Telegram 으로 돌아옴 → 활성화 4 ms 뒤 deactivate → ABC. homi 는 source 종료를 보고 Caps Lock remap 을 풀었다 |
| 15:50:20.37 | 실행 끝, 꺼짐 — 15:53 까지 다시 켜진 적 없음 (20 ms polling) |
| 15:50:23.98 | Caps Lock → **진짜 Caps Lock 켜짐** (주인이 알아챈 순간) |
| 15:50:27–50 | TextInputMenuAgent 가 TextInputSwitcher 를 띄움 (`_InputSwitcherStart`) — 전환 HUD 가 30.1·33.4·42.5·50.8 에 4번. **선택 알림도 homi 활성화도 없었다**. 사이사이 Caps Lock 은 26.4·37.3·45.0·47.4·53.9·56.1 에 진짜 Caps Lock 으로 토글 |
| 15:51:01.77 | Orca 로 옮김 → 활성화 → 3 ms 뒤 deactivate → ABC. **꺼진 지 41초** |
| 15:51:08.70 | input menu 에서 homi 선택 → 활성화·유지. 이후 Caps Lock 정상 (말풍선 15:51:21–), 15:51:25 에 Caps Lock 끔 |

14:09 의 사례(Safari 에서 강제 → 40초 뒤 Telegram 활성화에서 저절로 복귀)와 구조가 같은데 결과가 다르다. 그 사이에 있었던 것은 key 전환 시도 4번뿐이다.
해석 🔶: 강제된 문서에서 key 전환기(주인: ⌃Space 였다)는 허용 목록(ABC 뿐)만 돌며 ABC 를 **사용자 선택으로 다시 고른다**. 그 뒤 다른 문서의 활성화는
문서가 기억한 homi 를 활성화했다가 사용자 선택(ABC)을 적용해 끝난다. 07:16 의 Orca(3분간 menu 에 ABC 뿐, key 시도 없음)와 14:09 는 사용자 선택이 homi 로 남아 재활성화에서 돌아왔다.
여기서 "기억" 은 설정 "문서의 입력 소스로 자동 전환" 이 아니다 — 그 설정은 [10-31 에 껐고](#문서별-input-source-복원-재확인-2026-10-31) 11-05 에도 `com.apple.HIToolbox` 의 `AppleGlobalTextInputProperties.TextInputGlobalPropertyPerContextInput = 0` 이다. 꺼진 채로도 TSM 은 문서마다 마지막에 연결한 입력기를 두고, 활성화 때 그 입력기를 먼저 깨운 뒤 session 의 선택 하나에 맞춘다 🔶 —
마지막이 homi 였던 문서만 Activate → 2–13 ms → Deactivate 를 보이고, 마지막이 ABC 였던 문서(17:38:08 Terminal·17:38:29 Safari)는 homi 를 깨우지 않았다. 설정은 이 장부를 복원할지(켬) session 선택에 맞출지(끔)의 방향이다.
이 절의 가설과 실험은 모두 꺼진 상태의 것이다.
11-03 의 "⌃Space 가 ABC·Apple 두벌식만 돈다" 도 같은 자리다.

**17:36–17:38 의 A/B 는 무효였다** (주인 실행, 기록 `record-2026-11-05T173902.txt`). 계획은 "Terminal 의 Secure Keyboard Entry 켬 → TextEdit (ABC 강제) → ⌃Space → 끔 → Safari" 였는데,
Terminal.app 은 [앞에 있을 때만 켠다](#보안-입력이-켜진-동안-문서-활성화는-homi-대신-abc-를-고른다-2026-11-05-확인) — poller 는 TextEdit·Orca 로 옮긴 20 ms 안의 꺼짐을 6번 다 적었고 07:16 같은 순서 역전은 없었다.
그래서 TextEdit 는 한 번도 강제되지 않았고(활성화마다 homi), 17:37:46.55 의 ⌃Space 는 보통 문서의 보통 전환이었다(→ ABC, HUD 없이 즉시 선택 알림). 그 뒤 Safari 가 ABC 인 것은 두 가설 모두의 예측이라 가르지 못한다.
이 실행이 대신 더해 준 것:

- 대조군 4번 ✅ — Secure Keyboard Entry 를 켠 Terminal 로 **돌아올 때**는 Terminal 자신의 문서가 강제됐고(17:36:39.95·59.84, 17:37:26.00·32.39·34.63 — 활성화 → 2–8 ms 뒤 deactivate → ABC),
  key 시도 없이 Orca·TextEdit 로 옮기자 그 활성화에서 매번 homi 로 돌아왔다 (17:36:43.4, 17:37:27.9·34.1·42.3).
- "활성화 → 몇 ms 뒤 deactivate → ABC" 는 보안 입력의 표식이 아니라 **사용자 선택이 homi 가 아닐 때 TSM 이 문서를 거기에 맞추는 모양**이다 — 주인이 ABC 를 고른 뒤의 Safari(17:37:59.72, 꺼진 지 7초)·Orca(17:38:11.94)도 같았다.
  15:51:01.77 Orca 의 모양이 이것이다.
- key 전환의 겉모양이 달랐다: 15:50 의 강제된 Telegram 에서는 TextInputSwitcher 의 HUD 가 4번(0.8–1.8초) 뜨고 선택 알림이 없었다. 17:37:46 TextEdit·17:38:39 Orca(보통 문서)에서는 HUD 없이 바로 선택됐다(ABC·homi).
  누른 길이의 차이일 수도 있다 🔶.

확정 실험은 Terminal 로는 안 된다 — 보안 입력을 **앞 app 과 무관하게** 들고 있을 process 가 필요하다 (다른 agent 의 headless Chromium 이 그랬다). 그래서 `tis secure hold <초>` 를 만들었다.

**`tis secure hold 20` 네 번** (주인, 18:22–18:31, 기록 `record-2026-11-05T182905.txt`) — 결과는 한 가지가 아니었다:

| 실행 (켜짐 21초) | TextEdit 강제 | 꺼진 뒤 TextEdit 에서 | 다음 app |
|---|---|---|---|
| A 18:22:48 | ✓ 18:22:53.58 활성화 → 3 ms → deactivate → ABC | 18:23:12.98–19.18 전환 목록 6.2초 (A 뿐, TextInputSwitcher log 있음), 선택 알림 없음 | Safari 18:23:25 → **homi** |
| B 18:27:01 | ✓ 18:27:04.37 같은 모양 | 없음 | Safari 18:27:27 → **homi** |
| C 18:27:46 | ✓ 18:27:49.1 — homi 활성화 없이 `selected ABC` ×2 (A·B 와 다른 모양, 까닭 미확인) | 18:28:09.98 caret 옆 표시 1.5초, switcher log 없음, 선택 알림 없음 | Safari 18:28:12 → **ABC**, Orca 18:28:20 → ABC. Orca 에서 ⌃Space 2번(HUD 29.0·35.5) → 둘째에 homi 36.7 |
| D 18:30:49 | ✗ 켜진 동안 앞 app 이 Ghostty 그대로 — 강제 없음 | — | Safari 18:31:15 → homi (정보 없음) |

주인의 말: 첫 실행은 "소리 뒤 ⌃Space 를 눌러도 A 만 있었고 Safari 는 homi" (= A), 대조군은 "ABC 였고 Orca 로 와도 몇 번 만에 homi" (= C) 였다가 "실수, 다시" 한 뒤 "그냥 homi" (= D).
그 사이에도 Playwright 가 돌아 Ghostty 를 두 번 강제했고(18:21:42·18:25:50) 둘 다 Orca 활성화에서 저절로 돌아왔다 (18:21:58·18:26:09).

읽기: 단순한 "강제된 문서에서 ⌃Space 면 ABC 고정" 은 A 가 기각한다 — 목록을 6초 띄웠다 놓아도 Safari 는 homi 였다.
14:09 부터의 강제 12번 중 꺼진 뒤 key 없이 app 을 옮긴 9번(14:09, Terminal 5, Ghostty 2, B)은 모두 다음 활성화에서 homi 로 돌아왔고, 목록을 띄웠다 놓은 A 도 돌아왔다.
고정된 둘(15:50 Telegram·C)에는 둘 다 **꺼진 뒤 강제된 문서 안에서의 짧은 key 사건**이 있다 — 15:50 은 HUD 가 0.8–1.8초씩 4번(선택 알림 없음), C 는 1.5초 표시 1번(switcher log 없음).
남은 가설 🔶: **⌃Space 를 짧게 tap** 하면 "이전 source 로" 경로가 허용되지 않은 homi 대신 ABC 를 사용자 선택으로 고르고(이미 ABC 라 알림은 없음), **누르고 있다 놓으면** 목록의 같은 항목이라 아무것도 고르지 않는다.
C 의 1.5초가 무엇이었는지(⌃Space tap·🌐·다른 key)는 주인에게 물어 적는다. 무작위라기보다 가려지지 않은 변수일 가능성이 높지만, 두 번으로는 확정하지 않는다.
가르는 실험(각 40초): hold 20 → TextEdit → 알림음 뒤 (T) ⌃Space **짧게 한 번** → Safari / (H) ⌃Space **1초 누르고 놓기** → Safari. 예측 T=ABC, H=homi. 다른 key 는 누르지 않는다.
poller 는 18:43 부터 TIS 공유 pasteboard(선택된 input method·history·layout override·UI 순서)의 변화도 적는다 — "사용자 선택" 이 언제 바뀌는지 직접 보기 위해서다.
그 사이 input menu 는 열지 않는다 — 닫힐 때 문서가 다시 활성화된다 (17:37:10 Terminal).

**그 뒤의 두 실행과 자연 발생 한 번 (18:44–18:54, 기록 `record-2026-11-05T185448.txt`)** 이 그림을 바꿨다.

| 때 | 강제된 문서 | 강제의 모양 | 꺼진 뒤 |
|---|---|---|---|
| E `hold 20` 18:53:35 | TextEdit 18:53:38.7 | homi 활성화 → 8 ms → deactivate → ABC | Safari 18:53:59.9 → **homi** |
| F `hold 20` 18:54:12 | TextEdit 18:54:16.0, 켜진 채 옮긴 Safari 18:54:26.9 도 | 둘 다 같은 모양 | TextEdit 18:54:34.6 → **homi**, Safari 38.4 → homi |
| 18:44:27 Safari 비밀번호 칸 (주인의 손, 보안 입력 0.16초) | Safari 의 그 문서 | **homi 활성화 없이** `deactivate unknown` 뒤 `selected ABC` | Safari 의 다른 문서 18:46:58.5 → ABC, Orca 18:47:04.8 → **ABC**. 진짜 Caps Lock 18:48:16–24. Orca 에서 ⌃Space(HUD 없음) 18:48:25.3 → homi |

강제의 **모양이 둘**이다.

- ① homi 를 깨웠다가 몇 ms 뒤 재우고 ABC 로 간다 (override). 오늘 19번 — 12:34 Safari 비밀번호 칸 4, 14:09, Terminal 5, Ghostty 2, A·B·E, F 의 둘, 15:50 — 중 17번이 꺼진 뒤 첫 활성화에서 homi 로 돌아왔고,
  12:35:06 은 다음 활성화가 관측 창 밖이며, 고정된 것은 15:50 Telegram 하나다 (그 뒤 ⌃Space tap 4번).
- ② **homi 를 깨우지 않고** ABC 를 고른다. C 의 TextEdit(18:27:49 — B 에서 강제된 뒤 보통 활성화를 거치지 않은 문서)과 18:44:27 Safari(비밀번호 칸으로 바뀌며 이전 context 는 `deactivate unknown`) 둘뿐이고, **둘 다 고정**됐다.

해석 🔶: ①은 TSM 이 내려놓은 입력기를 기억해 두는 override 라 보안 입력이 꺼지면 다음 활성화에서 되살리고, ②는 깨운 입력기가 없어 ABC 를 보통 선택처럼 적는다 — 그래서 사용자 선택이 ABC 가 되고 app 을 옮겨도 돌아오지 않는다.
②가 되는 문서는 보안 입력 중에 **새로 생기거나 이미 ASCII 표시가 남은** 문서로 보인다 (비밀번호 칸, 새 입력 context, 한 번 강제된 뒤 보통 활성화를 못 거친 문서). 12:34 의 비밀번호 칸들이 ①이었던 것과 18:44:27 이 ②인 차이는 미확인이다.
15:50 의 고정은 ①이라 이것으로 설명되지 않는다 — tap 가설은 그대로 둔다. 두 길 모두 끝은 같다: **사용자 선택이 ABC**. 그래서 돌아오는 길도 같다 — input menu, 또는 강제되지 않은 문서에서의 key 전환(18:48:25 Orca, 18:28:36 Orca).
IMK log 가 남지 않은 06:06:54 Safari(06:45 까지 고정)와 10:29:47 Telegram·10:30:16 KakaoTalk(10:34:43 menu 로 복귀)은 모양을 모른다.
poller 가 적는 TIS pasteboard 는 현재 source 만 비췄다 (18:44:27 뒤 `KeyboardInputMethods = ( )`, homi 복귀 때 다시 homi) — TSM 이 기억하는 사용자 선택은 거기 없다.

가르는 실험 하나(40초): `hold 20` → TextEdit → 켜진 동안 **⌘N 으로 새 문서** → 알림음 → Safari. 새 문서가 ②라면 Safari 는 ABC 다 (E 와의 차이는 ⌘N 뿐). 맞으면 "보안 입력 중에 새 입력칸을 만들면 고정" 으로 적는다.

**돌아오는 길**: 그 app 에서 ⌃Space·🌐 를 누르지 말고 **input menu 에서 homi 를 고르거나**(10:34 Telegram·15:51 Orca 에서 됐다) **다른 app 으로 옮긴다**(14:09).
menu 에 ABC 뿐이면 아직 켜져 있거나 그 문서가 강제된 채다 — app 을 옮겼다 돌아온다.

**대응** (주인이 고른다): ① system 설정 "Caps Lock 키로 ABC 입력 소스 전환" 은 **지금 구성(ABC + homi)에서는 설정 창에 나오지 않는다** — 그 자리에 🌐 key 항목이 보인다 (11-05 주인).
11-03 의 "켤 수 없다"도 이 뜻이었다. 이 항목은 켜진 입력기 중 Info.plist 에 `TICapsLockLanguageSwitchCapable` 을 선언한 것이 있을 때 생긴다 — Apple 입력기는 선언하고
homi 는 **일부러 선언하지 않는다** ([연구 기록](research/imk-platform.md), homi 가 Caps Lock 을 직접 다루기 때문). 선언하면 system 의 Caps Lock 전환이 homi 의 Caps Lock 과 겹친다. 그래서 이 길은 없다.
어차피 보안 입력이 켜진 동안은 어느 key 로도 homi 를 고를 수 없고, 꺼진 뒤에는 문서 재활성화(app 왕복)로 돌아온다.
② 켠 쪽을 찾아 그쪽을 고친다 — 찾았다: 다른 agent 의 Playwright headless Chromium 이다 (아래). 고칠 곳은 homi 가 아니라 그 agent 의 test 이고 주인이 고른다.
③ homi 가 보안 입력이 꺼지는 순간 스스로 돌아오는 것은 다른 process 의 `TISSelectInputSource` 라 믿을 수 없고 결정 4 의 정신과도 멀다 — 채택하지 않는다.

#### 켠 process 는 다른 agent 의 Playwright headless Chromium (2026-11-05, 확인)

10:29 에 주인이 Telegram 에서 ABC 를 다시 만났다 (기록 저장 10:34:48 → `record-2026-11-05T103448.txt`). 이번엔 **input menu 에 homi 가 보였다** — 켜짐이 짧아
주인이 목록을 볼 때는 이미 꺼져 있었기 때문이다. 목록에서 빠짐은 "지금 켜져 있음", 목록에는 있는데 ABC 는 "활성화 순간에 켜져 있었음" 이다.

| 시각 | 기록 (`tis watch` · homi 기록) |
|---|---|
| 10:29:38–10:29:48 | Telegram 이 앞인 채 보안 입력이 4번 켜졌다 꺼짐 (0.25–0.75초씩). 그 사이 homi 에 온 key·modifier·활성화는 없다 — 주인의 손이 아니다 ✅ |
| 10:29:47.774–48.025 | 켜진 것으로 읽힌 0.25초 안에 10:29:47.965 KakaoTalk 활성화 → 47.982 deactivate → `selected ABC` 47.977 |
| 10:29:53–10:30:15.8 | KakaoTalk 이 앞인 채 8번 더 (0.25–2.75초씩) |
| 10:30:16.036 | Telegram 으로 돌아옴 → 활성화 2 ms 뒤 deactivate → ABC. polling 은 꺼짐으로 읽었다 — 0.25초보다 짧은 켜짐을 놓친 것으로 본다 🔶 |
| 10:34:43.55 | 주인이 input menu 에서 homi 를 고름 (활성화, 유지) → 기록 저장 |

켜고 끄는 **안무가 매번 같다**: 0.5–0.75초 → 4–5초 간격으로 0.25초 ×3 → 2초 간격으로 2.5–2.75초 ×3 → 0.5·1.25·1.25초, 모두 36초. 오늘 07:13(Orca 앞)·07:32(Orca→Safari)·
08:01·08:17(Telegram)·09:52(T3)·10:12(Telegram→Safari)·10:29(Telegram→KakaoTalk) 에 같은 안무가 돌았고, 따로 **10초 켜짐**이 07:25·07:52·08:13·10:05·10:24 에 있었다. 앞 app 과 무관한 자동화다.
unified log 의 process 활동과 대조하면 (`log show --style compact`, process 별 줄 수):

| 구간 | `chrome-headless-shell` (Playwright 의 headless Chromium) |
|---|---|
| 안무 07:13 · 07:32 · 08:01 · 09:52 · 10:12 · 10:29 | 339 · 331 · 472 · 470 · 475 · 459 줄 |
| 10초 켜짐 07:25 · 07:52 · 08:13 · 10:05 · 10:24 | 148 · 142 · 140 · 140 · 140 줄 |
| 10:47 Messages 앞 · 10:48 Telegram 앞 (20 ms polling 으로 0.64–0.85초 pulse 관측) | 168 · 119 줄 |
| 그 사이 조용한 8개 구간 (07:14·07:36·08:05·09:55·10:20·10:31·10:49) | 0 줄 |
| 10:50:21 Safari 1.1초 (1Password 자동 채움 popover 뒤 — 주인의 로그인) | 0 줄 |

켜진 구간마다 있고 조용한 구간엔 없으며 같은 안무는 같은 줄 수다 ✅. 주인 확인: "playwright 는 내 다른 agent 가 쓴거야" (10:5x). 10:50:54 에는 `Playwright` 라는 창(pid 40049, 곧 사라짐)도 떴다.
기전 🔶: Chromium 은 page 의 비밀번호 칸이 focus 를 얻으면 `EnableSecureEventInput()` 을, 잃으면 해제를 부른다 — macOS 의 headless shell 도 Cocoa 의 view 층을 쓴다
(같은 log 에 `CVDisplayLinkCreateWithCGDisplays` 오류). 로그인 test 가 비밀번호 칸을 잡는 동안(0.25–2.75초, 기다리는 test 는 10초) session 전역으로 켜지고, 그 사이 주인이 app 을 옮기면 ABC 로 강제된다.
안무의 켜진 시간은 36초 중 약 12초라 app 을 두 번 옮긴 10:29 은 둘 다 걸렸다. 06:06:50–58·06:08 에는 headless 의 log 가 없다 — 그 Safari 사례는 Playwright 가 아니라
Safari 의 로그인 칸으로 본다 🔶 (주인: 정확히 기억나지 않지만 로그인한 것 같다). 11-03 의 일곱 구간에도 headless 의 log 는 거의 없다 (15:33:50–15:34:40 에 3줄뿐, 나머지 0) —
그날의 켠 쪽은 다른 것이고 기록이 없다. 모든 사례를 Playwright 로 돌리지 않는다.

켜짐 자체를 줄이는 길은 그 agent 쪽에 있다: suite 가 로그인을 매 test 마다 하지 않게 하거나(Playwright 의 `storageState` 재사용 — 로그인 한 번), 10초 기다리는 test 를 손보거나,
headless 실행을 Linux container 로 옮기면 macOS 의 보안 입력에 닿지 않는다. 당시에는 이것을 유일한 대응으로 보았다 ("대응은 homi 밖").
켜져 있어도 homi 가 밀려나지 않게 하는 길은 homi 의 [설치 위치](#보안-입력-문서의-secure-source-와-입력기의-설치-위치-2026-11-13-확인)다 (2026-11-13).

**계보의 직접 확인 (12:34–14:28)** — `build/availability-20261103-telegram/secure-poller.log` 가 20 ms polling 으로 켜짐·앞 app 과, 켜진 순간 살아 있는 headless process 의 계보를 적었다
(scratchpad 의 `secpoll`, 입력 내용·창 제목은 읽지 않는다). 켜짐 122번 중 118번에 같은 계보가 있었다 ✅:

```text
T3 Code (Beta) [39954] → codex [67577] → fnm → node → npm run test:web tests/<spec>.spec.ts --project=chromium → node → node
  → ~/.t3/worktrees/<project>/<id>/.artifacts/playwright-browsers/chromium_headless_shell-1248/chrome-headless-shell (+ 자식 2)
```

| 실행 (첫 켜짐) | spec | 모양 |
|---|---|---|
| 12:37 · 13:02 · 13:27 · 13:49 · 14:08 | `A.spec.ts` | 36초 안무 |
| 12:53 · 13:16 · 13:41 · 14:02 · 14:22 | `B.spec.ts` | 0.25초 뒤 9.4–10.8초 (12:53 은 16.8초) — 아침의 "10초 켜짐" 이 이것이다 |
| 14:26 · 14:28 | `C.spec.ts` · `D.spec.ts` | 0.7–0.8초 ×5 뒤 11.7초 · (읽은 시점에 진행 중) |

그 프로젝트의 이름·worktree id 와 spec 이름은 자리표시(`<project>/<id>`, A–D)로 적는다 — 이 저장소는 공개이고, homi 가 남길 사실이 아니다.

codex 의 pid 가 내내 같다 — 한 agent session 이 같은 suite 를 10–15분마다 돌린다. 나머지 4번(12:34:16–12:35:10, Safari 앞)은 그 순간 headless·Playwright process 가 없었고,
Safari 가 앞일 때 켜지고 주인이 Ghostty 로 옮기자 같은 ms 에 꺼졌다 — Safari 의 비밀번호 칸으로 본다 🔶. 모든 켜짐이 Playwright 는 아니라는 직접 증거다.

그 사이 **14:09:00 에 또 ABC 로 갔다**: `A.spec` 실행의 켜짐(14:08:59.84–14:09:02.70) 안에서 주인이 Telegram → Safari 로 옮겼고(poller `front` 14:09:00.400),
IMK 의 Activate Server 14:09:00.414 → Deactivate 00.418 (4 ms) → `selected ABC` 00.441. 02.017 의 Safari 재활성화도 ABC. 꺼진(14:09:13.9) 뒤 첫 문서 활성화인 14:09:39.98 의 Telegram 에서
homi 로 돌아왔다 (`selected homi` 40.05) — ABC 는 40초였고 기록 저장은 없었다. 122번 켜짐 중 ABC 는 이 한 번뿐이다: 켜진 안에 문서 활성화가 끼어야 걸린다.

### 보안 입력 문서의 secure source 와 입력기의 설치 위치 (2026-11-13, 확인)

위 절의 "ABC 를 고른다"는 모든 입력기의 이야기가 아니다. TSM 은 보안 입력이 켜진 채 활성화된 문서에서 **secure 로 분류한 source 만** 쓰고,
입력기의 분류는 **설치 위치**로 정해진다. `~/Library/Input Methods` 의 homi 는 secure 가 아니어서 밀려났다 — 2026-11-15 에 `/Library/Input Methods` 로 [옮겼다](#옮긴-뒤-읽은-값-2026-11-15).

TSM document 는 app 의 입력칸(text context) 하나에 대응하는 TSM 쪽 객체다. 입력칸이 focus 를 얻으면 그 document 가 활성화되고, 그때 어떤 input source 를 쓸지가 정해진다.
macOS 27.2 (26B123) HIToolbox 의 disassembly 에서 세 곳이 맞물린다 ✅ (dyld shared cache, lldb):

| 단계 | 함수 | 하는 일 |
|---|---|---|
| 분류 | `islGetInputSourceIsSecureCandidate` | source 마다 `TSMInputSourcePropertyIsSecure` 를 정한다. true 는 keyboard layout, `/System/` 아래의 것, bundle 경로가 `/Library/Input Methods/` 로 시작하는 입력기. 나머지는 false 다 — 서명이나 plist 는 보지 않는다 |
| 문서 활성화 | `MyActivateTSMDocument` | 그 순간의 `SLSIsSecureEventInputSet()` 을 **한 번** 읽어 문서에 적는다 (이 값을 쓰는 곳은 여기뿐이다). secure 문서가 고를 수 있는 것은 `TISCreateSecureKeyboardInputSourceList()` — 활성화된 source 중 secure 인 것 — 이고, 지금 source 가 거기 없으면 그 안에서 고른다 |
| key 전달 | `-[IMKInputSession_Modern _postEvent:completionHandler:]` · `_Legacy` · `TSMEventToInputMethod_WithCompletionHandler` | secure 문서에서는 secure 가 아닌 입력기에 event 를 보내지 않는다 (오류 -9874) |

옮기기 전에 읽은 값 ✅ — `tis secure sources` 가 private `TSMGetInputSourceProperty` 로 읽기만 한다 (Apple 두벌식은 11-13 에 목록 전체를 읽은 값):

| source | secure | 입력기 bundle |
|---|---|---|
| `com.apple.keylayout.ABC` | true | (keyboard layout) |
| `com.apple.inputmethod.Korean.2SetKorean` | true | `/System/Library/Input Methods/KoreanIM.app/Contents/PlugIns/KIM_Extension.appex` |
| `com.unocult.inputmethod.homi.korean` | **false** | `~/Library/Input Methods/homi.app` |

위 절의 관측이 여기서 나온다:

- 켜진 순간에 문서 활성화가 끼어야 걸리고, 강제된 문서는 꺼진 뒤에도 다시 활성화될 때까지 ABC 다 — 문서의 secure 표시를 활성화 때만 적기 때문이다.
- Secure Keyboard Entry 를 켠 Terminal 자신은 homi 그대로다 — 이미 활성화된 문서다.
- 되돌리려는 ⌃Space 가 ABC·Apple 두벌식만 돈다 — secure 목록이다.

외부 사례도 같다. macSKK 는 macOS 15.4.1 에서 같은 증상을 `/Library/Input Methods` 이동으로 풀었고 v2.0.0 부터 그 위치가 기본이다 (macskk#351, [조사](research/imk-platform.md)).
이 사실은 9-25 조사에 있었지만 10-09 에 "두 위치 모두에서 발생"이라는 관측으로 [기각](stability-review.md)됐고, 11-05 의 실험 후보에도 들지 않았다.

따로 남는 것:

- 비밀번호 칸 자체가 ABC 인 것은 다른 제한이다 (AGENTS.md 함정 7). 옮긴 뒤에도 그런지는 아래의 남은 확인에 든다.
- 옮기면 homi 가 보안 입력 중에도 동작한다 — 그동안 event tap 은 keyboard 를 보지 못하므로 수식키 tap 은 [기존 counter 판정](#quartz-와-imk-사이-modifier-event-의-연결-2026-10-29)으로 내려간다. 이미 활성화된 문서에서는 옮기기 전에도 그랬다.

#### 옮긴 뒤 읽은 값 (2026-11-15)

15:52 KST 에 주인이 `scripts/install.sh --system` 으로 같은 build 를 옮겼다. 읽기만 해서 확인한 것 ✅:

| 무엇 | 값 | 읽은 방법 |
|---|---|---|
| 분류 | homi 의 두 source 모두 secure, 입력기 bundle 은 `/Library/Input Methods/homi.app` | `tis secure sources` |
| secure 목록 | `com.apple.keylayout.ABC` 와 `com.unocult.inputmethod.homi.korean` | `TISCreateSecureKeyboardInputSourceList()` 직접 호출 |
| 반영 | sandbox 밖의 app 에는 logout 없이 됐다 — 14:21 부터 돌던 imklaunchagent 가 15:52:48 에 새 위치의 homi 를 띄웠다. sandbox app 은 [아니다](#sandbox-된-app-은-옮긴-위치를-logout-전에는-알지-못한다-2026-11-16) | `ps` |
| enabled·선택 | 그대로다. third-party 입력기의 enabled 목록(`com.apple.inputsources` 의 `AppleEnabledThirdPartyInputSources`)은 bundle ID 로 적혀 있고 경로가 없다 | `tis list`, `defaults read` |
| 손쉬운 사용 허가 | 그대로다. 서명의 designated requirement 는 identifier 와 인증서뿐이고 경로가 없다 — 새 process 가 허가를 확인한 뒤에만 만드는 session event tap 이 요청한 mask 그대로 걸려 있다 | `codesign -d -r-`, `CGGetEventTapList` |
| 사본·등록 | disk 와 LaunchServices 에 하나씩 | `mdfind`, `lsregister -dump` |

보안 입력을 켜야 해서 주인이 본 것 ✅ — 켜진 동안 새로 활성화한 문서에서 homi 가 유지되고 Caps Lock 전환도 된다
([11-17](#주인-확인-보안-입력-중에도-sandbox-app-에서-homi-가-유지된다-2026-11-17)).
아직 보지 않은 것 🔶 — 비밀번호 칸을 나온 뒤 homi 로 돌아오는가(아래의 한 번뿐이다), 보안 입력 중의 조합 중 Enter 다시 보내기.

비밀번호 칸의 관측 하나 (2026-11-16, 주인이 T3 Code 의 암호 입력 card 를 쓰는 동안 `tis watch` 와 homi 의 lifecycle log): 칸이 보안 입력을 켜자(16:24:59.927)
homi 가 activate 됐다가 3 ms 뒤 deactivate 되고 ABC 가 됐다(16:25:00.126) — 칸 안은 ABC 다 ✅. card 가 닫히고 보안 입력이 꺼진 직후의 첫 문서 활성화(16:25:19.046)에서
homi 로 돌아왔다 ✅. 옮기기 전에도 저절로 돌아오던 모양(깨웠다 재우는 override)이라 이 한 번을 옮긴 효과로 세지 않는다.
11-17 의 같은 card 에서도 같았다 — 켜지고(02:06:57.562) 0.3초 뒤 ABC, card 가 닫히며 02:07:00.884 에 homi. Safari 같은 sandbox app 의 비밀번호 칸은 옮긴 뒤에 아직 보지 않았다.

#### sandbox 된 app 은 옮긴 위치를 logout 전에는 알지 못한다 (2026-11-16)

위 표의 "logout 없이 반영됐다"는 sandbox 밖의 process 만 보고 내린 결론이었다 — 틀렸다. 옮긴 뒤 새로 뜬 sandbox app 은 homi 를 찾지 못한다 ✅:

- 옮긴 뒤에 input source cache 를 다시 쓴 sandbox app 10개(`$DARWIN_USER_CACHE_DIR/<bundle ID>/com.apple.IntlDataCache.le` — FaceTime·Books·TextEdit 등) 모두에 입력기 목록(`.le.kbdx`)이 없다.
  옮기기 전에 쓴 66개의 `.le.kbdx` 는 모두 옛 `~/Library/Input Methods/homi.app` 을 적고 있다. sandbox 밖의 cache(`$DARWIN_USER_CACHE_DIR/com.apple.IntlDataCache.le.kbdx`)만 새 위치다.
- App Sandbox 로 서명한 시험 process 는 `/Library/Input Methods/homi.app` 을 읽을 수 있는데도 TIS 목록에 homi 가 없다 (설치된 source 331개, sandbox 밖은 333개).
  `TISCopyInputSourceRefForInputSourceID` 도 NULL 을 준다. 시험 source 는 `build/system-location-20261115/sandbox-probe/` 에 있다.
- 옮기기 전부터 떠 있던 sandbox app(Safari·Telegram·KakaoTalk·Mail·Notes, 11-15 14:21 시작)은 memory 의 목록으로 계속 동작한다. sandbox 밖의 app(Ghostty·T3 Code·Orca·Finder)은 바로 새 위치를 썼다.

입력기를 `/Library/Input Methods` 에 처음 놓으면 logout 하라는 관례가 여기서 나온다 — [재시동 뒤](#재시동-뒤에는-sandbox-process-가-homi-를-찾는다-2026-11-17)에는 찾는다.

**이 상태에서 TextEdit 이 죽었다** (16:31:57, 주인의 `tis secure hold 20` 실험 중 — 보안 입력이 원인은 아니다). 입력 소스 전환 HUD 를 띄우라는 message 가 TextEdit 에 왔다 ✅ (log):
`-[TUINSCursorUIController showTextInputMenuHUD:]`, `tsmEnabledInputSourceIDs = (ABC, homi.korean)`, `tsmSelection = 1`.
`TextInputUIMacHelper` 의 `-[TUINSCursorUIController _selectCurrentInputSource]` 는 고른 ID 를 `TISCopyInputSourceRefForInputSourceID` 로 찾아 `TSMSelectInputSource` 에 넘기고 `CFRelease` 한다 —
NULL 검사가 없다 ✅ (disassembly, macOS 27.2.1 26B131). TextEdit 의 process 는 homi 를 모르니 NULL 이 왔고 `CFRelease(NULL)` 로 죽었다 (`TextEdit-2026-11-16-163201.ips`).
homi 는 죽지 않았고 TextEdit 의 문서에서 activate 된 적도 없다. HUD 의 목록은 homi 를 아는 process 가 만들고, 고르는 일은 homi 를 모르는 app 이 한다 —
둘이 어긋나 있는 동안 그 app 에서 ⌃Space·🌐 로 HUD 를 띄우면 같은 일이 난다.

같은 실험에서 **보안 입력 중의 문서 활성화는 homi 를 유지했다** ✅ — 켜진 21초(16:31:49.677–16:32:10.679) 동안 Ghostty 2번·UserNotificationCenter 1번의 활성화에서
선택된 source 는 줄곧 `homi.korean` 이었다 (`tis watch`, homi 의 lifecycle log). 옮기기 전에는 이런 활성화마다 4 ms 뒤 ABC 가 됐다. sandbox app 에서의 확인은 logout 뒤로 남는다.
그 구간에 homi 가 받은 key 는 없어, 보안 입력 중의 기록 제외는 실제 app 에서 아직 보지 못했다.

#### 재시동 뒤에는 sandbox process 가 homi 를 찾는다 (2026-11-17)

01:24 에 재시동하고 01:26 에 login 했다. 같은 시험 process 가 sandbox 안에서도 source 333개를 읽고, 입력 소스 HUD 가 쓰는 조회(ID 로 거른 enabled 목록)로
`homi.korean` 을 찾는다 ✅ — TextEdit 을 죽인 NULL 이 더는 나오지 않는다.

바뀐 것은 root 만 쓰는 system cache 다 ✅: `/System/Library/Caches/com.apple.IntlDataCache.le.kbdx` 가 login 때(01:26:49) 새로 만들어졌고 `/Library/Input Methods/homi.app` 을 적는다.
같은 순간 sandbox 된 agent(MenuBarAgent·SSMenuAgent)가 그 cache 를 쓰려다 kernel 에 거부당했다 (log 의 `deny(1) file-write-data`).
재시동 뒤에 자기 container 의 cache 를 쓴 process 17개는 `.le` 만 두고 `.le.kbdx` 는 두지 않는다.

그래서 이렇게 읽는다 🔶: sandbox process 는 `/System`·`/Library` 의 입력기를 login 때 만들어지는 system cache 로 알고, 자기 container 의 `.le.kbdx` 는 user 위치의 입력기가 있을 때만 만든다.
옮긴 날의 system cache 는 옮기기 전 login(11-15 14:20)의 것이었고 user 위치는 비어 있었다 — 그날 그 cache 의 내용은 읽어 두지 않았다.

- logout 만으로 되는지는 보지 않았다.
- 같은 자리의 교체(재설치) 뒤에도 찾는다 ✅ — 02:07:12 에 다시 설치한 직후, system cache 는 login 때의 것 그대로인데 시험 process 가 sandbox 안에서 333개와 homi 를 읽었다.
  경로가 같으면 낡은 cache 로도 맞는다. 재설치마다 logout 할 필요는 없다.
- 손쉬운 사용 허가는 재시동 뒤에도 그대로다 ✅ — tccd 가 homi 의 `kTCCServiceListenEvent` 조회에 허가(`authValue=2`)로 답했고 event tap 이 걸려 있다.
- 실제 sandbox app 의 입력과 보안 입력 중의 유지는 같은 날 주인이 [확인했다](#주인-확인-보안-입력-중에도-sandbox-app-에서-homi-가-유지된다-2026-11-17).

#### 주인 확인: 보안 입력 중에도 sandbox app 에서 homi 가 유지된다 (2026-11-17)

재시동 뒤에 주인이 TextEdit 에서 한글을 치고, Ghostty 에서 `tis secure hold 30` 을 건 채 다시 쳤다. `tis watch`·homi 의 lifecycle log·주인이 저장한 기록으로 본 것 ✅:

- 보안 입력 없이: 재시동 뒤에 뜬 sandbox app 인 Safari(01:40:50)와 TextEdit(01:49:42)이 homi 를 activate 하고 key 를 보냈다.
- 켜진 31.5초(01:50:08.312–01:50:39.815) 동안 문서 활성화가 7번 있었다 — TextEdit 3·T3 Code 2·Ghostty 1·Finder 1. 선택된 source 는 줄곧 `homi.korean` 이다.
  [11-05 의 실험](#보안-입력이-켜진-동안-문서-활성화는-homi-대신-abc-를-고른다-2026-11-05-확인)에서는 같은 활성화마다 ABC 가 됐다.
- 그동안 TextEdit 에서 homi 가 key 37개를 받아 20개를 조합하고(mark·insert 각 20) 17개를 넘겼다. Caps Lock tap 10번이 모두 mode 를 바꿨다 (`modifier kc=62 → toggle`).
- 기록에는 그 구간의 key·mark·insert 77줄이 `(secure input)` 으로만 남았고 구간 밖의 159줄에는 내용이 있다 — 어긋난 줄이 없다 (`Recorder.line`).

같은 시간에 입력 소스 단축키가 두 번 쓰였다 — Safari 에서 ⌃⌥Space(01:42:19, ABC 로), TextEdit 에서 ⌃Space(01:49:42, homi 로). system log 에는 수식키와 시각만 남아,
key 는 단축키 설정(symbolic hotkey 60·61)과 맞춰 본 것이다 🔶. 둘 다 짧게 눌러 HUD 는 뜨지 않았다 (`showTextInputMenuHUD:` 가 없다) —
HUD 를 띄운 채의 선택은 실제 app 에서 아직 보지 않았다. 시험 process 의 조회는 NULL 을 주지 않는다.

남은 것 🔶: 비밀번호 칸을 나온 뒤의 복귀(sandbox app), 보안 입력 중의 조합 중 Enter 다시 보내기.

### input menu 의 비활성·누락 (2026-10-09, 미해결)

> 2026-11-03 의 Telegram 보고는 [homi 에서 벗어나는 구간](#input-source-가-homi-에서-벗어나는-구간-2026-11-03)으로 기록했다 — 같은 증상일 수 있으나 원인은 미확정이다.
> 2026-11-05 에 [보안 입력 중의 문서 활성화](#보안-입력이-켜진-동안-문서-활성화는-homi-대신-abc-를-고른다-2026-11-05-확인)가 같은 모양을 만드는 것을 확인했다.
> 아래 과거 사례들의 당시 보안 입력 상태는 미관측이라 사례별 확정은 아니다.

- 주인: homi 가 흐려져 선택되지 않거나 menu bar 의 input menu 에서 사라졌다. 모든 app 에서 이상한 때도,
  app 을 옮기면 회복되는 때도 있었고, 잠금화면을 다녀오면 회복되기도 했다. ✅ (사용 관측)
- user·system 두 설치 위치에서도 같은 증상이 있었다. 설치 위치 변경은 해결의 증거가 아니다. ✅ (주인)
  — 2026-11-13: 보안 입력의 배제는 [설치 위치로 갈린다](#보안-입력-문서의-secure-source-와-입력기의-설치-위치-2026-11-13-확인). 당시 system 위치에 어떻게 설치했는지와 보안 입력 상태는 기록이 없어,
  이 관측이 다른 원인(문서별 자동 전환은 10-31 까지 켜져 있었다)의 것인지는 모른다 🔶.
- System Settings 의 등록까지 사라졌는지는 확인하지 않았다. menu 의 가용성 변화와 등록 소실을 같은 현상으로 판단하지 않는다.
  당시 Secure Keyboard Entry 상태·TIS 속성·process 상태의 동시 관찰이 없어 원인은 아직 모른다.
- 2026-10-30 [T3 Code 의 메시지 입력칸에서 항목 누락이 재발](apps/t3-code.md#input-menu-에서-homi-누락-2026-10-30-미해결)했다.
  같은 process·controller 표시 ID 의 선택 해제와 회복 log 를 확보했다. TIS·Secure Event Input 조회는 회복 뒤라 원인은 계속 미확정이다.
- 2026-10-31 [Orca 에서 누락 보고 당시 enabled·process 유지와 Secure Event Input=false 를 확보](apps/orca.md#input-menu-의-homi-누락-보고와-회복-2026-10-31-미해결)했다.
  주인은 웹에서 ⌘Tab 복귀 직후 없었고, 그 창에서 기다리다가 다시 선택할 수 있었다고 정정했다. 다른 app 을 다시 다녀와 회복했다고 해석하지 않는다.
  접근성 menu 조회에는 ABC 만 있었지만 화면 전체·동일 입력칸 focus 는 미확인이라 보기 착오와 정상적인 context 제한도 배제하지 않는다.

다음 재발에서는 app 이동·잠금·재설치 전에 아래 `tis snapshot`으로 상태를 확보한다. System Settings의 등록이나 실제 menu 표시까지
이 명령이 확인하는 것은 아니므로, 주인이 본 화면·시각과 함께 대조한다.

- parent·mode 의 enabled 와 현재 source/layout 은 함께 읽는다. enabled 만으로 menu 의 선택 가능 여부를 판정하지 않는다.
- `kTISPropertyInputSourceIsSelectCapable` 은 현재 상태와 무관한 **static capability**다. gray menu 의 detector 로 쓰지 않는다.
  ✅ (macOS 27 SDK `TextInputSources.h` · 2026-10-09)
- `IsSecureEventInputEnabled()` 는 어느 process 에서든 Secure Event Input 이 켜졌으면 true 다. thread safe 하지 않으므로 main thread 에서 읽는다.
  true 만으로 homi 비활성의 원인을 확정하거나 켠 app 을 알아낸 것은 아니다. ✅ (같은 SDK `CarbonEventsCore.h`)
- `kTSMDocumentEnabledInputSourcesPropertyTag`는 문서에서 허용할 source 를 전역 enabled 목록의 일부로 제한한다.
  하나만 허용하면 그 source 를 자동 선택한다. `TSMGetActiveDocument`는 호출한 app 의 context 를 가리키므로 외부 probe 의 값을 대상 app 의 값으로 읽지 않는다.
  ✅ (macOS 27.2 SDK `TextServices.h` · 2026-10-31). Secure Event Input 과 이 제한의 조작은 [Chromium 코드에서도 별개](apps/engines/chromium.md#입력-context-와-source-제한-2026-10-30)다.
- `tis watch`와 homi 의 source 알림 log 는 callback 때의 현재 source 를 읽는다. 알림 도착 사이에 여러 전환이 있으면 중간 상태를 놓칠 수 있다.
  ✅ (`Watcher.report`·`SourceWatcher.sourceChanged` + [Orca 동시 관측](apps/orca.md#input-menu-의-homi-누락-보고와-회복-2026-10-31-미해결)).
- TIS source ID는 unique reverse-DNS 문자열이며, property가 없음·invalid일 때 Get은 NULL을 반환할 수 있다(`TextInputSources.h:313–332, 703–710`).
  현재 keyboard source의 ID가 실제로 NULL이었던 증거는 없다. `TISCopyCurrentKeyboardInputSource` 주석은 NULL 발생 조건을 명시하지 않는다.
  2026-11-01 `CurrentSource`가 nil·CF 타입 불일치·빈 ID를 이유별 unknown으로 구분하도록 바꿨다([교훈](lessons.md#source-id-의-앞부분만-비교해-다른-입력기를-homi-로-본다-2026-11-01)).
  관측과 행동은 별개다. property nil·빈 ID의 기존 false fallback은 유지하고 Copy nil·타입 오류에도 방어적으로 false를 쓴다.
  종료 생략·Caps remap 유지·Chromium commit은 손실 조건이 서로 달라 새 방침을 채택하지 않았다. [source 종료의 정보 경계](stability-review.md#유지보류기각하는-제안)를 따른다.
  2026-11-03: 알림의 판단은 `SourceNotice` 로 분리해 test 로 고정했고, 바꿀 기준은 [두 세계](stability-review.md#source-종료-판단의-두-세계-2026-11-03)에 있다. 경고를 넣은 뒤 persisted log 에 unknown 은 없다.

이 관찰을 typing 경로에 넣거나 system 상태를 바꾸지 않는다. 관찰 중 `imklaunchagent` 를 종료하지 않는다.

### 읽기 전용 availability snapshot (2026-11-01)

`tools/tis`의 `snapshot`은 일회성 JSON 관측이다. 평소 `swift build --product tis`로 준비한 뒤,
재발 시 agent의 shell에서 다음 명령을 실행한다. Terminal로 직접 이동하면 관측할 front app이 바뀔 수 있다.

```sh
.build/debug/tis snapshot
```

| 수집값 | 해석 범위 |
|---|---|
| 앞뒤 front app의 bundle ID·PID·launchDate, 현재 source | 관측 사이의 변화를 비교한다. 앞뒤가 같아도 중간 전환·복귀를 배제하지 않는다. |
| 현재 layout, 최근 ASCII-capable source·layout, homi parent·mode의 enabled/selected/static selectCapable | 서로 다른 TIS 속성이다. 등록·enabled만으로 특정 입력칸의 menu 표시나 선택 성공을 판단하지 않는다. |
| Secure Event Input | system 전역 활성 여부. 켠 pid 는 `tis secure`·`tis watch` 가 IORegistry 에서 읽는다 — [기전과 한계](#보안-입력이-켜진-동안-문서-활성화는-homi-대신-abc-를-고른다-2026-11-05-확인). |
| homi process 후보의 PID·시작 시각·실행 경로·종료 여부 | `NSRunningApplication`의 bundle ID 조회 결과다. 빈 목록은 이 API에서 찾지 못했다는 뜻이며, PID만으로 process 수명을 확정하지 않는다. |
| user·system 설치 위치의 on-disk UUID·CDHash | 디스크의 파일만 식별한다. UUID는 architecture별, CDHash는 host native architecture의 display 결과이며 서명 검증 결과가 아니다. 실행 중인 loaded UUID는 `not_collected`로 남긴다. |
| 현재 Caps Lock source의 HID mapping 목적지 | 현재 설정값만 읽는다. 물리 key 전달·mapping 적용 성공·설정 소유권은 확인하지 않는다. |

수집은 순차적이고 원자적이지 않다. 항목마다 시작·끝 시각을 붙이고, 설치 경로의 전후 file metadata가 달라지면 변경을 표시한다.
metadata가 같아도 UUID와 CDHash가 같은 설치 순간을 보았다고 보장하지 않는다. 외부 도구에는 출력 상한과 timeout을 두지만,
이 제한이 main thread의 TIS·AppKit·HID 동기 호출까지 중단시키는 것은 아니다.

성공한 빈 조회와 nil·타입 오류·실패를 구분한다. `partial=true`이면 확인 가능한 값과 실패 사유를 모두 출력하고 exit 1,
완전 수집은 exit 0, 사용법·JSON 출력 준비 오류는 exit 2다. `not_collected`는 의도적 제외이며 그 자체로 partial이 되지 않는다.
exit 1의 JSON도 버리지 않는다. 결과는 stdout에만 출력하며 자동 저장·상시 감시는 없다.
입력 내용·key 기록·AX·window title·웹 URL·사용자 log는 조회하지 않는다. 결과의 homi 실행 경로에는 사용자 홈 경로가 포함될 수 있다.
source 선택·enable·등록, HID 변경, app activation이나 복구 동작은 호출하지 않는다.

**검증**: 새 TIS test 11개는 빈 조회·nil·CF 타입 오류, 수집 순서·전후 변화·부분 실패, 여러 process 후보,
설치 파일 교체·출력 형식 오류, child의 timeout·출력 상한·pipe 설정 실패를 검사한다.
`swift build`와 Release tool build가 성공했고 Debug·Release 각각 326개 test에서 기존 일반 key 재진입 known issue 1개 외 새 실패나 warning은 없었다.
2026-11-01 08:46 KST, Debug·Release 명령을 실제 실행해 exit 0·`partial=false`와 올바른 JSON key를 확인했다.
각 수집의 앞뒤는 Emacs·homi 선택으로 같았고 디스크 UUID는 기존 설치 기록과 일치했다.
이는 정상 상태의 도구 검사이며 비활성 재현이나 원인 교정의 증거는 아니다. 제품 코드를 바꾸거나 재설치하지 않았다.
근거는 `build/availability-snapshot-20261101/`의 `final-debug-tests.log`·`release-tests.log`·`command-verification.json`·`smoke-final-{debug,release}.json`이다.

## client 호출은 IMK lifecycle 을 재진입시킬 수 있다

기존의 lifecycle 재진입 관측과 일반 key가 같은 controller로 중첩되는지는 별개다. 제품 코드 모델에는 후자를 허용한 [조건부 반례와 가정](stability-review.md#imk-이론-검증-범위-2026-11-01)이 있으나,
2026-11-03 실제 IMK 경로에서는 client 호출 중의 새 key 가 homi 에 오지 않았다 — [아래 실험](#client-호출-중-같은-입력칸의-새-key-2026-11-03).

- client 를 부르는 동안 `commitComposition`·deactivate·activate 가 끼어들 수 있다.
  macOS 27 의 실제 관측은 [PriType #15](https://github.com/ghostface2232/PriType-Swift/pull/15)에 있다.
  homi 에 같은 callback 순서를 주입하자 한자 질의는 Swift exclusive access 충돌로 abort 했고,
  `insert → mark` 도중 deactivate 는 Session 이 비었는데 client 에 mark 를 다시 남겼다. ✅ (2026-10-09, Debug·Release regression)
- `SessionDriver` 가 질의·상태 변경·client 반영을 함께 감싸고, 재진입한 종료 요청을 경계 끝에서 처리한다.
  한자 질의는 원본 Session 접근 밖에서 같은 동기 event 안에 두고, 중첩 전이로 낡아진 결과는 취소한다 ([교훈](lessons.md#한자-질의-중-중첩-입력이-session-접근과-겹친다-2026-11-01)).
  같은 경계 안의 deactivate → activate 는 명시적인 commit 요청이 없을 때만 상쇄한다. 지연된 후보 표시는 controller 와 조합 세대가 맞는지 확인한다.
- macOS 26 에서 다른 process 의 input source 전환에 deactivate 가 빠진 관측이 있다
  ([Squirrel #1140](https://github.com/rime/squirrel/issues/1140), [대응 #1142](https://github.com/rime/squirrel/pull/1142)).
  homi 도 source 알림에서 bound client 의 조합을 정리한다. ✅ (callback 누락을 주입한 regression)
  대상은 마지막으로 활성화되거나 event 를 받은 weak controller 하나다. 모든 종료 순서와 실제 app 을 검증한 것은 아니다.
  이것이 menu bar 의 비활성 증상을 고쳤다는 증거는 아직 없다.
  2026-11-01 정적 검토: `SourceWatcher`는 현재 TIS 선택을 먼저 읽고 remap·표시 등을 갱신한 뒤, 그때의 최신 owner에게 전달한다.
  그 사이 재진입으로 owner가 바뀔 수 있다고 가정하면 조회 시점과 대상이 어긋나지만, 실제 발생은 미확인이다.
  다른 source를 거쳐 homi로 돌아온 뒤 알림을 받으면 현재 선택은 true여서 이전 controller의 종료를 복구하지 않는다.
  이 사실만으로 글자 유실을 확정할 수는 없다. client 자체 확정과 별도 종료 여부가 필요하며 [대상 확대의 판단](stability-review.md#유지보류기각하는-제안)을 따른다.

### client 호출 중 같은 입력칸의 새 key (2026-11-03)

probe(`NSTextView`)가 homi 의 client 호출을 처리하는 **도중에** 같은 입력칸에 새 key `k` 를 보냈다. 주인이 실제로 친 key 위에 한 번만 얹었다
(`scripts/probe.sh <log> --inject-nested-key` 는 첫 `insertText`, `--inject-nested-key-on-mark` 는 첫 `setMarkedText` 도중). macOS 27.2, 설치본 `059B2844`, 근거는 `build/key-reentry-20261103/`.

| homi 가 진행 중인 호출 | 끼어든 key 의 결과 (probe log) | homi 가 받았나 | 화면 (주인 확인) |
|---|---|---|---|
| `insertText "한"` (`한` 뒤 `ㄱ`) | 그 안에서 client 에 `insertText "k"`, handled | 아니다 — `key.whileBusy` 없음 | `한kㄱ` |
| `setMarkedText "ㅎ"` (첫 `ㅎ`) | client 호출 없이 handled — key 가 사라졌다 | 아니다 | 밑줄 친 `ㅎ` |

- **IMK 는 client 호출 중의 새 key 를 같은 controller 에 넣지 않았다** ✅. homi 의 조합과 client 의 mark 도 어긋나지 않았다(`ㄱ`·`ㅎ`).
  [일반 key 재진입 반례](stability-review.md#imk-이론-검증-범위-2026-11-01)의 전제 — 중첩 key 를 homi 가 처리한다 — 는 이 두 경로에서 성립하지 않았다.
- 대신 그 key 는 **homi 를 거치지 않고** 글자 그대로 들어가거나(insert 중) 사라졌다(mark 중) ✅. insert 중의 경우는 순서도 바뀌었다.
  homi 는 그 key 를 보지 못하므로 homi 쪽에서 되돌릴 수 없다. 처리하는 쪽이 app 의 IMK 다리인지 homi process 의 framework 인지, 두 결과가 왜 다른지는 모른다 🔶.
- app 이 client 호출을 처리하는 **도중에** key 를 꺼내 보낸 경우다. 보통의 AppKit app 은 그 사이 key 를 꺼내지 않는다고 본다 🔶. 실제 app 이 이 순서를 만드는지,
  activate 의 layout 호출 중에도 같은지는 확인하지 않았다 (probe 가 그 호출에 끼어들 방법이 없다).
- 겉모양은 [Telegram 의 두 미해결 증상](apps/telegram.md#client-호출-중-새-key-의-우회와-대조-2026-11-03)과 같다 — 원인으로 단정하지 않는다.
  homi 의 최근 기록은 homi 에 도착한 key 마다 `key` 줄을 남기므로, 재발 직후 "최근 key 기록 저장"이 그 key 의 도착 여부를 가른다.
- 같은 날 `--check-input-manual` 자동 검사는 첫 입력칸을 비우는 layout 에서 probe 가 crash 했다 — `@objc ProbeTextView.selectedRange` getter 의
  executor 검사 안 EXC_BAD_ACCESS(`build/key-reentry-20261103/probe-crash.ips`). 원인을 확인하기 전에는 actor 검사를 우회하지 않는다.

### 실행본과 진단 기록의 연결 (2026-11-01)

설치 경로를 새 bundle로 교환해도 이미 실행 중인 process는 이전 코드를 계속 가진다. 이후 그 경로의 executable을 다시 읽으면
실행 중인 코드와 다른 파일을 식별할 수 있다. homi는 startup에 `dladdr`로 자기 executable 안의 주소가 속한 loaded image를 찾고,
`MH_EXECUTE`인 64-bit Mach-O의 `LC_UUID`를 한 번 읽어 보존한다. 설치 SDK의 `dlfcn.h`·`mach-o/loader.h`와
제품 helper를 직접 compile한 독립 Debug·Release A/B 실행본으로 확인했다. 첫 UUID 조회 전에 A의 경로를 B로 바꿔도
기존 process는 A, 새 process는 B의 `dwarfdump --uuid` 결과와 일치했다(`build/diagnostic-identity-20261101/product-helper/output.txt`).

시작 log와 주인이 요청한 최근 기록 header는 같은 `BinaryIdentity.current`와 `ControllerTraceID.process` 값을 쓴다.
installer는 서명·strict 검증한 staging executable의 architecture별 UUID를 조회하고 교환 성공 뒤 출력한다.
그 출력만으로 새 process가 이미 실행됐다는 뜻은 아니다. loaded UUID와 설치 출력의 해당 slice를 대조해야 한다.
조회 불가·형식 오류는 `unknown`으로 표시하며 입력기 기동이나 설치·export를 막지 않는다. 코드 서명 실패는 기존처럼 설치를 중단한다.

UUID는 executable slice 식별자이며 bundle 전체·resource·code signature/CDHash·source commit이나 암호학적 동일성의 증거가 아니다.
loaded pointer 경로는 dyld가 유효한 image를 올렸다는 전제를 둔다. bounded parser의 잘못된 buffer 검사는 임의 포인터의 안전성을 증명하지 않는다.
key마다 UUID를 계산하거나 disk를 읽지 않으며 입력 내용을 추가 수집하지 않는다.
기록 파일의 충돌 방지는 [별도 교훈](lessons.md#같은-초에-저장한-진단-기록이-이전-파일을-덮어쓴다-2026-11-01)을 따른다.

2026-11-01 08:08 설치본의 출력은 `491DDEFC-CD9C-307F-9F87-3E2CE248C435`(arm64)이며,
08:09 시작한 실제 homi process `67210-029131E8-A9DF-4B0C-8B2B-9D219E95207E`의 시작 log와 일치했다.
근거는 `build/diagnostic-identity-20261101/final-install.log`·`startup-final.log`다. 사용자의 실제 기록 export는 실행하지 않았으며,
header 연결은 제품 helper에 합성 identity·snapshot을 넣은 test와 `saveRecord`의 호출 연결로 확인했다.

### client 호출 단계의 관측

controller 표시 ID 는 2026-10-31 12:44 설치본부터 process PID·UUID 와 생성 번호다.
[이전 hash 방식의 한계와 교정](lessons.md#controller-진단-id-의-수명-구분)을 따른다. 이 ID 는 controller 수명을 구분하며 실제 입력칸의 소유권을 증명하지 않는다.

`SessionDriver.clientTrace` 는 마지막 안전한 경계에서 옮긴 `composing`·`candidates` boolean 과 호출 metadata 만 가진다.
`perform`·`finish` 의 mutating call 이 반환한 뒤 cache 를 갱신한다. callback 에서 Session 을 직접 읽거나 client 에 더 묻지 않는다.
실제 `Client` 의 fake proxy callback 과 mutating 질의 test 로 exclusivity 충돌 없이 읽히고 추가 질의가 없음을 확인했다. ✅ (2026-10-09, Debug·Release)

| 기록 | 의미 · 한계 |
|---|---|
| `event` | driver 의 동기 transaction ID. key 외의 명시적 commit·종료 flush 에도 붙으므로 물리 key 번호가 아니다 |
| `batch`·`action` | client 에 보낼 목록과 그 안의 순서. 목록 전체를 첫 IPC 전에 계획한다 |
| `localMarkPlan` | 가장 최근 계획한 mark 의 token. `insert(old) → mark(next)` 의 insert 중에도 next 계획을 볼 수 있다 |
| `markAttempt`·`markReturn` | 마지막 mark 호출의 시작·정상 반환 token. 반환은 renderer 적용·확정의 증거가 아니다 |
| `call(kind,depth,…)` | 지금 실행 중인 insert·mark·query·layout 과 중첩 깊이 |
| `returnedCall` | `.return` log 에서 방금 반환한 호출 ID. 이때 `call(…)` 은 이미 복구된 바깥 frame 이다 |
| `inputDepth`·`mutation`·`explicitEnd` | 실제 입력 handler 안인지, Session 변경 중인지, 명시적 종료가 대기·flush 중인지 |

token 은 글자의 동일성·DOM 입력칸·callback 의 적용 대상을 증명하지 않는다. 같은 글자와 빈 mark 도 새 계획이고,
조합이 끝난 뒤에도 이력은 남는다. cached state 는 진행 중 mutation 이전의 값일 수 있으며 `composing=false, candidates=true` 도 가능하다.
lifecycle `.return` 은 callback 반환이다. 경계 끝의 pending commit 완료를 뜻하지 않는다.

lifecycle snapshot 은 info log 와 memory ring buffer 에, client 호출의 시작·반환은 debug log 에 남긴다.
새 snapshot 에 글자·key code·문서 위치는 없다. 기록의 추가 비용이 timing 을 바꿀 수 있으므로 관측된 순서를 일반화하지 않는다.

2026-11-01 추가한 `key.whileBusy`는 `InputCoordinator.keyDown` 진입 직전 같은 controller의 input·driver event·client 호출 중
하나가 진행 중이라는 신호다. 기존 snapshot을 info log와 memory ring buffer에 남기며 client 질의나 Session 직접 조회는 추가하지 않는다.
호출 종류 `insert`·`mark`·`query`·`layout`·frame 없음마다 최초 1건, controller 수명당 최대 5건만 기록한다.
종류는 callback 전에 등록해 관측 자체가 재진입해도 반복 기록하지 않는다. 일반 key의 판단·action·handled는 바꾸지 않는다.
기록에는 시각·controller ID·호출 종류·깊이·cached 상태가 있으며 글자·key code·문서 위치는 없다.
기록에는 문자열 생성·Logger·recorder의 Mutex 비용이 있다. 제한은 controller 재생성 때 초기화된다.
이미 기록한 종류의 후속 발생은 생략하므로 기록 부재를 재진입 부재로 해석하지 않는다.
다른 controller의 중첩, 별개의 물리 key인지, client 적용 전후나 실제 입력칸 소유권도 이 신호로 확정할 수 없다.

`BusyKeyObservationTests`는 실제 coordinator·driver·Client와 fake proxy로 normal/lifecycle 단독 무기록, 종류별 제한,
notice 재진입·새 controller 독립성과 기존 한글 action·handled 보존을 검사한다.
Session mutation 중에는 trace의 primitive 조회만 검사하며, 그때 일반 key 처리 전체가 안전하다는 증명이 아니다.
일반 key의 [조건부 반례와 후보별 한계](stability-review.md#imk-이론-검증-범위-2026-11-01)는 그대로 남는다.

native `probe --check-input-manual` 은 주인이 선택한 homi·실제 `가` 입력으로 준비한 뒤 자기 NSTextView 에서 기본 입력·insert/mark callback·입력칸 이동을 검사한다.
도구가 source 를 고르거나 system 에 key 를 post 하지 않는다. context injection 은 실제 lifecycle 도착 단계와 log 를 대조해야 한다.

일반 probe 의 실제 입력에서 다음 순서를 확인했다. ✅ (2026-10-09 12:37:33 KST, 같은 controller 의 event 6·batch 6, 내용 없는 homi trace)

| 단계 | `localMarkPlan` | `markAttempt` | `markReturn` |
|---|---|---|---|
| insert 시작·반환 | 4 | 3 | 3 |
| 다음 mark 시작 | 4 | 4 | 3 |
| 다음 mark 반환 | 4 | 4 | 4 |

또한 12:37:43 의 deactivate 는 `inputDepth=0, composing=true` 로 시작했고, 종료 insert 는 `explicitEnd=true, composing=false` 인 별도 transaction 으로 실행됐다.
이 표의 입력 중에는 commit·deactivate·activate 의 재진입을 관측하지 않았다. 계획·호출 이력의 연결을 확인한 것이며 callback 의 확정 대상은 아직 가르지 못했다.
주인의 일반 입력 확인과 자동 검사 중단의 범위는 [작업 기록](lessons.md#2026-10-09-activation-교정callback-관측)에 있다.

macOS 27에서 `NSTextView`는 gesture 기반 selection을 쓰며 기존 `mouseDown:` override subclass에는 fallback이 있다. 이는 IMK callback 변경을 뜻하지 않는다. ✅ ([Apple release notes와 검증 범위](research/apple-input-sdk-27.md))

## Apple 한국어 입력기가 하는 일

### marked text 없이 확정하고 바꿔치기한다

probe run 1 (NSTextView), `한글` + Return:

```
keyDown kc=5  (g)  → insertText "ㅎ" [314E] repl={-,0}     확정해서 넣는다
keyDown kc=40 (k)  → insertText "하" [D558] repl={0,1}     방금 넣은 0번 글자를 바꿔치기
keyDown kc=1  (s)  → insertText "한" [D55C] repl={0,1}
keyDown kc=15 (r)  → insertText "한" repl={0,1}, insertText "ㄱ" [3131] repl={-,0}
keyDown kc=46 (m)  → insertText "그" [ADF8] repl={1,1}
keyDown kc=3  (f)  → insertText "글" [AE00] repl={1,1}
keyDown return     → insertText "글" repl={1,1} → doCommand insertNewline: → insertText "\n"
```

- **이 실행에서 client 가 받은 것은 insert 와 교체다.** `setMarkedText` 호출이 한 번도 없다. ✅
  2026-12-27 macOS 27.3.1 (26C91)에서 [실제 IMK 와 합성 client](research/apple-korean-ime-internals.md#실제-imk-와-합성-client)를 연결했다.
  안쪽에 mark 를 두 번 줘도 바깥에는 insert → 교체가 나왔다. 첫 insert 직후 커서 위치를 한 번 늦게 답하면 cache 무효화 callback 이 오고 다음 쓰기는 mark 였다. ✅
  실제 KIM 이 이때 다음 자모를 어떻게 처리했는지는 미확인이다.
- 이 방식은 입력기가 문서 위치를 정확히 알고, client 가 `replacementRange` 를 정확히 지켜야 성립한다. 문서 model 이 복잡하거나 비동기인
  client(웹·Electron·terminal)에서 위치가 어긋나면 자모가 따로 확정된다 — **풀어쓰기와 같은 모양** 🔶.
  Telegram(NSTextView)에서 Apple 두벌식이 초성을 잃은 것(`아` → `ㅏ`, 주인)도 이 방식이 어긋난 모양으로 본다 — homi 로는 재현되지 않았다 🔶. 결정 5 의 근거다.
- **풀림은 app 을 가리지 않았다** (2026-11-23 주인의 기억): 여러 app 에서 보였고, 한번 풀리기 시작하면 어느 app 으로 가도 풀렸다. homi 로 바꾼 뒤로는 기억에 없다.
  IMK 의 문서 신뢰 판정은 일부 bundle ID 에서만 다음 adaptor 에 이어졌다. 한 app 의 판정이 다른 ID 에도 전파된다는 증거는 없고, 여러 app 에서 지속된 원인은 미확인이다.
  그러니 "위치를 정확히 답하는 app(AppKit text 엔진)에서는 이 방식이 안전하다"고 보지 않는다 — [Calendar 의 추천 click](apps/calendar.md)을 이 방식으로 풀지 않는 까닭이다.
- 이때 probe 에 기록된 질의는 `selectedRange`(key 마다 여러 번)·`hasMarkedText`·`validAttributesForMarkedText` 뿐이었고 문서 내용 질의는 없었다 (run 2).
  그러나 probe 는 입력기의 문서 질의를 보지 못한다 — [아래 대조](#probe-에-닿지-않는-입력기의-질의-2026-11-03). Apple 이 문서를 묻지 않는다는 증거로 쓰지 않는다.
  [Apple 입력기 내부 조사](research/apple-korean-ime-internals.md#어느-때-조합을-잊는가)에 cache 무효화와 조합기 reset 의 연결 근거가 있다.
- 낱자모는 호환 자모(U+3131–318E), 음절은 완성형(U+AC00–D7A3)이다. Backspace 도 자모 단위의 바꿔치기이고 마지막 자모는 app 이 지운다(`deleteBackward:`).
  도깨비불은 `insertText` 두 번(`일`+ㅓ → `이` 바꿔치기 + `러`). Return 은 조합 중인 글자를 같은 자리에 다시 넣어 확정하고 먹지 않는다 → app 이 `insertNewline:`. ✅ (run 2)
- **입력기 내부의 조합과 client의 marked text는 별개다.** 2026-11-01 기본 `NSTokenField`에서 실제 Apple 두벌식은 첫 `가`부터 hasMark=false로
  변경 알림·추천 요청을 보냈고, 추천 뒤에도 다음 자음으로 `간`을 이어 만들었다. homi는 같은 control의 한글 입력 중 mark를 유지했다.
  [실제 대조와 준비 한계](apps/mail.md#첫-음절의-실제-apple-대조-2026-11-01-1138-kst)는 Mail 원장에 있다. 이 관측을 현재 Mail 안의 Apple 호출·선택 범위로 확대하지 않는다.

### probe 에 닿지 않는 입력기의 질의 (2026-11-03)

macOS 27.2, 같은 probe 창에서 주인이 차례로 쳤다 (`build/substring-probe-20261103/probe.log`).

- **Apple 두벌식 `한글` + Return** — 쓰기는 run 1·2 와 같다: `ㅎ`{NSNotFound} → `하`{0,1} → `한`{0,1} → `한`{0,1}·`ㄱ`{NSNotFound} → `그`{1,1} → `글`{1,1} →
  Return 의 `글`{1,1} 뒤 app 의 `insertNewline:`. 둘째 key 의 `selectedRange` 는 `{1,0}`이었고 `attributedSubstring` 은 한 번도 기록되지 않았다. ✅
- **homi `한자` 뒤 ⌥↩ (방금 친 단어)** — homi 는 `markedRange`(`{4,1}`)와 mark 앞 `attributedSubstringFromRange:{3,1}`(`한`)을 받아야만 `한자`를 `{3,2}` 위에 다시 mark 한다.
  기록에는 그 `setMarkedText "한자" repl={3,2}`가 있지만, 같은 key 에 `markedRange`·`attributedSubstring {3,1}` 은 없다. ✅
- 그러니 **입력기가 보낸 문서 질의는 probe 의 `NSTextInputClient` override 에 닿지 않는다** ✅. 기구는 SDK 에 있다 (`IMKInputSession.h:96–119`, 2026-11-03 확인):
  `IMKTextInput` 의 `selectedRange`·`markedRange`·`length`·`attributedSubstringFromRange:` 는 **TSMDocumentAccess Carbon event** 에 기대고, 지원하지 않는 client 에서는 `NSNotFound`·nil 이 온다.
  `replacementRange` 도 `kEventParamTextInputSendReplaceRange` 로 가며 그런 client 에서는 무시된다. ✅ (header)
  TSMDocumentAccess event 에는 길이·selection·문자·font·glyph·첫 rect·lock 만 있고 **marked range 를 묻는 event 가 없다** (`CarbonEvents.h:2272–2285`) —
  그래서 `markedRange` 는 IMK 가 자기가 보낸 mark 로 계산한 값이라고 본다 🔶. binary 분석은 IMK 가 자체 protocol 로 app process 의 IMK 다리에 묻고
  그 다리가 답한다고 본다 [I] — view 의 override 가 불리지 않는 것과 맞는다 ([조사](research/apple-korean-ime-internals.md)).
  key 시작마다 보이는 `selectedRange` → 선택 범위의 `attributedSubstring` 과 잦은 `selectedRange`·`hasMarkedText`·`validAttributesForMarkedText` 는
  homi 가 묻지 않는 key 에서도 나온다 — framework·app 쪽 입력 처리의 질의다.
- probe 로 믿을 수 있는 것은 client 가 받은 쓰기(`insertText`·`setMarkedText`)와 그 순서다. 입력기가 무엇을 물었는지는 입력기 쪽 호출 기록으로 본다.
  [내부 조사](research/apple-korean-ime-internals.md#어느-때-조합을-잊는가)에서 본 커서 앞 글자 질의에는 buffer 와 위치 조건이 있다.

### 위치를 준 mark 뒤의 markedRange 응답 (2026-11-03)

[Mail 에서 본](apps/mail.md#mail-의-markedrange-응답과-위치-기억-2026-11-01-1418-주인-확인) "다시 mark 뒤 `markedRange` 가 한 음절 뒤" 가 Mail 의 것인지 가르려고,
probe 의 bundle ID 에 Mail 규칙(`insertsWithComposing`)과 11-01 의 숫자 진단을 잠시 넣은 build(UUID `49DC8543-FF29-3A26-80B8-2CDB9C5E1398`)로
평범한 `NSTextView` 인 probe 창에 `최효` → 대기 → `주` → Return → `가나다` 를 쳤다 (`build/markedrange-20261103/`, 글자는 남기지 않았다).

| key | homi 가 보낸 것 | 직후 `markedRange` | `selectedRange` | 문서 길이 |
|---|---|---|---|---|
| `ㅊ`·`초`·`최`·`쵷` | 제자리 mark | `{0,1}` | `{0,1}` | 1 |
| `효` 경계 | insert `최효` + mark `효` at `{1,1}` | **`{2,1}`** | `{1,1}` | 2 |
| `횾` | 제자리 mark | **`{2,1}`** | `{1,1}` | 2 |
| `주` 경계 | insert `효주` + mark `주` at `{2,1}` | **`{3,1}`** | `{2,1}` | 3 |
| Return 뒤 `ㄱ`·`가`·`간` | 제자리 mark | `{4,1}` | `{4,1}` | 5 |
| `나`·`다` 경계 | mark at `{5,1}`·`{6,1}` | **`{6,1}`·`{7,1}`** | `{5,1}`·`{6,1}` | 6·7 |

- **Mail 과 숫자까지 같다** ✅. 위치를 준 mark 뒤의 `markedRange` 는 선택 범위의 끝(= 실제 mark 한 음절 뒤)을 답하고, 이어지는 제자리 mark 동안 그 값을 유지하며,
  확정 뒤 새 조합에서는 다시 맞다. 위치 없는 mark 뒤의 답도 맞다. 자체 `NSTokenTextView` 를 in-process 로 직접 부른 11-01 대조가 맞았던 것은 IMK 경로를 거치지 않아서다.
- **그러니 틀린 값의 주인은 Mail 이 아니라 IMK 경로다** ✅ (TSM 에 marked range event 가 없고, 분석가는 app process 쪽 IMK 다리의 계산으로 본다 — 어느 쪽이든 IMK 경로다 🔶). homi 의 [위치 기억](apps/mail.md#mail-의-markedrange-응답과-위치-기억-2026-11-01-1418-주인-확인)은
  Mail 특례가 아니라 **위치를 준 mark 뒤의 `markedRange` 는 어느 app 에서도 믿지 않는다**는 규칙이다. 당시에는 Mail 의 함께 넣기만 검토했다.
  2026-12-27 에는 [한자 변환도 같은 응답을 쓴다는 반례](apps/mail.md#한자와-위치-기억의-교차-2026-12-27-모델)를 확인해 위치가 충돌할 때 단어 교체를 막았다.
- **marked text 의 selection 은 음절 전체로 닿는다** ✅. homi 는 `setMarkedText` 에 글자 뒤 caret `{len,0}` 을 보내지만(`Client.swift`, `ClientTests`),
  probe 의 `setMarkedText` 가 받은 selection 은 늘 `{0,len}` 이고 client 의 `selectedRange` 도 조합 중 음절 `{n,1}` 에 머문다 (9월 기록부터 같다).
  SDK 는 NSString 을 주면 "전체에 2 pixel 밑줄의 기본 marking" 이라 하고 selection 은 "가능하면" 반영한다고 한다 (`IMKInputSession.h:81`). hilite 가 전체를 선택 스타일로 덮어 caret 이 무시된다는 것이 해석이다 🔶.
  알려진 피해는 없다. app 이 selection 을 뜻으로 쓰는 곳(자동완성)에서는 조건이 된다. `mark(forStyle:)` 로 스타일을 붙여 보내는 실험은 피해가 보일 때 한다 (`AERegistry.h:731–739` 에 상수가 남아 있다).

### Caps Lock 전환은 key 와 다른 통로로 늦게 온다

probe run 1, 한→영:

```
41.212  flags   kc=57 capslock mods=⇪     누름 — app 은 "caps lock 켜짐" 을 받는다
41.245  flags   kc=255 mods=-             실제 key 가 아닌 kc=255 — system 이 caps lock 을 도로 끄는 합성 event
41.277  flags   kc=57 capslock mods=-     뗌
41.279  sys source → com.apple.keylayout.ABC   TIS 알림 수신 — 누름 뒤 67ms, 뗌 뒤 2ms
41.614  keyDown kc=5 chars="g"  ctx=ABC   335ms 뒤에 쳐서 새 source 로 처리됨
```

- 누름부터 [probe](../tools/probe/main.swift)가 TIS 변경 알림을 받고 source 를 읽기까지 43–106ms 였다. ✅
  [분산 알림](https://developer.apple.com/documentation/foundation/distributednotificationcenter?language=objc) 수신 시각으로 system 내부 확정 시점이나 context 반영 순서를 정할 수 없다.
- 전환 알림은 key event 와 **다른 통로**로 온다. 전환 직후 친 key 가 이전 source 로 처리될 가능성은
  "한글 모드인데 첫 자음이 영문" 의 유력한 기전이다 🔶. probe 에서는 재현하지 못했다 — 전환 뒤 200ms 넘게 지나서 쳤다.
- 조합 중에 전환하면 입력기가 비활성화되며 스스로 조합을 확정하는데, 그 `insertText` 는 어느 `handleEvent` 에도 속하지 않는다 —
  다음 key 와의 순서가 보장되지 않는다 🔶 (run 2: `flags kc=57` → `insertText "글" repl={11,1}` → `sys source → ABC`).
- **"문서의 입력 소스로 자동 전환"** 이 켜져 있으면 app 전환 때 system 이 문서별 input source 를 되살린다 — `app active` 18ms 뒤 `ctx source → ABC`.
  그 사이에 친 key 는 이전 source 로 간다 🔶 — 또 하나의 "첫 글자" 경로. homi 를 고른 채 돌아와도 ABC 를 되살렸다 ✅ — 그래서 이 설정을 껐다.
- input source 를 바꾸는 key 는 app 에 오지 않는다 — ⌘Tab 의 Tab, ⌃Space 의 Space. app 은 수식키 flags 만 보고, 돌아오면 `flags kc=0` 합성 event 가 온다. ✅
  → 수식키 tap 을 입력기가 본 event 만으로 판정하면 ⌘Tab 도 tap 이 된다.

## homi 의 방식

- **조합 중인 글자는 `setMarkedText` 로 보이고, 음절이 넘어갈 때만 `insertText` 로 확정한다.** `replacementRange` 는 늘 NSNotFound. ✅ (probe run 3)

  ```
  ㅇ ㅜ ㄹ   → setMarked "ㅇ" → "우" → "울"
  ㅣ         → insertText "우" + setMarked "리"     도깨비불
  space      → insertText "가" → (app 이) " "
  ㄴ ⌫       → setMarked ""                        조합 중 Backspace 는 homi 가
  ⌫          → doCommand deleteBackward:           조합이 없으면 app 이
  ```

- marked text 안의 선택을 `{글자 수, 0}`(커서를 글자 뒤로)으로 보냈는데 app 은 `{0, 글자 수}`(전체 선택)로 받았다 — IMK 가 중간에서 바꾼 것으로 보인다 🔶.
  당시 probe 에서 화면에 드러난 문제는 없었다 (2026-09-25).
- `IMKTextInput.insertText` 의 "현재 selection" 지정은 위치·길이가 **모두** NSNotFound 다.
  `setMarkedText` 는 위치가 NSNotFound 인 것으로 설명한다. ✅ (macOS 27 SDK `IMKInputSession.h`)
  서로 다른 API 층의 range·sentinel은 섞지 않는다 ([SDK 조사](research/apple-input-sdk-27.md)).
  계약대로 바꾼 실험은 Chrome 전환·입력칸 이동의 실패를 해결하지 못했다. 현재는 기존 `{NSNotFound, 0}` 으로 복귀했다.
  실제 IMK 전달과 SDK 계약의 차이는 [교정 보류 기록](lessons.md#imk-현재-selection-의-range-계약이-구현과-다르다-2026-10-09-교정-보류)에 둔다.
- **전환 key 는 remap 한 수식키다.** Caps Lock 은 homi 가 선택된 동안 `UserKeyMapping`(공개 API `IOHIDEventSystemClientSetProperty`, 관리자 권한 없이 ✅)으로
  오른쪽 Control 로 바꿔 flagsChanged 로 받는다. 처음엔 F18 로 바꿔 keyDown 으로 받았는데 terminal 에 F18 의 문자가 샜다 (아래 "먹었다" 판정) —
  그래서 글자를 만들지 않는 수식키로 바꿨다. homi 는 `TICapsLockLanguageSwitchCapable` 을 선언하지 않으므로 선택된 동안 system 의 Caps Lock 전환이 끼지 않는다. ✅
- **수식키 tap 은 app 앞에서 관찰한 누름·뗌 사이의 활동으로 판정한다.** 입력기가 못 본 ⌘C 의 C 도 센다.
  2026-10-29 의 [gesture 연결과 fallback](#quartz-와-imk-사이-modifier-event-의-연결-2026-10-29)을 따른다. ✅ 코드·실제 IMK 비교
  권한이 없거나 press 연결이 모호하면 기존 `CGEventSource.counterForEventType` 비교를 유지한다. 이 API 는 권한 없이 읽을 수 있지만
  event 당시의 snapshot 은 아니므로 [시간 구간의 문제](stability-review.md#caps-lock-전환-code-review-2026-10-29)가 남는다.
  Caps Lock 을 단독으로 0.5초 누르면 떼기 전에 대문자 고정을 뒤집는 것이 요구사항이다. 기존 동작의 주인 확인과 새 hold 경계의 검증을 구분한다.
- `recognizedEvents` 가 keyDown 말고 다른 event 도 받겠다고 하면 IMK 의 기본 mouse 처리(조합 영역 밖 click → `commitComposition`)가 꺼진다 —
  그래서 homi 는 leftMouseDown 도 받아 직접 확정한다. ✅ `IMKInputController.h` (recognizedEvents 주석)
- **전환 직후의 첫 key 는 새 모드였다** — 35번 전환에 틀린 경우 0 (probe run 4). ✅
  **전환으로 인정된 뒤**의 내부 mode 변경과 다음 key 는 같은 흐름에서 처리된다. `ToggleTests` 의 첫 key 검사는 `.toggle` 을 직접 주입한다.
  정상 tap 자체가 인정되는지는 별개이며, [live counter 를 섞는 판정의 반례](stability-review.md#caps-lock-전환-code-review-2026-10-29)가 있다.
  이 관측이 재진입 activation 의 mode reset 까지 검증한 것은 아니다. 그 교정과 제한은 [교훈](lessons.md#재활성화가-mode-를-reset-하고-실제-client-의-시작-규칙을-놓친다-2026-10-09)에 둔다.

### Caps Lock 전환 누락 관측 (2026-10-29)

주인은 어제까지 괜찮았으나 오늘 Mac 의 일반 app 에서 Caps Lock 전환 누락이 늘었다고 보고했다.
최초 관측 시 실행 중인 binary 는 2026-10-10 설치본(CDHash `de243ec81f0f85b0d84c6520192e6aa068b62cfa`),
환경은 macOS 27.2 (`26B123`)다. 주인은 후속 대화에서 **오늘 OS update 가 있었다**고 확인했다.
`/Library/Receipts/InstallHistory.plist` 에 27.2 설치가 2026-10-29 06:34:27 KST 로 기록돼 있다.
그 직전 macOS 설치 기록은 27.0.1 이며, update 직전 실행 중이던 정확한 build 는 확보하지 못했다.
update 와 누락 증가의 시간상 연관은 조사 단서이며 인과관계는 미확정이다. binary 가 같다는 사실만으로 code 결함을 배제하지 않는다.

- **관측** ✅: PN06 (USB) 의 물리 Caps Lock 누름·뗌과 remap 뒤 오른쪽 Control 신호가 모두 들어온 구간에서 모드 전환이 빠졌다.
  [Orca 원장](apps/orca.md#caps-lock-누락-관측-2026-10-29)에 횟수와 app version 을 둔다. 누락과 외부 관찰기의 activity counter 변화가 함께 나타났다.
  종류를 구분한 검사에서는 `keyDown` counter 가 변했고, 해당 누름·뗌 구간의 mouse·scroll counter 변화는 없었다.
- **code** ✅: `HomiInputController` 는 event 처리 시점에 `Activity.now()` 를 읽고, `ModifierTap.release` 는 press 때와 counter 가 다르면 `.none` 을 반환한다.
  [Apple 의 counter 정의](https://developer.apple.com/documentation/coregraphics/cgeventsource/counterforeventtype(_:eventtype:)?changes=_2_4)는
  WindowServer 시작 이후의 누적 횟수다. event 에 붙은 과거 snapshot 이 아니다 (2026-10-29 조회).
- **가설** 🔶: event 전달과 live counter 조회의 시점 차이로, tap 밖의 key 도 중간 입력으로 오인할 여지가 있다.
  외부 관찰기에는 누르는 중 입력이 없고 다음 입력이 release 뒤 214ms·290ms 인 사례에서도 counter 가 변했다.
  homi 가 **실제로 읽은** counter·취소 사유를 확보한 결과는 아니다. 다른 process 의 snapshot 을 같다고 단정하지 않는다.
- **측정 한계**: 첫 streaming 관찰기는 callback 밖에서도 같은 run loop 에서 출력·TIS·app·mapping 질의를 했다.
  이 부하가 관찰을 늦출 수 있어 현재 도구는 수집을 멈춘 뒤 출력하고 `counterSampleLagMs` 를 남긴다.
  HID tap 단계의 Quartz timestamp 는 단위 해석이 맞지 않는 값을 관측해 시간 간격의 증거에서 제외했다. 도구는 session tap 만 쓴다.
  교정 뒤 batch 방식은 실행 smoke check 까지만 했으며, 실입력 검사를 다시 통과했다고 세지 않는다.
- **현재 판단**: 포착한 누락에서 key 신호 자체가 소실된 keyboard 결함 가능성은 낮아졌다. software 판정 경로를 먼저 조사한다.
  homi 단독 결함·macOS 변화·app 과의 상호작용 중 원인은 미확정이다. 초기 읽기 전용 관측에서는 설치본·system 설정을 바꾸지 않았다.
  이후 교정본의 전환 실패와 rollback 은 [교훈](lessons.md#event-snapshot-실험본이-caps-lock-전환을-전부-거부한다-2026-10-29-rollback), 실제 전달 경로의 관측은 아래에 둔다.
  `activity` 검사를 무조건 없애면 Ctrl 조합·⌘C·⌘Tab 을 tap 으로 잘못 처리할 수 있어 즉시 적용하지 않는다.
- **후속 code review**: [전환 판정의 반례와 검증 공백](stability-review.md#caps-lock-전환-code-review-2026-10-29)을 확인했다.
  처리 지연만으로 정상 tap 을 버리는 model 은 성립하지만, 이것을 이번 실관측의 원인 확정으로 확대하지 않는다.
- **13:20 동시 비교** ✅: [Orca 의 실제 IMK 비교](apps/orca.md#기존-판정과-gesture-후보의-동시-비교-2026-10-29-1320-kst)에서
  관찰상 단독 tap 29개 중 기존 코드가 4개를 거부했고 gesture 후보는 전부 인정했다. keyboard 신호 누락과 판정 거부를 분리했다.
  당시 press·release 의 live counter 값 자체는 모두 log 에 넣지 않았으므로, 어떤 event 가 counter 를 바꾸었는지까지 특정한 것은 아니다.

읽기 전용 도구: `swift run caps-probe --seconds 90`. HID 는 Caps Lock element 만, Quartz 는 해당 modifier 신호와 인접 입력의 시각·counter 차이만 본다.
일반 key code·문자는 조회·출력하지 않는다. 권한은 요청 없이 `BLOCKED`, 관측 누락·buffer 초과는 `INCOMPLETE` 로 표시한다.
app·source·mapping 은 시작·종료 snapshot 이므로 event 마다의 client 를 보증하지 않는다. homi 모드 변경은 별도 subsystem log 와 대조한다.

### Quartz 와 IMK 사이 modifier event 의 연결 (2026-10-29)

macOS 27.2 (`26B123`)에서 기존 전환 판정을 유지한 진단본으로 Caps Lock 단독 누름·뗌을 관찰했다.
Quartz 의 session event tap 은 별도 thread 에서 원본을 반환하고, IMK 쪽은 수식키의 시각·방향·opaque metadata 만 비교했다.
일반 입력의 key code·문자는 읽거나 기록하지 않았다.

- **timestamp 는 같지 않다** ✅: Ghostty 의 첫 표본은 Quartz press `21796.264679750`, IMK press `21796.267433958` 초였다.
  다른 press·release 에서도 수 ms 차이가 났다. IMK event 의 `cgEvent.timestamp` 도 원본 Quartz 시각을 되찾아 주지 않았다.
  따라서 부동소수점 변환 오차만 허용하는 timestamp 검색으로 실제 IMK event 를 연결할 수 없다.
- **IMK callback 은 중복될 수 있다** ✅: Orca 에서 Quartz press `21870.013258208` 하나에
  IMK press `21870.017572833`·`21870.018796458` 이 왔다. release 도 두 번 왔고, 실제 mode 변경은 한 번이었다.
  같은 시각의 중복만 제거하면 되는 문제가 아니다.
- **`eventSourceUserData` 도 보존되지 않았다** ✅: Caps Lock 을 remap 한 오른쪽 Control event 에만
  식별용 상수를 넣은 짧은 실험에서 IMK 는 `0`을 반환했다. 이 결과는 모든 app 의 모든 metadata 가 사라진다는 뜻이 아니다.
  원본 key code·flags·기존 전환 판정은 유지했다. 다음 비교 진단본에서는 이 metadata 쓰기를 제거했다.
- **OS update 의 영향은 미확정**: 이전 OS 에서 같은 비교 실험을 하지 않았다. 위 차이가 27.2 에서 새로 생긴 것인지는 알 수 없다.
- **remap 된 modifier 의 직접 상태 조회도 관찰과 같지 않았다** ✅: 13:48 의 Caps Lock 긴 누름 4회에서
  관찰기는 오른쪽 Control 의 press 뒤 아직 release 가 없는 상태였으나, `CGEventSource.keyState(.hidSystemState, key: 62)` 는 모두 `false`였다.
  이 조회를 hold 의 추가 거부 조건으로 쓰지 않는다. 같은 gesture 의 관찰 상태·활동·경과 시간으로 판단한 뒤 네 번 모두 release 전에 실행됐고
  주인도 정상 동작을 확인했다. 다른 key·source state ID·OS version 에서의 반환값까지 일반화하지 않는다.

새 후보는 물리 press·release 를 관찰 단계에서 gesture 번호로 묶고, 같은 app·source context 의 미처리 press 가
하나일 때만 IMK 에 연결한다. IMK timestamp 에 가까운 event 를 고르는 방식은 쓰지 않는다.
중복 callback·관찰 공백·buffer 초과·context 변경을 test 하되, callback 의 모든 전달 순서까지 증명한 것은 아니다.
[Orca 동시 비교](apps/orca.md#기존-판정과-gesture-후보의-동시-비교-2026-10-29-1320-kst)에서 실제 연결을 확인했다.
관찰 권한이 없거나 대응이 모호한 press 는 해당 gesture 에 기존 counter 판정을 유지한다. 이 fallback 에는 기존 시간차의 한계가 남는다.
관찰 공백·context 변경으로 이미 연결한 release 를 잃으면 전환하지 않는다. 입력칸 종료 때는 release 를 계속 기다리지 않고 binding 을 버린다.
새 action 의 실제 적용과 일상 사용 검증은 별도이며 **비교 결과만으로 간헐 누락의 해결을 선언하지 않는다**.

### homi process 와 HID mapping 의 수명

- key remap 은 설정한 process 가 아니라 active keyboard service 의 수명에 묶인다. ✅
  ([Apple TN2450](https://developer.apple.com/library/archive/technotes/tn2450/_index.html), 2026-10-09 재검토)
- homi 는 source·app·설정 알림에서 remap 을 푼다. 2026-10-10 에 `willTerminate` 복원도 연결했다. ✅ (코드)
  이 알림이 오지 않는 crash·installer 의 `pkill` 뒤 즉시 복원은 보장하지 않는다.
  process 가 끝나 복원 주체가 없으면 ABC 에서도 remap 이 남을 수 있다. 🔶 (macOS 27 실제 발생은 미확인)
  새 process 의 `CapsLockMapping` 은 기존 homi 와 같은 항목을 원래 mapping 으로 다시 저장하지 않지만,
  일반 오른쪽 Control remap 의 복원값은 process memory 에만 있어 재시작을 넘어 복원을 보장하지 않는다.
- Windows App·Emacs 의 remap 은 덮기 전 Caps Lock 항목을 UserDefaults 에 따로 저장한다. 다음 process 는 그 기록이 있을 때만
  남은 LANG1·오른쪽 Option·F18 을 homi 소유로 보고 원래 값을 복원한다. 기록 없는 다른 도구의 같은 값은 지우지 않는다. ✅ (실패·재시작 주입 test)
  저장 key `windowsCapsLockOriginalMapping`은 이전 설치본과의 호환을 위해 유지한다 (2026-10-29).
  disk 기록의 비동기성·crash 직후의 즉시 복원까지 증명한 것은 아니다. 원격 전달 검증은 [Windows App 원장](apps/windows-app.md#caps-lock-전달-실험-2026-10-10).
- `IOHIDEventSystemClientCopyProperty`의 NULL은 반환값만으로 정상 무설정과 읽기 실패를 구별할 근거가 부족하다.
  SDK는 성공 외 NULL을 명시하지만 [TN2450](https://developer.apple.com/library/archive/technotes/tn2450/)의 `hidutil` 예제는 `(null)`을 활성 remap 없음으로 설명한다.
  CLI와 API의 두 경계를 같은 것으로 단정하지 않는다. 현재 `nil → []`를 무조건 오류로 바꾸면 정상 첫 remap도 막을 수 있어 유지한다.
  반대로 읽기 실패 뒤 빈 mapping을 쓰면 다른 항목을 잃을 수 있다는 조건부 위험은 남는다. 실제 발생은 미확인이다. (2026-11-01 계약 검토)
- `hidutil property --set '{"UserKeyMapping":[]}'` 는 homi 가 건 mapping 을 모든 keyboard service(240개)에서 즉시 지운다. homi 의 client 수준 읽기도 그 소실을 보고 다시 걸었다. ✅ (2026-11-03,
  [교훈](lessons.md#같은-route-라고-caps-lock-mapping-을-다시-확인하지-않는다-2026-11-03)) 새로 붙은 keyboard service 하나만 빠지는 경우가 client 수준 읽기에 보이는지는 미확인이다.
- `UserKeyMapping` 은 이어서 적용되지 않는다. `Caps Lock → 오른쪽 Control` 과 `오른쪽 Control → 왼쪽 Control` 을 함께 걸어도 Caps Lock 은 오른쪽 Control(kc 62),
  물리 오른쪽 Control 은 왼쪽 Control(kc 59)로 왔다. ✅ (2026-11-03 probe, PN06 — [교훈](lessons.md#물리-오른쪽-control-이-caps-lock-처럼-한영을-바꾼다-2026-11-03))

### mode 저장과 key 처리

`Memory.save` 는 mode 가 바뀌면 `UserDefaults.set` 을 호출한다. Apple 은 in-memory 값은 즉시, disk 기록은 비동기로 갱신한다고 설명한다. ✅
([UserDefaults](https://developer.apple.com/documentation/foundation/userdefaults), 2026-10-09 확인)
이 호출의 존재만으로 동기 disk stall 이라고 단정하지 않는다. 실제 지연은 측정 대상이며 mode 의 판단은 계속 동기 memory 를 SOT 로 한다.

## app 은 "입력기가 key 를 먹었다" 를 제각각 판정한다

입력기가 `handle` 에서 YES(먹었다)를 돌려줘도, app 이 그 대답을 보지 않고 key 를 스스로 처리하는 경우가 있다. source 로 확인한 규칙 ✅:

| app | key 를 app 이 처리하지 않는 조건 (그 밖에는 key 를 스스로 보낸다) | source |
|---|---|---|
| Ghostty | ① 이 key 전에 조합 중이었다 (그때는 확정 글자만 보내고, 화살표 말고는 key 를 버린다) ② 입력기가 **비지 않은** 글자를 `insertText` ③ key 처리 중 **keyboard layout 이 바뀌었다** | `SurfaceView_AppKit.swift` `keyDown` |
| iTerm2 (기본 설정) | ① 조합 중이었다 ② 입력기가 **1글자 이상** `insertText` ③ 처리 뒤 marked text 가 남았다. 입력기의 YES 는 실험 설정에서만 본다 | `iTermKeyboardHandler.m` `shouldPassPostCocoaEventToDelegate` |
| IntelliJ (JetBrains Runtime) | marked text 가 있거나, 입력기가 **빈 marked text 를 세웠거나** `insertText` 로 넣었다 (`fKeyEventsNeeded = NO`) | `AWTView.m` `keyDown`, `setMarkedText` |
| Telegram | Enter 는 marked text 가 없을 때만 전송 | `ChatInputTextView.swift` `keyDown` |

- 그래서 **조합도 글자도 없이 먹은 key 는 terminal 로 샌다** — F18 의 문자 U+F715, Shift+Space 전환의 space ✅ 주인.
  한글 → 영문 전환은 조합을 확정하는 `insertText` 가 곧 "먹었다" 가 되어 새지 않는다.
  빈 `insertText("")` 도, marked text 를 세웠다 지우는 신호(macSKK 방식)도 Ghostty·iTerm2 에는 통하지 않는다. ✅
  → **전환 key 는 글자를 만들지 않는 수식키여야 한다.** Shift+Space 는 이것을 알고 고르는 선택지로 남겼다.
- **같은 까닭으로, 입력기가 먹는 key 는 marked text 가 있는 채로 와야 한다** ✅ source:
  - JBR: key 처리 중 marked text 없이 온 `insertText` 는 누른 key 의 입력으로 Java 에 간다 — KEY_PRESSED 다음에 글자마다 KEY_TYPED.
    Enter 로 한자를 골랐다면 Enter 동작까지 일어날 것이다 🔶.
  - Chromium: key 전에 marked text 가 없었고 넣는 글자가 한 글자면 원래 keydown 을 page 에 보낸다. key 처리 중의 `setMarkedText` 는 모아 두었다가 마지막 것 하나만 보낸다.
  - 그래서 한자를 고르는 key 도 marked text 가 있는 채로 오게 한다 — 선택 영역도 ⌥↩ 때 marked text 로 만든다.

## key 다시 보내기

- 조합 중 Enter(Telegram)·ESC(terminal 의 vim)는 확정한 뒤 그 key 를 먹고 **다시 보낸다** — 두 번째 key 가 도착할 때는 marked text 가 없다.
  ✅ 주인 (Telegram 전송, Ghostty·iTerm2 의 vim 에서 ESC 한 번)
- **원래 event 를 복사해 보내면 닿지 않는다** — `NSEvent.cgEvent.copy()` 를 key 처리 도중에 보냈더니 Telegram 에서 "틱" 소리만 나고 Enter 가 사라졌다. ✅
  **새 event**(`CGEvent(keyboardEventSource:virtualKey:keyDown:)`, key code 와 수식키만 옮김)를 **원래 key 처리가 끝난 뒤**(`DispatchQueue.main.async`)
  HID 경로(`.cghidEventTap`)로 보내니 됐다. ✅ 복사본에 딸린 창·시각 정보 탓인지, 처리 도중이라는 시점 탓인지는 가르지 않았다 🔶.
- 다시 보내려면 **손쉬운 사용** 허가가 있어야 한다(`CGPreflightPostEventAccess`). macOS 27 에서는 개인정보 보호 및 보안의 **Device & Data Access** 아래에 있다 (주인).
  `x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility` 가 그 화면을 연다. homi 가 목록에 없으면 "+" 로 설치 위치의 `homi.app` 을 넣는다.
- 허가는 서명 신원(bundle ID + 인증서)에 붙는다 — 자체 서명 인증서로 서명하니 다시 build·설치해도, 설치 위치를 옮겨도([2026-11-15](#옮긴-뒤-읽은-값-2026-11-15)) 유지됐다. ✅
- 2026-10-31 15:23 교정본은 현재 app 과 실제 client bundle ID 를 대조해 원래 process 를 잡고 down/up 을 미리 만든다.
  준비 실패면 key 를 넘기며, client 반영·종료 flush 뒤 main queue 에 예약해 `CGEvent.postToPid`로 보낸다.
  기존의 새 event·권한 확인은 유지한다. 주인은 Telegram 의 조합 중 Enter, 사용하는 Ghostty/iTerm2 의 Enter·ESC 확인 요청에 양쪽 모두 정상이라고 답했다.
  개별 terminal 구분·Tab·빠른 다음 key·focus 변경 순간은 미확인이다. 15:32 최종본도 같은 resend 구현이다.
  [교훈과 test 범위](lessons.md#resend-가-준비되지-않은-key-를-먹고-목적지를-잃는다-2026-10-31).
- Apple 의 [CGEvent API](https://developer.apple.com/documentation/coregraphics/cgevent)와 macOS 27.2 SDK `CGEvent.h`는
  process 를 지정하는 전달 경로를 제공한다. 다음 실제 key 보다 먼저 처리되거나 같은 process 의 입력칸을 고정한다는 보장은 없다.
  [tapPostEvent](https://developer.apple.com/documentation/coregraphics/cgevent/tappostevent(_:))의 순서 보장은 event tap callback 의 proxy 를 쓰는 경우이며 IMK callback 에 그대로 적용할 수 없다.
  OS queue 의 다음 key 순서·같은 app 안의 입력칸은 미해결이다. 그 보장을 위해 전체 keyboard 를 가로채거나 blocking 하지 않는다.

## 모드 표시

- **menu bar 표시(NSStatusItem)는 앱 객체(`NSApplication.shared`)가 있은 뒤에 만들어야 한다** — 먼저 만들면 오류 없이 아무것도 생기지 않는다. ✅
- **커서 옆 말풍선**: 위치는 `attributes(forCharacterIndex: 0, lineHeightRectangle:)` 로 묻는다 — 입력기가 후보 창을 띄울 때 쓰는 질의.
  **key 처리 도중에만** 묻는다: 그 밖에서 client 를 부르면 Chrome 과 교착한 사례가 있다 (조사: az#317).
  SDK에서 index 0은 inline 조합 중에는 그 시작이고 조합이 없을 때 현재 selection이다. 질의 실패의 zero rect는 후보 창 위치에 영향을 줄 수 있으나 실제 발생은 미확인이다.
  key 처리 중에도 질의의 재진입은 가능하므로 위의 동기 경계 안에서 묻는다. 그리기는 key 처리 뒤로 미룬다 (`Task @MainActor`, borderless·nonactivating NSPanel).
- **대문자 고정 표시는 macOS 에 맡긴다** — homi 가 IOKit 으로 lock 상태를 바꾸면 macOS 가 자기 표시를 띄운다. ✅
  macOS 는 대문자 고정이 켜진 동안 입력을 멈출 때마다 커서 아래에 표시를 띄운다 (Sonoma 부터, homi 와 무관 ✅ 주인).
  끄는 feature flag(`redesigned_text_cursor`)가 있다고 하나 🔶 주인은 끄지 않기로 했다.

### 진행 중 fade 와 새 표시의 제한 관측 (2026-11-01)

macOS 27.2 (`26B123`)의 별도 AppKit fixture에서 `ModeHUD`와 같은 취소·alpha 복원·0.9초 대기·0.25초 fade 순서를 실행했다.
첫 fade 시작 뒤 0.01·0.10·0.20·0.24초에 새 show를 예약한 각 1회에서, 새 show와 이전 completion 전후 모두 alpha 1·visible true였다.
0.10초 case의 별도 연장 관측 1회에서는 새 show의 다음 fade도 정상 종료했다. 이 조건에서 새 표시가 숨겨지는 반례는 없었다.
제품 `ModeHUD`를 직접 실행한 검사가 아니며, 화면 밖 `NSPanel`의 API 값 관측이라 실제 픽셀·깜빡임·모든 timing을 보장하지 않는다.
completion의 정확한 동기 실행 지점·내부 animation 취소 방식도 확정하지 않는다. 제품 fade는 변경하지 않았다.
근거·재실행 방법은 `build/fade-source-20261101/fade.md`·`fade-probe.swift`·`fade*-output.txt`다.

## 확정한 글자를 바꾸는 호출은 app 마다 다르다 (한자)

- ⌥↩ 가 선택 없이 방금 친 단어를 바꾸려면(Apple 식) 확정한 글자를 marked text 로 되돌려야 한다 —
  `setMarkedText(단어, replacementRange: 그 자리)`, 일본어 입력기의 재변환과 같은 호출이다. 주인 관측 ✅:

  | app | 결과 |
  |---|---|
  | TextEdit · Telegram | 맞다 — 단어에만 밑줄, 고르면 한자 |
  | Chrome | 되는 입력칸과 안 되는 입력칸이 있다 |
  | VS Code · Orca | 단어가 선택된 듯 보이지만 고르면 `나는한자漢字` — 조합을 커서에 따로 만들었다 |
  | IntelliJ | 고르면 단어가 지워지고 한자도 생기지 않는다 |

- 왜 다른가: IntelliJ 의 editor 는 JBR 이 넘긴 교체 범위를 무시한다 — speed search 에만 쓴다 ✅ (source: `IdeEventQueue.kt`).
  Chromium 은 교체 범위를 지원한다고 알리고 Blink 는 그 범위에서 조합을 시작하지만, VS Code(Monaco) 같은 JS editor 는 자기가 모르는 선택에서 시작한 조합을
  커서 자리의 새 입력으로 다룬다 🔶 — 입력기는 page 안의 JS 를 알 수 없다. Office 는 위치를 준 교체에 깨진다 (조사).
- 된 곳은 macOS text 엔진(NSTextView)이고, client 가 알리는 `validAttributesForMarkedText` 로 가려진다 ✅ (NSTextView 는 실험, 나머지는 source):

  | client | 알리는 attribute |
  |---|---|
  | NSTextView (TextEdit, Telegram 의 입력칸) | `NSFont` `NSUnderline` `NSColor` `NSBackgroundColor` `NSUnderlineColor` `NSMarkedClauseSegment` `NSLanguage` **`NSTextInputReplacementRangeAttributeName`** `NSGlyphInfo` **`NSTextAlternatives`** `NSTextInsertionUndoable` `NSAttachment` |
  | Chromium · WebKit | `NSUnderline` `NSUnderlineColor` `NSMarkedClauseSegment` `NSTextInputReplacementRangeAttributeName` |
  | JetBrains Runtime · Ghostty | 없음 |

  교체 범위와 받아쓰기 대안(`NSTextAlternatives`)을 함께 알리는 client 에서만 Apple 식을 쓴다 — app 목록이 아니라 client 가 스스로 밝힌 입력 지원이다.
- terminal 은 화면의 선택을 선택 영역으로 알려 준다 (Ghostty ✅) — 그 선택은 입력이 아니라 출력이라, 거기서 조합을 시작하면 prompt 에 들어간다.
  그래서 terminal 에서는 조합 중인 글자만 바꾼다.

## Chromium 은 click 때 조합을 스스로 확정한다

- Chromium 의 view 는 mouse event 를 입력기에 넘기지 않는다. click 이면 page 가 조합을 확정하고(`finishComposingText`), view 가
  `cancelComposition` → `[inputContext discardMarkedText]` 를 부른다 — 이것이 입력기의 `commitComposition` 으로 온다.
  ✅ (source·homi 기록). focus·caret 질의의 cancel 과 renderer 확정의 차이는 [Chromium 원장](apps/engines/chromium.md)에 둔다.
- 그때 입력기가 `insertText` 하면 이미 확정된 음절이 한 번 더 들어간다. `commitComposition` 안에서 `markedRange` 를 물으면 아직 "있다" 다 —
  `discardMarkedText` 는 입력기를 기다리는 호출이고, Chromium 은 그 뒤에야 `_hasMarkedText` 를 끈다. ✅ (homi 기록)
- **TIS 선택으로 commit 의 원인을 구분할 수 없다.** 실제 Chrome 에서 ABC 를 mouse 로 선택한 `commitComposition` 때도 TIS 가 homi 를 가리켰고,
  10ms 뒤 source 알림에서 ABC 로 바뀌었다. 이미 ABC 를 가리킨 호출도 있었다. ✅ (154.0.8037.98, macOS 27.0.1, 2026-10-09 lifecycle log·주인)
- callback 뒤의 다음 event 에서 mark 를 확인하는 교정은 **실패했다**. 이전 DOM 칸의 `compositionend`·blur 뒤,
  다음 칸의 첫 key 때도 proxy 는 mark 를 보고했고 보류한 확정이 새 칸에 들어갔다. ✅ (같은 관찰)
  이 경로를 제거했다. 현재는 기존 TIS 기반 우회로 복귀했으며 source 전환의 구분은 불완전하다.
- Chromium Cocoa 의 `markedRange` getter 는 `_hasMarkedText` cache 를 읽으며 renderer 에 문서 위치를 동기 질의하지 않는다.
  ✅ ([Chromium source](https://github.com/chromium/chromium/blob/154.0.8037.98/content/app_shim_remote_cocoa/render_widget_host_view_cocoa.mm), `154.0.8037.98` · 2026-10-09)
  그러나 그 사실만으로 IMK proxy 의 늦은 답이 이전 DOM 입력칸의 상태라고 보장할 수는 없다.
  mark 답을 client 의 현재 입력칸이나 이전 조합의 소유권으로 쓰지 않는다.
  실제 교정본의 확인 범위와 남은 문제는 [Chrome 원장](apps/chrome.md)에 둔다.

## 화면 공유(Remote Desktop)는 입력기의 글자가 아니라 keyboard layout 으로 만든 글자를 보낸다

- **화면은 입력기가 만든 글자를 받지 않는다** ✅. 화면(`SSFrameBufferView`)은 `keyDown:` 으로 key 를 직접 받아 원격에 보낸다 —
  `ScreenSharing.framework` 에 `insertText`·`setMarkedText`·`interpretKeyEvents` 가 하나도 없다 (symbol 조사).
  ⌘Tab 같은 system key 는 helper(`EventHelperGrabKeys_rpc`)가 가로챈다. ⌃Space 는 이 Mac 의 system 이 먼저 받는다 (이 Mac 의 입력 소스가 바뀐다).
- **key 를 보내는 두 방식** ✅ (`__UpdateKeyboardInputSourceInfo_block_invoke_2` 를 disassemble + log):
  이 Mac 과 원격의 입력 소스 ID 가 같으면 **key code**, 다르면 **keysym**(글자). 원격은 자기 입력 소스가 바뀔 때마다 ID 를 알려 온다
  (log 는 ID 를 가리지만 길이는 남긴다: ABC 23, 두벌식 39). homi 가 선택되어 있으면 원격에 homi 가 없으니 늘 keysym 이다.
- **keysym 은 이 Mac 의 keyboard layout 으로 만든다** ✅. `ConvertKeycodeToX11Keysym` 이 key code 를 지금의 layout
  (`TISCopyCurrentKeyboardLayoutInputSource` 의 uchr, log 의 `KeyLayoutData size` — ABC 5032 byte, `2SetHangul` 2964 byte)으로 바꾼다.
- **원격은 keysym 을 자기 layout 에서 key 로 되돌려 치고, 없으면 글자 그대로 넣는다** ✅. 원격의 `ScreensharingAgent`(`KeyMap.c`)는 지금의 layout 에서
  keysym 의 key code 를 찾아 key event 를 만들고(`KeyMapDictionary_ConvertKeysym`, `CGEventCreateKeyboardEvent`), 없으면 Unicode 글자로 넣는다
  (`CGEventKeyboardSetUnicodeString`, 비밀번호 칸에서는 넣지 않는다) — 받는 쪽 binary 의 import·문자열.
  그래서 원격이 두벌식이면 자모가 두벌식 key 로 되돌아가 **원격 입력기가 조합**하고, 원격이 ABC 면 **자모가 그대로 들어간다**(풀어쓰기).
  영문 글자는 원격이 두벌식이어도 영문으로 들어간다 (주인).
- **그래서 한/영을 정하는 것은 이 Mac 의 layout 이다** ✅. Apple 입력기로 원격에 한/영이 먹은 것도 이 Mac 의 입력 소스가 ABC ↔ 두벌식으로 바뀌며
  layout 이 바뀌었기 때문이다 — ⌃Space 로 이 Mac 만 20초에 8번 바뀌는 동안 원격은 그대로였다 (주인 + log).
  homi 는 입력 소스를 바꾸지 않고 layout 만 바꾼다 — `overrideKeyboardWithKeyboardNamed:` 로 한 → `2SetHangul`, A → ABC.
  그러면 선택된 입력 소스 변경 알림이 가고, Remote Desktop 은 곧바로 layout 을 다시 읽는다 (`local keyboard changed` → 새 `KeyLayoutData`). ✅ log
  남는 조건 하나: 조합은 원격 입력기가 하므로 **원격은 두벌식이어야 한다**.
- **입력 소스 ID 동기화("키보드 언어 동기화")는 Remote Desktop 에서 켤 수 없다** ✅. 켜져 있으면 이 Mac 의 입력 소스가 바뀔 때마다 ID 를 보내고
  (`RFBShareKeyboardSourceID`), 원격의 `ScreensharingAgent` 는 정확히 그 ID 를 찾아 켜고 고르며, 늘 key code 로 보낸다.
  꺼져 있으면 log 에 `do not set keyboard source` 만 남는다. 원격 창의 nib 에 단추(`Keyboard`)는 있지만 toolbar delegate 의 기본·허용 목록에 없고
  사용자화도 꺼져 있다 (nib 해독 + app 전체 disassemble).
- 수식키는 왼쪽·오른쪽을 가려 key code 로 보낸다 ✅ (`SSSendChangedModifierFlags` 의 표) — 오른쪽 ⌘ 54 · 오른쪽 ⌥ 61 · 오른쪽 Control 62 · Caps Lock 57.
  homi 의 Caps Lock(오른쪽 Control 로 remap)은 원격에 62 로 간다 — 원격의 입력 소스는 바뀌지 않는다.
- 조사 방법: `dlopen` 으로 framework 를 불러 ObjC runtime 으로 class·method 를 나열하고, lldb 로 method 와 C 함수를 disassemble 했다.
  shared cache 의 stub(`adrp x17 / add / ldr x16,[x17] / braa`)은 GOT 의 pointer 를 읽어 이름을 풀었다. 컴파일된 nib 은 NIBArchive 형식을 직접 읽었다.
  layout 은 `UCKeyTranslate` 로 쳐 보고, `kTISPropertyUnicodeKeyLayoutData` 의 크기로 log 의 `KeyLayoutData size` 와 맞췄다.
