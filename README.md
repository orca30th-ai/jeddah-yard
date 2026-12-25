# Jeddah Yard — النسخة الإلكترونية (GitHub Pages + Supabase)

نسخة مستقلة من نظام الساحة يستخدمها الموظفون **بدون حساب Claude**، كلٌّ باسم مستخدم وكلمة مرور خاصة به.
النظام الحالي في Claude **يبقى كما هو** ولا يتغيّر فيه شيء؛ هذه نسخة منفصلة.

| الخدمة | الدور | الرابط |
|---|---|---|
| GitHub | استضافة صفحة النظام مجاناً | https://github.com/signup |
| GitHub Pages | نشر الصفحة كرابط | https://docs.github.com/pages |
| Supabase | قاعدة البيانات + تسجيل دخول الموظفين | https://supabase.com/dashboard/sign-up |
| أسعار Supabase (الخطة المجانية) | للاطلاع | https://supabase.com/pricing |

> تنبيه الخطة المجانية: مشروع Supabase المجاني **يتوقف مؤقتاً بعد أسبوع بلا استخدام**. الاستخدام اليومي يمنع ذلك، وإن توقف تضغط **Restore** في لوحة Supabase ولا تضيع البيانات.
> مستودع GitHub المجاني **عام**: الكود ظاهر للناس، لكن **البيانات ليست فيه**؛ هي محمية في Supabase ولا يراها إلا من له حساب ودور.

---

## الخطوة 1 — إنشاء مشروع Supabase
1. سجّل في https://supabase.com/dashboard/sign-up (يمكن بحساب GitHub).
2. **New project** ← الاسم: `jeddah-yard` ← اختر كلمة مرور لقاعدة البيانات واحفظها ← المنطقة: أقرب منطقة (مثلاً Frankfurt أو Mumbai) ← **Create**.
3. انتظر دقيقتين حتى يجهز.

## الخطوة 2 — تجهيز الجداول والصلاحيات
1. من القائمة: **SQL Editor** ← **New query**.
2. افتح ملف `schema.sql`، انسخ كل محتواه، الصقه، واضغط **Run**. (آمن لو أعدت تشغيله؛ لا يحذف شيئاً.)

## الخطوة 3 — إعداد تسجيل الدخول
1. **Authentication** ← **Sign In / Providers** ← **Email**: أطفئ **Confirm email** واحفظ.
   (لأن الموظفين يدخلون باسم مستخدم وليس بريداً حقيقياً.)
2. **Authentication** ← **Users** ← **Add user** ← **Create new user**:
   - Email: `amir@yard.app` — Password: كلمتك — فعّل **Auto Confirm User** ← **Create**.
3. ارجع إلى **SQL Editor** ونفّذ هذا السطر لتصبح المدير:
   ```sql
   insert into public.profiles (id, username, role)
   select id, 'AMIR', 'admin' from auth.users where email = 'amir@yard.app'
   on conflict (id) do update set role = 'admin';
   ```
4. ثم شغّل بنفس الطريقة ملف `supabase/signup-otp.sql`، وبعده `supabase/owner.sql` (يجعل أول مدير هو **المالك**، ولا يستطيع أي مدير آخر حذفه أو تغييره).
5. ثم `supabase/subscription.sql` (الاشتراك: بدون تاريخ نهاية يبقى النظام مفتوحاً دائماً).

## الخطوة 4 — ربط الصفحة بقاعدة البيانات
1. **Project Settings** ← **API** (أو زر **Connect** أعلى الصفحة): انسخ **Project URL** و **anon public key**.
2. افتح `config.js` والصقهما بين علامتي التنصيص في `url` و `key`.

## الخطوة 5 — النشر على GitHub Pages
1. سجّل في https://github.com/signup.
2. **New repository** ← الاسم `jeddah-yard` ← **Public** ← **Create repository**.
3. **uploading an existing file** ← اسحب كل ملفات هذا المجلد (index.html, config.js, schema.sql, manifest.webmanifest, sw.js, icon-192.png, icon-512.png, README.md) ← **Commit changes**.
4. **Settings** ← **Pages** ← Source: **Deploy from a branch** ← Branch: `main` / `(root)` ← **Save**.
5. بعد دقيقة يظهر الرابط: `https://اسم-حسابك.github.io/jeddah-yard/` — هذا رابط النظام للجميع.

## الخطوة 6 — نقل بياناتك (بدون أي تغيير على الأصل)
1. في النظام الحالي داخل Claude: الترس ⚙ ← **Data** ← **Download transfer file (for the web version)**.
   هذا **يقرأ فقط** وينزّل نسخة من كل السيارات والحركات والإعدادات (بدون كلمات المرور).
2. افتح رابط GitHub الجديد وادخل بـ `AMIR` وكلمتك.
3. الترس ⚙ ← **Data** ← **Import transfer file** ← اختر الملف.
   - الاستيراد يعمل **فقط إذا كانت القاعدة الجديدة فارغة**، فلا يمكن أن يكتب فوق بيانات موجودة.
4. تأكد أن عدد السيارات في المخزون مطابق للنظام القديم.

## الخطوة 7 — إضافة الموظفين
الترس ⚙ ← **Users**: اكتب اسم المستخدم وكلمة المرور واختر الدور:
- **Entry clerk** — تطبيق صغير لتسجيل الشاصات مسبقاً (تظهر في المخزون: بانتظار الدخول).
- **Exit clerk** — شاشة البوابة مقفلة على **الخروج** فقط.
- **Full access** — كل الشاشات بدون إدارة المستخدمين والإعدادات.
- **Admin** — كل شيء.

إعادة تعيين كلمة مرور موظف: Supabase ← Authentication ← Users ← المستخدم ← **Reset password** / **Update user**.
إيقاف موظف: **Remove** في قائمة المستخدمين (يسحب الدور فوراً).

## على الجوال
افتح الرابط في Chrome/Safari ← **Add to Home screen** فيصبح كتطبيق. القارئ الضوئي (Scanner) يعمل كما في النظام الحالي، والكاميرا كذلك.

## تحديثات لاحقة
أي تعديل أجهّزه لك تستبدل به ملف `index.html` في GitHub (Add file ← Upload files) فيصل للجميع خلال دقيقة.

## إشعارات الجوال حتى لو كان التطبيق مغلقاً (مرة واحدة فقط)
تصل للموظف إشعارات **طلبات الخروج** و**التحديثات الجديدة** حتى لو كان التطبيق مغلقاً.
1. **SQL Editor** ← **New query** ← انسخ الجزء **8)** من آخر ملف `schema.sql` ← **Run**.
2. **Edge Functions** ← **Deploy a new function** ← **Via Editor** ← الاسم: `push` ← احذف المثال والصق محتوى الملف `supabase/functions/push/index.ts` ← **Deploy function**.
3. افتح الدالة `push` ← **Details** (أو Settings) ← أطفئ **Verify JWT** (أو Enforce JWT verification) ← **Save**. الدالة تتحقق من المدير بنفسها.
4. على كل جوال: افتح النظام ← **Add to Home screen** (ضروري في iPhone، iOS 16.4 أو أحدث) ← سجّل الدخول ← اضغط أي مكان ← **سماح** للإشعارات.
لا توجد مفاتيح تنسخها: مفاتيح الإشعارات تُنشأ تلقائياً في قاعدة البيانات أول مرة.
عند نشر نسخة جديدة يرسل GitHub تلقائياً إشعار "تحديث جديد" لكل المستخدمين (ملف `.github/workflows/notify-update.yml`).

## صور الخلفية
`bg-warehouse.webp` و`bg-car.webp` مشهدان ثلاثيا الأبعاد مصنوعان خصيصاً لنظام Azones، بلا أسماء ولا شعارات ولا كتابة.
Car model based on "Car Concept" (Khronos glTF Sample Assets, © Darmstadt Graphics Group / Eric Chadwick, original by Unity Fan, CC0), licensed [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/); logos and licence plate removed, materials changed.

## نسخة جديدة لشركة مستأجرة
1. مشروع Supabase جديد، ثم **Authentication ← Users ← Add user** (حساب المالك، مع Auto Confirm)، وإيقاف **Confirm email**.
2. `python3 tools/make_sql.py > file.sql` (أو مع `demo` لبيانات وهمية) وتشغيل الملف في SQL Editor.
3. `python3 tools/make_copy.py اسم-النسخة رابط-المشروع المفتاح-العام "العنوان"` ثم النشر. بعد كل تحديث: `python3 tools/make_copy.py اسم-النسخة`.

Pictures and sign-in film (`bg-yard.webp`, `login.mp4`, `login.jpg`): made from Pexels photos 41651571, 1606957, 34539243, 5360013, 11053643 and videos 41650544, 4293960, 4296840, 4292579 (Pexels licence); company marks and plates removed.
