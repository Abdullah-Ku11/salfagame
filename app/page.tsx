'use client';
import { createClient, RealtimeChannel } from '@supabase/supabase-js';
import { useCallback, useEffect, useRef, useState } from 'react';

const db = createClient(process.env.NEXT_PUBLIC_SUPABASE_URL!, process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY!);
const arabic = (m: string) => (/[\u0600-\u06FF]/.test(m) ? m : 'تعذر الاتصال، حاول مرة أخرى');

export default function Game() {
  const [token, setToken] = useState('');
  const [s, setS] = useState<any>(null);
  const [err, setErr] = useState('');
  const [name, setName] = useState('');
  const [code, setCode] = useState('');
  const [texts, setTexts] = useState(['', '', '']);
  const [pick, setPick] = useState('');
  const channel = useRef<RealtimeChannel | null>(null);

  useEffect(() => {
    setToken(localStorage.getItem('salfa') ?? '');
    setCode(new URLSearchParams(location.search).get('code') ?? '');
  }, []);

  const load = useCallback(async () => {
    if (!token) return;
    const { data, error } = await db.rpc('get_state', { p_token: token });
    if (error) return setErr(arabic(error.message));
    setS(data);
    const saved: string[] = data.me.stories ?? [];
    if (saved.length) setTexts(old => old.every(x => !x) ? [...saved, '', ''].slice(0, Math.max(3, saved.length)) : old);
  }, [token]);

  useEffect(() => { load(); const t = setInterval(load, 3000); return () => clearInterval(t); }, [load]);
  useEffect(() => {
    if (!s?.code) return;
    const c = db.channel('room-' + s.code).on('broadcast', { event: 'ping' }, () => load()).subscribe();
    channel.current = c;
    return () => { db.removeChannel(c); };
  }, [s?.code, load]);
  useEffect(() => { setPick(''); }, [s?.round?.id]);
  useEffect(() => {
    const t = setInterval(() => setS((v: any) => v?.status === 'voting' && v.left > 0 ? { ...v, left: v.left - 1 } : v), 1000);
    return () => clearInterval(t);
  }, []);

  const ping = () => channel.current?.send({ type: 'broadcast', event: 'ping', payload: {} });
  async function act(action: string, arg?: object) {
    setErr('');
    const { error } = await db.rpc('act', { p_token: token, p_action: action, p_arg: arg ?? null });
    if (error) return setErr(arabic(error.message));
    ping();
    if (action === 'leave') return home();
    load();
  }
  async function enter(join: boolean) {
    setErr('');
    if (join && !code.trim()) return setErr('اكتب رمز الغرفة');
    const { data, error } = await db.rpc('enter_room', { p_name: name, p_code: join ? code : null });
    if (error) return setErr(arabic(error.message));
    localStorage.setItem('salfa', data.token); setToken(data.token);
  }
  const home = () => { localStorage.removeItem('salfa'); setToken(''); setS(null); setErr(''); };

  if (!s) return (
    <main>
      <h1>مين صاحب السالفة؟</h1>
      <p>كل واحد عنده سالفة.. تقدر تعرف مين صاحبها؟</p>
      {err && <p className="err">{err}</p>}
      <input placeholder="اسمك" maxLength={20} value={name} onChange={e => setName(e.target.value)} />
      <button onClick={() => enter(false)}>إنشاء غرفة جديدة</button>
      <input placeholder="رمز الغرفة" value={code} onChange={e => setCode(e.target.value)} />
      <button className="alt" onClick={() => enter(true)}>الانضمام إلى غرفة</button>
      {token && <button className="alt" onClick={home}>مسح الجلسة السابقة</button>}
      <p>اكتبوا سوالفكم، ثم خمّنوا صاحب كل سالفة.</p>
    </main>
  );

  const { me, round, players, status } = s;
  const nameOf = (id: string) => players.find((p: any) => p.id === id)?.name;
  return (
    <main>
      <h2>رمز الغرفة: {s.code}</h2>
<button className="alt" onClick={home}>🚪 الخروج من الغرفة</button>
      {err && <p className="err">{err}</p>}

      {status === 'lobby' && <>
<button className="alt" onClick={async () => {
  const link = `${location.origin}?code=${s.code}`;
  try {
    if (navigator.clipboard?.writeText) {
      await navigator.clipboard.writeText(link);
    } else {
      const el = document.createElement('textarea');
      el.value = link;
      document.body.appendChild(el);
      el.select();
      document.execCommand('copy');
      el.remove();
    }
    alert('تم نسخ رابط الدعوة');
  } catch {
    alert(`انسخ الرابط يدويًا: ${link}`);
  }
}}>نسخ رابط الدعوة</button>        {texts.map((t, i) => <div key={i}>
          <textarea maxLength={500} placeholder={`السالفة ${i + 1}`} value={t} onChange={e => setTexts(texts.map((x, j) => j === i ? e.target.value : x))} />
          {texts.length > 3 && <button className="alt" onClick={() => setTexts(texts.filter((_, j) => j !== i))}>حذف</button>}
        </div>)}
        {texts.length < 10 && <button className="alt" onClick={() => setTexts([...texts, ''])}>+ إضافة سالفة أخرى</button>}
        <button onClick={() => act('stories', texts)}>{me.submitted ? 'تحديث السوالف' : 'إرسال السوالف'}</button>
        {me.submitted && me.stories.length < 3 && <p className="err">عدد سوالفك المقبولة أقل من 3، أكملها وأعد الإرسال.</p>}
        {me.submitted && me.stories.length >= 3 && <p>تم إرسال سوالفك بنجاح. بانتظار الهوست.</p>}
        {me.host ? <div className="card">
          <label>وقت التصويت
            <select value={s.secs} onChange={e => act('settings', { secs: +e.target.value, rounds: s.rounds ?? 0 })}>
              {[15, 30, 45, 60, 0].map(n => <option key={n} value={n}>{n ? `${n} ثانية` : 'بدون مؤقت'}</option>)}
            </select></label>
          <label>عدد الجولات (0 = الكل)
            <input type="number" min={0} value={s.rounds ?? 0} onChange={e => act('settings', { secs: s.secs, rounds: +e.target.value })} /></label>
          <details><summary>مراجعة السوالف ({s.review?.length ?? 0})</summary>
            {s.review?.map((x: any) => <p key={x.id}>{x.body} <button className="alt" onClick={() => act('delete', { id: x.id })}>حذف</button></p>)}
          </details>
          <button onClick={() => act('next')}>بدء اللعبة</button>
        </div> : <button className="alt" onClick={() => act('leave')}>مغادرة الغرفة</button>}
      </>}

      {round && status !== 'finished' && <>
        <p>الجولة {round.n}{s.rounds ? ` من ${s.rounds}` : ''}</p>
        <div className="card story">{round.text}</div>
        {status === 'paused' && <p>اللعبة متوقفة مؤقتًا</p>}
        {status === 'voting' && <>
          {s.secs > 0 && <h2>{s.left > 0 ? s.left : 'انتهى الوقت، بانتظار الهوست'}</h2>}
          {round.mine ? <p>هذه سالفتك 🤫</p> : round.voted ? <p>تم تسجيل تصويتك.</p> : <>
            {players.map((p: any) =>
              <button key={p.id} className={pick === p.id ? '' : 'alt'} onClick={() => setPick(p.id)}>{p.name}</button>)}
            <button disabled={!pick} onClick={() => act('vote', { pick, round: round.id })}>تأكيد التصويت</button>
          </>}
          {me.host && <p>صوّت {round.count} من {players.length - 1}</p>}
        </>}
        {status === 'reveal' && <div className="card reveal">
          <p>صاحب السالفة هو…</p><h1>{nameOf(round.author)}!</h1>
          {players.map((p: any) => {
            const v = round.votes?.filter((x: any) => x.pick === p.id) ?? [];
            return v.length > 0 && <p key={p.id}>{p.name}: {Math.round(v.length * 100 / round.votes.length)}٪ ({v.map((x: any) => nameOf(x.voter)).join('، ')})</p>;
          })}
        </div>}
      </>}
      {status === 'reveal' && !round && <p>تم تخطي السالفة.</p>}
      {status === 'finished' && <h1 className="reveal">🎉 النتائج النهائية 🎉</h1>}

      <div className="card">{players.map((p: any) => <p key={p.id}>
        {status === 'lobby' ? (p.submitted ? '✅' : '✍️') : `${p.rank}.`} {p.name} {p.online ? '🟢' : '⚪'}
        {status !== 'lobby' && <b> {p.score} نقطة · صح {p.correct} · خدع {p.fooled}</b>}
        {me.host && status !== 'lobby' && <>
          <button className="mini" onClick={() => act('adjust', { id: p.id, points: 50 })}>+50</button>
          <button className="mini" onClick={() => act('adjust', { id: p.id, points: -50 })}>−50</button></>}
      </p>)}</div>

      {me.host && <>
        {status === 'voting' && <><button onClick={() => act('reveal')}>إنهاء التصويت وكشف الإجابة</button>
          <button className="alt" onClick={() => act('pause')}>إيقاف مؤقت</button>
          {s.secs > 0 && <button className="alt" onClick={() => act('extend')}>تمديد 15 ثانية</button>}</>}
        {status === 'paused' && <button onClick={() => act('resume')}>استئناف</button>}
        {(status === 'voting' || status === 'paused') && <button className="alt" onClick={() => act('skip')}>تخطي السالفة</button>}
        {status === 'reveal' && <button onClick={() => act('next')}>الجولة التالية</button>}
        {status !== 'lobby' && status !== 'finished' && <button className="alt" onClick={() => act('finish')}>إنهاء اللعبة</button>}
        {status === 'finished' && <button onClick={() => act('again')}>لعبة جديدة بنفس اللاعبين</button>}
      </>}
      {status === 'finished' && <button className="alt" onClick={home}>العودة للرئيسية</button>}
    </main>
  );
}
