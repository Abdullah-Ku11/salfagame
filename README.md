# مين صاحب السالفة؟
## الإعداد
1. أنشئ مشروعًا في supabase.com، ثم الصق `supabase/schema.sql` في SQL Editor وشغّله.
2. انسخ `.env.example` إلى `.env.local` وضع رابط المشروع ومفتاح publishable (لا تحتاج المفتاح السري).
3. محليًا: `npm install` ثم `npm run dev` وافتح http://localhost:3000
## النشر
ارفع المجلد إلى GitHub، استورده في Vercel، أضف المتغيرين، ثم Deploy.
## الترقية من النسخة السابقة
شغّل `supabase/reset.sql` (يحذف البيانات) ثم `supabase/schema.sql`.
## الاختبارات
- قاعدة البيانات: الصق `supabase/test.sql` في SQL Editor. لم يُنفَّذ بعد.
- النوع والبناء: `npm install` ثم `npm run build`. لم يُنفَّذ بعد.
- يدويًا على 5 أجهزة: Realtime، عداد المؤقت، إغلاق المتصفح وعودة الهوست، نسخ الرابط، شكل الشاشات على iPhone وAndroid.
## غير منفذ بعد
الأصوات، Framer Motion، Tailwind، Confetti، تحديد معدل الطلبات، وصفحات منفصلة لكل مرحلة.
