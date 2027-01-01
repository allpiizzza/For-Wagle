-- 백룸 표지: brooms.books 에 표지 칸 3개 추가, books_list 가 표지도 돌려줌, 표지 저장 함수 추가
begin;
alter table brooms.books
    add column if not exists cover_url        text check (cover_url is null or cover_url = '' or cover_url ~ '^https://[a-z0-9.-]+\.kakaocdn\.net/'),
    add column if not exists cover_checked_at timestamptz,
    add column if not exists cover_pick       boolean not null default false;
comment on column brooms.books.cover_url        is '표지 주소. null = 아직 안 찾음, 빈 값 = 찾았지만 없음';
comment on column brooms.books.cover_checked_at is '표지를 마지막으로 찾은 때';
comment on column brooms.books.cover_pick       is 'true = 사람이 "표지 바꾸기"로 고른 표지 (자동으로 바꾸지 않음)';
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
create or replace function brooms.book_covers_set(p_token text, p_ids bigint[], p_cover text, p_pick boolean default false) returns void
language sql volatile security definer set search_path = '' as $$
    select brooms.require(p_token);
    update brooms.books
       set cover_url = p_cover, cover_checked_at = now(), cover_pick = p_pick
     where id = any(p_ids[1:50]);
$$;
revoke all on function brooms.book_covers_set(text, bigint[], text, boolean) from public, anon, authenticated;
grant execute on function brooms.book_covers_set(text, bigint[], text, boolean) to anon, authenticated;
commit;
notify pgrst, 'reload schema';
