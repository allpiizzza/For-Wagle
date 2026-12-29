-- 면제권 부가설명 (화면에서 이름 아래 작게 보임). 없으면 출처(point/received/carried)로 기본 문구
alter table club.exemptions add column if not exists note text;
comment on column club.exemptions.note is '면제권 부가설명. 예: 2026 포인트 면제권 / 생일인 달에 쓸수있어요';
