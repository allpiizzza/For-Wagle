-- =====================================================================
--  /backrooms.html : 전자책 목록 · 추천 · 플랫폼 계정
--  실행 위치: 기존 와글 DB(skpmxrgewpdmlvckzekh) → SQL Editor
--  (호그와트 공용 DB 아님)
--
--  ⚠️ 이 저장소는 GitHub에 올라간다. 실제 비밀번호를 이 파일에 적지 말 것.
--  여러 번 실행해도 안전하다. (예전 버전을 이미 실행했어도 그대로 실행하면 됨)
--
--  구조: 브라우저는 테이블에 직접 접근할 수 없고 아래 함수만 부를 수 있다.
--        backrooms_login(비밀번호) → 토큰, 나머지 함수는 모두 토큰을 검사한다.
-- =====================================================================
begin;

create extension if not exists pgcrypto with schema extensions;
create extension if not exists supabase_vault;

-- ---------------------------------------------------------------------
-- 1. 입장 비밀번호 · 세션 · 실패 기록
-- ---------------------------------------------------------------------
create table if not exists public.backrooms_passwords (
    id             bigint generated always as identity primary key,
    password_hash  text not null check (password_hash like '$2a$%'),  -- 원문 저장 실수 방지
    memo           text,
    is_active      boolean not null default true,
    created_at     timestamptz not null default now()
);
comment on table  public.backrooms_passwords is '/backrooms.html 입장 비밀번호 (bcrypt 해시). 활성 행 중 하나와 맞으면 입장';
comment on column public.backrooms_passwords.memo      is '구분용 메모 (비밀번호를 적지 말 것)';
comment on column public.backrooms_passwords.is_active is 'false = 입장 불가. 이 비밀번호로 들어온 세션도 바로 끊긴다';

create table if not exists public.backrooms_sessions (
    token_hash   bytea primary key,
    password_id  bigint not null references public.backrooms_passwords(id) on delete cascade,
    expires_at   timestamptz not null
);
comment on table public.backrooms_sessions is '입장 세션. 토큰은 해시로만 저장, 12시간 유효';

create table if not exists public.backrooms_login_failures (
    id         bigint generated always as identity primary key,
    ip         text not null,
    failed_at  timestamptz not null default now()
);
create index if not exists backrooms_login_failures_failed_at on public.backrooms_login_failures (failed_at);
comment on table public.backrooms_login_failures is '비밀번호 실패 기록 (무작위 대입 방지). 하루 지나면 지움';

-- ---------------------------------------------------------------------
-- 2. 플랫폼 계정 · 책 · 추천
-- ---------------------------------------------------------------------
create table if not exists public.backrooms_accounts (
    id            bigint generated always as identity primary key,
    owner         text not null check (char_length(owner) between 1 and 30),
    platform      text not null check (char_length(platform) between 1 and 30),
    login_id      text not null default '' check (char_length(login_id) <= 100),
    secret_enc    bytea,
    has_2fa       boolean not null default false,
    twofa_method  text not null default '' check (char_length(twofa_method) <= 200),
    created_at    timestamptz not null default now(),
    updated_at    timestamptz not null default now(),
    unique (owner, platform, login_id)
);
comment on table  public.backrooms_accounts is '전자책 플랫폼 계정';
comment on column public.backrooms_accounts.owner        is '소유자';
comment on column public.backrooms_accounts.platform     is '플랫폼명 (예: 리디, 밀리의서재)';
comment on column public.backrooms_accounts.login_id     is '플랫폼 로그인 ID. 빈 값 = 공유 안 함';
comment on column public.backrooms_accounts.secret_enc   is '플랫폼 PW (암호화). 열쇠는 Vault 의 backrooms_key';
comment on column public.backrooms_accounts.has_2fa      is '2차인증 여부';
comment on column public.backrooms_accounts.twofa_method is '2차인증 방법 (예: 소유자에게 카톡으로 문의)';

create table if not exists public.backrooms_books (
    id          bigint generated always as identity primary key,
    account_id  bigint not null references public.backrooms_accounts(id) on delete cascade,
    category    text not null default '' check (char_length(category) <= 30),
    title       text not null check (char_length(title) between 1 and 200),
    author      text not null default '' check (char_length(author) <= 100),
    created_at  timestamptz not null default now()
);
create unique index if not exists backrooms_books_once
    on public.backrooms_books (account_id, lower(title), lower(author));
comment on table  public.backrooms_books is '전자책. 플랫폼명·소유자는 연결된 계정에서 가져온다';
comment on column public.backrooms_books.category is '분류';

create table if not exists public.backrooms_likes (
    id          bigint generated always as identity primary key,
    book_id     bigint not null references public.backrooms_books(id) on delete cascade,
    name        text not null check (char_length(name) between 1 and 20),
    comment     text not null default '' check (char_length(comment) <= 300),
    created_at  timestamptz not null default now(),
    unique (book_id, name)
);
comment on table public.backrooms_likes is '책 추천(따봉) + 한마디. 한 책에 이름당 1번, 다시 누르면 한마디 수정';

-- PW 암호화 열쇠: 무작위로 한 번만 만들어 Vault 에 보관
-- ⚠️ Vault 에서 backrooms_key 를 지우거나 바꾸면 저장된 PW 를 되살릴 수 없다
do $$
begin
    if not exists (select 1 from vault.secrets where name = 'backrooms_key') then
        perform vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'),
                                    'backrooms_key', '/backrooms.html 계정 PW 암호화 열쇠');
    end if;
end $$;

-- ---------------------------------------------------------------------
-- 3. 내부 함수 (브라우저에서 호출 불가)
-- ---------------------------------------------------------------------
create or replace function public.backrooms_key() returns text
language plpgsql stable security definer set search_path = '' as $$
declare v text;
begin
    select decrypted_secret into v from vault.decrypted_secrets where name = 'backrooms_key';
    if v is null then raise exception 'backrooms_key 가 Vault 에 없습니다'; end if;
    return v;
end $$;

-- 토큰이 유효하지 않으면 HTTP 401
create or replace function public.backrooms_require(p_token text) returns void
language plpgsql stable security definer set search_path = '' as $$
begin
    if not exists (
        select 1
          from public.backrooms_sessions s
          join public.backrooms_passwords p on p.id = s.password_id and p.is_active
         where s.token_hash = sha256(convert_to(p_token, 'UTF8'))
           and s.expires_at > now()
    ) then
        raise exception 'SESSION_EXPIRED' using errcode = 'PT401';
    end if;
end $$;

-- ---------------------------------------------------------------------
-- 4. 입장
-- ---------------------------------------------------------------------
drop function if exists public.backrooms_check_password(text);  -- 예전 버전

create or replace function public.backrooms_login(p_password text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
    v_headers json := nullif(current_setting('request.headers', true), '')::json;
    v_ip      text := coalesce(v_headers->>'cf-connecting-ip',
                               split_part(v_headers->>'x-forwarded-for', ',', 1), 'unknown');
    v_pw_id   bigint;
    v_token   text;
begin
    delete from public.backrooms_login_failures where failed_at < now() - interval '1 day';
    delete from public.backrooms_sessions where expires_at < now();

    -- 10분 동안 같은 IP 10번, 전체 200번 틀리면 잠금
    if (select count(*) filter (where ip = v_ip) >= 10 or count(*) >= 200
          from public.backrooms_login_failures
         where failed_at > now() - interval '10 minutes') then
        return jsonb_build_object('ok', false, 'reason', 'locked');
    end if;

    if octet_length(p_password) between 1 and 72 then   -- bcrypt 는 72바이트까지만 비교
        select id into v_pw_id
          from public.backrooms_passwords
         where is_active and password_hash = extensions.crypt(p_password, password_hash)
         limit 1;
    end if;

    if v_pw_id is null then
        insert into public.backrooms_login_failures (ip) values (v_ip);
        return jsonb_build_object('ok', false, 'reason', 'wrong');
    end if;

    v_token := encode(extensions.gen_random_bytes(32), 'hex');
    insert into public.backrooms_sessions (token_hash, password_id, expires_at)
    values (sha256(convert_to(v_token, 'UTF8')), v_pw_id, now() + interval '12 hours');
    return jsonb_build_object('ok', true, 'token', v_token);
end $$;

create or replace function public.backrooms_logout(p_token text) returns void
language sql volatile security definer set search_path = '' as $$
    delete from public.backrooms_sessions where token_hash = sha256(convert_to(p_token, 'UTF8'));
$$;

-- ---------------------------------------------------------------------
-- 5. 책
-- ---------------------------------------------------------------------
create or replace function public.backrooms_books_list(p_token text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
    perform public.backrooms_require(p_token);
    return (
        select coalesce(jsonb_agg(jsonb_build_object(
                   'id', b.id, 'account_id', b.account_id, 'category', b.category,
                   'title', b.title, 'author', b.author,
                   'platform', a.platform, 'owner', a.owner,
                   'likes', (select count(*) from public.backrooms_likes l where l.book_id = b.id)
               ) order by b.id desc), '[]'::jsonb)
          from public.backrooms_books b
          join public.backrooms_accounts a on a.id = b.account_id);
end $$;

-- p_books: [{"category": "...", "title": "...", "author": "..."}]  한 권도 여러 권도 이 함수로
create or replace function public.backrooms_books_add(p_token text, p_account_id bigint, p_books jsonb) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare v_added int;
begin
    perform public.backrooms_require(p_token);
    if jsonb_typeof(p_books) is distinct from 'array' or jsonb_array_length(p_books) > 1000 then
        raise exception '한 번에 1000권까지 추가할 수 있습니다' using errcode = 'PT400';
    end if;
    insert into public.backrooms_books (account_id, category, title, author)
    select p_account_id, btrim(coalesce(x->>'category', '')), btrim(x->>'title'), btrim(coalesce(x->>'author', ''))
      from jsonb_array_elements(p_books) x
    on conflict do nothing;                       -- 같은 계정의 같은 책은 건너뜀
    get diagnostics v_added = row_count;
    return jsonb_build_object('added', v_added, 'skipped', jsonb_array_length(p_books) - v_added);
end $$;

create or replace function public.backrooms_book_update(
    p_token text, p_id bigint, p_account_id bigint, p_category text, p_title text, p_author text) returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
    perform public.backrooms_require(p_token);
    update public.backrooms_books
       set account_id = p_account_id, category = btrim(p_category), title = btrim(p_title), author = btrim(p_author)
     where id = p_id;
    if not found then raise exception '이미 삭제된 책입니다' using errcode = 'PT404'; end if;
end $$;

create or replace function public.backrooms_book_delete(p_token text, p_id bigint) returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
    perform public.backrooms_require(p_token);
    delete from public.backrooms_books where id = p_id;
end $$;

-- ---------------------------------------------------------------------
-- 6. 추천
-- ---------------------------------------------------------------------
create or replace function public.backrooms_likes_list(p_token text, p_book_id bigint) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
    perform public.backrooms_require(p_token);
    return (
        select coalesce(jsonb_agg(jsonb_build_object(
                   'id', id, 'name', name, 'comment', comment, 'created_at', created_at) order by id desc), '[]'::jsonb)
          from public.backrooms_likes where book_id = p_book_id);
end $$;

create or replace function public.backrooms_like_save(p_token text, p_book_id bigint, p_name text, p_comment text) returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
    perform public.backrooms_require(p_token);
    insert into public.backrooms_likes (book_id, name, comment)
    values (p_book_id, btrim(p_name), btrim(coalesce(p_comment, '')))
    on conflict (book_id, name) do update set comment = excluded.comment;
end $$;

create or replace function public.backrooms_like_delete(p_token text, p_id bigint) returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
    perform public.backrooms_require(p_token);
    delete from public.backrooms_likes where id = p_id;
end $$;

-- ---------------------------------------------------------------------
-- 7. 플랫폼 계정
-- ---------------------------------------------------------------------
-- 목록에는 PW 를 싣지 않는다 (있는지만)
create or replace function public.backrooms_accounts_list(p_token text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
    perform public.backrooms_require(p_token);
    return (
        select coalesce(jsonb_agg(jsonb_build_object(
                   'id', a.id, 'owner', a.owner, 'platform', a.platform, 'login_id', a.login_id,
                   'has_secret', a.secret_enc is not null,
                   'has_2fa', a.has_2fa, 'twofa_method', a.twofa_method,
                   'books', (select count(*) from public.backrooms_books b where b.account_id = a.id)
               ) order by a.owner, a.platform, a.id), '[]'::jsonb)
          from public.backrooms_accounts a);
end $$;

-- PW 는 "보기/복사"를 눌렀을 때 1건씩만 푼다
create or replace function public.backrooms_account_secret(p_token text, p_id bigint) returns text
language plpgsql stable security definer set search_path = '' as $$
begin
    perform public.backrooms_require(p_token);
    return (select extensions.pgp_sym_decrypt(secret_enc, public.backrooms_key())
              from public.backrooms_accounts where id = p_id);
end $$;

-- p_id null = 새 계정 / p_secret null = PW 그대로, '' = PW 지움
create or replace function public.backrooms_account_save(
    p_token text, p_id bigint, p_owner text, p_platform text, p_login_id text,
    p_secret text, p_has_2fa boolean, p_twofa_method text) returns bigint
language plpgsql volatile security definer set search_path = '' as $$
declare
    v_id  bigint;
    v_enc bytea := case when p_secret <> '' then extensions.pgp_sym_encrypt(p_secret, public.backrooms_key()) end;
begin
    perform public.backrooms_require(p_token);
    if p_id is null then
        insert into public.backrooms_accounts (owner, platform, login_id, secret_enc, has_2fa, twofa_method)
        values (btrim(p_owner), btrim(p_platform), btrim(p_login_id), v_enc, p_has_2fa, btrim(p_twofa_method))
        returning id into v_id;
    else
        update public.backrooms_accounts
           set owner = btrim(p_owner), platform = btrim(p_platform), login_id = btrim(p_login_id),
               secret_enc = case when p_secret is null then secret_enc else v_enc end,
               has_2fa = p_has_2fa, twofa_method = btrim(p_twofa_method), updated_at = now()
         where id = p_id
        returning id into v_id;
        if v_id is null then raise exception '이미 삭제된 계정입니다' using errcode = 'PT404'; end if;
    end if;
    return v_id;
end $$;

create or replace function public.backrooms_account_delete(p_token text, p_id bigint) returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
    perform public.backrooms_require(p_token);
    delete from public.backrooms_accounts where id = p_id;   -- 연결된 책·추천도 함께 삭제
end $$;

-- ---------------------------------------------------------------------
-- 8. 권한: 테이블은 전부 차단, 함수는 내부용을 뺀 나머지만 허용
-- ---------------------------------------------------------------------
do $$
declare r record;
begin
    for r in select c.oid::regclass as t from pg_class c
              where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and c.relname like 'backrooms\_%' loop
        execute format('alter table %s enable row level security', r.t);
        execute format('revoke all on table %s from public, anon, authenticated', r.t);
    end loop;
    for r in select p.oid::regprocedure as f, p.proname from pg_proc p
              where p.pronamespace = 'public'::regnamespace and p.proname like 'backrooms\_%' loop
        execute format('revoke all on function %s from public, anon, authenticated', r.f);
        if r.proname not in ('backrooms_key', 'backrooms_require') then
            execute format('grant execute on function %s to anon, authenticated', r.f);
        end if;
    end loop;
end $$;

commit;

-- API 가 새 함수를 바로 알아보게 함
notify pgrst, 'reload schema';


-- =====================================================================
--  입장 비밀번호 등록·변경 (SQL Editor 새 탭에 붙여 넣고 값만 바꿔서 실행)
--  기존 비밀번호를 모두 끄고 새 비밀번호 하나만 켠다. 72바이트(한글 24자) 이하.
-- =====================================================================
-- begin;
-- update public.backrooms_passwords set is_active = false where is_active;
-- insert into public.backrooms_passwords (password_hash)
-- values (extensions.crypt('여기에_비밀번호', extensions.gen_salt('bf', 10)));
-- commit;
