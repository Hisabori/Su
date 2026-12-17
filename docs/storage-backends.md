# 서버 비공개 저장소 어댑터 (Vercel Blob · Supabase KV)

커뮤니티(`api/community.js`), 접속 기록(`api/access.js`), 점검 상태(`api/maintenance.js`), 수거기 10분 표본(`server/collector.cjs`)은 모두 `server/storage.cjs`의 공통 `{ get, put, list, del }` 어댑터를 통해 동작합니다.

Vercel Blob 스토어가 쿼터 초과(`limits-exceeded-suspended`)로 중단됐을 때, 별도 npm 패키지 추가 없이 Node 내장 `fetch`만으로 **Supabase PostgREST(`suho_kv` 테이블)**로 즉시 전환할 수 있습니다.

---

## 1. Supabase 테이블 생성 SQL

Supabase 대시보드의 **SQL Editor**에서 아래 SQL을 한 번 실행합니다.

```sql
create table if not exists public.suho_kv (
  pathname text collate "C" primary key,
  content text not null,
  updated_at timestamptz not null default now()
);

-- 익명(anon)·클라이언트 직접 접근 완전 차단 (서버의 service_role 키만 접근 가능)
alter table public.suho_kv enable row level security;
```

> `collate "C"`는 역순 타임스탬프(`9999999999999 - ts`) 기반 페이지네이션과 접두사(`prefix`) 범위 스캔이 ASCII 바이트 순서로 정확히 정렬되도록 보장합니다.

---

## 2. Vercel 환경변수 설정

Vercel 프로젝트 **Settings → Environment Variables** (Production)에 아래 값을 등록하고 재배포합니다.

| 환경변수 | 필수 여부 | 설명 |
|---|---|---|
| `SUPABASE_URL` | Supabase 사용 시 필수 | 예: `https://<project-ref>.supabase.co` (`https://`만 허용, 로컬 테스트만 `http://127.0.0.1` 허용) |
| `SUPABASE_SERVICE_ROLE_KEY` | Supabase 사용 시 필수 | Supabase 서버 전용 `service_role` 시크릿 키 (절대 Flutter 빌드나 클라이언트에 넣지 않음) |
| `STORAGE_BACKEND` | 선택 (기본 `auto`) | `auto`(기본: Supabase 변수가 있으면 Supabase, 없으면 Vercel Blob), `supabase`, `blob` 중 선택 |
| `SUPABASE_KV_TABLE` | 선택 (기본 `suho_kv`) | 사용할 테이블명 |

`STORAGE_BACKEND`를 따로 지정하지 않아도(`auto`), `SUPABASE_URL`과 `SUPABASE_SERVICE_ROLE_KEY` 두 개만 추가해 재배포하면 자동으로 Supabase로 전환됩니다. 기존 Vercel Blob으로 되돌리려면 `STORAGE_BACKEND=blob`으로 설정하거나 두 변수를 제거하면 됩니다.
