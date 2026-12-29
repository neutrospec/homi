# 결함과 교훈

고친 결함마다 **증상 · 원인 · 증거 · 대응**을 남긴다 (AGENTS.md 작업 규칙). 새 결함은 맨 위에 더한다.
배운 macOS 구조 자체는 `docs/macos-input.md` 에 있다. 여기에는 무엇이 틀렸고 그것을 어떻게 알았는지를 남긴다.

- 간헐 결함의 증거는 homi 의 기록이다 — 이상하면 주인이 곧바로 input menu 의 "최근 key 기록 저장" 을 누르고(`~/Library/Logs/homi/`), 그 file 로 가린다.
- 원인에 🔶 가 붙은 것은 대응이 통했지만 원인은 추정이라는 뜻이다.

## 분해형 한글의 길이와 한자 변환 (2026-12-27)

- **증상과 증거** — 짧은 분해형 단어의 교정 후에도 [긴 단어를 선택한 AppKit 검사](apps/engines/appkit.md#apple-두벌식-사례를-homi-로-대조-2026-12-27)에서 ⌥↩ 가 선택을 줄바꿈으로 바꿨다.
- **원인** — [Client](../Sources/homi/Client.swift) 가 원문을 읽기 전에 UTF-16 길이 40을 넘는 선택을 건너뛰었다.
  사전의 같은 18음절 단어도 완성형은 18단위, 분해형은 46단위다. 후자는 사전 조회까지 도달하지 못해 key 가 app 에 넘어갔다.
- **대응** — 현대 한글 한 음절은 분해하면 최대 세 단위다. 원문 조회를 120단위로 제한하고 NFC 기준으로 40단위까지 받는다.
  mark 와 Esc 에는 원문의 UTF-16 을 그대로 쓴다. 조회 중 답이 없거나 요청한 길이와 다르면 ⌥↩ 를 소비하고 문서는 건드리지 않는다.
  [회귀 test](../Tests/HomiTests/ClientTests.swift)는 두 표기, 상한과 그 직후, 불완전한 답을 대조한다.
  원문 120단위 초과 또는 NFC 40단위 초과는 기존대로 app 에 넘긴다.

## 조합과 그 결과를 언제까지 쓰는가 (2026-12-27)

아래는 제품 코드에 응답·순서를 주입해 변경 전 실패와 교정 후 결과를 대조한 것이다. 실제 app 에서 관찰한 범위는 따로 표시한다.

| 증상과 원인 | 증거와 교정 |
|---|---|
| Mail 의 잘못된 위치에 같은 글자가 있으면 한자 변환이 뒤 글자를 덮는다. 후보를 취소할 때 위치만 잊어도 다음 음절이 겹친다. | [Mail 모델](apps/mail.md#한자와-위치-기억의-교차-2026-12-27-모델)에서 같은 조합의 위치를 보존하고 위치가 충돌하면 단어 교체를 생략했다. |
| 보안 입력이 끝난 다음 줄에 앞서 가린 글자가 나타났다. 기록 순간의 상태만 봤기 때문이다. | [ClientTests](../Tests/HomiTests/ClientTests.swift)에서 보안 상태가 바뀌는 시각만 주입했다. controller 별로 중첩 입력·수식키·도깨비불·최근 단어·후보와 마지막 확정까지 보호한다. 다른 controller 와 다음 독립 입력의 기록은 정상이다. |
| app ID 를 늦게 얻으면 다른 controller 가 바꾼 fallback mode 를 다시 읽어 `하` 가 `ㅎk` 가 됐다. | [ActivationTests](../Tests/InputSessionTests/ActivationTests.swift)에서 당시 선택한 mode 만 실제 app 으로 한 번 옮긴다. 그 사이 실제 app 에 더 늦은 전환이 있으면 우선한다. |
| 한자 질의 중 칸이 바뀌어도 옛 선택으로 후보를 열었다. 같은 proxy 가 다른 칸을 가리킬 수 있다. | [PreparedInputTests](../Tests/InputSessionTests/PreparedInputTests.swift)에서 종료 대기·mode 왕복 때 변환을 취소한다. 즉시 재활성화하면 선택 원문만 한 번 다시 대조한다. 불완전한 응답에는 ⌥↩ 도 넘기지 않는다. |
| 후보를 열 때 insert·mark·caret 질의 중 ↓ 가 오면 옛 표시가 새 선택을 덮었다. | [CandidatePresentationTests](../Tests/HomiTests/CandidatePresentationTests.swift)에서 첫 client 호출 전에 세대를 고정했다. 화면의 글자와 Enter 확정 결과를 비교한다. |
| wake·전달 app 전환·쓰기 실패에서 외부 Caps Lock 변경을 잊었다. 보안 입력으로 관찰이 끊겨도 옛 tap 을 읽거나 중복 press 로 hold 를 다시 시작했다. | [가짜 HID](../Tests/HomiTests/CapsLockMappingTests.swift)에서 마지막 외부 값과 전달 소유 기록을 분리했다. [관찰 세대](../Tests/HomiTests/ModifierActivityStoreTests.swift)는 보안 입력 감지 시 닫고 [중복 press](../Tests/InputSessionTests/ModifierEventBindingTests.swift)는 첫 활동과 시각을 보존한다. |
| 분해형 한글을 선택하고 ⌥↩ 를 누르면 선택이 줄바꿈으로 바뀌었다. 한글 판별과 사전이 완성형만 받았다. | [AppKit 실측](apps/engines/appkit.md#분해형-한글-선택과-한자-2026-12-27). 원문은 그대로 보관하고 판별·조회에만 NFC 를 쓴다. |

## 보안 입력이 켜지면 homi 가 ABC 로 밀려난다 (2026-11-17 확인)

- **증상**: 암호를 넣는 순간이 끼면 homi 가 ABC 로 바뀌어 있고 input menu 에서도 빠져 보였다 (10-09 부터, 주인이 가장 힘들어 한 증상).
  보안 입력이 꺼진 뒤에도 그 문서는 다시 활성화될 때까지 ABC 였다.
- **원인**: macOS 27.2 는 보안 입력이 켜진 채 활성화된 문서에서 secure 로 분류한 source 만 쓰고, 입력기의 분류는 설치 위치로 정한다 —
  `/System`·`/Library/Input Methods` 만 secure 다. homi 는 `~/Library/Input Methods` 에 있었다 ([기전](macos-input.md#보안-입력-문서의-secure-source-와-입력기의-설치-위치-2026-11-13-확인)).
  켜는 쪽은 거의 다 (11-05 의 122번 중 118번) 주인의 다른 agent 가 10–15분마다 돌리는 [Playwright 의 비밀번호 칸](macos-input.md#켠-process-는-다른-agent-의-playwright-headless-chromium-2026-11-05-확인)이었다 — 주인이 암호를 넣지 않을 때에도 켜졌다.
- **증거**: HIToolbox 의 disassembly(`islGetInputSourceIsSecureCandidate`), `tis secure sources` 가 읽은 분류, 옮기기 전후의 `tis secure hold` 실험 —
  11-05 에는 켜진 동안의 문서 활성화마다 ABC 였고, 11-17 에는 7번 모두 homi 였다 ([기록](macos-input.md#주인-확인-보안-입력-중에도-sandbox-app-에서-homi-가-유지된다-2026-11-17)).
- **대응**: `/Library/Input Methods` 로 옮겼다 (11-15). `install.sh` 는 그 위치에만 설치한다. 이제 보안 입력 중에도 key 를 받으므로 그동안에는 최근 기록에 key 와 글자를 담지 않는다.
- **늦어진 까닭**: 이 사실은 9-25 조사에 있었다. 10-09 에 "두 위치 모두에서 발생"이라는 관측 하나로 기각했는데 그때의 설치 방법과 보안 입력 상태는 적어 두지 않았다.
  11-05 에는 기전을 확인하고도 대응을 homi 밖(켜는 쪽을 줄이기)에서만 찾았다. 기각의 근거가 되는 관측은 조건까지 적고, 기전을 새로 알면 기각했던 안건부터 다시 본다.

## 설치 위치를 옮긴 뒤 "logout 없이 반영됐다"고 적었다 (2026-11-16)

- **증상**: 옮긴 다음 날 주인의 실험 중에 TextEdit 이 죽었다. 옮긴 뒤 새로 뜬 sandbox app 에서는 homi 가 동작하지 않았다.
- **원인**: sandbox app 은 `/Library` 의 입력기를 login 때 만들어지는 system cache 로 안다 🔶 — 옮긴 위치를 재시동 전에는 몰랐다 ([근거](macos-input.md#sandbox-된-app-은-옮긴-위치를-logout-전에는-알지-못한다-2026-11-16)).
  그 상태에서 입력 소스 HUD 가 homi 를 고르라고 하자 Apple 의 code 가 NULL 을 검사 없이 해제했다.
  "반영됐다"는 sandbox 밖의 process(Ghostty·T3 Code)만 보고 적은 결론이었다.
- **대응**: 재시동으로 풀렸다 ([11-17](macos-input.md#재시동-뒤에는-sandbox-process-가-homi-를-찾는다-2026-11-17)). `install.sh` 는 위치를 옮긴 설치 끝에 logout 이 필요하다고 알린다.
  입력기의 등록·위치를 바꾼 뒤에는 sandbox app 을 새로 띄워서도 확인한다 — sandbox 밖의 app 만 보고 "된다"고 하지 않는다.

## LaunchServices 에 homi 가 둘 등록돼 있었다 (2026-11-03)

- **증상**: [입력 소스가 homi 에서 벗어나 목록에도 없는 구간](macos-input.md#input-source-가-homi-에서-벗어나는-구간-2026-11-03)을 조사하다 발견했다. 이 결함이 그 구간의 원인이라는 증거는 없다 🔶.
- **원인**: 9월 26일 옛 설치 흐름이 남긴 `build/homi.app`(같은 bundle ID·같은 `InputMethodConnectionName`, ad-hoc 서명)을 2026-10-29 06:34 — macOS 27.2 update 뒤 첫 부팅 — 에 LaunchServices 가 함께 등록했다.
  `lsregister -dump` 에 `com.unocult.inputmethod.homi` 가 둘, Spotlight 도 두 bundle 을 찾았다. 10-09 교훈은 사본을 새로 만들지 않기로 했을 뿐 남은 것을 지우지 않았다.
- **대응**: `lsregister -u` 로 등록을 지우고 directory 를 삭제했다(주인 승인). 등록은 하나만 남았고 실행 중인 homi 는 그대로다.
  `scripts/install.sh` 는 설치 뒤 같은 bundle ID 의 다른 사본이 disk 에 있으면 경고한다(`mdfind`). 설치를 막지는 않는다.
- **한계**: 지운 뒤에도 imklaunchagent 의 `Refusing connection name … unrecognized 'InputMethodConnectionName' value` 는 homi 를 처음 쓰는 app 마다 남았다(17:28 TextEdit) — 그 줄은 중복 때문이 아니다.
  옛 사본이 실행된 기록은 없다. 이 정리가 벗어나는 구간을 줄이는지는 일상 사용으로 본다.

## 물리 오른쪽 Control 이 Caps Lock 처럼 한/영을 바꾼다 (2026-11-03)

- **증상**: 오른쪽 Control 이 있는 외장 keyboard(PN06)에서 오른쪽 Control 을 혼자 짧게 누르면 한/영이 바뀌고, 혼자 0.5초 누르면 대문자 고정이 됐다 (주인).
- **원인**: homi 는 Caps Lock 을 HID 에서 오른쪽 Control 로 바꿔 받는다. 그 뒤로는 IMK·event tap 모두 둘을 같은 key(kc 62)로 본다.
  code 는 "MacBook 에는 물리 오른쪽 Control 이 없다"고 전제했다. 처음(M3)부터 있던 부작용이다.
- **대응** (주인 선택): homi route 동안 물리 오른쪽 Control 도 왼쪽 Control 로 바꿔 건다. 단축키는 Control 그대로이고, 혼자 눌러도 전환·대문자 고정이 없다.
  Windows App·Emacs 전달과 homi 밖에서는 걸지 않는다. 다른 도구가 오른쪽 Control 을 바꿨으면 이미 구별되므로 덮지 않는다. 같은 값이 남아 있으면 homi 의 것으로 보고 해제 때 치운다.
  물리 Caps Lock 을 HID 에서 직접 보는 방법은 입력 모니터링 권한과 Caps Lock 전환을 놓칠 새 위험이 있어 택하지 않았다.
- **증거**: 교정 전 네 test 실패, 뒤 Debug·Release 각각 378개 test 에서 기존 known issue 1개 외 실패·warning 없음. 07:14 설치본(UUID `B18E61AB-3775-37FD-A039-23D2878AC9CB`)의 probe 에서
  Caps Lock 은 kc 62, 물리 오른쪽 Control 은 kc 59 로 왔고 오른쪽 Control + A 는 줄 맨 앞 이동이었다. 주인이 Caps Lock 전환과 오른쪽 Control 의 무전환을 확인했다.
- **한계**: homi route 동안 왼쪽·오른쪽 Control 의 구별이 없다. 사용자가 직접 건 같은 값(오른쪽 → 왼쪽 Control)은 homi 의 것과 구별하지 못해 해제 때 지운다.

## 같은 route 라고 Caps Lock mapping 을 다시 확인하지 않는다 (2026-11-03)

- **증상**: 주인 보고는 없었다 — [code review 의 반례](stability-review.md#caps-lock-전환-code-review-2026-10-29)다. homi 가 건 Caps Lock → 오른쪽 Control mapping 이 밖에서 지워지거나 바뀌어도,
  같은 route 의 요청은 실제 값을 읽지 않고 성공을 돌려줬다. 그동안 Caps Lock 은 원래의 대문자 고정으로 돌아가 한/영 전환이 끊기고, 다음 route 변경이나 wake 까지 회복하지 않는다.
- **원인**: `CapsLockMapping.apply` 의 `applied == route` 조기 반환. HID mapping 은 keyboard service 의 수명에 묶이고 다른 도구도 바꾸는데, cache 는 homi 가 마지막으로 쓴 기억일 뿐이다.
- **증거**: 지워진 mapping·다른 도구의 교체·재시도·Emacs/Windows 전달의 네 test 가 교정 전 실패했다. 2026-11-03 07:01 주인이 `hidutil property --set '{"UserKeyMapping":[]}'` 로
  mapping 을 비우자(keyboard service 240개 모두 항목 없음) app 을 한 번 바꾼 뒤 homi 가 240개 모두에 다시 걸었고, 주인이 Caps Lock 전환을 정상 확인했다. 교정 전 build 로 같은 순서를 돌린 비교는 하지 않았다.
- **대응**: mapping 을 거는 route(homi·Windows App·Emacs)는 같은 route 라도 실제 값을 읽고, Caps Lock 항목이 우리 값 하나일 때만 믿는다. 빠졌으면 다시 걸고,
  다른 도구가 Caps Lock 을 새로 바꿨으면 그 값을 해제 때의 복원값으로 삼는다(전달 route 는 소유 기록도 갱신). homi 밖(`.system`)은 cache 를 유지해 다른 도구와 다투지 않는다.
  읽기는 app·source·설정 알림 때뿐이고 key 처리 경로에는 없다.
- **한계**: `CopyProperty` 의 nil 은 무설정과 읽기 실패를 구별하지 못한다 — 같은 route 에서 읽기가 실패하면 빈 값으로 보고 우리 값만 다시 써 다른 도구의 항목을 잃을 수 있다.
  첫 적용·wake 와 같은 기존 위험이며 실제 발생은 미확인이다. client 수준의 값을 읽으므로 새로 붙은 keyboard service 하나만 빠진 경우를 알아본다는 증거는 없다.
- **검증**: Debug·Release 각각 372개 test 에서 기존 known issue 1개 외 실패·warning 없음 (`build/caps-mapping-20261103/`).
  설치 06:59 KST, executable UUID `975C20FB-C420-3A19-AF0E-0AE13212E033`, CDHash `cbedcad835e87121f548ae0414b3187dfa45c866`, 새 PID `54170` 의 시작 UUID 일치.
- **교훈**: process 밖 상태의 cache 는 마지막으로 쓴 값일 뿐이다. 밖에서 바뀔 수 있는 값이면 알림 때마다 읽어 확인한다 — 다시 쓸지의 판단은 읽은 값으로 한다.

## Mail recipient 의 자동완성이 대기 뒤 음절을 지운다 (2026-11-01)

- **증상**: 빈 recipient 에서 `가나` 를 치고 기다리면 `가` 기준 추천이 `나` 를 지워, 이어 친 `다` 와 함께 `가다` 가 됐다.
  `최효주` 를 친 뒤에는 추천이 사라지며 `주` 가 지워졌다. Apple 입력기에서는 없었다.
- **원인** 🔶: homi 의 `insert(앞 음절) → mark(현재 음절)` 사이에 문서가 앞 음절만 가진 순간이 있다. Mail 은 mark 없는 그 text change 때 completion prefix 를 저장하는 것으로 보인다.
  prefix 가 한 음절 짧아 대기 뒤 completion 이 그 prefix 로 채우거나 되돌리며 보이는 음절을 지웠다. Mail 구현을 직접 본 것이 아니라, 세 관측을 모두 재현한 모델과 교정 결과로 뒷받침한다.
- **실패한 대응**: insert range 의 SDK sentinel 단독 변경과, idle 확정 음절을 다음 key 가 이어 가는 재개 규칙은 누락을 고치지 못해 원복했다.
- **대응**: Mail 에서만 음절 경계에 두 음절을 함께 insert 하고 현재 음절만 그 자리에 다시 mark 한다 (`insertsWithComposing`, 결정 5 의 Mail 예외). text engine client 에서, 위치를 준비 단계에서 확인한 뒤에만.
- **대응 중 생긴 결함**: 위치를 준 mark 뒤의 `markedRange` 가 한 음절 뒤로 와, 둘째 음절 경계에서 음절이 겹쳤다 (`가나다다`). Mail 이 아니라 [IMK 경로의 답](macos-input.md#위치를-준-mark-뒤의-markedrange-응답-2026-11-03)이다 (2026-11-03 확인).
  위치·길이 숫자만 남기는 임시 진단으로 확인했고, 다시 mark 한 위치를 homi 가 기억해 같은 조합 동안 묻지 않게 고쳤다.
- **증거·확인**: 문서 모델 test 가 교정 전 누락과 겹침을 재현하고 교정 뒤 음절을 보존한다. Debug·Release 각각 366개 test 통과.
  진단본에서 주인이 Mail recipient 의 네 경우를, 최종본 `059B2844-AD9E-379E-A8AF-CDDE755C3819` 에서 probe 와 Mail `최효주` 를 정상 확인했다. 자세한 것은 [Mail 원장](apps/mail.md#mail-의-markedrange-응답과-위치-기억-2026-11-01-1418-주인-확인).
- **교훈**: app 이 답하는 문서 위치는 입력기가 위치를 준 호출 뒤에 틀릴 수 있다. homi 가 계산한 위치는 homi 가 기억하고, app 의 답은 app 이 스스로 둔 mark 에 대해서만 믿는다.

## source ID 의 앞부분만 비교해 다른 입력기를 homi 로 본다 (2026-11-01)

- **증상·원인**: `hasPrefix("com.unocult.inputmethod.homi")`는 `…homily`·`…homi.evil`·`…homi.korean.extra`도 homi로 판단했다. Caps remap·표시·Chromium commit 정책에 들어가는 값이다. 이런 source를 실제 설치·선택했거나 최근 증상을 일으켰다는 증거는 없다.
- **증거·대응**: 기존 prefix를 추출한 제품 판정 함수에서 세 반례의 실패를 먼저 확인한 뒤, 현재 bundle이 선언한 parent·한국어 mode 두 ID와 정확히 비교하도록 바꿨다. 실제 `Info.plist`와 허용 ID의 일치도 test로 고정했다. 근거는 `SourceSelectionTests`와 `build/fade-source-20261101/source-prefix-before.log`다.
- **조회 실패의 분리**: TIS Copy nil·ID property nil·CF 타입 불일치·빈 ID는 이유가 있는 `unknown`으로 반환한다. 질의하지 않은 경우와도 구분하며 원시 ID·입력 내용은 새 log에 넣지 않는다. Watcher는 이유별 첫 발생만 warning을 남기고 기존 notification·commit 진단에도 unknown을 표시한다.
- **한계**: property nil·빈 ID에는 기존 false fallback을 유지한다. Copy nil·타입 불일치의 false는 새 방어적 fallback이다. unknown에서 source 종료·Chromium commit을 어떻게 결정할지는 해결하지 않았다. 추가 TIS 질의 없이 기존 Caps → observer → indicator → 최신 owner 전달 순서를 유지하며, 이를 실제 입력칸의 소유권 증명으로 보지 않는다.

`swift build`, Debug·Release 각각 **347개 test**(TIS 11·Install 9·InputSession 190·Homi 119·HangulCore 18)를 실행했다.
기존 일반 key 중첩 known issue 1개 외 새 실패·warning은 없다. **09:18 KST** 자체 서명으로 설치했고 새 PID `45843`의 startup과 설치 출력 UUID가 일치했다.
설치 뒤 실제 source notification에서 yes/no 분류도 확인했다(`source-observation.log`). 조회 실패나 유사 ID를 실제 TIS에 발생시킨 검사는 아니다.
근거는 `build/fade-source-20261101/{build,debug-tests,release-tests,install,startup}.log`.
[probe의 기본 조합·Caps Lock 전환·app 복귀](apps/engines/appkit.md#source-id-판정-교정본의-probe-확인-2026-11-01)는 주인이 `한a가나`로 정상 확인했다.

## ID 질의의 중첩이 이미 확인한 app 을 놓친다 (2026-11-01)

- **증상·원인**: 첫 `bundleIdentifier` 질의 도중 중첩 입력이 실제 app ID를 확인했어도, 바깥 질의가 nil·빈 문자열로 돌아오면 `resolveApp`은 fallback app의 mode를 썼다. 실제 app은 한글·fallback은 영문인 조건과 그 반대 모두 잘못된 판단을 만들었다. 제품 코드의 조건부 반례이며 실제 IMK 발생이나 Telegram 증상과의 인과는 미확인이다.
- **증거**: 제품 `Client`·coordinator·SessionDriver와 fake IMK proxy를 연결한 `ClientIdentityTests`에서 실패를 먼저 확인했다(`build/explicit-review-20261101/key-identity-before.log`). 단순 cache 재사용은 다른 proxy의 ID까지 채택하는 대조 반례가 있어 사용하지 않았다.
- **대응**: 추가 IPC 없이 ID 질의의 출처 proxy를 확인한다. 바깥 답이 nil·빈 값이고 그 질의 중 **같은 출처**가 실제 ID를 확인했을 때만 재사용한다. 질의 동안 지역 참조로 출처를 보존하고 cache의 출처는 weak로 둔다. 출처가 없거나 바뀌면 기존 fallback, 유효한 바깥 답과 기존 cache의 우선순위도 유지한다. 실제 영문 시작 뒤 중첩 한글 전환, 두 mode 방향, 출처 변경·해제와 질의 횟수를 회귀로 검사한다.
- **한계**: 같은 proxy가 한 동기 질의 동안 같은 client process를 가리킨다는 기존 app 식별의 가정을 둔다. proxy를 DOM 입력칸·focus·확정 완료의 증거로 쓰지 않는다. 첫 ID가 끝내 없을 때의 fallback과 일반 `insert → mark` 중첩 known issue는 별개로 남는다.

## 오래된 모드 말풍선 요청이 뒤늦게 표시된다 (2026-11-01)

- **증상·원인**: `showMode`는 caret 질의 후 과거 mode·좌표를 조건 없는 Task로 예약했다. 질의 중 새 요청이 생기거나 실행 전에 mode·owner가 바뀌어도 옛 말풍선이 표시될 수 있었다. 사용자가 이 표시 오류를 보고한 것은 아니다.
- **대응**: 제품 `ModePresentation`이 caret 질의 전에 요청 세대를 잡고, `afterEvent` 뒤에도 최신 요청·active owner·app·mode·pass-through를 확인한다. busy 중 실행되면 Session을 읽거나 Task를 반복 생성하지 않고 현재 event 끝에 연결한다. commit·mouse·deactivate·source 종료·close와 owner 교체는 옛 요청을 무효화한다. 실제 app ID가 없는 경우에는 HUD만 생략하며 입력과 mode는 기존대로 처리한다.
- **증거·한계**: 실제 presentation helper·SessionDriver에 queue·caret·context를 주입해 중첩 질의·역순 실행·mode ABA·무효화 뒤 owner 복귀·busy·수명과 추가 caret 질의 없음을 검사한다. IMK callback 자체의 실행 test는 아니며 controller hook의 연결은 code review로 확인했다. 같은 proxy의 실제 입력칸 소유권, 이미 표시된 창의 이동, 진행 중인 fade animation 취소까지 검증하거나 교정한 것은 아니다.

## 한자 사전 load 실패가 진단 없이 묻힌다 (2026-11-01)

`Memory.swift`의 `try?`는 사전 파일 읽기·mapping 실패를 기록 없이 nil로 바꿨다. `do/catch`에서 고정 영문 error를 한 번 남기고
기존 nil 반환·초기화 시점·기본 입력을 유지한다. 경로·오류 description·입력 내용은 기록하지 않는다.
`HanjaDictionary(contentsOf:)`가 여기서 던지는 것은 `Data(contentsOf:options:)`의 오류이며, malformed 사전의 형식 검사를 추가한 것은 아니다.

위 세 변경은 `swift build`, Debug·Release 각각 **342개 test**(TIS 11·Install 9·InputSession 187·Homi 117·HangulCore 18)를 확인했다.
기존 일반 key 중첩 known issue 1개 외 예상 밖 실패나 warning은 없다. 2026-11-01 **09:02 KST** 자체 서명으로 설치했고
새 PID `21412`의 startup과 설치 출력의 executable UUID가 일치했다. [probe 기본 입력·전환·app 복귀와 표시](apps/engines/appkit.md#id-질의모드-표시-교정본의-probe-확인-2026-11-01)는 주인이 정상 확인했다.
근거: `build/explicit-review-20261101/{build,debug-tests,release-tests,install,startup}.log`. 조건부 중첩 순서의 실제 발생이나 다른 app 전체의 검증을 뜻하지 않는다.

## 같은 초에 저장한 진단 기록이 이전 파일을 덮어쓴다 (2026-11-01)

- **증상·원인**: `saveRecord`의 파일 이름은 초 단위인데 atomic write는 기존 이름을 교체한다. 같은 초에 두 번 저장하면 첫 snapshot을 잃는다. 사용자 기록에서 실제 유실을 발견한 것은 아니다.
- **증거**: 기존 filename·atomic write를 그대로 추출한 제품 `writeRecord`에 고정 Date·합성 Recorder snapshot 두 개를 넣자 URL이 같고 첫 파일 내용도 바뀌어 regression이 실패했다(`build/diagnostic-identity-20261101/export-before.log`). 실제 recorder와 Logs directory는 사용하지 않았다.
- **대응**: 같은 directory의 `mkstemp` 파일을 mode `0600`으로 만들고 전체 write·close가 성공한 뒤 `renamex_np(RENAME_EXCL)`로 공개한다. 이름 충돌 `EEXIST`에만 suffix를 바꿔 최대 100개 이름을 시도한다. 그 밖의 오류는 즉시 반환하며 기존 파일을 덮는 fallback은 없다. recorder lock은 snapshot을 얻을 때만 잡는다. header에는 [실행본 UUID와 process 식별값](macos-input.md#실행본과-진단-기록의-연결-2026-11-01)을 넣는다.
- **검증**: 임시 directory의 합성 기록으로 같은 초 저장·동시 writer 12개·기존 suffix·충돌 상한·빈 기록·한글 UTF-8와 경로·mode `0600`, short write·EINTR·write/close/publish 실패·directory 생성 실패의 보존을 검사했다. close 실패 test는 실제 descriptor를 닫은 뒤 오류를 던진 모델이다. `swift build` 성공, Debug·Release 각각 315개 test(Install 9·InputSession 187·Homi 101·HangulCore 18)에서 기존 key 재진입 known issue 1개 외 예상 밖 실패나 build warning은 없다. 근거는 `build/diagnostic-identity-20261101/final-{build,debug-tests,release-tests}.log`다.
- **설치**: 2026-11-01 08:08 KST `homi code signing`으로 설치했다(CDHash `054cf996799eccaac8f6cd3c605fcc3d0b72696f`). 새 process와 설치 출력의 executable UUID가 일치한 [실행 확인](macos-input.md#실행본과-진단-기록의-연결-2026-11-01)을 마쳤다. 실제 사용자 recorder를 저장하는 검사는 하지 않았다. 입력 판단·조합·IMK callback 경로는 이번에 바꾸지 않았다.
- **한계**: exclusive rename을 지원하지 않는 filesystem에서는 오류를 보고한다. 전원 장애의 durability나 crash·cleanup 실패 뒤 임시 파일 부재를 보장하지 않는다. close 오류 후 descriptor 상태를 일반화할 근거가 없어 같은 번호를 다시 닫지 않는다. 입력 동작을 고친 변경은 아니다.

## 한자 질의 중 중첩 입력이 Session 접근과 겹친다 (2026-11-01)

- **증상·원인**: 선택 한자 질의 중 같은 controller에 일반 key가 중첩된다는 모델에서 Swift exclusivity 충돌로 process가 종료됐다. 기존 코드는 `Session`의 mutating 접근 안에서 client 질의를 호출했다. 실제 macOS가 이 key 순서를 전달하는지는 미확인이다.
- **증거**: 제품 coordinator 경로의 독립 process에서 `selectedText` 중 중첩 key로 exit 134를 확인했다. 같은 독립 query 재현을 현재 제품으로 다시 compile해 guard 없이 실행하니 exit 0, client mark·Session `ㅎ`, 후보 없음이었다 (`build/imk-theory-review-20261101/fixed-query-repro/{stdout,stderr,exit}.txt`; fixture 변경은 `fixture.patch`). 교정 전후 regression은 두 한자 trigger의 정상 결과·질의 횟수, nil·두 질의 경로, 중첩 key·같은 한자 요청·공유 mode 변경을 대조한다. 실제 `Client` adapter와 fake IMK proxy를 연결해 각 IPC 사이 중단도 검사한다.
- **대응**: `Session` 값 복사본을 순수 응답 cache로 평가하고, 실제 client 질의는 원본 `inout` 밖의 같은 동기 event 안에서 필요한 것만 호출한다. 미응답과 nil을 구분하고 완료된 proposal만 반영한다. 중간 Session 전이 또는 확인 시 client ID·app mode의 현재값 변경이 있으면 이전 요청을 취소하고 ⌥↩는 먹으며 새 상태·mode를 보존한다. `Client`는 IPC마다 유효성을 다시 검사해 불필요한 후속 질의를 중단한다. 기존 pending lifecycle flush는 유지하므로 commit 요청이 있으면 새 글자가 확정될 수도 있다.
- **검증·설치**: `swift build` 성공, Debug·Release 각각 282개 test 실행(Install 7·InputSession 187·Homi 70·HangulCore 18). 일반 insert 중 중첩 key의 known issue 1개 외 예상 밖 실패는 없다. 2026-11-01 07:23:01 KST `homi code signing`으로 설치했다(CDHash `6d2952cde9fa553bb81cdcc96485271162519c9d`, 설치 직후 PID `58681`). 근거: `build/imk-theory-review-20261101/prepared-{build,debug-tests,release-tests,install}.log`. [native probe의 기본 입력·한자 정상 경로](apps/engines/appkit.md#한자-질의-교정본의-probe-확인-2026-11-01)는 주인이 확인했다. 다른 app·일상 사용은 남는다.
- **한계**: 같은 controller의 Session 전이는 세대로 검사하지만, 다른 controller의 공유 mode A→B→A는 현재값 비교로 감지하지 못한다. client ID도 실제 DOM 입력칸 소유권을 증명하지 않는다. 일반 action 반영 도중 중첩 key의 별도 반례는 `InterleavingTests`의 known issue로 남고 실제 OS 발생은 미확인이다. Secure Input·source 누락·Telegram 증상의 원인이나 해결로 확대하지 않는다. [이론 검증 범위와 다음 순서](stability-review.md#imk-이론-검증-범위-2026-11-01).

## 이전 mark 의 확인이 다음 조합을 지운다 (2026-10-31)

- **증상·원인**: `insert("한") → mark("ㄱ")`의 insert 도중 `alreadyCommittedByClient`가 들어오면,
  event 끝에서 최종 Session 을 비우면서 insert 를 생략했다. client 에는 `ㄱ` mark 가 남고 Session 은 비어 다음 조합이 끊겼다.
  callback 의 확인 범위를 event 끝의 상태 전체로 넓힌 코드의 반례이며, 실제 app 에서 이 순서를 포착한 것은 아니다.
- **증거**: `ReentrancyTests`의 위 반례와 이후 commit·deactivate·source 종료 세 조건이 수정 전 실패했다.
  수정 후 제품 `Client`·coordinator 를 연결한 insert/mark callback 대조군까지 통과했다. 기존 Chromium click 중복 방지와
  같은 proxy 의 입력칸 이동 regression 도 유지한다. 근거: `build/remaining-boundaries-{before,integration}-20261031.log`.
  이어 같은 insert callback 에 재활성화까지 주입하자 `startsInEnglish`가 다음 key 를 영문으로 바꾸는 반례도 확인했다
  (`build/confirmation-activation-before-20261031.log`). 새 mark 가 예정된 같은 입력은 mode 도 이어 가도록 보완했다.
- **대응**: `CompositionSubmission`은 각 mark 를 실제로 보내기 직전에 세대를 올린다. client 확인은 callback 때까지 보낸 mark 에 한정한다.
  그 뒤 새 mark 를 보냈다면 새 조합을 이어 가고, 별도 commit·deactivate 가 있다면 새 조합은 정상 확정한다.
  남은 mark 계획과 실제 전송을 구분하므로 이전 mark 의 확인만으로 새 입력 시작을 선언하지 않는다. 현재 mark 의 실제 종료·재활성화는 기존 시작 규칙을 유지한다.
  다음 key 까지 확정을 미루거나 `markedRange`를 다시 묻지 않는다.
- **제한**: 전송 세대는 renderer 의 확정 증거가 아니다. `CommitPolicy`가 callback 을 client 확정으로 판단하는 기존 조건은 유지한다.
  이 교정은 그 판단을 미래의 mark 까지 적용하지 않게 한다. Chrome source 왕복·첫 key 누락·input menu 문제의 해결을 주장하지 않는다.

## busy 상태가 후보 show·hide 를 영구히 버린다 (2026-10-31)

- **증상·원인**: 이전 event 에서 예약한 UI 가 다음 event 의 client IPC 중 실행되면 busy guard 가 작업을 버렸다.
  후보 선택은 진행 중인데 창이 없거나, 선택이 끝났는데 창이 남는 코드의 반례다.
- **증거**: `CandidatePresentationTests`에서 일반 event·Session mutation 도중의 show 와 busy 도중 hide 가 수정 전 실패했다.
  수정 후 event 종료 시 표시·닫기, 기다리는 동안 종료·선택 변경·owner 변경, 추가 client 질의가 없음을 확인했다.
- **대응**: busy 동안 Session 을 읽지 않고 현재 event 의 `afterEvent`에 작업을 연결한다. 종료 후 revision·owner·active 를 다시 검사한다.
  timer·계속 도는 Task 재시도·비동기 client 질의를 추가하지 않는다. 주인이 보류한 후보 뜻 표시 문제와는 별개다.

## resend 가 준비되지 않은 key 를 먹고 목적지를 잃는다 (2026-10-31)

- **증상·원인**: 기존 resend 는 권한만 확인하고 원래 key 를 먹었다. 이후 main queue 에서 down/up 을 각각 만들었으므로
  생성 실패 때 key 를 잃거나 한쪽만 보낼 수 있었다. 전역 HID 경로의 목적지는 그 사이 바뀐 focus 를 따랐다.
  또한 client 반영이 끝나기 전에 queue 에 작업을 넣었다. 실제 잘못된 전송·생성 실패를 관측한 것은 아니다.
- **대응**: client bundle ID 와 현재 app 을 대조하고 목적지 process 및 새 down/up 을 먼저 준비한다.
  준비 실패면 기존 coordinator 가 원래 key 를 넘긴다. 성공한 요청은 동기 입력 경계의 flush 뒤 예약해 원래 process 로 한 번 보낸다.
  원래 app 이 종료되면 다른 app 으로 보내지 않는다. 새 event 를 쓰는 기존 Telegram 호환 조건은 유지한다.
- **증거·제한**: `ResendTests`는 권한·대상·생성 실패 7조건, flush 뒤 예약, focus 변경에도 원래 PID 유지, down/up 순서·수식키 보존,
  중복 예약 방지·종료된 app 처리까지 제품 코드와 fake transport 로 확인한다. 실제 전달은 이 test 의 증거 범위 밖이다.
  OS 에 이미 대기 중인 다음 key 와의 순서, 같은 app 안의 창·입력칸은 여전히 보장하지 못한다. [현재 전달 경로](macos-input.md#key-다시-보내기)를 따른다.

처음 세 교정은 Debug·Release 각각 259개 test 뒤 **15:23:02 KST** 설치했다(CDHash `0837e041fda90c78086c87a600a0a825aaae0a09`).
주인이 probe 의 기본 조합·Backspace·후보 선택·app 왕복 뒤 `한글 漢 한글`을 정상 확인했고 AX 로도 같은 결과를 읽었다.
재전송 확인에는 주인이 Telegram 과 terminal 쪽 모두 정상이라고 답했다. Ghostty/iTerm2 개별 구분·Tab·빠른 다음 key 의 순서는 미확인이다.
이어 1번의 재활성화 경계를 보완해 `swift build`, Debug·Release 각각 **260개 test**를 통과하고 **15:32:16 KST** 재설치했다.
최종 CDHash `96033f5236d336e7b518ae7c30da2be2f3fce07d`, 자체 서명 `homi code signing`이다.
최종본의 [Chrome 입력칸 이동](apps/chrome.md#세-경계-교정본의-입력칸-이동-2026-10-31)도 주인이 정상 보고했고 AX·내용 없는 DOM event 순서를 확인했다.

## 인증서가 없으면 제품 설치가 ad-hoc 서명으로 계속된다 (2026-10-31)

- **증상·원인**: `app.sh`가 인증서 부재·조회 실패를 ad-hoc 서명으로 대체했다. 이 서명도 검증을 통과하면 installer 는 기존 자체 서명본을 교환하고 process 를 종료했다.
  실제 사용 환경의 인증서 소실을 관측한 것은 아니다.
- **증거**: 실제 설치 script 의 대상 경로를 임시 fixture 로 옮기고 외부 명령을 대체한 `SigningTests`에서 인증서 부재·조회 실패·다른 이름의 세 조건 모두
  기존 bundle 교환·종료 요청까지 진행했다. 교정 전 실패, 교정 후 통과했다(`build/signing-policy-{before,after}-20261031.log`).
- **대응**: bundle 조립 전에 정확한 이름의 유효 signing identity 를 요구한다. 조회 실패·부재면 실패하고, 서명·검증 실패도 교환·process 종료 전에 멈춘다.
  `probe.sh` 같은 개발 도구에서만 `app.sh --allow-ad-hoc`을 명시한다. 제품 installer 는 이 대체 서명을 허용하지 않는다.
- **검증**: 새 검사 4개(총 7조건)로 실패 때 기존 bundle·process 보존, 정상 때 서명 → 검증 → 교환 → 종료, 개발 도구의 명시적 대체 서명을 확인했다.
  test 는 실제 인증서·입력기를 건드리지 않는다. 실제 인증서로 별도 임시 bundle 의 서명·strict 검증도 통과했고 그 bundle 은 정리했다.
  `swift build`, Debug·Release 각각 **251개 test**가 통과했다. 근거는 `build/signing-policy-{build,debug-tests,release-tests,bundle}-20261031.log`다.
  입력기 source·현재 설치본은 바꾸지 않았고 실행 중인 homi 를 재시작하지 않았다.

## 무변화 event 가 한자 후보 표시를 취소한다 (2026-10-31)

- **증상**: `⌥↩ → Option release → 예약한 show 실행` 순서에서 Session 은 후보 선택 중인데 창은 뜨지 않는 코드의 반례다.
  숫자·Enter 를 보이지 않는 후보 선택으로 해석할 수 있다. 실제 macOS 의 이 Task 순서나 주인의 간헐 증상과의 인과는 미확인이다.
- **원인**: 후보 표시 Task 가 모든 외부 event 에서 바뀌는 `SessionDriver.revision`을 검사했다.
  modifier release·무시한 event·후보를 바꾸지 않는 한자 key 도 유효한 표시를 취소했다.
- **증거**: 제품 coordinator·Client·표시 guard 를 실행하고 client·owner·mode 저장소·panel·UI queue 환경을 대체했다. 세 무변화 event 의 표시 기대가 모두 실패했고,
  종료·선택 변경·caret 재진입·owner 변경 대조군은 통과했다(`build/candidate-revision-before-20261031.log`).
  교정 후 같은 반례와 [확장 검사](stability-review.md#4번-입력-revision과-후보-ui-revision-분리)가 통과했다.
- **대응**: 입력 경계의 `inputRevision`과 Session 의 후보 열기·갱신·닫기 세대인 `candidateRevision`을 분리했다.
  show·hide 는 후보 세대를 검사한다. 같은 글자로 재시작해도 옛 show 는 버리고, 닫기 역시 새 후보를 건드리지 않는다.
  `CandidatePresentation`으로 제품 표시 경계를 분리해 실행 순서를 test 에서 직접 고를 수 있게 했다.
- **제한**: owner·busy·active 검사와 caret 질의의 동기 위치는 유지한다. UI 를 띄우려고 client 를 다시 묻거나 입력 상태를 바꾸지 않는다.
  이 단계에서는 busy 중 실행된 작업을 버리는 경로를 유지했다. 같은 날 후속 [busy 교정](#busy-상태가-후보-showhide-를-영구히-버린다-2026-10-31)에서 보완했다.

## renderer 조회 실패가 영구적인 부재 판정이 된다 (2026-10-31)

- **증상**: 첫 조회에서 app 위치가 없거나 directory 읽기가 실패하면, 다음 callback 에 읽을 수 있어도 기존 renderer 를 찾지 못했다.
  client 자체 확정 우회를 계속 건너뛰는 코드의 반례다. 실제 menu 누락·첫 key 이상과의 인과는 미확인이다.
- **원인**: 기존 `Chromium.hosts`가 조회 실패와 확인된 부재를 모두 false 로 만들고 process 동안 cache 했다.
- **증거**: 기존 판별을 환경 주입 경계로 옮긴 뒤 `rendererUnavailableCanRecover`의 위치 없음·읽기 실패 두 조건에서
  회복 후 판별·종료 방침 기대가 실패했다(`build/renderer-policy-before-20261031.log`). 교정 후 같은 test 와 다른 경계 검사가 통과했다.
- **대응**: `RendererDiscovery`는 미확인·확인한 부재·기존 helper·다른 renderer 이름을 구분하고 미확인만 cache 하지 않는다.
  directory 가 없다는 판단은 부모 목록으로 확인한다. 일부 경로를 못 읽어도 다른 경로에서 찾은 기존 helper 는 유효하다.
  `CommitPolicy`가 별도로 기존 우회 적용을 결정하므로 새로운 renderer 이름의 발견이 곧바로 입력 동작을 바꾸지 않는다.
- **제한**: 조회에 계속 실패하면 callback 마다 동기 조회할 수 있다. 첫 조회의 실패 때는 기존처럼 homi 가 확정한다.
  cold 조회를 비동기로 바꾸는 일과 알려진 source 왕복 실패는 해결하지 않았다. [구조 개선 3번](stability-review.md#3번-renderer-판별과-commit-정책-분리)의 검증 범위를 따른다.

## 늦은 client ID 가 실제 app 의 mode 기억을 덮는다 (2026-10-31)

- **증상**: client ID 가 없는 첫 key 를 영문 fallback app 의 mode 로 넘긴 뒤 실제 ID 를 알면,
  그 app 의 한글 기억까지 영문으로 덮었다. 조합·한/영 전환 없는 Control 단축키에서도 같은 반례가 성립했다.
  [source review](stability-review.md#focus와-source-전환-code-review-2026-10-31)에서 찾은 코드의 결함이며, 실제 Telegram 누락의 원인으로 확인한 것은 아니다.
- **원인**: `ModeActivation.inputStarted`가 모든 keyDown 전에 시작을 소비하고 fallback app 을 저장했다.
  이후 `prepare`는 이어 갈 조합·사용자의 mode 변경이 없어도 그 기억을 실제 app 에 복사했다.
- **증거**: `ActivationTests`에 일반 key·Control 단축키의 regression 두 개를 먼저 추가했고,
  교정 전 각각 실제 app 의 mode·확정 text·mark 기대가 실패했다. 교정 뒤에는 두 반례와 기존 조합·toggle 보존이 통과했다.
  실제 app 의 영문 시작 규칙, 전환 뒤 다른 fallback 의 무변화 key, 한자 질의 중 명시적 새 시작·같은 입력 재활성화도 검사했다.
- **대응**: Session 판단 뒤 조합·후보가 있거나 mode 를 바꾼 입력에만 fallback 이전을 허용한다.
  판단 전의 activation 세대를 잡고 client 반영 전에 확인하여, 질의 중 새로 생긴 시작을 옛 결과가 소비하지 않게 했다.
  mode 의 SOT 는 계속 `ModeMemory`다. 이미 입력한 첫 key 를 재전송하거나 source·layout 을 강제 변경하지 않는다.
- **검증·설치**: `swift build`, Debug·Release 각각 **213개 test 통과**. 12:44:29 KST 에 기존 자체 인증서로 서명·검증·설치했다.
  CDHash `c4fb95bcde22750f1260a0832f71676a287fdcbd`, 새 process PID `27571`과 modifier observer 시작을 확인했다.
  도구가 probe 에 보낸 합성 key 는 client 에 도착했지만 homi event 경로를 확인하지 못해 통과로 세지 않았다.
  주인은 실제 keyboard 로 `한글 → Backspace → ㄹ` 조합·편집과, 다른 app 을 거쳐 ⌘Tab 복귀 뒤 `가` 입력을 확인했고
  **모두 정상이며 `한글가`가 남는다**고 답했다. 도구로는 probe 의 `한`·`글` insert 호출을 별도로 확인했다.
- **제한**: 첫 key 에 실제 ID 가 없을 때 그 key 자체를 어느 app 의 mode 로 해석할지는 여전히 fallback 에 의존한다.
  Telegram 첫 key·menu 누락·source UI 지연의 해결을 뜻하지 않는다. 현재 ChatGPT 의 Chromium 판별·commit 정책과 activation layout 호출은 바꾸지 않았다.

### controller 진단 ID 의 수명 구분

같이 보완한 진단 ID 는 `ObjectIdentifier.hashValue` 대신 **process PID·UUID + 생성 번호**다.
controller 가 사라진 뒤 주소가 재사용돼도 이전 수명의 ID 와 같아지지 않는다. 번호는 Atomic 으로 발급하고 생성 때 한 번 저장한다.
새 process 에서 `/1` Safari, `/2`·`/3` Telegram 의 실제 event·activation 기록을 확인했다.
입력 내용 수집은 늘리지 않았다. 과거 동일 hash 의 log 를 하나의 controller 로 합치지 않는다는 제한은 계속 적용한다.

## 2026-10-09 재검토에서 적용할 교훈

- 주인 결정: 기본 조합·편집·homi 내부 한/영·focus 이동을 우선한다. 드문 source 왕복의 교정이 일상 입력을 악화시키면 철회한다.
  [개선 검토](stability-review.md)에 모든 안건의 채택·보류·기각과 다음 검증을 남겼다. 새 model 의 counterexample 은 실제 app 실패와 구분한다.
- 재진입 경계가 Session 을 보호해도 mode reset·layout·표시까지 같은 판단을 따르는지 별도로 검증해야 한다.
  stale UI 를 막는 세대 검사도 무변화 event 에 필요한 UI 를 버릴 수 있다. 보호 장치 자체의 반례를 검사한다.
- `commitComposition` 의 callback 은 왜 왔는지와 무엇을 끝냈는지를 가른다. old mark·new mark·renderer 확정을 하나로 가정하지 않는다.
  fake client 의 즉시 반영을 실제 app 완료로 세었던 실패를 반복하지 않는다.
- "우리 insert 기록이 없다" 는 app 결함의 확정 증거가 아니다. VS Code 원장의 남은 중복도 원인 미확정으로 바로잡았다.
  한 번에 한 가정을 바꾸고, 설치본의 기본 동작이 복구됐는지 확인한 뒤 다음 실험을 한다.

## 2026-10-09 activation 교정·callback 관측

- 주인은 변경 전에 “한글 입력기는 현재 상태로 잘 동작 하는 것 같다”고 확인했다. 기본 입력의 사용 관측이며,
  Chrome 의 각 입력칸 이동·source 왕복이나 모든 app 의 개별 검사 결과로 확대하지 않는다.
- activation 의 두 counterexample 을 기존 glue 를 재현한 test 에서 먼저 실패시켰다. `ModeActivation` 교정 뒤 통과했고,
  늦은 client ID·첫 modifier·명시적 종료·실제 새 시작을 포함해 14개 regression 을 추가했다(아래 결함).
- 내용 없는 client 호출 관측을 연결했다. helper 9개·실제 `Client` proxy 3개 test 가 계획·호출·반환·cache 의 경계와 질의 횟수를 검사한다.
  token 의 뜻과 한계는 [입력 구조](macos-input.md#client-호출-단계의-관측)에 둔다. commit 정책·range·한글 엔진은 바꾸지 않았다.
- `swift build` 와 Debug·Release 전체 test 통과: 각각 164개(HangulCore 18, InputSession 129, Homi 14, Install 3).
  11:55 KST 에 자체 인증서로 서명·검증·설치했다(CDHash `46e0de87a668649237dff2deeb85a593392ae360`).
  native probe 는 처음 ABC 상태의 준비 단계에서 `BLOCKED` 였다. 12:33 KST 에 실제 `가` 입력·marked text 와 homi 선택은 확인했다.
  그 뒤 준비 글자를 비우는 단계에서 진행이 멈추고 probe 가 SIGSEGV 로 종료됐다. crash stack 은 main thread 의 `AppDelegate.activeChanged` executor 검사에 있다
  (`probe-2026-10-09-123318.ips`). 일반적인 actor isolation 불일치 trap 과는 다르며, stack 에 clear·injection 은 없다. 원인은 미확정이다.
  같은 probe binary(UUID `D29CB4B9-F65F-3092-A8C2-8DF3E49D8665`)의 일반 창에서는 주인이 긴 입력을 정상으로 확인했다.
  실제 insert·mark 의 관측 연결은 [입력 구조](macos-input.md#client-호출-단계의-관측)에 남겼다. insert/mark 중 callback 의 확정 대상·강제 injection·두 입력칸 이동은 아직 검증하지 못했다.
- input menu 의 비활성·누락과 Chrome 의 다른 source 왕복은 **미해결**이다.

## 2026-10-09 작업 마감

- 유지한 변경: 재진입 경계·source 종료 알림 보완·activate 의 client 질의 제거, Caps Lock timer 수명·mapping 실패 처리,
  후보 창의 controller·조합 세대 확인, 완성된 bundle 의 atomic 설치. startup 의 `@main` 전환은 app 을 test target 에서 참조하기 위한 구조 변경이다.
- 최종 rollback 은 09:54 KST 에 자체 인증서 `homi code signing` 으로 서명·검증·설치했다.
  보류한 Chromium 확정과 `replacementRange` 실험은 철회했다. 한글 엔진의 조합 규칙·input mode 구성·설치 위치는 바꾸지 않았다.
- `swift build` 와 Debug·Release test 통과: 각각 138개(HangulCore 18, InputSession 106, Homi 11, Install 3).
  재진입·owner 해제·HID 실패 주입·directory 교환의 검증이다. 후보 창의 실제 표시·모든 app 의 호환성을 증명하지 않는다.
- native probe 자동 검사는 합성 수식키로 한글 모드에 들어가지 못해 `BLOCKED` 였다. 도구의 system keyboard event 전송 권한도 없었다.
  자기 창의 `--check-manual` 경로는 준비했지만 끝까지 `PASS` 를 확인하지 않았다.
- Chrome source 전환·input menu 의 비활성/누락은 **미해결**이다. 당시 rollback 뒤 실제 입력칸 이동의 복구는 주인 확인이 없었다.
  다음 작업의 시작점은 [Chrome 원장](apps/chrome.md#다음-작업)과 [비활성 관측](macos-input.md#input-menu-의-비활성누락-2026-10-09-미해결)에 둔다.

## homi 의 결함

### 정상 Caps tap 을 기존 판정이 거부한다 (2026-10-29)

- **증상**: Caps Lock 단독 시험은 정상이지만 평소 입력을 섞으면 한/영 전환이 빠진다. keyboard 문제를 전제하지 않고 관찰했다.
- **확인한 결함**: `4326e70`은 event 의 timestamp 와 처리 시점의 live counter 를 섞어 tap 을 판정한다.
  물리 release 뒤에 생긴 활동도 release 를 늦게 처리하면 중간 입력으로 오인할 수 있다. 순수 반례는 [code review](stability-review.md#caps-lock-전환-code-review-2026-10-29)에 있다.
- **실제 증거**: 같은 IMK callback 에서 기존 판정과 새 후보를 비교했다. [Orca 29쌍](apps/orca.md#기존-판정과-gesture-후보의-동시-비교-2026-10-29-1320-kst) 중
  4개의 관찰상 단독 tap 을 기존 코드만 거부했다. 어떤 event 가 live counter 를 바꾸었는지는 별도로 남으며 OS update 와의 인과관계도 미확정이다.
- **교정**: 별도 관찰 thread 가 물리 누름·뗌 사이의 활동과 gesture 번호만 기억한다. IMK 에서 유일하게 연결한 gesture 의 snapshot 으로 판단하고
  mode 변경은 계속 IMK 안에서 동기적으로 처리한다. 중복 callback 은 같은 press 를 재사용하고 release 는 한 번만 적용한다.
  권한 부재·모호한 press 에서는 기존 counter 경로를 유지한다. 그 경로의 시간차 한계까지 해결한 것은 아니다.
- **함께 막은 경계**: 짧게 뗀 key 의 늦은 release 가 hold 로 오인되지 않도록 실제 눌림·같은 press·0.5초 경과를 함께 확인한다.
  좌우 modifier 를 구분한다. keyDown 뒤 중복 press 는 다시 arm 하지 않으며, 입력칸 종료로 release 가 안 와도 복귀 후 첫 새 tap 을 막지 않는다.
  마지막 경계는 실패하는 regression 을 먼저 확인했다. timestamp 검색과 metadata 식별 실험은 제품 코드에서 제거했다.
- **검증 범위**: 비교 진단은 새 action 을 실행하지 않았다. 실제 적용 뒤의 입력·hold·focus 이동은 주인 시험으로 확인한다. push 는 그 뒤다.
- **설치**: `swift build`, Debug·Release 전체 201개 test 통과(HangulCore 18, InputSession 149, Homi 31, Install 3).
  13:32 KST 에 설치했고 13:33 에 process 시작·gesture 관찰 준비를 확인했다. 자체 인증서 `homi code signing`,
  CDHash `686f2190b15963148e871777aee4a950064266f7`. 이 설치본은 비교 진단이 아니라 새 판정을 실제 mode 변경에 적용한다.
  일반 조합·Windows App mapping·Telegram 첫 key 의 별도 문제는 수정하지 않았다.
- **사용 확인**: [13:35 시험](apps/orca.md#교정본의-실제-사용-2026-10-29-1335-kst)에서 짧은 전환 34회가 모두 mode 변경으로 이어졌고,
  주인이 누락 개선을 확인했다. 다만 긴 누름 4회는 release 에서 대문자 고정을 처리했다. 이 결과를 hold timer 성공으로 확대하지 않는다.
  remap 된 오른쪽 Control 의 `keyState(.hidSystemState, key: 62)` 를 추가 veto 로 쓰던 hold 경계를 제거하고,
  이미 연결한 같은 press 의 관찰 상태로 판단한다. 직접 조회와 관찰의 차이를 함께 기록해 확인한다.
  이 보완본도 `swift build`, Debug·Release 201개 test 를 통과했다. 13:45 에 시작된 설치본의 CDHash 는
  `cd0baf2767e62f15aceca5a9ad877522ff270b1b`이며 자체 인증서 서명·gesture 관찰 준비를 확인했다.
  13:48 에 긴 누름 4회 모두 release 전에 대문자 고정을 처리했고 release 에서는 다시 처리하지 않았다. 주인도 정상 동작을 확인했다.
  직접 조회는 네 번 모두 `false`, 관찰된 눌림은 `true`였다. [API 관측의 범위](macos-input.md#quartz-와-imk-사이-modifier-event-의-연결-2026-10-29)를 따른다.
  이번 재현 시험의 통과를 모든 app·관찰 불가 환경·일상 사용 기간의 무결함으로 확대하지 않는다.

### event snapshot 실험본이 Caps Lock 전환을 전부 거부한다 (2026-10-29, rollback)

- **증상**: live counter 의 시간차를 교정한 실험본 설치 후 주인이 Caps Lock 전환이 전혀 되지 않는다고 보고했다.
  12:25–12:26 의 실제 IMK log 에 press·release 가 도착했지만 모두 `evidence: missing, action: none` 이었다.
- **확인한 결함**: snapshot 을 찾지 못하면 전환하지 않는 경로를 넣었으나, 실제 IMK 와 Quartz event 의 연결을 설치 전에 검증하지 못했다.
  생성한 CGEvent → NSEvent 의 timestamp test 는 실제 IMK bridge 의 표현을 검증하지 않는다.
  후속 진단에서 [timestamp 불일치·중복 callback·metadata 미보존](macos-input.md#quartz-와-imk-사이-modifier-event-의-연결-2026-10-29)을 확인했다.
- **검증의 한계**: Debug·Release 191개 test 는 모두 통과했다. 순수 판정·합성 event adapter·atomic store 의 통과를 실제 IMK 연결의 증거로 확대했다.
- **대응**: 12:26 에 기존 서명본(CDHash `de243ec81f0f85b0d84c6520192e6aa068b62cfa`)으로 복구했고 주인이 전환 회복을 확인했다.
  원래의 간헐 누락은 여전히 보고됐다. 당시 working tree 의 timestamp snapshot 교정은 실험 코드로 두고 재설치하지 않았다.
  기존 `4326e70` 판정을 유지하고 수식키의 시각·방향만 비교하는 별도 진단본으로 실제 연결부터 확인한다. push 하지 않았다.
  12:35 에 이 진단본을 설치했다. 원본 controller 의 `Activity.now()` 를 먼저 읽고 같은 값으로 판정하며,
  관찰 기록은 비교 log 에만 쓴다(Release 기존 178개 test 통과). 진단 source 위치는 `build/modifier-diagnostic-path.txt` 에 있다.
  13:15 에 gesture 연결을 **비교만 하는** 다음 진단본이 시작됐다. 실제 전환은 `4326e70`의 `ModifierKeys`·`ModifierTap`·adapter·timer 를
  이름만 구분해 유지한다. 새 코드는 전환·대문자 고정을 실행하지 않고 제안 결과만 기록한다. metadata 를 쓰는 실험도 제거했다.
  후보 코드의 Debug·Release 199개 및 별도 진단본의 Release 199개 test 가 통과했다. 실제 IMK 비교는 별도 검증이며 아직 통과로 세지 않는다.
  진단 source 위치는 `build/modifier-shadow-path.txt` 에 있다. 이 분리 설치본을 working tree 전체와 같다고 취급하지 않는다.
  자체 인증서 `homi code signing`, CDHash `c88f80e2defabf06d07a189380ce1159eea91b99`. 시작 log 의
  `legacy decisions, gesture comparison only`와 관찰기 준비를 확인했다. 이후 [13:20 비교](apps/orca.md#기존-판정과-gesture-후보의-동시-비교-2026-10-29-1320-kst)에서 실제 연결을 확인했다.

### Mac LANG1 을 Windows 전용 한/영 전달로 취급한다 (2026-10-10, 미해결)

- **증상**: Windows App 전달 옵션을 켜니 Caps Lock 대문자 고정은 사라졌지만 한/영 전환도 안 됐다 (주인).
- **원인**: Apple 의 LANG1 정의만으로 원격 Windows 의 전용 한/영 key 와 동등한 전달 경로를 확보했다고 볼 수 없었다.
  Windows App 의 변환표와 platform 표의 불일치는 [원장](apps/windows-app.md#주인-시험과-target-재검토-2026-10-10)에 있다.
  실제 원격 수신 key 는 미관측이므로 전환 실패의 전체 원인은 아직 확정하지 않는다.
- **증거**: 주인 시험, 설치된 Windows App 11.4.3 의 static 변환표, Chromium 의 platform key 표 대조.
  unit test 는 homi 의 target 선택·mapping 복원을 검사할 뿐 RDP 이후의 key 의미를 증명하지 않았다.
- **대응**: 성공 여부를 전환 실패로 갱신하고 실제로 통과하는 전환 key 를 먼저 확인한다. Windows 설정 오류로 돌리거나
  다른 target 으로 바꾼 시험본을 근거 없이 설치하지 않는다. 이어진 주인 요청으로 [목적지 선택](apps/windows-app.md#목적지-선택-2026-10-10)을 준비했다.
  오른쪽 Alt 선택은 주인 환경에서 정상 확인했다 ([결과와 범위](apps/windows-app.md#목적지-선택-2026-10-10)). 전용 한/영 key 전달 실패는 남아 있다.

### 재활성화가 mode 를 reset 하고 실제 client 의 시작 규칙을 놓친다 (2026-10-09)

- **증상**: `startsInEnglish` app 의 mark 중 deactivate → activate 를 주입하면 조합은 남고 mode 만 영문이 되어,
  다음 모음이 조합에 붙지 않고 통과했다. activate 의 fallback 과 실제 client 가 다르면 다른 app 의 기억을 reset 하고 실제 시작 규칙은 놓쳤다.
  주인 사용 중의 발생·빈도를 확인한 결함은 아니다.
- **원인**: `SessionDriver` 는 같은 event 의 재활성화를 이어 갔지만 glue 는 모든 activate 에 `ModeMemory.activate` 를 실행했다.
  client ID 를 첫 event 에서 알아낸 뒤 그 시작 intent 를 적용할 경계가 없었다.
- **증거**: 기존 glue 를 재현한 `ActivationTests` 의 첫 두 test 가 수정 전에 실패하고 수정 뒤 통과했다.
  별도 검토에서 fallback A → B → 실제 ID C 의 mode 이동도 잘못된 slot 을 쓰는 반례를 발견해 먼저 실패시킨 뒤 고쳤다.
  실제 IMK 의 재진입 여부는 순수 test 와 구분해 확인한다.
- **대응**: `ModeActivation` 은 시작 intent 와 ID 보정만 맡고 mode 는 `ModeMemory` 하나에 둔다. 실제 ID 또는 그 cache 로
  새 시작의 규칙을 한 번 적용한다. 입력 event 안의 재활성화는 mode·layout 도 이어 가며, 명시적인 commit·종료 flush 는 새 시작과 구분한다.
  activate 의 client 질의는 되살리지 않고 첫 key 중 layout 교정도 넣지 않았다. 늦게 ID 를 얻으면 진행 중 조합·사용자가 고른 mode 를 보존한다.
- **제한**: ID 를 모르고 입력을 시작한 경우 실제 app 의 시작 규칙을 소급해 보장할 수 없다. 같은 controller 의 ID cache 가 정확하다는 전제도 남는다.
  menu bar 표시는 owner·app·현재 mode·pass-through 를 다시 확인하지만 ModeHUD·후보 revision 의 별도 안건까지 해결한 것은 아니다.

### 보류한 Chromium 확정이 다음 입력칸에 들어간다 (2026-10-09)

- **증상**: source 전환 교정본에서 조합 중인 `글` 을 둔 채 다른 입력칸을 click 하고 `한` 을 치면 새 칸에 `글한` 이 들어갔다.
- **원인**: `commitComposition` 에서 Session 을 남기고 다음 event 의 `markedRange` 답으로 확정했다.
  proxy 하나를 여러 DOM 입력칸이 공유하며, 그 답은 이전 칸의 mark 가 남았다는 증거가 아니었다.
- **증거**: 실제 Chrome lifecycle·DOM 순서와 주인 관측은 [Chrome 원장](apps/chrome.md)에 있다.
  같은 proxy 의 focus 를 바꾸는 regression 도 수정 전에 Session 잔류·`글한` 으로 실패했다.
- **대응**: 다음 event 에서 확정하는 경로를 제거하고 기존 Chromium 우회로 복귀했다.
  client 가 확정한 Session 은 callback 반환 전에 끝낸다. key 처리 중의 재진입만 같은 event 끝에서 처리한다.
  source 전환의 기존 실패는 남는다 — rollback 을 그 문제의 해결로 세지 않는다.

### IMK 현재 selection 의 range 계약이 구현과 다르다 (2026-10-09, 교정 보류)

- **증상·원인**: `insertText` 의 `replacementRange` 를 `{NSNotFound, 0}` 으로 보냈다.
  IMK 의 현재 selection 지정은 `{NSNotFound, NSNotFound}` 다 — `setMarkedText` 의 위치만 지정하는 설명과 혼동했다.
- **증거**: macOS 27 SDK `IMKInputSession.h`, 실제 `Client.apply` 의 proxy 인자를 검사한 `ClientTests` 실패.
- **실험·현재 처리**: 길이도 `NSNotFound` 로 바꿔 설치했지만 Chrome 의 대체·입력칸 누출은 계속됐고 주인은 더 나쁘다고 보고했다.
  인과관계는 가르지 못했다. 입력칸 이동의 실패를 먼저 제거하면서 range 도 기존 `{NSNotFound, 0}` 으로 되돌렸다.
  SDK 계약과 실제 IMK 전달의 차이는 미해결이며, proxy 인자 test 만으로 app 동작을 증명할 수 없다.
- **2026-11-01 단독 재검증**: 다른 처리를 유지하고 insert length만 바꾼 [Mail 대조 결과와 원복](apps/mail.md#insert-range-단독-대조-2026-11-01-원복)을 남겼다.
  계약 차이의 영향과 원래 Chrome 실패의 원인은 여전히 구분해서 검증한다.

### Chrome 에서 ABC 를 거쳐 돌아오면 조합하던 글자를 덮어쓴다 (2026-10-09, 미해결)

- **증상**: 주인 — 조합 중 input menu 를 mouse 로 ABC → homi 전환하고 바로 `한글` 을 치면 이전 글자가 대체됐다.
  mouse 로 입력 위치를 옮기는 경로는 정상이었다. ⌃Space 전환은 별도 확인하지 않았다.
- **기존 처리의 결함**: `commitComposition` 때 TIS 가 아직 homi 라는 이유로 client 가 이미 확정했다고 판단해 Session 만 비웠다.
  source 종료 알림이 와도 이미 비었으므로 client 에 남은 mark 를 확정할 수 없었다.
- **증거**: Chrome 154.0.8037.98·macOS 27.0.1 의 lifecycle log — 07:51:23.347 commit 의 선택은 homi,
  07:51:23.357 source 알림에서는 ABC. 이미 ABC 인 commit 도 관측됐다.
- **실패한 대응**: callback 뒤의 다음 event·종료 경계에서 Cocoa mark cache 를 확인했다.
  실제 입력칸 이동에서는 보류한 글자가 새 칸에 들어가 이 처리를 제거했다(위의 결함).
  현재는 기존 TIS 기반 우회로 돌아왔으며 source 전환의 구분은 불완전하다. 실제 관측은 [Chrome 원장](apps/chrome.md)에 둔다.
- **test 의 한계**: 초기 fake client 는 insert 가 곧바로 문서와 mark 에 반영된다고 가정해 실제 실패를 놓쳤다.
  현재 `explicitSourceCommitBeforeSourceNotification` 은 명시적 확정·source 알림·deactivate 의 중복 방지만 검사한다.
  TIS 로 종료 원인을 가리는 것과 IMK 호출이 renderer 에 전달되는 것은 검증하지 않는다.

### client 호출의 재진입으로 abort 하거나 mark 가 다시 남는다 (2026-10-09)

- **증상**: 한자 질의 중 commit 이 끼면 process 가 abort 했다. `한` 다음 `ㄱ` 을 처리하는 `insert → mark` 중 deactivate 가 끼면,
  Session 은 비었는데 client 에 `ㄱ` 의 mark 가 남았다.
- **원인**: mutating `Session.handle` 이 client 질의를 실행하는 동안 다시 `Session.commit` 에 접근했다.
  상태 변경 뒤 목록을 반영해도, 목록 중간에 lifecycle 이 들어오는 것은 막지 못했다.
- **증거**: lifecycle 을 주입한 `ReentrancyTests` — 수정 전 mark 불일치와 Swift exclusive access abort, Debug·Release 에서 확인.
  실제 macOS 관측의 근거는 [입력 구조](macos-input.md#client-호출은-imk-lifecycle-을-재진입시킬-수-있다)에 있다.
- **대응**: `SessionDriver` 에서 질의부터 client 반영까지 감싸고 재진입한 종료를 마지막에 처리한다.
  deactivate 누락은 source 알림으로 보완한다. 지연된 후보 표시는 끝난 조합이나 다른 controller 의 창을 건드리지 않는다.
  client 가 이미 확정한 callback 은 뒤의 deactivate·source 종료가 다시 넣지 않도록 같은 경계에서 합친다.
  deactivate·source 알림 두 regression 으로 중복 방지를 확인한다.
  실제 Chrome 의 source 전환은 [Chrome 원장](apps/chrome.md)에 별도로 검증한다 — 주입 test 만으로 app 호환성을 확정하지 않는다.

### Caps Lock timer 가 controller 를 붙잡는다 (2026-10-09)

- **증상**: timer 를 취소하거나 실행을 마친 뒤에도 owner 가 해제되지 않았다.
- **원인**: controller → `DispatchWorkItem` → controller 의 strong reference 순환.
- **증거**: `HoldTimerTests` 의 weak owner 검사 — 기존 구조는 해제 실패, 수정 뒤 취소·대기·완료 경로 모두 해제.
- **대응**: timer 는 owner 를 weak 로 들고, 취소·실행 때 작업을 비운다. 이것이 IMK 내부나 system 의 모든 누수를 해결한다는 뜻은 아니다.

### Caps Lock mapping 실패를 성공으로 기억하고 다른 mapping 을 지운다 (2026-10-09)

- **증상**: HID 쓰기가 실패해도 다음 알림에서 재시도하지 않았다. homi 를 떠날 때 다른 도구의 Caps Lock mapping 도 사라질 수 있었다.
- **원인**: setter 결과를 무시하고 적용 상태를 cache 했다. 해제 때 source 가 Caps Lock 인 항목을 모두 지웠다.
- **증거**: 실제 keyboard 를 바꾸지 않는 `CapsLockMappingTests` — setter 실패·다른 도구의 변경·wake 를 주입.
- **대응**: 성공만 cache 하고, homi 의 Caps Lock → 오른쪽 Control 항목만 해제한다. 덮기 전 mapping 은 복원하며 다른 도구가 새로 바꾼 값은 보존한다.
  source·destination 이 homi 와 정확히 같은 항목은 소유자를 구분할 수 없다 — 모든 도구와의 동시 제어를 보장한 것은 아니다.

### 설치 실패 때 입력기가 없는 구간이 생긴다 (2026-10-09)

- **증상**: 기존 app 을 지운 뒤 복사에 실패하면 설치 위치에 homi 가 없다. 복사 중에도 불완전한 app 이 노출될 수 있었다.
- **원인**: process 종료 → 설치본 삭제 → 복사 순서였다. 완성된 bundle 을 교환하지 않았다.
- **증거**: 설치 script 검토, `AtomicInstallTests` 의 실패·첫 설치·교환 검사. 수정한 script 로 서명·설치 성공.
- **대응**: 같은 volume 에서 조립·서명·검증한 뒤 `renamex_np(RENAME_SWAP)` 으로 교환하고 process 를 종료한다.
  지속적인 `build/homi.app` 사본도 새로 만들지 않는다. 과거 사본이 등록돼 있었다는 것만으로 비활성의 원인이라고 단정하지 않는다.

### Remote Desktop 에서 원격에 한글이 가지 않는다 (2026-09-26, M7 중)
- **증상**: homi 로 한/영을 바꿔도 원격 입력칸에는 영문만 들어갔다. Apple 입력기로는 됐다 (주인).
- **원인**: 화면 공유는 입력기의 글자를 받지 않고, key 를 이 Mac 의 keyboard layout 으로 글자로 바꿔 보낸다. homi 아래 layout 은 늘 ABC 였다.
- **증거**: framework 에 입력기의 글자를 받는 method 가 없다(symbol). keysym 을 layout 으로 만든다(disassemble). Remote Desktop log 의 `KeyLayoutData size` 와
  주인의 ⌃Space 관측 — 이 Mac 만 바뀌고 원격은 그대로인데 한/영이 됐다.
  처음 세운 "입력 소스 ID 동기화 덕" 이라는 설명은 틀렸다 — 그 동기화는 Remote Desktop 에서 켤 수 없다.
- **대응**: Remote Desktop 에서는 homi 가 모드에 따라 layout 을 바꾼다 (한 → `2SetHangul`, `d226abe`). 원격은 두벌식에 둔다.
- **교훈**: binary 에서 찾은 기능이 UI 에도 있다고 가정하지 않는다. 주인의 관측이 설명과 어긋나면 관측이 맞다 — 다시 판다.

### 설정 창이 보이지 않는다 (2026-09-25, M7)
- **증상**: input menu 의 "설정…" 을 눌러도 창이 보이지 않았다 (주인).
- **원인** 🔶: homi 는 background app 이라 `NSApp.activate()` 가 받아들여지지 않을 수 있고, 그러면 창이 다른 app 의 창 뒤에 뜬다.
- **증거**: 주인 관측. 아래 대응 뒤로 주인이 설정을 바꿔 쓰고 있다.
- **대응**: 활성화와 상관없이 `orderFrontRegardless` 로 맨 앞에, mouse 가 있는 화면 가운데에 띄운다 (`44e27e7`).

### Chromium 에서 조합 중에 click 하면 음절이 두 번 들어간다 (2026-09-25, M6 중)
- **증상**: VS Code 에서 `자`를 조합하던 중 mouse 로 click·선택하면, 그 음절이 누른 자리에 한 번 더 들어갔다 (주인).
- **원인**: Chromium 은 click·blur 때 page 가 조합을 스스로 확정한 뒤 `discardMarkedText` 로 입력기의 `commitComposition` 을 부른다.
  homi 는 그때 조합을 또 `insertText` 했다. 조사에서 알던 함정(AGENTS.md 함정 3)인데 막지 않았었다.
- **증거**: source — `render_widget_host_view_cocoa.mm` `mouseEvent:` → `finishComposingText` → `cancelComposition`.
  homi 기록 — click 때 `commitComposition` 다음에 `insert "자"`.
  첫 대응("client 에 marked text 가 남았을 때만 넣기")이 통하지 않은 것도 기록으로 알았다: 입력기를 부르는 동안 Chromium 은 아직 "있다" 고 답했다.
- **대응**: Chromium 계열 app(bundle 안의 `… Helper (Renderer).app`)의 `commitComposition` 은 homi 가 선택된 동안 넣지 않는다 (`7e4c1fd`).
- **교훈**: app 이 부르는 IMK 호출의 뜻은 app 마다 다르다 — "조합을 끝내 달라" 일 수도, "이미 끝냈다" 일 수도 있다. 가설은 기록으로 확인한다.

### 확정한 단어를 한자로 바꾸면 app 마다 틀어진다 (2026-09-25, M6)
- **증상**: `나는한자` + ⌥↩ 가 TextEdit·Telegram 에서는 맞았다. VS Code·Orca 는 `나는한자漢字`, IntelliJ 는 단어가 사라지고 한자도 없었다 (주인).
- **원인**: 확정한 글자를 marked text 로 되돌리려면 `replacementRange` 를 줘야 하는데, 이 교체를 app 마다 다르게 다룬다.
  IntelliJ editor 는 범위를 무시하고, VS Code 같은 JS editor 는 자기가 모르는 범위에서 시작한 조합을 커서 자리의 새 입력으로 다룬다 🔶.
- **증거**: 주인 관측(app 별 표는 docs/macos-input.md). source — IntelliJ `IdeEventQueue.kt` 는 JBR 의 선택 요청을 speed search 에만 쓴다.
  client 가 알리는 `validAttributesForMarkedText` 가 된 곳(NSTextView)과 안 된 곳(Chromium·JBR)을 가른다.
- **대응**: 방금 친 단어는 NSTextView 수준을 알리는 client(교체 범위 + `NSTextAlternatives`)에서만 바꾼다. terminal·Office 는 app 규칙으로 뺀다.
  고르는 key 는 늘 marked text 가 있는 채로 오게 한다 — 선택 영역도 ⌥↩ 때 marked text 로 만든다 (`c884edd`).
- **교훈**: 결정 5(확정한 글자를 고쳐 쓰지 않는다)의 이유가 실제로 드러났다. 예외는 client 가 스스로 밝힌 능력으로만 연다.

### menu bar 표시가 생기지 않는다 (2026-09-25, M4)
- **증상**: homi 를 골라도 menu bar 에 한/A 가 나타나지 않았다 (주인).
- **원인**: `NSStatusItem` 을 앱 객체(`NSApplication.shared`)보다 먼저 만들었다 — 오류 없이 아무것도 생기지 않는다.
- **증거**: homi process 가 창을 하나도 갖지 않았다 (`CGWindowListCopyWindowInfo`).
- **대응**: `main.swift` 에서 앱 객체를 먼저 만든다 (`b9e220a`).

### 대문자 고정이 뗄 때 켜진다 (2026-09-25, M4)
- **증상**: Caps Lock 을 길게 눌러도 macOS 와 달리 떼야 대문자 고정이 켜졌다 (주인).
- **원인**: 길게 누름을 뗄 때 판정했다.
- **증거**: 주인 관측.
- **대응**: 0.5초가 되는 순간 timer 로 켠다 (`ModifierTap.holdReached`, `b9e220a`).

### 대문자 고정 표시가 둘 뜬다 (2026-09-25, M4)
- **증상**: 대문자 고정을 바꿀 때 homi 의 ⇪ 말풍선과 macOS 자신의 대문자 고정 표시가 함께 떴다 (주인).
- **원인**: homi 가 IOKit 으로 lock 상태를 바꾸면 macOS 가 자기 표시를 띄운다. homi 가 따로 그릴 까닭이 없었다.
- **증거**: 주인 관측.
- **대응**: homi 의 대문자 고정 표시를 없애고 macOS 에 맡긴다 (`b9e220a`).

### 다시 보낸 Enter 가 Telegram 에 닿지 않는다 (2026-09-25, M4)
- **증상**: 조합 중 Enter 를 먹고 다시 보냈더니 Telegram 에서 "틱" 소리만 나고 Enter 가 사라졌다 (주인).
- **원인** 🔶: 원래 event 의 복사본(`NSEvent.cgEvent.copy()`)을 key 처리 도중에 보냈다. 복사본에 딸린 창·시각 정보 때문인지 보낸 시점 때문인지는 가르지 않았다.
- **증거**: homi 기록으로 다시 보낸 것은 확인했다. Telegram 의 전송 조건(`flags == 0` + 입력칸에 글자)은 맞았다 (source) → event 가 입력칸에 닿지 않았다.
- **대응**: 새 event(`CGEvent(keyboardEventSource:virtualKey:keyDown:)`)를 원래 key 처리가 끝난 뒤 HID 경로로 보낸다 (`c08572b`).

### Telegram 에서 조합 중 Enter 가 전송이 아니라 줄바꿈이 된다 (2026-09-25, M4 — Apple 입력기 때부터)
- **증상**: 한글을 조합하다 Enter 를 누르면 전송되지 않고 줄이 바뀌었다 (주인).
- **원인**: Telegram 은 marked text 가 없을 때만 Enter 로 보낸다 — 조합 중이면 입력기에 넘기고, 입력기가 확정한 뒤 줄바꿈이 된다.
- **증거**: source — TelegramSwift `ChatInputTextView.keyDown`.
- **대응**: 조합 중 Enter 는 확정하고 먹은 뒤 다시 보낸다 (`AppRules` 의 `resendWhileComposing`, `c08572b`).

### terminal 에서 조합 중 ESC·Enter 가 사라진다 (2026-09-25, M4 — Apple 입력기 때부터)
- **증상**: vim 에서 한글을 치다 ESC 를 두 번 눌러야 했다.
- **원인**: Ghostty·iTerm2 는 조합 중에 온 key 를 음절 확정에만 쓰고 key 자체는 버린다.
- **증거**: source — Ghostty `SurfaceView_AppKit.keyDown`, iTerm2 `iTermKeyboardHandler.m`. 조사(gt#1663, gureum#1).
- **대응**: 조합 중 Enter·ESC·Tab 은 확정하고 먹은 뒤 다시 보낸다 (`c08572b`). 주인 확인 — vim 의 ESC 한 번.

### 전환 key 가 terminal 에 새어 나간다 (2026-09-25, M3→M4)
- **증상**: Caps Lock 을 F18 로 받았을 때 Ghostty 에 F18 의 문자(U+F715)가, Shift+Space 로 전환하면 space 가 들어갔다 (주인).
- **원인**: Ghostty·iTerm2 는 입력기의 YES(먹었다)를 보지 않는다. 조합도 글자도 없이 먹은 key 는 스스로 보낸다.
  marked text 를 세웠다 지우는 신호(macSKK 방식)도 통하지 않았다.
- **증거**: source — Ghostty `keyDown`(markedTextBefore·insertText·layout 변화 세 조건), iTerm2 `shouldPassPostCocoaEventToDelegate`.
- **대응**: 전환 key 는 글자를 만들지 않는 수식키로 — Caps Lock 은 homi 가 선택된 동안 오른쪽 Control 로 remap, Shift+Space 전환은 없앴다 (주인 결정, `c08572b`). Shift+Space 는 M7 에서 알고 고르는 선택지로 되살렸다.
- **교훈**: "입력기가 key 를 먹었다" 의 판정은 app 이 한다 (docs/macos-input.md 의 표).

### system 이 homi 를 밀어낸다 (2026-09-25, M0·M4)
- **증상**: homi 를 고른 채 다른 창에 갔다 오면 ABC 로 돌아가 있었다. menu bar 표시가 켜졌다 꺼졌다 했다.
- **원인**: "문서의 입력 소스로 자동 전환" 이 문서마다 input source 를 되살린다.
- **증거**: probe — homi 를 고른 채 돌아오자 system 이 ABC 를 되살렸다. `SourceWatcher` 의 선택 알림이 오락가락했다.
- **대응**: 주인이 그 설정을 껐다 (`TextInputGlobalPropertyPerContextInput = 0`, `633c572`). app 별 한/영은 homi 가 기억한다.

## 원인이 아직 확정되지 않은 관측

- **VS Code 에서 가끔, click 한 자리에 조합 중이던 음절이 한 번 더** (`자한자`) — 해당 homi 기록에 insert 가 없다.
  Chromium 의 타이밍으로 추정했지만, 지연된 lifecycle·mark 반영까지 배제한 증거는 아니다. homi 의 결함이 아니라고 확정하지 않는다.

## homi 의 결함이 아니었던 것

같은 증상을 다시 보면 먼저 여기를 본다.

- **IntelliJ 에서 선택 영역을 한자로 바꾸면 글자가 사라진다** — IdeaVim 은 mouse 선택을 Visual mode 로 받고, 조합을 시작하며 선택이 지워지면 Visual 을 나온다.
  Insert 로 돌아가지 않으면 고른 한자는 Normal mode 명령으로 읽혀 버려진다 (source: IdeaVim `IdeaSelectionControl` — 주인 관측과 맞다 🔶). 조합 중인 글자는 된다.
- **Word 에서 선택만 있을 때 ⌥↩ 가 무시된다** — homi 기록에 그 key 가 없다. marked text 가 없으면 Word 가 key 를 먼저 가져가는 듯하다 🔶.
- **homi 가 갑자기 ABC 로 바뀌어 있고 ⌃Space HUD·input menu 에 보이지 않는다** (주인은 Caps Lock 이 대문자 고정이 되는 것으로 알아챈다) —
  어느 process 가 켠 Secure Event Input(보안 입력)이 살아 있는 동안 TSM 이 문서 활성화마다 homi 대신 ABC 를 고른다. 꺼진 뒤 다음 문서 활성화에서 돌아온다.
  homi 의 등록·enabled·process 는 그대로다. [기전과 실험](macos-input.md#보안-입력이-켜진-동안-문서-활성화는-homi-대신-abc-를-고른다-2026-11-05-확인) ✅ (2026-11-05).
  켠 쪽은 주인의 다른 agent 가 돌리는 Playwright 의 headless Chromium 이었다 — 로그인 test 가 비밀번호 칸을 잡을 때마다 session 전역으로 켜진다
  ([대조](macos-input.md#켠-process-는-다른-agent-의-playwright-headless-chromium-2026-11-05-확인) ✅; 12:37–14:28 에는 poller 가 켜진 순간의 계보까지 직접 적었다 — T3 Code 안의 codex 가 돌리는 `npm run test:web`). 같은 날 Safari 의 비밀번호 칸이 켠 4번도 있었다 — 모든 켜짐이 Playwright 는 아니다.
  IORegistry 의 pid 는 켠 process 가 아니라 앞 app 이라 Orca·Telegram·KakaoTalk 을 의심하게 만든다 —
  켜진 구간과 조용한 구간에 살아 있는 process 의 log 를 대조해야 보인다. 켜짐 자체는 그 agent 의 test 를 손봐야 준다.
  **2026-11-13 정정**: 11-05 에는 대응을 homi 밖으로만 보았다. homi 만 밀려나는 까닭은 [설치 위치](macos-input.md#보안-입력-문서의-secure-source-와-입력기의-설치-위치-2026-11-13-확인)다 —
  보안 입력 문서는 `/System`·`/Library/Input Methods` 의 입력기만 쓰고 homi 는 `~/Library` 에 있다. 이 항목은 "결함이 아니었던 것"이 아니다. 2026-11-15 에 옮겼고 11-17 에 주인이 확인했다 — [맨 위의 교훈](#보안-입력이-켜지면-homi-가-abc-로-밀려난다-2026-11-17-확인)으로 옮겨 적었다.
  돌아오는 길: 그 app 에서 ⌃Space·🌐 로 되돌리려 하지 말고 input menu 에서 homi 를 고르거나 다른 app 으로 옮긴다 — 강제된 문서에서의 key 전환 시도는 듣지 않았고 그 뒤의 다른 app 활성화도 ABC 로 갔다 (15:50·18:28·18:47). 고정된 뒤에는 app 이동으로 안 돌아온다 — input menu, 또는 강제되지 않은 문서에서의 key 전환(18:48 Orca)으로 돌아온다.
  고정은 homi 를 깨우지 않고 ABC 로 간 강제(비밀번호 칸·다시 활성화되지 않은 문서, 18:44·18:27)와 tap 뒤(15:50)에서 났고, homi 를 깨웠다 재운 보통의 강제 17번은 저절로 돌아왔다 🔶
  ([15:50 🔶](macos-input.md#강제된-문서에서-key-전환을-시도한-뒤에는-다른-app-의-활성화도-abc-였다-2026-11-05-1550-🔶)).

## 개발 도구에서

- **TIS 를 병렬 test 에서 부르면 process 가 abort 한다** (signal 6) — TIS 는 main thread 에서만. test 에 `@MainActor` (M1).
- **bundle 없이 띄운 창은 앞으로 나오지 않는다** — probe 를 `.app` 으로 조립해 `open` 한다 (M0).
- **app 을 죽이자마자 `open` 하면 LaunchServices 가 -600** — 죽어가는 process 에 붙으려 한다. 종료를 기다린다 (`scripts/probe.sh`).
- **probe 가 무한 재귀했다** — text input context 는 만들어질 때 client 에게 `validAttributesForMarkedText` 를 묻는데, probe 가 그 질문을 기록하며
  context 를 다시 찾았다(`lazy`). 만들어지기 전에는 nil 로 두어 끊었다.
- **Swift Testing 의 `#expect(...)` 안에서는 mutating method 를 부를 수 없다** — 결과를 변수에 먼저 받는다 (세 번 되풀이).
