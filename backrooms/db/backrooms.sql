-- =====================================================================
--  /backrooms.html : 전자책 목록 · 추천 · 플랫폼 계정
--  실행 위치: Supabase 프로젝트 dutjivcufmeofejiwfqo → SQL Editor
--  모든 테이블·함수는 brooms 스키마 안에 있다 (public 은 건드리지 않음)
--  ⚠️ 대시보드의 Data API 설정에서 Exposed schemas 에 brooms 를 추가해야 페이지에서 부를 수 있다
--
--  ⚠️ 이 저장소는 GitHub에 올라간다. 실제 비밀번호를 이 파일에 적지 말 것.
--  여러 번 실행해도 안전하다.
--
--  구조: 브라우저는 테이블에 직접 접근할 수 없고 아래 함수만 부를 수 있다.
--        brooms.login(비밀번호) → 토큰, 나머지 함수는 모두 토큰을 검사한다.
-- =====================================================================
begin;

create schema if not exists brooms;
comment on schema brooms is '/backrooms.html 전자책 목록·추천·계정';

create extension if not exists pgcrypto with schema extensions;
create extension if not exists supabase_vault;

-- ---------------------------------------------------------------------
-- 1. 입장 비밀번호 · 세션 · 실패 기록
-- ---------------------------------------------------------------------
create table if not exists brooms.passwords (
    id             bigint generated always as identity primary key,
    password_hash  text not null check (password_hash like '$2a$%'),  -- 원문 저장 실수 방지
    memo           text,
    is_active      boolean not null default true,
    created_at     timestamptz not null default now()
);
comment on table  brooms.passwords is '/backrooms.html 입장 비밀번호 (bcrypt 해시). 활성 행 중 하나와 맞으면 입장';
comment on column brooms.passwords.memo      is '구분용 메모 (비밀번호를 적지 말 것)';
comment on column brooms.passwords.is_active is 'false = 입장 불가. 이 비밀번호로 들어온 세션도 바로 끊긴다';

create table if not exists brooms.sessions (
    token_hash   bytea primary key,
    password_id  bigint not null references brooms.passwords(id) on delete cascade,
    expires_at   timestamptz not null
);
comment on table brooms.sessions is '입장 세션. 토큰은 해시로만 저장, 12시간 유효';

create table if not exists brooms.login_failures (
    id         bigint generated always as identity primary key,
    ip         text not null,
    failed_at  timestamptz not null default now()
);
create index if not exists login_failures_failed_at on brooms.login_failures (failed_at);
comment on table brooms.login_failures is '비밀번호 실패 기록 (무작위 대입 방지). 하루 지나면 지움';

-- ---------------------------------------------------------------------
-- 2. 플랫폼 계정 · 책 · 추천
-- ---------------------------------------------------------------------
create table if not exists brooms.accounts (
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
comment on table  brooms.accounts is '전자책 플랫폼 계정';
comment on column brooms.accounts.owner        is '소유자';
comment on column brooms.accounts.platform     is '플랫폼명 (예: 리디, 밀리의서재)';
comment on column brooms.accounts.login_id     is '플랫폼 로그인 ID. 빈 값 = 공유 안 함';
comment on column brooms.accounts.secret_enc   is '플랫폼 PW (암호화). 열쇠는 Vault 의 brooms_key';
comment on column brooms.accounts.has_2fa      is '2차인증 여부';
comment on column brooms.accounts.twofa_method is '2차인증 방법 (예: 소유자에게 카톡으로 문의)';

create table if not exists brooms.books (
    id          bigint generated always as identity primary key,
    account_id  bigint not null references brooms.accounts(id) on delete cascade,
    category    text not null default '' check (char_length(category) <= 30),
    genre       text not null default '' check (char_length(genre) <= 30),
    title       text not null check (char_length(title) between 1 and 200),
    author      text not null default '' check (char_length(author) <= 100),
    created_at  timestamptz not null default now()
);
alter table brooms.books add column if not exists genre text not null default '' check (char_length(genre) <= 30);  -- 예전 버전에서 올릴 때
alter table brooms.books
    add column if not exists holding     text not null default '' check (holding in ('', '전체', '일부')),
    add column if not exists owned_count int check (owned_count is null or (owned_count between 1 and 99999 and holding = '일부')),
    add column if not exists owned_unit  text not null default '권' check (owned_unit in ('권', '화'));
create unique index if not exists books_once
    on brooms.books (account_id, lower(title), lower(author));
comment on table  brooms.books is '전자책. 플랫폼명·소유자는 연결된 계정에서 가져온다';
comment on column brooms.books.category is '1차 분류 (웹소설, 웹툰, 만화 등)';
comment on column brooms.books.genre    is '2차 분류: 장르 (판타지, 추리, 로판, BL 등)';

-- 표지: 카카오 책 검색 미리보기 주소. 카카오 정책상 오래 쌓아두지 않고 가끔 다시 찾는다 (페이지가 알아서 함)
alter table brooms.books
    add column if not exists cover_url        text check (cover_url is null or cover_url = '' or cover_url ~ '^https://[a-z0-9.-]+\.kakaocdn\.net/'),
    add column if not exists cover_checked_at timestamptz,
    add column if not exists cover_pick       boolean not null default false;
comment on column brooms.books.cover_url        is '표지 주소. null = 아직 안 찾음, 빈 값 = 찾았지만 없음';
comment on column brooms.books.cover_checked_at is '표지를 마지막으로 찾은 때';
comment on column brooms.books.cover_pick       is 'true = 사람이 "표지 바꾸기"로 고른 표지 (자동으로 바꾸지 않음)';

comment on column brooms.books.holding     is '소장 구분: 전체 / 일부 / 빈칸(미입력)';
comment on column brooms.books.owned_count is '일부 소장일 때 가진 수량. 단위는 owned_unit(권/화)';

create table if not exists brooms.likes (
    id          bigint generated always as identity primary key,
    book_id     bigint not null references brooms.books(id) on delete cascade,
    name        text not null check (char_length(name) between 1 and 20),
    comment     text not null default '' check (char_length(comment) <= 300),
    created_at  timestamptz not null default now(),
    unique (book_id, name)
);
comment on table brooms.likes is '책 추천(따봉) + 한마디. 한 책에 이름당 1번, 다시 누르면 한마디 수정';

-- PW 암호화 열쇠: 무작위로 한 번만 만들어 Vault 에 보관
-- ⚠️ Vault 에서 brooms_key 를 지우거나 바꾸면 저장된 PW 를 되살릴 수 없다
do $$
begin
    if not exists (select 1 from vault.secrets where name = 'brooms_key') then
        perform vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'),
                                    'brooms_key', '/backrooms.html 계정 PW 암호화 열쇠');
    end if;
end $$;

-- ---------------------------------------------------------------------
-- 3. 내부 함수 (브라우저에서 호출 불가)
-- ---------------------------------------------------------------------
create or replace function brooms.key() returns text
language plpgsql stable security definer set search_path = '' as $$
declare v text;
begin
    select decrypted_secret into v from vault.decrypted_secrets where name = 'brooms_key';
    if v is null then raise exception 'brooms_key 가 Vault 에 없습니다'; end if;
    return v;
end $$;

-- 토큰이 유효하지 않으면 HTTP 401
create or replace function brooms.require(p_token text) returns void
language plpgsql stable security definer set search_path = '' as $$
begin
    if not exists (
        select 1
          from brooms.sessions s
          join brooms.passwords p on p.id = s.password_id and p.is_active
         where s.token_hash = sha256(convert_to(p_token, 'UTF8'))
           and s.expires_at > now()
    ) then
        raise exception 'SESSION_EXPIRED' using errcode = 'PT401';
    end if;
end $$;

-- ---------------------------------------------------------------------
-- 4. 입장
-- ---------------------------------------------------------------------
create or replace function brooms.login(p_password text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
    v_headers json := nullif(current_setting('request.headers', true), '')::json;
    v_ip      text := coalesce(v_headers->>'cf-connecting-ip',
                               split_part(v_headers->>'x-forwarded-for', ',', 1), 'unknown');
    v_pw_id   bigint;
    v_token   text;
begin
    delete from brooms.login_failures where failed_at < now() - interval '1 day';
    delete from brooms.sessions where expires_at < now();

    -- 같은 IP 의 시도는 한 번에 하나씩 처리한다 (동시에 여러 번 보내 횟수 제한을 넘기는 것 방지)
    perform pg_advisory_xact_lock(hashtextextended('brooms.login:' || v_ip, 0));

    -- 10분 동안 같은 IP 10번, 전체 200번 틀리면 잠금
    if (select count(*) filter (where ip = v_ip) >= 10 or count(*) >= 200
          from brooms.login_failures
         where failed_at > now() - interval '10 minutes') then
        return jsonb_build_object('ok', false, 'reason', 'locked');
    end if;

    if octet_length(p_password) between 1 and 72 then   -- bcrypt 는 72바이트까지만 비교
        select id into v_pw_id
          from brooms.passwords
         where is_active and password_hash = extensions.crypt(p_password, password_hash)
         limit 1;
    end if;

    if v_pw_id is null then
        insert into brooms.login_failures (ip) values (v_ip);
        return jsonb_build_object('ok', false, 'reason', 'wrong');
    end if;

    v_token := encode(extensions.gen_random_bytes(32), 'hex');
    insert into brooms.sessions (token_hash, password_id, expires_at)
    values (sha256(convert_to(v_token, 'UTF8')), v_pw_id, now() + interval '12 hours');
    return jsonb_build_object('ok', true, 'token', v_token);
end $$;

create or replace function brooms.logout(p_token text) returns void
language sql volatile security definer set search_path = '' as $$
    delete from brooms.sessions where token_hash = sha256(convert_to(p_token, 'UTF8'));
$$;

-- ---------------------------------------------------------------------
-- 5. 책
-- ---------------------------------------------------------------------
create or replace function brooms.books_list(p_token text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
    perform brooms.require(p_token);
    return (
        select coalesce(jsonb_agg(jsonb_build_object(
                   'id', b.id, 'account_id', b.account_id, 'category', b.category, 'genre', b.genre,
                   'title', b.title, 'author', b.author,
                   'holding', b.holding, 'owned_count', b.owned_count, 'owned_unit', b.owned_unit,
                   'platform', a.platform, 'owner', a.owner,
                   'cover', b.cover_url, 'cover_checked_at', b.cover_checked_at, 'cover_pick', b.cover_pick,
                   'likes', (select count(*) from brooms.likes l where l.book_id = b.id)
               ) order by b.id desc), '[]'::jsonb)
          from brooms.books b
          join brooms.accounts a on a.id = b.account_id);
end $$;

-- p_books: [{"category": "...", "genre": "...", "title": "...", "author": "...",
--            "holding": "일부", "owned_count": 50, "owned_unit": "권"}]  한 권도 여러 권도 이 함수로
-- p_update_holding: 이미 있는 책이면 소장 정보만 새 값으로 바꾼다
drop function if exists brooms.books_add(text, bigint, jsonb);  -- 소장 정보 갱신이 없던 예전 버전
create or replace function brooms.books_add(
    p_token text, p_account_id bigint, p_books jsonb, p_update_holding boolean default false) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
    r record;
    v_ids bigint[];
    v_added int := 0;
    v_updated int := 0;
begin
    perform brooms.require(p_token);
    if jsonb_typeof(p_books) is distinct from 'array' or jsonb_array_length(p_books) > 1000 then
        raise exception '한 번에 1000권까지 추가할 수 있습니다' using errcode = 'PT400';
    end if;
    for r in
        select btrim(coalesce(x->>'category', '')) as category, btrim(coalesce(x->>'genre', '')) as genre,
               btrim(x->>'title') as title, btrim(coalesce(x->>'author', '')) as author,
               coalesce(x->>'holding', '') as holding, (x->>'owned_count')::int as owned_count, coalesce(x->>'owned_unit', '권') as owned_unit
          from jsonb_array_elements(p_books) x
    loop
        -- 같은 계정(= 같은 소유자·플랫폼)의 같은 책 찾기. 작가까지 같은 책이 먼저고,
        -- 없으면 제목이 같으면서 작가가 한쪽만 비었거나 한 명이라도 겹치는 책
        select array_agg(b.id) filter (where lower(b.author) = lower(r.author)) into v_ids
          from brooms.books b where b.account_id = p_account_id and lower(b.title) = lower(r.title);
        if v_ids is null then
            select array_agg(b.id) into v_ids
              from brooms.books b
             where p_update_holding and b.account_id = p_account_id and lower(b.title) = lower(r.title)
               and (b.author = '' or r.author = ''
                    or regexp_split_to_array(lower(b.author), '\s*[,/·]\s*') && regexp_split_to_array(lower(r.author), '\s*[,/·]\s*'));
        end if;

        if v_ids is null then
            insert into brooms.books (account_id, category, genre, title, author, holding, owned_count, owned_unit)
            values (p_account_id, r.category, r.genre, r.title, r.author, r.holding, r.owned_count, r.owned_unit)
            on conflict do nothing;
            if found then v_added := v_added + 1; end if;
        elsif p_update_holding and cardinality(v_ids) = 1 then      -- 어느 책인지 분명할 때만
            update brooms.books b
               set holding = r.holding, owned_count = r.owned_count, owned_unit = r.owned_unit
             where b.id = v_ids[1]
               and r.holding <> ''                                                          -- 모르는 값으로 덮지 않는다
               and not (r.holding = '일부' and r.owned_count is null and b.holding = '일부')
               and (b.holding, b.owned_count, b.owned_unit) is distinct from (r.holding, r.owned_count, r.owned_unit);
            if found then v_updated := v_updated + 1; end if;
        end if;
    end loop;
    return jsonb_build_object('added', v_added, 'updated', v_updated, 'skipped', jsonb_array_length(p_books) - v_added - v_updated);
end $$;

drop function if exists brooms.book_update(text, bigint, bigint, text, text, text);  -- 장르가 없던 예전 버전
drop function if exists brooms.book_update(text, bigint, bigint, text, text, text, text);  -- 소장 구분이 없던 예전 버전
create or replace function brooms.book_update(
    p_token text, p_id bigint, p_account_id bigint, p_category text, p_genre text, p_title text, p_author text,
    p_holding text default '', p_owned_count int default null, p_owned_unit text default '권') returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
    perform brooms.require(p_token);
    update brooms.books
       set account_id = p_account_id, category = btrim(p_category), genre = btrim(p_genre), title = btrim(p_title), author = btrim(p_author),
           holding = p_holding, owned_count = p_owned_count, owned_unit = p_owned_unit
     where id = p_id;
    if not found then raise exception '이미 삭제된 책입니다' using errcode = 'PT404'; end if;
end $$;

-- 같은 작품(여러 소유자의 같은 책)의 표지를 한 번에 저장. p_cover '' = 표지 없음
-- 판단(어떤 표지가 맞는지)은 /api/book-cover 와 페이지에서 하고, 여기서는 저장만 한다
create or replace function brooms.book_covers_set(p_token text, p_ids bigint[], p_cover text, p_pick boolean default false) returns void
language sql volatile security definer set search_path = '' as $$
    select brooms.require(p_token);
    update brooms.books
       set cover_url = p_cover, cover_checked_at = now(), cover_pick = p_pick
     where id = any(p_ids[1:50]);
$$;

create or replace function brooms.book_delete(p_token text, p_id bigint) returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
    perform brooms.require(p_token);
    delete from brooms.books where id = p_id;
end $$;

-- ---------------------------------------------------------------------
-- 6. 추천
-- ---------------------------------------------------------------------
create or replace function brooms.likes_list(p_token text, p_book_id bigint) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
    perform brooms.require(p_token);
    return (
        select coalesce(jsonb_agg(jsonb_build_object(
                   'id', id, 'name', name, 'comment', comment, 'created_at', created_at) order by id desc), '[]'::jsonb)
          from brooms.likes where book_id = p_book_id);
end $$;

create or replace function brooms.like_save(p_token text, p_book_id bigint, p_name text, p_comment text) returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
    perform brooms.require(p_token);
    insert into brooms.likes (book_id, name, comment)
    values (p_book_id, btrim(p_name), btrim(coalesce(p_comment, '')))
    on conflict (book_id, name) do update set comment = excluded.comment;
end $$;

create or replace function brooms.like_delete(p_token text, p_id bigint) returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
    perform brooms.require(p_token);
    delete from brooms.likes where id = p_id;
end $$;

-- ---------------------------------------------------------------------
-- 7. 플랫폼 계정
-- ---------------------------------------------------------------------
-- 목록에는 PW 를 싣지 않는다 (있는지만)
create or replace function brooms.accounts_list(p_token text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
    perform brooms.require(p_token);
    return (
        select coalesce(jsonb_agg(jsonb_build_object(
                   'id', a.id, 'owner', a.owner, 'platform', a.platform, 'login_id', a.login_id,
                   'has_secret', a.secret_enc is not null,
                   'has_2fa', a.has_2fa, 'twofa_method', a.twofa_method,
                   'books', (select count(*) from brooms.books b where b.account_id = a.id)
               ) order by a.owner, a.platform, a.id), '[]'::jsonb)
          from brooms.accounts a);
end $$;

-- PW 는 "보기/복사"를 눌렀을 때 1건씩만 푼다
create or replace function brooms.account_secret(p_token text, p_id bigint) returns text
language plpgsql stable security definer set search_path = '' as $$
begin
    perform brooms.require(p_token);
    return (select extensions.pgp_sym_decrypt(secret_enc, brooms.key())
              from brooms.accounts where id = p_id);
end $$;

-- p_id null = 새 계정 / p_secret null = PW 그대로, '' = PW 지움
create or replace function brooms.account_save(
    p_token text, p_id bigint, p_owner text, p_platform text, p_login_id text,
    p_secret text, p_has_2fa boolean, p_twofa_method text) returns bigint
language plpgsql volatile security definer set search_path = '' as $$
declare
    v_id  bigint;
    v_enc bytea := case when p_secret <> '' then extensions.pgp_sym_encrypt(p_secret, brooms.key()) end;
begin
    perform brooms.require(p_token);
    if p_id is null then
        insert into brooms.accounts (owner, platform, login_id, secret_enc, has_2fa, twofa_method)
        values (btrim(p_owner), btrim(p_platform), btrim(p_login_id), v_enc, p_has_2fa, btrim(p_twofa_method))
        returning id into v_id;
    else
        update brooms.accounts
           set owner = btrim(p_owner), platform = btrim(p_platform), login_id = btrim(p_login_id),
               secret_enc = case when p_secret is null then secret_enc else v_enc end,
               has_2fa = p_has_2fa, twofa_method = btrim(p_twofa_method), updated_at = now()
         where id = p_id
        returning id into v_id;
        if v_id is null then raise exception '이미 삭제된 계정입니다' using errcode = 'PT404'; end if;
    end if;
    return v_id;
end $$;

create or replace function brooms.account_delete(p_token text, p_id bigint) returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
    perform brooms.require(p_token);
    delete from brooms.accounts where id = p_id;   -- 연결된 책·추천도 함께 삭제
end $$;

-- ---------------------------------------------------------------------
-- 8. 권한: 테이블은 전부 차단, 함수는 내부용을 뺀 나머지만 허용
-- ---------------------------------------------------------------------
grant usage on schema brooms to anon, authenticated;

do $$
declare r record;
begin
    for r in select c.oid::regclass as t from pg_class c
              where c.relnamespace = 'brooms'::regnamespace and c.relkind = 'r' loop
        execute format('alter table %s enable row level security', r.t);
        execute format('revoke all on table %s from public, anon, authenticated', r.t);
    end loop;
    for r in select p.oid::regprocedure as f, p.proname from pg_proc p
              where p.pronamespace = 'brooms'::regnamespace loop
        execute format('revoke all on function %s from public, anon, authenticated', r.f);
        if r.proname not in ('key', 'require') then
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
-- update brooms.passwords set is_active = false where is_active;
-- insert into brooms.passwords (password_hash)
-- values (extensions.crypt('여기에_비밀번호', extensions.gen_salt('bf', 10)));
-- commit;
