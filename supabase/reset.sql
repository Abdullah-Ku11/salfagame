-- تحذير: يحذف كل بيانات اللعبة. للترقية من النسخة السابقة فقط.
drop table if exists votes,rounds,stories,players,rooms cascade;
drop function if exists enter_room(text,text), act(uuid,text,jsonb), get_state(uuid);
