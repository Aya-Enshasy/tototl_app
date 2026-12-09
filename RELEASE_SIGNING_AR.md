# توقيع نسخة TOTOTL الخاصة بالعميل

**مهم:** النسخة السابقة كانت تستخدم مفتاح Debug في بناء Release. تمت إزالة ذلك الربط.

لا ترسلي APK أو AAB إنتاجيًا قبل امتلاك العميل مفتاح توقيع خاص به وحفظه نسخة احتياطية آمنة.

1. على Windows، أنشئي المفتاح باستخدام `keytool` من JDK، واحفظيه خارج Git والمشروع:

   ```powershell
   keytool -genkeypair -v -keystore C:\secure\tototl-client-upload.jks -keyalg RSA -keysize 3072 -validity 10000 -alias tototl-upload
   ```

2. أنشئي ملف `android/key.properties` **على جهازك فقط**. لا ترفعيه ولا تشاركيه في ZIP أو المحادثات:

   ```properties
   storeFile=C:/secure/tototl-client-upload.jks
   storePassword=YOUR_PRIVATE_PASSWORD
   keyAlias=tototl-upload
   keyPassword=YOUR_PRIVATE_PASSWORD
   ```

   **الاسم والمعلمات أمثلة**؛ استخدمي مفاتيح وبيانات العميل. تحققي من مسار `storeFile`، إذ يقيّمه Gradle نسبيًا إلى مجلد `android/app` عند عدم استخدام مسار مطلق.

3. شغّلي `flutter analyze` و`flutter test`، ثم `flutter build appbundle --release` أو `flutter build apk --release` بعد نجاح التحليل والتجارب.

4. تحققي من توقيع ملف الـAPK باستخدام أداة `apksigner verify --verbose <apk>`، وقارني شهادة التوقيع مع شهادة العميل.

**المراجعة التشغيلية قبل التسليم:** حسابات منفصلة لكل دور، اختبار Stripe في وضع تجريبي، إرسال FCM من السيرفر الحقيقي، رسائل Pusher على جهازين، استجابة الصور، تحوّل اللغات الثلاث، ودورة العقد كاملة. يجب الاحتفاظ بتقرير نتائج الاختبارات.

لا تحتوي الحزمة على Keystore إنتاجي أو أسرار دفع.
