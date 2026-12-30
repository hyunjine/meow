# Meow 아이폰 앱

맥 앱과 로직(`MeowKit`)을 함께 쓰는 SwiftUI 앱이다. iOS 26 이상.
App Store · TestFlight 없이 **Xcode 로 직접 빌드해 내 아이폰에 설치**하는 것만 지원한다.

## 구성

| 위치 | 내용 |
| --- | --- |
| `MeowKit/` | 화면 없는 로직 패키지 (GitHub · Microsoft · 주간 보고 · 구내 식당 · 실시간). 테스트도 여기 있다 |
| `App/Shared/` | 맥 · 아이폰이 함께 쓰는 화면 |
| `App/iOS/` · `App/macOS/` | 플랫폼별 앱 진입점과 화면 |
| `project.yml` | Xcode 프로젝트 생성 스펙(XcodeGen). 고치거나 파일을 더하면 `xcodegen generate` |
| `scripts/make-ios-icon.swift` | 맥 아이콘으로 iOS 아이콘(1024, 불투명) 생성 |

아이폰은 사이드바 대신 하단 탭 바(GitHub · 주간 보고 · 출근 · 구내 식당)를 쓰고, 새로고침은 당겨서 한다.

## 테스트 · 시뮬레이터에서 실행

```bash
(cd MeowKit && swift test)

xcrun simctl list devices available
xcodebuild -project Meow.xcodeproj -scheme Meow-iOS \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -derivedDataPath build/ios build

xcrun simctl boot 'iPhone 17'
open -a Simulator
xcrun simctl install booted build/ios/Build/Products/Debug-iphonesimulator/Meow.app
xcrun simctl launch booted com.aivn.meow
```

개발본(Debug)은 환경변수로 시작 상태를 고를 수 있다. 시뮬레이터는 이름 앞에 `SIMCTL_CHILD_` 를 붙인다.

| 변수 | 값 |
| --- | --- |
| `MEOW_START_SCREEN` | `github` · `weeklyReport` · `attendance` · `cafeteria` (아이폰은 `settings` 도) |
| `MEOW_SAMPLE` | 켜면 계정 없이 예시 데이터로 GitHub · 주간 보고 · 출근 화면을 본다. 스크린샷은 이걸로 찍는다 |
| `MEOW_REALTIME` | 켜야 실시간 구독을 한다 (맥 · 시뮬레이터 개발본은 기본 꺼짐) |
| `MEOW_NOTICE` | 맥: 불러온 항목으로 이 수만큼 시험 알림을 보낸다 |

```bash
SIMCTL_CHILD_MEOW_START_SCREEN=attendance xcrun simctl launch booted com.aivn.meow
```

## 내 아이폰에 설치

1. 아이폰을 USB(또는 같은 Wi-Fi)로 Mac 에 연결하고, 아이폰에서 **이 컴퓨터를 신뢰**를 누른다.
2. 아이폰 **설정 › 개인정보 보호 및 보안 › 개발자 모드**를 켜고 재시동한다 (처음 한 번).
3. Xcode 에서 `Meow.xcodeproj` 를 열고, 위쪽 스킴에서 `Meow-iOS` 를, 실행 대상에서 내 아이폰을 고른다.
4. `Meow-iOS` 타깃 › **Signing & Capabilities** 에서 Team 이 `YCCX589JXZ`(Apple Development: 현진 양)인지 확인한다.
   자동 서명이라 프로비저닝 프로파일은 Xcode 가 만든다. 다른 팀으로 빌드하려면 `project.yml` 의 `DEVELOPMENT_TEAM` 을 바꾸고 `xcodegen generate` 를 실행한다.
5. ▶︎ 로 빌드 · 설치한다.
6. 처음 실행할 때 "신뢰하지 않는 개발자" 가 뜨면 아이폰 **설정 › 일반 › VPN 및 기기 관리**에서
   `Apple Development: 현진 양` 개발자 앱을 **신뢰**한 뒤 다시 실행한다.

무료(개인) 팀으로 서명한 앱은 7일, 유료 Apple Developer Program 팀은 1년 뒤 서명이 만료된다. 만료되면 Xcode 로 다시 설치하면 된다.

## 설정 · 로그인

**설정** 화면에서 GitHub 토큰 · Microsoft 계정 · 실시간 알림(Supabase)을 연결한다. 토큰과 키는 **키체인**에,
조직 이름 · 주소 · 즐겨찾기는 앱 설정(UserDefaults)에 저장한다. 실시간 알림을 연결하지 않으면 전체 조회만 한다.

### GitHub 토큰

- **Classic**: `repo`, `read:org`
- **Fine-grained**: 리소스 소유자 Team-AIVN · 모든 저장소, Pull requests · Contents 읽기/쓰기(머지), Issues · Metadata 읽기,
  조직 권한 Members 읽기. 조직 정책상 조직 관리자 승인이 필요할 수 있다.

### Microsoft 로그인 — Entra 앱에 리디렉션 URI 추가 (한 번, 관리자)

맥은 기본 브라우저와 루프백 서버로, 아이폰은 `ASWebAuthenticationSession`(앱 안 Safari 로그인 창) + Authorization Code + PKCE 로 로그인하고,
리디렉션 URI 로 **`msauth.com.aivn.meow://auth`** 를 쓴다 (Info.plist `CFBundleURLTypes` 에 스킴 등록됨).
이 주소가 Entra 앱 등록에 없으면 로그인 페이지에서 `AADSTS50011 (redirect URI mismatch)` 오류가 난다.

1. <https://entra.microsoft.com> → **App registrations** → 앱 `7e970034-cbcd-4a89-9e40-0a3dc40024db` (Meow) 를 연다.
2. **Authentication** → **Add a platform** 에서 둘 중 하나:
   - **iOS / macOS** → Bundle ID `com.aivn.meow` 입력 → Configure. (`msauth.com.aivn.meow://auth` 가 자동으로 만들어진다)
   - 또는 **Mobile and desktop applications** → Custom redirect URIs 에 `msauth.com.aivn.meow://auth` 입력.
3. **Save**. 같은 화면의 *Allow public client flows* 등 맥이 쓰는 설정(`http://localhost`)은 그대로 둔다.

권한(scope)은 맥과 같다: `User.Read`, `Mail.Read`, `Files.ReadWrite.All`, `offline_access`
(출근 화면의 캘린더 읽기는 맥과 마찬가지로 앱에 동의된 Graph 권한으로 들어온다).

## 맥과 다른 점

- **실적 요약**: Claude CLI 가 없어 PR · 이슈 제목으로 초안을 만든다. 문서 반영은 맥과 같다.
- **Outlook 열기**: Outlook 앱을 열고, 없으면 웹 캘린더를 연다.
- **시스템 알림 · 메뉴 막대 아이콘**: 맥 전용이다.
