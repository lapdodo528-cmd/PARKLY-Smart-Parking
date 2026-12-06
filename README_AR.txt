PARKLY – Cloud Ready Edition
================================

هذه النسخة مكتملة من ناحية ملفات التطبيق وقاعدة البيانات والصلاحيات وسير العمل، ومهيأة للربط والنشر ضمن مشروع Cloud Computing – PaaS. تشغيلها على الإنترنت يتطلب إنشاء مشروع Supabase خاص بالفريق وإضافة بياناته؛ لا يمكن وضع مفاتيح مشروع غير مملوك لكم أو إنشاء حسابات الفريق دون بياناتكم.
- Web application: HTML / CSS / JavaScript
- Cloud database: Supabase PostgreSQL
- CRUD: إدارة مواقف السيارات والحجوزات وسجلات الدفع
- Authentication: Sign up / Log in / Log out عبر Supabase Auth
- Access control: PostgreSQL Row Level Security (RLS)
- Ready for deployment to GitHub Pages أو استضافة مناسبة

مهم: الموقع لا يتصل بقاعدة البيانات قبل وضع بيانات مشروع Supabase في app.js.
ولا يمكن إنشاء حسابات الموظفات وكلمات مرورهن نيابة عنكن؛ كل واحدة تسجل حسابها بنفسها ثم يتم تعيين دورها من SQL Editor.

الخطوات:

1) إنشاء Supabase
- افتحي https://supabase.com وسجلي الدخول.
- أنشئي مشروعًا مجانيًا جديدًا.
- من Project Settings > API انسخي Project URL و anon/public key.
- افتحي app.js وضعيهما مكان:
  PASTE_YOUR_SUPABASE_PROJECT_URL
  PASTE_YOUR_SUPABASE_ANON_KEY
- لا تضعي service_role key في الموقع أبدًا.

2) إنشاء قاعدة البيانات
- افتحي SQL Editor في Supabase.
- افتحي الملف supabase_setup.sql وانسخي كل محتواه إلى SQL Editor.
- اضغطي Run.
- سينشئ الجداول: profiles, parking_slots, bookings, payments, gate_logs.
- سيضيف 12 موقفًا تجريبيًا.
- سيجهز سياسات RLS وصلاحيات منفصلة للأدوار.
- سيضيف عمليات قاعدة بيانات آمنة (RPC) لإنشاء الحجز ومنع تداخل الحجوزات، ومراجعة الطلب، وتسجيل الدخول والخروج بشكل ذري.

3) إنشاء الحسابات
- شغلي الموقع عبر VS Code Live Server.
- أنشئي حسابات الفريق من زر Get started باستخدام البريد وكلمة مرور من اختيار كل طالبة.
- إذا كان إعداد Supabase يطلب تأكيد البريد، افتحي رسالة التأكيد أولًا.
- بعد التسجيل، كل حساب يبدأ بصلاحية customer.
- من Supabase > SQL Editor عيّني الأدوار باستخدام عبارات UPDATE الموجودة في آخر supabase_setup.sql:
  admin
  booking_officer
  payment_officer
  gate_officer
- استخدمي البريد الحقيقي لكل حساب بدل الأمثلة، ثم سجلي الخروج والدخول مجددًا.
- لا تسمحي للمستخدم باختيار دور Admin أو Staff من صفحة التسجيل.

4) التشغيل محليًا
- ضعي الملفات index.html و style.css و app.js في مجلد واحد.
- افتحي المجلد في VS Code.
- ثبتي إضافة Live Server إذا لم تكن موجودة.
- اضغطي بزر الفأرة الأيمن على index.html ثم Open with Live Server.

5) سير العمل
- Customer: ينشئ حجزًا ويشاهد حجوزاته.
- Booking Officer: يراجع الطلب ويوافق أو يرفض من خلال عملية قاعدة بيانات آمنة. عند الموافقة ينشأ سجل دفع تجريبي تلقائيًا.
- Payment Officer: يؤكد الدفع التجريبي أو يسجل Refund.
- Gate Officer: يبحث برقم الحجز، ويتحقق من الموافقة والدفع، ويسجل دخول السيارة وخروجها. تُحدّث حالة الموقف وسجل الحركة وحالة الحجز ضمن عملية واحدة، وتظهر رسالة واضحة عند فشل أي شرط.
- Admin: يدير المواقف ويشاهد الحجوزات والمدفوعات والبوابة والفريق والتقارير.

6) النشر على GitHub Pages
- ارفعي ملفات الموقع إلى GitHub repository.
- من Settings > Pages اختاري Deploy from a branch.
- اختاري main و /root ثم Save.
- انتظري رابط النشر.
- ضعي إعدادات Supabase في app.js قبل النشر.

تنبيهات مهمة:
- الدفع في هذا المشروع تجريبي فقط؛ لا يتم خصم أموال حقيقية.
- لا يوجد تكامل فعلي مع بوابة أو حساس مواقف؛ حركة الدخول والخروج تسجل من لوحة Gate Officer.
- Supabase URL و anon/public key مخصصان للواجهة ويمكن استخدامهما مع RLS مضبوط. لا تضعي service_role key أو كلمات مرور داخل GitHub.
- منع النظام الحجز المتداخل لنفس الموقف في الفترات الزمنية المتعارضة على مستوى قاعدة البيانات، وليس في المتصفح فقط.
- يجب اختبار السياسات بحسابات الأدوار المختلفة قبل التسليم النهائي.
- في حال تفعيل تأكيد البريد، يجب إعداد Site URL و Redirect URLs من Authentication > URL Configuration في Supabase.
- يمكن للدكتورة فتح الموقع من الرابط، لكن كل مستخدم يحتاج حسابًا واتصال إنترنت.
