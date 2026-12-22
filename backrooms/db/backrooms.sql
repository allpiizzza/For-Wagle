-- =====================================================================
--  /backrooms.html 입장 비밀번호
--  실행 위치: 기존 와글 DB(skpmxrgewpdmlvckzekh) → SQL Editor
--  (호그와트 공용 DB 아님)
--
--  ⚠️ 이 저장소는 GitHub에 올라간다. 실제 비밀번호를 이 파일에 적지 말 것.
--  여러 번 실행해도 안전하다.
-- =====================================================================
begin;

create extension if not exists pgcrypto with schema extensions;

-- 비밀번호는 원문이 아니라 bcrypt 해시로만 저장
create table if not exists public.backrooms_passwords (
    id             bigint generated always as identity primary key,
    password_hash  text not null check (password_hash like '$2a$%'),  -- 원문 저장 실수 방지
    memo           text,
    is_active      boolean not null default true,
    created_at     timestamptz not null default now()
);

comment on table  public.backrooms_passwords is '/backrooms.html 입장 비밀번호 (해시). 활성 행 중 하나와 맞으면 입장';
comment on column public.backrooms_passwords.password_hash is 'bcrypt 해시. extensions.crypt(비밀번호, extensions.gen_salt(''bf'', 10))';
comment on column public.backrooms_passwords.memo          is '구분용 메모 (비밀번호를 적지 말 것)';
comment on column public.backrooms_passwords.is_active     is 'false = 이 비밀번호로 입장 불가';

-- 정책 없는 RLS + 권한 회수: 브라우저(publishable key)에서는 읽기·쓰기 모두 불가
alter table public.backrooms_passwords enable row level security;
revoke all on table public.backrooms_passwords from public, anon, authenticated;

-- 브라우저가 부를 수 있는 유일한 창구. 맞는지(true/false)만 돌려준다.
create or replace function public.backrooms_check_password(p_password text)
returns boolean
language sql
volatile
security definer
set search_path = ''
as $$
    select octet_length(p_password) between 1 and 72   -- bcrypt 는 72바이트까지만 비교
       and exists (
        select 1
          from public.backrooms_passwords
         where is_active
           and password_hash = extensions.crypt(p_password, password_hash)
    );
$$;

revoke all on function public.backrooms_check_password(text) from public;
grant execute on function public.backrooms_check_password(text) to anon, authenticated;

commit;

-- API 가 새 함수를 바로 알아보게 함
notify pgrst, 'reload schema';


-- =====================================================================
--  비밀번호 등록·변경 (SQL Editor 새 탭에 붙여 넣고 값만 바꿔서 실행)
--  기존 비밀번호를 모두 끄고 새 비밀번호 하나만 켠다. 72바이트(한글 24자) 이하.
-- =====================================================================
-- begin;
-- update public.backrooms_passwords set is_active = false where is_active;
-- insert into public.backrooms_passwords (password_hash)
-- values (extensions.crypt('여기에_비밀번호', extensions.gen_salt('bf', 10)));
-- commit;
