# 펫담 아이폰 앱

공개 사이트의 `pet.html`을 앱 안에서 열고, 산책 거리는 앱이 재서 화면을 꺼도 이어지게 한다. TestFlight로 가족에게 배포한다(옛 이름: 골댕이라떼). 사이트를 고치면 앱에도 바로 반영되고, 앱 코드를 고쳤을 때만 새 빌드를 올린다.

- 번들 ID: `io.github.eric1147.lattewalk` (바꿀 수 없음)
- Xcode 16 이상, iOS 17 이상

## 새 버전 올리기
1. `LatteWalk.xcodeproj`의 `CURRENT_PROJECT_VERSION`을 1 올린다.
2. (명령줄로 서명 없이 archive하면 알림 권한이 빠지므로, 내보내기 전에 권한을 넣어 서명했는지 확인한다.) Xcode에서 Any iOS Device를 고르고 Product > Archive를 실행한다.
3. Distribute App > App Store Connect로 업로드한다.
4. App Store Connect > 펫담 > TestFlight에서 빌드가 `가족` 그룹에 있는지 확인한다.

TestFlight 빌드는 올린 지 90일이 지나면 열리지 않으므로 그 전에 새 빌드를 올린다.

## 알아 둘 점
- 앱에서는 처음에 한 번 다시 로그인해야 한다. Safari·홈 화면 앱에서 진행 중이던 산책은 이어지지 않는다.
- 앱을 위로 밀어 완전히 끄면 측정도 멈춘다. 화면만 끄거나 다른 앱을 쓰는 것은 괜찮다.
- 추억 내려받기와 추억 책(A5 PDF)은 아이폰의 공유 화면으로 저장하거나 인쇄한다.
- 새 사진 알림은 ‘계정 > 알림 받기’에서 켠다. 서버 함수 `latte-push`가 APNs로 보내며, 키는 Supabase 비밀 저장소에만 있다.
- 안드로이드는 이 앱이 아니라 `pet.html#/app`에서 크롬으로 설치한다.

## 휴대폰에서 확인할 것
산책 시작 → 옆면 버튼으로 화면 끄고 10분 이상 걷기 → 다시 켜서 거리·경로 확인 → 일시정지·끝내기 뒤 위치 표시가 사라지는지 확인.

## 검사
`node tests/replay.test.js`

## 테스트판

- 수정은 먼저 `pet-test.html`과 ‘펫담 테스트’ 앱에서 시험하고, 확인한 뒤 본판에 옮긴다. 두 페이지는 내용이 같은 파일이라 `cp pet-test.html pet.html`로 옮긴다(주소로 테스트판인지 구분).
- 테스트판은 서버(Supabase `petdam-test`), 로그인, 자료가 본판과 완전히 따로다. 서버를 새로 만들 때는 `supabase/test/base.sql`, 관리자 등록, `supabase/migrations` 순서로 실행한다.
- 앱 올리기: `./ship.sh test upload`(테스트), `./ship.sh main upload`(본판).
- 가족에게 꼭 앱 업데이트를 시켜야 하는 큰 업데이트일 때만 페이지의 `APP_NEED`를 새 빌드 번호로 올린다.
