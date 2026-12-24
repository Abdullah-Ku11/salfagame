create table rooms(id uuid primary key default gen_random_uuid(), code text unique not null,
 status text not null default 'lobby' check(status in('lobby','voting','paused','reveal','finished')),
 secs int not null default 30, max_rounds int, round_id uuid, ends_at timestamptz, left_s int, created_at timestamptz default now());
create table players(id uuid primary key default gen_random_uuid(), room_id uuid not null references rooms on delete cascade,
 token uuid unique not null default gen_random_uuid(), name text not null check(length(name) between 2 and 20),
 is_host boolean default false, submitted boolean default false, adjust int default 0, seen timestamptz default now());
create unique index on players(room_id, lower(name));
create table stories(id uuid primary key default gen_random_uuid(), room_id uuid not null references rooms on delete cascade,
 player_id uuid not null references players on delete cascade, body text not null check(length(body) between 10 and 500));
create table rounds(id uuid primary key default gen_random_uuid(), room_id uuid not null references rooms on delete cascade,
 story_id uuid unique not null references stories on delete cascade, n int not null, revealed boolean default false);
create table votes(round_id uuid references rounds on delete cascade, voter uuid references players on delete cascade,
 pick uuid not null references players on delete cascade, primary key(round_id,voter));
create index on players(room_id); create index on stories(room_id); create index on rounds(room_id);
-- لا توجد سياسات: لا أحد يقرأ الجداول مباشرة، والوصول عبر الدوال فقط
alter table rooms enable row level security; alter table players enable row level security;
alter table stories enable row level security; alter table rounds enable row level security;
alter table votes enable row level security;

create function enter_room(p_name text, p_code text default null) returns json language plpgsql security definer set search_path=public,pg_temp as $$
declare r rooms; p players;
begin
 if p_code is null then
  insert into rooms(code) values(upper(substr(md5(gen_random_uuid()::text),1,6))) returning * into r;
 else
  select * into r from rooms where code=upper(trim(p_code)) for update;
  if r.id is null then raise 'الغرفة غير موجودة'; end if;
  if r.status<>'lobby' then raise 'اللعبة بدأت بالفعل'; end if;
  if (select count(*) from players where room_id=r.id)>=20 then raise 'الغرفة ممتلئة'; end if;
 end if;
 if length(trim(p_name)) not between 2 and 20 then raise 'الاسم من حرفين إلى 20 حرفًا'; end if;
 insert into players(room_id,name,is_host) values(r.id,trim(p_name),p_code is null) returning * into p;
 return json_build_object('token',p.token,'code',r.code);
exception when unique_violation then raise 'الاسم مستخدم، اختر اسمًا آخر';
end $$;

create function act(p_token uuid, p_action text, p_arg jsonb default null) returns void language plpgsql security definer set search_path=public,pg_temp as $$
declare p players; r rooms; s uuid; k int; t text;
begin
 select * into p from players where token=p_token;
 if p.id is null then raise 'انتهت الجلسة'; end if;
 select * into r from rooms where id=p.room_id for update;
 if p_action='stories' then
  if r.status<>'lobby' then raise 'أُغلق الإرسال'; end if;
  if coalesce(jsonb_array_length(p_arg),0) not between 3 and 10 then raise 'أرسل من 3 إلى 10 سوالف'; end if;
  if exists(select 1 from jsonb_array_elements_text(p_arg) x where length(trim(x)) not between 10 and 500) then raise 'كل سالفة من 10 إلى 500 حرف'; end if;
  delete from stories where player_id=p.id;
  insert into stories(room_id,player_id,body) select r.id,p.id,trim(x) from jsonb_array_elements_text(p_arg) x;
  update players set submitted=true where id=p.id;
 elsif p_action='vote' then
  if r.status<>'voting' then raise 'التصويت مغلق'; end if;
  if r.round_id::text is distinct from p_arg->>'round' then raise 'انتهت هذه الجولة'; end if;
  if exists(select 1 from rounds d join stories st on st.id=d.story_id where d.id=r.round_id and st.player_id=p.id) then raise 'هذه سالفتك'; end if;
  if not exists(select 1 from players where id=(p_arg->>'pick')::uuid and room_id=r.id) then raise 'اختيار غير صالح'; end if;
  if exists(select 1 from votes where round_id=r.round_id and voter=p.id) then raise 'سبق أن صوّتّ'; end if;
  insert into votes values(r.round_id,p.id,(p_arg->>'pick')::uuid);
 elsif p_action='leave' then
  if r.status<>'lobby' or p.is_host then raise 'لا يمكن المغادرة الآن'; end if;
  delete from players where id=p.id;
 else
  if not p.is_host then raise 'هذا الإجراء للهوست فقط'; end if;
  if p_action='next' and r.status in('lobby','reveal') then
   if r.status='lobby' and ((select count(*) from players where room_id=r.id)<5 or exists(select 1 from players q where q.room_id=r.id and (select count(*) from stories x where x.player_id=q.id)<3))
    then raise 'يلزم 5 لاعبين على الأقل، وأن يرسل الجميع 3 سوالف'; end if;
   select count(*) into k from rounds where room_id=r.id;
   -- الأولوية لمن ظهرت سوالفه أقل، ثم عشوائيًا
   select st.id into s from stories st where st.room_id=r.id and not exists(select 1 from rounds d where d.story_id=st.id)
    order by (select count(*) from rounds d join stories o on o.id=d.story_id where o.player_id=st.player_id), random() limit 1;
   if s is null or k>=coalesce(r.max_rounds,999) then update rooms set status='finished' where id=r.id;
   else
    insert into rounds(room_id,story_id,n) values(r.id,s,k+1) returning id into s;
    update rooms set status='voting', round_id=s, ends_at=now()+make_interval(secs=>nullif(secs,0)) where id=r.id;
   end if;
  elsif p_action='reveal' and r.status='voting' then
   update rounds set revealed=true where id=r.round_id; update rooms set status='reveal' where id=r.id;
  elsif p_action='skip' and r.status in('voting','paused') then
   delete from votes where round_id=r.round_id; update rooms set status='reveal', round_id=null where id=r.id;
  elsif p_action='pause' and r.status='voting' then
   update rooms set status='paused', left_s=greatest(0,extract(epoch from ends_at-now()))::int where id=r.id;
  elsif p_action='resume' and r.status='paused' then
   update rooms set status='voting', ends_at=now()+make_interval(secs=>left_s) where id=r.id;
  elsif p_action='extend' and r.status='voting' then
   update rooms set ends_at=greatest(ends_at,now())+interval '15 seconds' where id=r.id;
  elsif p_action='settings' and r.status='lobby' then
   k:=(p_arg->>'secs')::int; if k not in(0,15,30,45,60) then raise 'وقت غير صالح'; end if;
   update rooms set secs=k, max_rounds=nullif((p_arg->>'rounds')::int,0) where id=r.id;
  elsif p_action='delete' and r.status='lobby' then delete from stories where id=(p_arg->>'id')::uuid and room_id=r.id;
  elsif p_action='adjust' then update players set adjust=adjust+(p_arg->>'points')::int where id=(p_arg->>'id')::uuid and room_id=r.id;
  elsif p_action='finish' and r.status<>'lobby' then update rooms set status='finished' where id=r.id;
  elsif p_action='again' and r.status='finished' then
   delete from stories where room_id=r.id; update players set submitted=false, adjust=0 where room_id=r.id;
   update rooms set status='lobby', round_id=null where id=r.id;
  else raise 'لا يمكن تنفيذ هذا الآن'; end if;
 end if;
end $$;

create function get_state(p_token uuid) returns json language plpgsql security definer set search_path=public,pg_temp as $$
declare p players; r rooms; d rounds; st stories;
begin
 update players set seen=now() where token=p_token returning * into p;
 if p.id is null then raise 'انتهت الجلسة'; end if;
 select * into r from rooms where id=p.room_id;
 select * into d from rounds where id=r.round_id;
 select * into st from stories where id=d.story_id;
 return json_build_object('code',r.code,'status',r.status,'secs',r.secs,'rounds',r.max_rounds,
  'left',case when r.status='paused' then r.left_s else greatest(0,ceil(extract(epoch from r.ends_at-now()))) end,
  'me',json_build_object('id',p.id,'host',p.is_host,'submitted',p.submitted,
    'stories',case when r.status='lobby' then coalesce((select json_agg(body order by id) from stories where player_id=p.id),'[]') end),
  'round',case when d.id is not null then json_build_object('id',d.id,'n',d.n,'text',st.body,'mine',st.player_id=p.id,
    'voted',exists(select 1 from votes where round_id=d.id and voter=p.id),
    'count',(select count(*) from votes where round_id=d.id),
    'author',case when d.revealed then st.player_id end,
    'votes',case when d.revealed then (select json_agg(json_build_object('voter',voter,'pick',pick)) from votes where round_id=d.id) end) end,
  'review',case when p.is_host and r.status='lobby' then (select json_agg(json_build_object('id',id,'body',body) order by id) from stories where room_id=r.id) end,
  'players',(with res as (
     select o.player_id author, v.voter, v.pick=o.player_id ok, ro.id rid from rounds ro join stories o on o.id=ro.story_id join votes v on v.round_id=ro.id where ro.room_id=r.id and ro.revealed),
    bonus as (select author, case when bool_and(not ok) then 100 when count(*) filter(where not ok)*2>count(*) then 50 else 0 end b from res group by rid,author),
    sc as (select q.id,q.name,q.submitted,q.seen>now()-interval '12 seconds' online,
     (select count(*) from res where voter=q.id and ok) correct,
     (select count(*) from bonus where author=q.id and b>0) fooled,
     q.adjust+100*(select count(*) from res where voter=q.id and ok)+coalesce((select sum(b) from bonus where author=q.id),0) score
     from players q where q.room_id=r.id)
    select json_agg(x order by x.rank,x.name) from (select *,rank() over(order by score desc) from sc) x));
end $$;

revoke all on rooms,players,stories,rounds,votes from anon,authenticated;
revoke all on function enter_room(text,text), act(uuid,text,jsonb), get_state(uuid) from public;
grant execute on function enter_room(text,text), act(uuid,text,jsonb), get_state(uuid) to anon,authenticated;
