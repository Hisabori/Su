# 수호천사 통합 CLI (`suho`) 가이드

추가 외부 패키지 없이 Node.js 22+ 기본 런타임만으로 동작하는 운영·진단·관리 CLI입니다.

## 빠른 실행

Windows PowerShell / CMD:
```powershell
.\suho.cmd --help
.\suho.cmd info
.\suho.cmd doctor
.\suho.cmd health
```

Node / npm 직접 실행:
```bash
node scripts/suho-cli.cjs health --json
npm run suho -- maintenance status
```

## 주요 명령

| 명령 | 설명 |
| --- | --- |
| `suho info [--json]` | 앱 버전, SDK 버전, 최근 정적 분석 및 Flutter/Node 통과 테스트 수 확인 |
| `suho doctor [--url=...] [--strict] [--json]` | Node 런타임 버전, `pubspec.yaml`·`verification.json` 버전 정합성, 스토리지 환경변수 완전성, 6개 라이브 엔드포인트 응답속도(평균·최대 ms) 통합 진단 |
| `suho health [--url=...] [--strict] [--json]` | 앱 셸(`/`), 관리 콘솔(`/pwa-admin.html`), 점검 게이트(`/api/maintenance`), 커뮤니티 인증 게이트(`/api/community`), 기상청 프록시(`/api/weather`), TAGO 버스 프록시(`/api/bus`) 6개 엔드포인트 상태·지연시간 측정 |
| `suho logs [--level=error\|warning\|info] [--route=/api/...] [--action=...] [--error=...] [--trace=...] [--slow] [--limit=30] [--json]` | 서버 인메모리 요청 로그, HTTP 상태 분포(`2xx/4xx/5xx`), `P95`·최소·평균·최대 응답시간, 주요 오류 코드 순위 및 라우트별 통계 조회 |
| `suho maintenance [status\|on\|off\|auto] [--via=admin\|operator] [--json]` | 점검 모드 조회 또는 전환 (`admin`은 관리자 세션으로 즉시 반영, `operator`는 `VERCEL_TOKEN` 환경변수 갱신·재배포) |
| `suho admin <overview\|status\|access\|posts\|reports\|pin\|unpin\|hide\|unhide\|resolve> [ID] [--json]` | 원격 PWA 관리자 단일 세션 통합 대시보드(`overview`), 목록 조회 및 커뮤니티 공지·숨김·신고 처리 |
| `suho storage <status\|migrate> [--dry-run\|--apply] [--prefix=...]` | 로컬 스토리지 환경변수(`Supabase KV` / `Vercel Blob`) 설정 유무 진단 및 데이터 이관 (기본 `dry-run`) |

## 보안 원칙

1. **명령줄 비밀번호·토큰 차단**: `--password` 또는 `--token` 인자를 전달하면 즉시 거부하여 셸 히스토리·프로세스 목록 유출을 방지합니다.
2. **SHA-256 해시 전송 & 임시 세션 자동 폐기**: 관리자 비밀번호는 `SUHO_ADMIN_PASSWORD` 환경변수 또는 마스킹된 터미널 프롬프트로만 입력받으며, 소문자 SHA-256 해시로만 전송하고 명령 종료 시 `finally` 블록에서 즉시 `logout`으로 세션을 폐기합니다.
3. **민감값 무출력**: 스토리지 상태 조회나 오류 메시지에도 토큰·서비스 키·원본 응답 본문을 출력하지 않습니다.
