-- شغّله في SQL Editor بعد schema.sql. النجاح = "Success"، وأي فشل يظهر كخطأ FAIL. لا يترك بيانات.
begin;
create function pg_temp.must_fail(q text, label text) returns void language plpgsql as $f$
begin begin execute q; exception when others then return; end; raise exception 'FAIL: %',label; end $f$;
create function pg_temp.ok(c boolean, label text) returns void language plpgsql as $f$
begin if c is not true then raise exception 'FAIL: %',label; end if; end $f$;
do $t$
declare j json; tok uuid[]; ids uuid[]; v_code text; v_room uuid; other uuid; s jsonb; i int; k int; a int; v_round uuid; v_story uuid;
 pts int[]:=array[0,0,0,0,0]; body text:='["سالفة تجريبية أولى","سالفة تجريبية ثانية","سالفة تجريبية ثالثة"]';
begin
 j:=enter_room('لاعب1'); v_code:=j->>'code'; tok:=array[(j->>'token')::uuid];
 for i in 2..5 loop tok:=tok||(enter_room('لاعب'||i,v_code)->>'token')::uuid; end loop;
 for i in 1..5 loop ids:=ids||(select id from players where token=tok[i]); end loop;
 select id into v_room from rooms where code=v_code;
 perform pg_temp.must_fail(format('select enter_room(%L,%L)','لاعب1',v_code),'اسم مكرر');
 perform pg_temp.must_fail('select enter_room(''زيد'',''XXXXXX'')','غرفة غير موجودة');
 perform pg_temp.must_fail(format('select act(%L,%L)',tok[1],'next'),'بدء بلا سوالف');
 perform pg_temp.must_fail(format('select act(%L,%L,%L)',tok[2],'stories','["سالفة طويلة بما يكفي"]'),'أقل من 3');
 perform pg_temp.must_fail(format('select act(%L,%L)',tok[2],'stories'),'سوالف فارغة');
 for i in 1..5 loop perform act(tok[i],'stories',body::jsonb); end loop;
 perform act(tok[1],'delete',jsonb_build_object('id',(select id from stories where player_id=ids[2] limit 1)));
 perform pg_temp.must_fail(format('select act(%L,%L)',tok[1],'next'),'بدء بعد الحذف');
 perform act(tok[2],'stories',body::jsonb);
 perform pg_temp.must_fail(format('select act(%L,%L)',tok[2],'next'),'غير الهوست يبدأ');
 perform pg_temp.must_fail(format('select act(%L,%L)',tok[1],'reveal'),'كشف من الانتظار');

 -- 4 جولات: (صحيح واحد => +50) (الكل خطأ => +100) (اثنان صحيحان => 0) (بلا تصويت => 0)
 for k in 1..4 loop
  perform act(tok[1],'next');
  select r.round_id, o.player_id into v_round, v_story from rooms r join rounds d on d.id=r.round_id join stories o on o.id=d.story_id where r.id=v_room;
  a:=array_position(ids,v_story);
  s:=get_state(tok[1])::jsonb;
  perform pg_temp.ok((s->'round'->>'author') is null and (s->'round'->>'votes') is null,'تسريب قبل الكشف');
  perform pg_temp.ok(position(tok[2]::text in s::text)=0,'تسريب رمز جلسة');
  perform pg_temp.must_fail(format('select act(%L,%L,%L)',tok[a],'vote',jsonb_build_object('round',v_round,'pick',ids[a])),'صاحب السالفة يصوت');
  if k<4 then
   i:=0;
   for n in 1..5 loop
    continue when n=a; i:=i+1;
    if (k=1 and i=1) or (k=3 and i<=2) then
     perform act(tok[n],'vote',jsonb_build_object('round',v_round,'pick',ids[a])); pts[n]:=pts[n]+100;
    else
     perform act(tok[n],'vote',jsonb_build_object('round',v_round,'pick',ids[n])); -- التصويت للنفس
    end if;
    perform pg_temp.must_fail(format('select act(%L,%L,%L)',tok[n],'vote',jsonb_build_object('round',v_round,'pick',ids[a])),'تصويت مكرر');
   end loop;
   if k=1 then pts[a]:=pts[a]+50; elsif k=2 then pts[a]:=pts[a]+100; end if;
  end if;
  perform act(tok[1],'reveal');
  perform pg_temp.ok((get_state(tok[2])::jsonb->'round'->>'author')::uuid=ids[a],'الكشف');
  perform pg_temp.must_fail(format('select act(%L,%L,%L)',tok[case when a=1 then 2 else 1 end],'vote',jsonb_build_object('round',v_round,'pick',ids[1])),'تصويت بعد الكشف');
 end loop;

 s:=get_state(tok[1])::jsonb;
 perform pg_temp.ok(jsonb_array_length(s->'players')=5,'ظهور الجميع');
 for i in 1..5 loop
  perform pg_temp.ok((select (x->>'score')::int=pts[i] and (x->>'rank')::int=1+(select count(*) from unnest(pts) u where u>pts[i])
   from jsonb_array_elements(s->'players') x where (x->>'id')::uuid=ids[i]),'النقاط أو التعادل');
 end loop;

 -- إيقاف واستئناف وتخطي
 perform act(tok[1],'next'); perform act(tok[1],'pause');
 v_round:=(select round_id from rooms where id=v_room);
 perform pg_temp.must_fail(format('select act(%L,%L,%L)',tok[1],'vote',jsonb_build_object('round',v_round,'pick',ids[1])),'تصويت أثناء الإيقاف');
 perform act(tok[1],'resume');
 perform pg_temp.ok((select status='voting' from rooms where id=v_room),'الاستئناف');
 perform act(tok[1],'skip');
 while (select status from rooms where id=v_room)<>'finished' loop
  perform act(tok[1],'next');
  if (select status from rooms where id=v_room)='voting' then perform act(tok[1],'reveal'); end if;
 end loop;
 perform pg_temp.ok((select count(*)=15 and count(distinct story_id)=15 from rounds where room_id=v_room),'تكرار أو نقص السوالف');

 -- غرفة أخرى لا تؤثر
 other:=(enter_room('غريب')->>'token')::uuid;
 perform act(other,'adjust',jsonb_build_object('id',ids[2],'points',500));
 perform pg_temp.ok((select adjust=0 from players where id=ids[2]),'تعديل عبر غرفة أخرى');
 perform pg_temp.must_fail(format('select act(%L,%L,%L)',tok[2],'adjust',jsonb_build_object('id',ids[2],'points',500)),'لاعب يعدل نقاطه');

 -- الاتصال
 update players set seen=now()-interval '1 minute' where id=ids[3];
 perform pg_temp.ok((select not (x->>'online')::boolean from jsonb_array_elements(get_state(tok[1])::jsonb->'players') x where (x->>'id')::uuid=ids[3]),'غير متصل');
 perform pg_temp.ok((select (x->>'online')::boolean from jsonb_array_elements(get_state(tok[3])::jsonb->'players') x where (x->>'id')::uuid=ids[3]),'العودة');

 perform act(tok[1],'again');
 for i in 6..20 loop perform enter_room('لاعب'||i,v_code); end loop;
 perform pg_temp.must_fail(format('select enter_room(%L,%L)','زائد',v_code),'أكثر من 20');

 -- صلاحيات الزائر المباشرة
 set local role anon;
 begin perform 1 from stories; raise exception 'FAIL: قراءة السوالف'; exception when insufficient_privilege then null; end;
 begin perform 1 from votes; raise exception 'FAIL: قراءة الأصوات'; exception when insufficient_privilege then null; end;
 begin update players set adjust=999; raise exception 'FAIL: تعديل النقاط'; exception when insufficient_privilege then null; end;
 perform get_state(tok[1]);
 reset role;
end $t$;
rollback;
