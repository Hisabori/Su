# PWA iOS 스타일과 레거시 디자인

기본 화면은 iOS HIG를 참고한 그룹형 UI로 변경했다. Flutter Web 구현이며
네이티브 iOS 앱이나 Apple 인증을 의미하지 않는다.

- 기본: 큰 제목,17px 본문, 단색 그룹 배경/표면, 얇은 선형 아이콘, 명확한 주 동작.
- 로그인: 계정 입력과 로그인 우선, 설치 안내는 펼침 영역, 로그인 유지 문구 간소화.
- 홈: 서버 배정/시간을 우선 표시하고 바로가기를 목록으로 제공한다.
- 질문: 진행 정보→질문→음성/답변 순서, 미디어 단계에서는 수동 답변을 표시하지 않는다.
- 완료: 서버 근무시간과 앱 응답 시간을 구분하고, 미확인 시간/저장 상태를 만들어내지 않는다.
- 수거기: 연결형 날짜 선택과 단색 그룹 카드. 그래프 측정/조회 공백 처리와 저장 흐름은 유지한다.
- 공통: 터치 영역44px 이상, 큰 글씨·좁은 화면·가로 화면 스크롤, 다크/고대비,
  기존 감소된 모션 설정을 유지한다. 새 표면에는 중첩 블러/반사광을 사용하지 않는다.
- 파란 버튼은 명암을 위해 라이트 #0066CC, 다크는 밝은 파랑/짙은 글자를 사용한다.
- 기존 NanumGothic/OFL 폰트와 Lucide/ISC 벡터 경로를 재사용한다.
  Apple SF 폰트나 SF Symbols 파일을 복사·배포하지 않는다.

## 레거시 모드

기존 기본값이던 글래스 디자인을 레거시 모드로 옮겼다. 예전 단순 클래식 UI 대신
직전 버전의 글래스 로그인/홈/질문/완료 구성을 사용한다. 라이트/다크 선택도 유지한다.
기존 suho_pref_legacy_enabled 키와 색상 설정을 그대로 사용한다. 기본값은 새iOS 스타일이며
명시적으로 저장한 레거시 선택은 유지한다. 계정/초안/결과 영수증/점검 백업 키를 변경하지 않는다.

Navigator 위치와 WorkScreen 상태를 유지하면서 테마를 변경한다. UI 파일과 공통 테마만 수정하며
전체UID 배정 확인·device_check 저장·새로고침 복구·중복 제출·API 인증 로직은 유지한다.
하단은 현재 페이지 선택을 가장하는 탭이 아닌 실제 화면 이동용 바로가기 툴바다.

## 기준과 검증

- Apple UI Design Tips: https://developer.apple.com/design/tips/
- Typography: https://developer.apple.com/design/human-interface-guidelines/typography
- Layout: https://developer.apple.com/design/human-interface-guidelines/layout
- Tab bars: https://developer.apple.com/design/human-interface-guidelines/tab-bars

로컬 캡처는 build/ios-ui-screenshots에 생성한다. 모든 화면 데이터는 모의 API이며
실제 사원 로그인이나 운영 근무 기록 쓰기 없이 검사한다.

검증 결과 (1.25.0+44): Flutter analyze 문제 없음, Flutter 테스트131개 통과,
Chromium 브라우저 테스트8개 그룹 모두 통과(PWA/다크/수거기/서버 이력/근무 상태/영상/커뮤니티/자동 로그인).
릴리스 JavaScript Web 빌드와 prepare-pwa.py 성공. 기존 Wasm 상호운용 및 Cupertino 폰트 경고는 남는다.
세로/가로, 스타일 전환과 초안 복구, 완료/퇴근 및 오프라인 앱 셸은 모의API로 검증했다.
실제 iPhone Safari/Home Screen PWA, 운영API 저장은 이번 UI 검증에 포함하지 않았다.


## 1.25.2 추가 정리

홈에 기기 기준 날짜를 표시하고 바로가기를 수거기/동료/기록 색상 아이콘으로 구분했다.
iOS 테마의 메뉴 모서리, 진행 표시, 시트 핸들, 버튼 누름 피드백을 통일했다.
기존 글래스 레거시 모드와 근무·결과 저장 흐름은 유지한다.
날씨 공통키는 production 서버 Secret에만 설정하며 Flutter 빌드에는 포함하지 않는다.

1.25.2 검증: Flutter analyze 문제 없음, 전체 Flutter 테스트137개 통과,
PWA 브라우저 회귀8개 및 날씨 설정11개 시나리오 통과. 릴리스 Web/PWA 준비 성공.
Windows 테스트 임시 파일 권한 문제는 기본 임시 폴더와 순차 실행으로 해결했다.
실제 iPhone Safari 시각/설치 검증은 아직 수행하지 않았다.
