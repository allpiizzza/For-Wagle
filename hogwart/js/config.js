/* =====================================================================
   hogwart 설정
   - Supabase 프로젝트 주소와 공개(publishable) 키. 공개 키는 브라우저에 노출돼도 되는 키이고,
     실제 권한은 DB 의 RLS·함수가 막는다. (service_role 키는 절대 넣지 말 것)
   - EVENT_CODE : 이 페이지들이 보여줄 이벤트 (events.code). 다음 이벤트는 코드만 바꾸면 됨
   ===================================================================== */
window.HW_CONFIG = {
  SUPABASE_URL: 'https://dutjivcufmeofejiwfqo.supabase.co',
  SUPABASE_KEY: 'sb_publishable_ufafxd5d6grVb1GSmtXzFQ_5zmPrzwx',
  EVENT_CODE: 'hogwart-2027',
  LOBBY: 'index.html',
};
