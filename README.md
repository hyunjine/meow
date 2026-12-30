<div align="center">
  <img src="docs/images/icon.png" width="96" alt="Meow 아이콘">
  <h1>Meow</h1>
  <p>흩어진 회사 업무를 한 화면에서 챙기는 개인용 대시보드 · macOS & iOS</p>
</div>

![리뷰를 기다리는 PR 목록](docs/images/github.png)

## 왜 만들었나

리뷰 요청은 여러 레포에서 들어와 메일과 알림에 묻히고, 주간 보고를 쓰려면 한 주 동안 머지한 PR 을 다시 찾아야 했어요.
누가 휴가인지, 오늘 점심이 뭔지 보려고 여는 앱도 제각각이었고요.

매일 반복하는 이 확인을 **앱 하나로 끝내려고** 만들었어요.

## 주요 기능

### GitHub — 내가 봐야 할 것만

리뷰 대기 PR · 내 PR · 이슈 · 멘션 · 새 댓글을 모아 보고, 내 PR 은 앱에서 바로 머지해요.
즐겨찾기한 레포에 새 소식이 오면 맥 알림으로 알려 줘요.

![PR 상세와 머지](docs/images/detail.png)

### 주간 보고 — 초안은 앱이

이번 주에 머지한 PR 로 실적과 계획 초안을 만들어요. 고친 뒤 버튼 하나로 팀의 Word 문서에 반영해요.

![주간 보고 초안](docs/images/weekly.png)

### 출근 — 이번 주 누가 없는지

팀 Outlook 캘린더에서 휴가 · 반차 · 출장을 뽑아 요일별로 보여 줘요.

![요일별 부재](docs/images/attendance.png)

### 구내 식당 — 오늘 점심

카카오톡 채널에 올라오는 주간 메뉴표와 그날의 사진을 보여 줘요.

### 아이폰에서도

![아이폰 화면](docs/images/iphone.png)

> 스크린샷의 레포 · 사람 · 일정은 모두 예시예요.

## 실행하기

macOS 26 · iOS 26 이상, Xcode 26 이 필요해요.

```bash
git clone https://github.com/hyunjine/meow.git && cd meow
open Meow.xcodeproj   # Meow-macOS 또는 Meow-iOS 스킴을 골라 실행
```

서명 팀은 본인 것으로 바꿔 주세요. 실행한 뒤 **설정**에서 GitHub 토큰(`repo`, `read:org`)과 조직 이름을 넣으면 돼요.

개인용이라 주간 보고 · 출근 · 구내 식당은 제 회사 환경에 맞춰져 있어요.
계정 없이 둘러보려면 스킴의 환경변수에 `MEOW_SAMPLE=1` 을 넣어 보세요.

## 구성

Swift 6 · SwiftUI. 외부 라이브러리는 쓰지 않아요.

| 위치 | 내용 |
|---|---|
| `MeowKit/` | 화면 없는 로직과 테스트 |
| `App/` | 맥 · 아이폰 화면 |
| `supabase/` | 실시간 알림 서버 (선택) |

더 보기: [배포 방법](docs/RELEASE.md) · [아이폰 설치](docs/IOS.md) · [실시간 알림 설정](supabase/README.md)
