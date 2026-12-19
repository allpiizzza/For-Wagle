-- =====================================================================
--  와글 공용 DB · 1. 멤버 · 역할 · 권한 (이벤트보다 상위)
--
--  roles            : 모임 역할 (관리자 / 운영진 / 멤버 / 신입)
--  permissions      : 권한 코드 목록
--  role_permissions : 역할별 권한
--  members          : 와글 멤버 (이벤트와 무관한 전역 명단)
--  account_requests : 구글 로그인 계정 → 멤버 연결 신청 (관리자 승인)
--
--  로그인 계정(auth.users)과 멤버(members)를 분리했다.
--   - 멤버 명단은 관리자가 미리 만들어 둘 수 있다 (auth_user_id = null)
--   - 처음 로그인한 사람은 account_requests 에 '나는 이 멤버예요' 신청
--   - 관리자가 승인하면 members.auth_user_id 가 채워져 연결된다
-- =====================================================================

-- ---------------------------------------------------------------------
-- roles
-- ---------------------------------------------------------------------
create table public.roles (
    role_code   text primary key,
    name        text not null,
    rank        smallint not null unique,      -- 작을수록 높은 권한
    description text
);
comment on table public.roles is '모임 역할. rank 가 작을수록 높은 권한';

insert into public.roles (role_code, name, rank, description) values
    ('admin',  '관리자', 0, '멤버 승인 · 역할 변경 · 모든 이벤트 관리'),
    ('staff',  '운영진', 1, '이벤트 생성 · 모든 이벤트 관리'),
    ('member', '멤버',   2, '이벤트 참가'),
    ('newbie', '신입',   3, '이벤트 참가 (신입 표시용)');

-- ---------------------------------------------------------------------
-- permissions / role_permissions
-- ---------------------------------------------------------------------
create table public.permissions (
    perm_code   text primary key,
    description text not null
);
comment on table public.permissions is '권한 코드. 화면·DB 함수는 역할이 아니라 권한으로 검사한다';

insert into public.permissions (perm_code, description) values
    ('member.manage',     '로그인 계정 승인 · 멤버 명단 관리'),
    ('role.manage',       '멤버 역할 변경'),
    ('event.create',      '이벤트 만들기'),
    ('event.manage_all',  '모든 이벤트 관리 (이벤트별 관리자 지정 없이)');

create table public.role_permissions (
    role_code text not null references public.roles(role_code) on delete cascade,
    perm_code text not null references public.permissions(perm_code) on delete cascade,
    primary key (role_code, perm_code)
);
comment on table public.role_permissions is '역할별 권한';

insert into public.role_permissions (role_code, perm_code) values
    ('admin', 'member.manage'), ('admin', 'role.manage'), ('admin', 'event.create'), ('admin', 'event.manage_all'),
    ('staff', 'event.create'),  ('staff', 'event.manage_all');

-- ---------------------------------------------------------------------
-- members
-- ---------------------------------------------------------------------
create table public.members (
    member_id    bigint generated always as identity primary key,
    auth_user_id uuid unique references auth.users(id) on delete set null,
    name         text not null unique,
    nickname     text,
    avatar_url   text,
    role_code    text not null default 'member' references public.roles(role_code),
    status       text not null default 'active' check (status in ('active', 'inactive')),
    joined_on    date,
    created_at   timestamptz not null default now(),
    updated_at   timestamptz not null default now()
);
comment on table  public.members is '와글 멤버 (전역). 이벤트 참가는 event_participants';
comment on column public.members.auth_user_id is '연결된 로그인 계정. null = 아직 로그인 연결 전';
comment on column public.members.role_code    is '모임 역할 (→ roles)';
comment on column public.members.status       is 'active=활동 / inactive=휴면·탈퇴 (권한 없음)';

-- ---------------------------------------------------------------------
-- account_requests
-- ---------------------------------------------------------------------
create table public.account_requests (
    auth_user_id        uuid primary key references auth.users(id) on delete cascade,
    email               text,
    display_name        text,
    requested_member_id bigint references public.members(member_id) on delete set null,
    note                text,
    status              text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
    decided_by          bigint references public.members(member_id) on delete set null,
    decided_at          timestamptz,
    created_at          timestamptz not null default now()
);
comment on table  public.account_requests is '로그인 계정 → 멤버 연결 신청. 관리자가 승인하면 members.auth_user_id 연결';
comment on column public.account_requests.requested_member_id is '신청자가 고른 기존 멤버. null = 명단에 없는 새 멤버';

-- =====================================================================
--  권한 확인 함수 (RLS·RPC 공용)
-- =====================================================================
create function public.my_member_id() returns bigint
language sql stable security definer set search_path = public as $$
    select member_id from public.members
     where auth_user_id = auth.uid() and status = 'active';
$$;
comment on function public.my_member_id() is '로그인한 사람의 활동 중 멤버 ID (없으면 null)';

create function public.has_perm(p_perm text) returns boolean
language sql stable security definer set search_path = public as $$
    select exists (
        select 1 from public.members m
          join public.role_permissions rp on rp.role_code = m.role_code
         where m.auth_user_id = auth.uid() and m.status = 'active' and rp.perm_code = p_perm
    );
$$;
comment on function public.has_perm(text) is '로그인한 멤버가 권한을 가졌는지';

create function public.is_member() returns boolean
language sql stable security definer set search_path = public as $$
    select public.my_member_id() is not null;
$$;
comment on function public.is_member() is '승인되어 멤버와 연결된 로그인인지';

-- =====================================================================
--  RLS
-- =====================================================================
alter table public.roles            enable row level security;
alter table public.permissions      enable row level security;
alter table public.role_permissions enable row level security;
alter table public.members          enable row level security;
alter table public.account_requests enable row level security;

create policy roles_read on public.roles for select to authenticated using (true);
create policy permissions_read on public.permissions for select to authenticated using (true);
create policy role_permissions_read on public.role_permissions for select to authenticated using (true);

create policy members_read on public.members for select to authenticated
    using (public.is_member() or auth_user_id = auth.uid());

create policy account_requests_read on public.account_requests for select to authenticated
    using (auth_user_id = auth.uid() or public.has_perm('member.manage'));

-- 쓰기는 모두 아래 함수로만 (테이블 직접 쓰기 권한 없음)
revoke all on public.roles, public.permissions, public.role_permissions, public.members, public.account_requests from anon;
revoke insert, update, delete on public.roles, public.permissions, public.role_permissions, public.members, public.account_requests from authenticated;
grant select on public.roles, public.permissions, public.role_permissions, public.members, public.account_requests to authenticated;

-- =====================================================================
--  RPC : 계정 연결 신청 · 승인 · 역할
-- =====================================================================

-- 아직 로그인과 연결되지 않은 멤버 이름 (신청 화면에서 고르기용)
create function public.list_claimable_members()
returns table (member_id bigint, name text, nickname text)
language sql stable security definer set search_path = public as $$
    select m.member_id, m.name, m.nickname
      from public.members m
     where auth.uid() is not null and m.auth_user_id is null and m.status = 'active'
     order by m.name;
$$;

-- 내 로그인 상태 한 번에: 연결된 멤버 / 신청 상태 / 권한 목록
create function public.my_account()
returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
    m public.members%rowtype;
    r public.account_requests%rowtype;
begin
    if auth.uid() is null then return jsonb_build_object('signed_in', false); end if;
    select * into m from public.members where auth_user_id = auth.uid();
    select * into r from public.account_requests where auth_user_id = auth.uid();
    return jsonb_build_object(
        'signed_in', true,
        'member', case when m.member_id is null then null else jsonb_build_object(
            'member_id', m.member_id, 'name', m.name, 'nickname', m.nickname, 'avatar_url', m.avatar_url,
            'role_code', m.role_code, 'status', m.status) end,
        'request', case when r.auth_user_id is null then null else jsonb_build_object(
            'status', r.status, 'display_name', r.display_name, 'requested_member_id', r.requested_member_id,
            'created_at', r.created_at) end,
        'perms', coalesce((select jsonb_agg(rp.perm_code order by rp.perm_code)
                             from public.role_permissions rp
                            where m.status = 'active' and rp.role_code = m.role_code), '[]'::jsonb)
    );
end $$;

-- 신청 (다시 부르면 내용 갱신 · 거절된 신청도 다시 대기로)
create function public.request_account(p_display_name text, p_member_id bigint default null, p_note text default null)
returns void
language plpgsql security definer set search_path = public as $$
begin
    if auth.uid() is null then raise exception '로그인이 필요해요'; end if;
    if exists (select 1 from public.members where auth_user_id = auth.uid()) then
        raise exception '이미 멤버와 연결된 계정이에요';
    end if;
    if p_member_id is not null and not exists (
        select 1 from public.members where member_id = p_member_id and auth_user_id is null and status = 'active') then
        raise exception '고른 멤버는 신청할 수 없어요 (이미 연결됐거나 없음)';
    end if;
    if coalesce(btrim(p_display_name), '') = '' and p_member_id is null then
        raise exception '이름을 적거나 명단에서 골라주세요';
    end if;

    insert into public.account_requests (auth_user_id, email, display_name, requested_member_id, note)
    values (auth.uid(), auth.jwt() ->> 'email', btrim(p_display_name), p_member_id, p_note)
    on conflict (auth_user_id) do update
       set display_name = excluded.display_name, requested_member_id = excluded.requested_member_id,
           note = excluded.note, email = excluded.email,
           status = 'pending', decided_by = null, decided_at = null, created_at = now();
end $$;

-- 승인 / 거절
--   p_member_id 가 있으면 그 멤버에 연결, 없으면 p_new_name 으로 새 멤버를 만들어 연결
create function public.decide_account(p_auth_user_id uuid, p_approve boolean,
                                      p_member_id bigint default null, p_new_name text default null,
                                      p_role_code text default 'member')
returns bigint
language plpgsql security definer set search_path = public as $$
declare
    req public.account_requests%rowtype;
    target bigint;
begin
    if not public.has_perm('member.manage') then raise exception '권한이 없어요 (member.manage)'; end if;
    select * into req from public.account_requests where auth_user_id = p_auth_user_id for update;
    if not found then raise exception '신청이 없어요'; end if;

    if not p_approve then
        update public.account_requests set status = 'rejected', decided_by = public.my_member_id(), decided_at = now()
         where auth_user_id = p_auth_user_id;
        return null;
    end if;

    if exists (select 1 from public.members where auth_user_id = p_auth_user_id) then
        raise exception '이미 다른 멤버와 연결된 계정이에요';
    end if;

    target := coalesce(p_member_id, req.requested_member_id);
    if target is not null then
        update public.members set auth_user_id = p_auth_user_id, updated_at = now()
         where member_id = target and auth_user_id is null
        returning member_id into target;
        if target is null then raise exception '그 멤버는 이미 다른 계정과 연결돼 있어요'; end if;
    else
        if coalesce(btrim(coalesce(p_new_name, req.display_name)), '') = '' then raise exception '새 멤버 이름이 필요해요'; end if;
        if p_role_code in ('admin', 'staff') and not public.has_perm('role.manage') then raise exception '권한이 없어요 (role.manage)'; end if;
        insert into public.members (auth_user_id, name, role_code)
        values (p_auth_user_id, btrim(coalesce(p_new_name, req.display_name)), coalesce(p_role_code, 'member'))
        returning member_id into target;
    end if;

    update public.account_requests set status = 'approved', decided_by = public.my_member_id(), decided_at = now()
     where auth_user_id = p_auth_user_id;
    return target;
end $$;

-- 멤버 명단 관리 (추가 · 이름/닉네임/상태 수정)
create function public.upsert_member(p_member_id bigint, p_name text, p_nickname text default null,
                                     p_status text default 'active', p_avatar_url text default null)
returns bigint
language plpgsql security definer set search_path = public as $$
declare id bigint;
begin
    if not public.has_perm('member.manage') then raise exception '권한이 없어요 (member.manage)'; end if;
    if coalesce(btrim(p_name), '') = '' then raise exception '이름이 필요해요'; end if;
    if p_member_id is null then
        insert into public.members (name, nickname, status, avatar_url)
        values (btrim(p_name), p_nickname, coalesce(p_status, 'active'), p_avatar_url) returning member_id into id;
    else
        if p_member_id = public.my_member_id() and p_status <> 'active' then raise exception '본인을 휴면 처리할 수 없어요'; end if;
        update public.members set name = btrim(p_name), nickname = p_nickname, status = coalesce(p_status, status),
               avatar_url = p_avatar_url, updated_at = now()
         where member_id = p_member_id returning member_id into id;
        if id is null then raise exception '멤버가 없어요'; end if;
    end if;
    return id;
end $$;

-- 계정 연결 해제 (잘못 연결했을 때)
create function public.unlink_member_account(p_member_id bigint)
returns void
language plpgsql security definer set search_path = public as $$
begin
    if not public.has_perm('member.manage') then raise exception '권한이 없어요 (member.manage)'; end if;
    if p_member_id = public.my_member_id() then raise exception '본인 계정은 해제할 수 없어요'; end if;
    update public.members set auth_user_id = null, updated_at = now() where member_id = p_member_id;
end $$;

-- 역할 변경 (본인 역할은 못 바꿈 · 마지막 관리자 보호)
create function public.set_member_role(p_member_id bigint, p_role_code text)
returns void
language plpgsql security definer set search_path = public as $$
begin
    if not public.has_perm('role.manage') then raise exception '권한이 없어요 (role.manage)'; end if;
    if p_member_id = public.my_member_id() then raise exception '본인 역할은 바꿀 수 없어요'; end if;
    if not exists (select 1 from public.roles where role_code = p_role_code) then raise exception '없는 역할이에요'; end if;
    update public.members set role_code = p_role_code, updated_at = now() where member_id = p_member_id;
    if not found then raise exception '멤버가 없어요'; end if;
end $$;

-- 함수 실행 권한: 로그인한 사람만
revoke execute on function public.my_member_id(), public.has_perm(text), public.is_member(),
    public.list_claimable_members(), public.my_account(), public.request_account(text, bigint, text),
    public.decide_account(uuid, boolean, bigint, text, text), public.upsert_member(bigint, text, text, text, text),
    public.unlink_member_account(bigint), public.set_member_role(bigint, text)
    from public, anon;
grant execute on function public.my_member_id(), public.has_perm(text), public.is_member(),
    public.list_claimable_members(), public.my_account(), public.request_account(text, bigint, text),
    public.decide_account(uuid, boolean, bigint, text, text), public.upsert_member(bigint, text, text, text, text),
    public.unlink_member_account(bigint), public.set_member_role(bigint, text)
    to authenticated;
