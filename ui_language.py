"""English source messages and offline translations. Only translate UI literals."""

import os
import tempfile
from pathlib import Path

LANGUAGES = ("en", "de", "tr", "ar")
NAMES = ("English", "Deutsch", "Türkçe", "العربية")
# English key -> German, Turkish, Arabic
MESSAGES = {
    "Check runtime": (
        "Laufzeit prüfen",
        "Çalışma zamanını denetle",
        "فحص بيئة التشغيل",
    ),
    "Checking runtime": (
        "Laufzeit wird geprüft",
        "Çalışma zamanı denetleniyor",
        "جارٍ فحص بيئة التشغيل",
    ),
    "Runtime verified": (
        "Laufzeit bestätigt",
        "Çalışma zamanı doğrulandı",
        "تم التحقق من بيئة التشغيل",
    ),
    "Runtime not verified": (
        "Laufzeit nicht bestätigt",
        "Çalışma zamanı doğrulanmadı",
        "لم يتم التحقق من بيئة التشغيل",
    ),
    "approved": ("freigegeben", "onaylandı", "معتمد"),
    "invalid": ("ungültig", "geçersiz", "غير صالح"),
    "missing": ("fehlt", "eksik", "مفقود"),
    "unsupported": ("nicht unterstützt", "desteklenmiyor", "غير مدعوم"),
    "not-required": ("nicht erforderlich", "gerekli değil", "غير مطلوب"),
    "Overview": ("Übersicht", "Genel bakış", "نظرة عامة"),
    "Settings": ("Einstellungen", "Ayarlar", "الإعدادات"),
    "Model or provider": (
        "Modell oder Anbieter",
        "Model veya sağlayıcı",
        "النموذج أو المزوّد",
    ),
    "Appearance": ("Darstellung", "Görünüm", "المظهر"),
    "Matrix effect": ("Matrix-Effekt", "Matrix efekti", "تأثير ماتريكس"),
    "Accessibility": ("Barrierefreiheit", "Erişilebilirlik", "إمكانية الوصول"),
    "Reduce motion": ("Bewegung reduzieren", "Hareketi azalt", "تقليل الحركة"),
    "High contrast": ("Hoher Kontrast", "Yüksek karşıtlık", "تباين عالٍ"),
    "Text size": ("Textgröße", "Metin boyutu", "حجم النص"),
    "Update": ("Update", "Güncelleme", "التحديث"),
    "Check for updates": (
        "Nach Updates suchen",
        "Güncellemeleri denetle",
        "التحقق من وجود تحديثات",
    ),
    "Install update": ("Update installieren", "Güncellemeyi yükle", "تثبيت التحديث"),
    "About": ("Info", "Hakkında", "حول التطبيق"),
    "Checking GitHub…": (
        "GitHub wird geprüft …",
        "GitHub kontrol ediliyor…",
        "جارٍ التحقق من GitHub…",
    ),
    "Downloading and verifying update…": (
        "Update wird heruntergeladen und geprüft …",
        "Güncelleme indiriliyor ve doğrulanıyor…",
        "جارٍ تنزيل التحديث والتحقق منه…",
    ),
    "Package verification failed.": (
        "Paketprüfung fehlgeschlagen.",
        "Paket doğrulanamadı.",
        "فشل التحقق من الحزمة.",
    ),
    "Update check failed.": (
        "Updateprüfung fehlgeschlagen.",
        "Güncelleme denetimi başarısız.",
        "تعذّر التحقق من التحديث.",
    ),
    "Unknown function.": (
        "Unbekannte Funktion.",
        "Bilinmeyen işlev.",
        "وظيفة غير معروفة.",
    ),
    "Local request cancelled.": (
        "Lokale Anfrage abgebrochen.",
        "Yerel istek iptal edildi.",
        "أُلغي الطلب المحلي.",
    ),
    "Image missing or larger than 32 MiB.": (
        "Bild fehlt oder ist größer als 32 MiB.",
        "Görüntü yok veya 32 MiB sınırını aşıyor.",
        "الصورة مفقودة أو أكبر من 32 MiB.",
    ),
    "Image too large to preview.": (
        "Bild für Vorschau zu groß.",
        "Görüntü önizleme için çok büyük.",
        "الصورة كبيرة جدًا للمعاينة.",
    ),
    "Preview:": ("Vorschau:", "Önizleme:", "معاينة:"),
    "Could not save setting.": (
        "Einstellung konnte nicht gespeichert werden.",
        "Ayar kaydedilemedi.",
        "تعذّر حفظ الإعداد.",
    ),
    "Output": ("Ausgabe", "Çıktı", "المخرجات"),
    "Job status": ("Auftragsstatus", "Görev durumu", "حالة المهمة"),
    "OUTPUT / Ready": ("AUSGABE    /    Bereit", "ÇIKTI / Hazır", "المخرجات / جاهز"),
    "Choose a tool. Results and notes appear here.": (
        "Wähle eine Funktion. Ergebnisse und Hinweise erscheinen hier.",
        "Bir araç seçin. Sonuçlar ve notlar burada görünür.",
        "اختر أداة. تظهر النتائج والملاحظات هنا.",
    ),
    "Chat": ("Chat", "Sohbet", "الدردشة"),
    "Text tools": ("Textwerkzeuge", "Metin araçları", "أدوات النص"),
    "Text recognition": ("Texterkennung", "Metin tanıma", "التعرف على النص"),
    "Media": ("Medien", "Medya", "الوسائط"),
    "Models & apps": (
        "Modelle & Apps",
        "Modeller ve uygulamalar",
        "النماذج والتطبيقات",
    ),
    "Diagnostics": ("Diagnose", "Tanılama", "التشخيص"),
    "Copy output": ("Ausgabe kopieren", "Çıktıyı kopyala", "نسخ المخرجات"),
    "Clear output": ("Ausgabe leeren", "Çıktıyı temizle", "مسح المخرجات"),
    "Wait for the current operation to finish.": (
        "Warte bitte auf den laufenden Vorgang.",
        "Geçerli işlemin bitmesini bekleyin.",
        "انتظر حتى تنتهي العملية الحالية.",
    ),
    "Back": ("Zurück", "Geri", "رجوع"),
    "Navigation temporarily unavailable.": (
        "Navigation vorübergehend nicht verfügbar.",
        "Gezinme geçici olarak kullanılamıyor.",
        "التنقل غير متاح مؤقتًا.",
    ),
    "What would you like to do?": (
        "Was möchtest du tun?",
        "Ne yapmak istersiniz?",
        "ماذا تريد أن تفعل؟",
    ),
    "Start with an installed model or use Diagnostics to check which components are available on this PC.": (
        "Starte mit einem vorhandenen Modell oder prüfe unter Diagnose, welche Komponenten auf diesem PC verfügbar sind.",
        "Kurulu bir modelle başlayın veya Tanılama ile bu bilgisayardaki bileşenleri kontrol edin.",
        "ابدأ بنموذج مثبّت أو استخدم التشخيص لفحص المكونات المتوفرة على هذا الجهاز.",
    ),
    "Ask a local model a question": (
        "Eine Frage an ein lokales Modell stellen",
        "Yerel bir modele soru sorun",
        "اطرح سؤالًا على نموذج محلي",
    ),
    "Summarize, rewrite and structure text": (
        "Zusammenfassen, umschreiben und strukturieren",
        "Metin özetleyin, yeniden yazın ve düzenleyin",
        "تلخيص النص وإعادة صياغته وتنظيمه",
    ),
    "Read text from a local image": (
        "Text aus einem lokalen Bild lesen",
        "Yerel görüntüden metin okuyun",
        "قراءة النص من صورة محلية",
    ),
    "Transcribe audio and edit images": (
        "Audio transkribieren und Bilder bearbeiten",
        "Sesi metne dönüştürün ve görüntüleri düzenleyin",
        "تحويل الصوت إلى نص وتحرير الصور",
    ),
    "Choose and set up AI components": (
        "KI-Komponenten auswählen und einrichten",
        "Yapay zekâ bileşenlerini seçin ve kurun",
        "اختيار مكونات الذكاء الاصطناعي وإعدادها",
    ),
    "Check Windows and local models": (
        "Windows und lokale Modelle prüfen",
        "Windows’u ve yerel modelleri kontrol edin",
        "فحص Windows والنماذج المحلية",
    ),
    "Open Windows apps and restore settings": (
        "Windows-Apps öffnen und Einstellungen wiederherstellen",
        "Windows uygulamalarını açın ve ayarları geri yükleyin",
        "فتح تطبيقات Windows واستعادة الإعدادات",
    ),
    "Ask an installed model a question. Auto chooses an available local provider.": (
        "Stelle eine einzelne Frage an ein installiertes Modell. Auto wählt einen verfügbaren lokalen Anbieter.",
        "Kurulu bir modele soru sorun. Otomatik seçim kullanılabilir bir yerel sağlayıcı bulur.",
        "اطرح سؤالًا على نموذج مثبّت. يختار الوضع التلقائي مزوّدًا محليًا متاحًا.",
    ),
    "Windows ML for Phi-3 and Phi-4": (
        "Windows ML für Phi-3 und Phi-4",
        "Phi-3 ve Phi-4 için Windows ML",
        "Windows ML لنموذجي Phi-3 وPhi-4",
    ),
    "Your question": ("Deine Frage", "Sorunuz", "سؤالك"),
    "Send": ("Senden", "Gönder", "إرسال"),
    "Open model window": (
        "Modellfenster öffnen",
        "Model penceresini aç",
        "فتح نافذة النموذج",
    ),
    "Compare models": (
        "Modelle vergleichen",
        "Modelleri karşılaştır",
        "مقارنة النماذج",
    ),
    "Session history": ("Sitzungsverlauf", "Oturum geçmişi", "سجل الجلسة"),
    "Clear history": ("Verlauf löschen", "Geçmişi temizle", "مسح السجل"),
    "Session history cleared.": (
        "Sitzungsverlauf gelöscht.",
        "Oturum geçmişi temizlendi.",
        "تم مسح سجل الجلسة.",
    ),
    "History stays in this window. Only the current question is sent with each request.": (
        "Der Verlauf bleibt nur in diesem Fenster. Pro Anfrage wird nur die aktuelle Frage übergeben.",
        "Geçmiş yalnızca bu pencerede tutulur. Her istekte sadece geçerli soru gönderilir.",
        "يبقى السجل في هذه النافذة. يُرسَل السؤال الحالي فقط مع كل طلب.",
    ),
    "Compare the same question on Phi-3 and Phi-4 in sequence. Only installed models are used.": (
        "Vergleich mit derselben Frage nacheinander auf Phi-3 und Phi-4. Nur vorhandene Modelle verwenden.",
        "Aynı soruyu sırayla Phi-3 ve Phi-4 üzerinde karşılaştırın. Yalnızca kurulu modeller kullanılır.",
        "قارن إجابة Phi-3 وPhi-4 عن السؤال نفسه بالتتابع. تُستخدم النماذج المثبّتة فقط.",
    ),
    "Windows AI processes your text using the local Windows interface.": (
        "Windows AI bearbeitet deinen Text mit der lokalen Windows-Schnittstelle.",
        "Windows AI metninizi yerel Windows arabirimiyle işler.",
        "يعالج Windows AI النص باستخدام واجهة Windows المحلية.",
    ),
    "Function": ("Funktion", "İşlev", "الوظيفة"),
    "Input": ("Eingabe", "Girdi", "المدخلات"),
    "JSON schema for structured output or follow-up question for context": (
        "Zusatz für structured (JSON-Schema) oder context (Folgefrage)",
        "Yapılandırılmış çıktı için JSON şeması veya bağlam için takip sorusu",
        "مخطط JSON للمخرجات المنظّمة أو سؤال متابعة للسياق",
    ),
    "Run": ("Ausführen", "Çalıştır", "تشغيل"),
    "Missing type field.": ("Feld type fehlt.", "type alanı eksik.", "حقل type مفقود."),
    "The properties field must be an object.": (
        "Feld properties muss ein Objekt sein.",
        "properties alanı bir nesne olmalıdır.",
        "يجب أن يكون حقل properties كائنًا.",
    ),
    "JSON schema:": ("JSON-Schema:", "JSON şeması:", "مخطط JSON:"),
    "Read text from an image with Windows OCR. The original file stays unchanged.": (
        "Lies Text aus einem Bild mit der Windows-OCR aus. Die Quelldatei bleibt erhalten.",
        "Windows OCR ile görüntüdeki metni okuyun. Kaynak dosya değişmez.",
        "اقرأ نص صورة باستخدام Windows OCR. يبقى الملف الأصلي دون تغيير.",
    ),
    "Local image file": ("Lokale Bilddatei", "Yerel görüntü dosyası", "ملف صورة محلي"),
    "Recognize text": ("Text erkennen", "Metni tanı", "التعرف على النص"),
    "Transcribe audio, remove backgrounds, enlarge images or erase masked areas.": (
        "speech transkribiert, cutout entfernt den Hintergrund, scale vergrößert und erase entfernt maskierte Bereiche.",
        "Sesi yazıya dökün, arka planı kaldırın, görüntüleri büyütün veya maskelenen alanları silin.",
        "حوّل الصوت إلى نص أو أزل الخلفية أو كبّر الصور أو امسح المناطق المحددة بقناع.",
    ),
    "Tool": ("Werkzeug", "Araç", "الأداة"),
    "Source file": ("Quelldatei", "Kaynak dosya", "الملف الأصلي"),
    "New output file": ("Neue Ausgabedatei", "Yeni çıktı dosyası", "ملف إخراج جديد"),
    "Eraser mask": ("Maske für erase", "Silme maskesi", "قناع المسح"),
    "Transcription language": (
        "Sprache für speech",
        "Yazıya dökme dili",
        "لغة التفريغ الصوتي",
    ),
    "Process": ("Verarbeiten", "İşle", "معالجة"),
    "Original": ("Original", "Orijinal", "الأصل"),
    "Result": ("Ergebnis", "Sonuç", "النتيجة"),
    "Show original": ("Original anzeigen", "Orijinali göster", "عرض الأصل"),
    "Show result": ("Ergebnis anzeigen", "Sonucu göster", "عرض النتيجة"),
    "Multiple files…": ("Mehrere Dateien …", "Birden çok dosya…", "ملفات متعددة…"),
    "Process masked images individually.": (
        "Für Masken bitte einzeln arbeiten.",
        "Maskeli görüntüleri tek tek işleyin.",
        "عالج الصور ذات الأقنعة واحدة تلو الأخرى.",
    ),
    "Output name already in use:": (
        "Ausgabename belegt:",
        "Çıktı adı kullanımda:",
        "اسم ملف الإخراج مستخدم بالفعل:",
    ),
    "files to process?": (
        "Dateien verarbeiten?",
        "dosya işlensin mi?",
        "ملفات للمعالجة؟",
    ),
    "Choose components to set up. Models and third-party apps may require additional downloads and licenses.": (
        "Wähle Komponenten für die Einrichtung aus. Modelle und Drittanbieter-Apps können zusätzliche Downloads und Lizenzen erfordern.",
        "Kurulacak bileşenleri seçin. Modeller ve üçüncü taraf uygulamaları ek indirmeler ve lisanslar gerektirebilir.",
        "اختر المكونات المطلوب إعدادها. قد تتطلب النماذج وتطبيقات الجهات الخارجية تنزيلات وتراخيص إضافية.",
    ),
    "Save selection": ("Auswahl speichern", "Seçimi kaydet", "حفظ التحديد"),
    "Selection saved.": (
        "Auswahl gespeichert.",
        "Seçim kaydedildi.",
        "تم حفظ التحديد.",
    ),
    "Install selection": ("Auswahl einrichten", "Seçilenleri kur", "تثبيت المحدد"),
    "View plan": ("Plan ansehen", "Planı görüntüle", "عرض الخطة"),
    "The system check reads the current status. Model tests may run local inference and use the GPU.": (
        "Der Systemcheck liest den aktuellen Stand. Ein Modelltest kann lokale Inferenz starten und die GPU belegen.",
        "Sistem denetimi geçerli durumu okur. Model testleri yerel çıkarım çalıştırabilir ve GPU kullanabilir.",
        "يعرض فحص النظام الحالة الحالية. قد تُشغّل الاختبارات استدلالًا محليًا وتستخدم معالج الرسومات.",
    ),
    "Check system": ("System prüfen", "Sistemi denetle", "فحص النظام"),
    "Test models": ("Modelle testen", "Modelleri test et", "اختبار النماذج"),
    "Windows AI, WinML and media runtimes are independent of the PyTorch matrix test profile.": (
        "Die Laufzeiten für Windows AI, WinML und Medien bleiben unabhängig vom PyTorch-Profil für Matrixmessungen.",
        "Windows AI, WinML ve medya ortamları PyTorch matris testi profilinden bağımsızdır.",
        "بيئات تشغيل Windows AI وWinML والوسائط مستقلة عن ملف اختبار مصفوفات PyTorch.",
    ),
    "Shared CUDA profile /": (
        "Gemeinsames CUDA-Profil   /",
        "Ortak CUDA profili /",
        "ملف ضبط CUDA المشترك /",
    ),
    "Present · Check GPU in the model studio": (
        "Vorhanden · GPU-Prüfung im LLM-Studio",
        "Mevcut · GPU’yu model stüdyosunda denetleyin",
        "متوفر · افحص معالج الرسومات في استوديو النماذج",
    ),
    "Not set up · Optional for Phi": (
        "Nicht eingerichtet · für Phi optional",
        "Kurulmadı · Phi için isteğe bağlı",
        "غير مُعدّ · اختياري لتطبيق Phi",
    ),
    "Appearance, accessibility, models and updates for this app": (
        "Darstellung, Bedienung, Modelle und Updates für diese App",
        "Bu uygulamanın görünümü, erişilebilirliği, modelleri ve güncellemeleri",
        "المظهر وإمكانية الوصول والنماذج والتحديثات لهذا التطبيق",
    ),
    "AI & models": (
        "KI & Modelle",
        "Yapay zekâ ve modeller",
        "الذكاء الاصطناعي والنماذج",
    ),
    "Chat model or provider": (
        "Modell oder Anbieter für den Chat",
        "Sohbet modeli veya sağlayıcısı",
        "نموذج الدردشة أو المزوّد",
    ),
    "This selection applies to this session. Installed components stay unchanged.": (
        "Die Auswahl gilt für diese Sitzung. Die installierten Komponenten bleiben unverändert.",
        "Seçim bu oturum için geçerlidir. Kurulu bileşenler değişmez.",
        "يسري الاختيار على هذه الجلسة. تبقى المكونات المثبّتة دون تغيير.",
    ),
    "Check online for a stable version. Review the output before installing.": (
        "Suche online nach einer stabilen Version. Prüfe vor der Installation die Angaben in der Ausgabe.",
        "Kararlı sürümü çevrimiçi denetleyin. Kurmadan önce çıktıyı inceleyin.",
        "تحقق عبر الإنترنت من توفر إصدار مستقر. راجع المخرجات قبل التثبيت.",
    ),
    "Install reviewed version and close the app": (
        "Geprüfte Version installieren und App schließen",
        "İncelenen sürümü yükle ve uygulamayı kapat",
        "تثبيت الإصدار المُراجع وإغلاق التطبيق",
    ),
    "Open installed apps or check system status before restoring.": (
        "Öffne die installierten Apps oder prüfe vor einer Wiederherstellung den aktuellen Systemzustand.",
        "Kurulu uygulamaları açın veya geri yüklemeden önce sistemi denetleyin.",
        "افتح التطبيقات المثبتة أو افحص حالة النظام قبل الاستعادة.",
    ),
    "Installed apps": ("Installierte Apps", "Kurulu uygulamalar", "التطبيقات المثبّتة"),
    "Restoring may change Windows services and previously saved settings.": (
        "Eine Wiederherstellung kann Windows-Dienste und zuvor gesicherte Einstellungen ändern.",
        "Geri yükleme Windows hizmetlerini ve kayıtlı ayarları değiştirebilir.",
        "قد تغيّر الاستعادة خدمات Windows والإعدادات المحفوظة سابقًا.",
    ),
    "No backups yet.": (
        "Noch keine Sicherung vorhanden.",
        "Henüz yedek yok.",
        "لا توجد نسخ احتياطية بعد.",
    ),
    "Backup": ("Sicherung", "Yedek", "نسخة احتياطية"),
    "Scope": ("Bereich", "Kapsam", "النطاق"),
    "All": ("All", "Tümü", "الكل"),
    "Services": ("Services", "Hizmetler", "الخدمات"),
    "Filters": ("Filters", "Filtreler", "عوامل التصفية"),
    "Privacy": ("Privacy", "Gizlilik", "الخصوصية"),
    "Review changes": (
        "Änderungen prüfen",
        "Değişiklikleri incele",
        "مراجعة التغييرات",
    ),
    "Restore": ("Wiederherstellen", "Geri yükle", "استعادة"),
    "Display settings saved.": (
        "Darstellung gespeichert.",
        "Görünüm ayarları kaydedildi.",
        "تم حفظ إعدادات العرض.",
    ),
    "· Verification unavailable": (
        "· Nachweis nicht verfügbar",
        "· Doğrulama kullanılamıyor",
        "· التحقق غير متاح",
    ),
    "Update failed": ("Update fehlgeschlagen", "Güncelleme başarısız", "فشل التحديث"),
    "Cancel after this step": (
        "Nach diesem Schritt abbrechen",
        "Bu adımdan sonra iptal et",
        "إلغاء بعد هذه الخطوة",
    ),
    "{0}/{1} completed · {2} errors": (
        "{0}/{1} abgeschlossen · {2} Fehler",
        "{0}/{1} tamamlandı · {2} hata",
        "اكتمل {0}/{1} · الأخطاء {2}",
    ),
    "Check your inputs and choose a new media output file.": (
        "Prüfe die Eingaben und wähle für Medien eine neue Ausgabedatei.",
        "Girdileri denetleyin ve yeni bir medya çıktı dosyası seçin.",
        "تحقق من المدخلات واختر ملف إخراج وسائط جديدًا.",
    ),
    "Selection:": ("Auswahl:", "Seçim:", "التحديد:"),
    ". Downloads, installation and registration may be required. Continue?": (
        ". Downloads, Installationen und Registrierung können erforderlich sein. Fortfahren?",
        ". İndirme, kurulum ve kayıt gerekebilir. Devam edilsin mi?",
        ". قد يلزم التنزيل والتثبيت والتسجيل. هل تريد المتابعة؟",
    ),
    "Restore saved Windows settings?": (
        "Gesicherte Windows-Einstellungen wiederherstellen?",
        "Kayıtlı Windows ayarları geri yüklensin mi?",
        "هل تريد استعادة إعدادات Windows المحفوظة؟",
    ),
    "WORKING /": ("IN ARBEIT    /", "ÇALIŞIYOR /", "قيد التنفيذ /"),
    "Cancel request": ("Anfrage abbrechen", "İsteği iptal et", "إلغاء الطلب"),
    "No diagnostic output received.": (
        "Keine Diagnoseausgabe erhalten.",
        "Tanılama çıktısı alınamadı.",
        "لم تصل مخرجات التشخيص.",
    ),
    "COMPLETED": ("ABGESCHLOSSEN", "TAMAMLANDI", "اكتمل"),
    "ERROR /": ("FEHLER    /", "HATA /", "خطأ /"),
    "Error": ("Fehler", "Hata", "خطأ"),
    "Unexpected update redirect.": (
        "Unerwartete Weiterleitung beim Update.",
        "Beklenmeyen güncelleme yönlendirmesi.",
        "إعادة توجيه غير متوقعة للتحديث.",
    ),
    "No public stable release available. Try later.": (
        "Keine öffentliche stabile Version abrufbar. Später erneut prüfen.",
        "Herkese açık kararlı sürüm yok. Sonra tekrar deneyin.",
        "لا يتوفر إصدار مستقر عام. حاول لاحقًا.",
    ),
    "Release response too large.": (
        "Release-Antwort zu groß.",
        "Sürüm yanıtı çok büyük.",
        "استجابة الإصدار كبيرة جدًا.",
    ),
    "No valid stable release found.": (
        "Keine gültige stabile Version gefunden.",
        "Geçerli bir kararlı sürüm bulunamadı.",
        "لم يُعثر على إصدار مستقر صالح.",
    ),
    "Invalid release size or SHA-256 checksum.": (
        "Die Release-Datei hat keine gültige Größe oder SHA-256-Prüfsumme.",
        "Sürüm boyutu veya SHA-256 sağlama toplamı geçersiz.",
        "حجم الإصدار أو قيمة SHA-256 غير صالحة.",
    ),
    "Download incomplete. Check again.": (
        "Download unvollständig. Erneut prüfen.",
        "İndirme tamamlanmadı. Tekrar kontrol edin.",
        "التنزيل غير مكتمل. أعد الفحص.",
    ),
    "Download differs from the reviewed version.": (
        "Der Download stimmt nicht mit der geprüften Version überein.",
        "İndirme incelenen sürümle eşleşmiyor.",
        "التنزيل لا يطابق الإصدار المُراجع.",
    ),
    "Invalid update path.": (
        "Ungültiger Updatepfad.",
        "Geçersiz güncelleme yolu.",
        "مسار التحديث غير صالح.",
    ),
    "No safe local update folder.": (
        "Kein sicheres lokales Updateverzeichnis.",
        "Güvenli yerel güncelleme klasörü yok.",
        "لا يوجد مجلد محلي آمن للتحديث.",
    ),
    "Signature verification unavailable. Use the full desktop EXE.": (
        "Signaturprüfung fehlt. Bitte die vollständige Desktop-EXE verwenden.",
        "İmza doğrulaması kullanılamıyor. Tam masaüstü EXE dosyasını kullanın.",
        "التحقق من التوقيع غير متاح. استخدم ملف EXE الكامل لسطح المكتب.",
    ),
    "Invalid package size.": (
        "Ungültige Paketgröße.",
        "Geçersiz paket boyutu.",
        "حجم الحزمة غير صالح.",
    ),
    "Invalid or missing signature. Update cancelled.": (
        "Signatur ungültig oder fehlt. Update wurde abgebrochen.",
        "İmza geçersiz veya eksik. Güncelleme iptal edildi.",
        "التوقيع غير صالح أو مفقود. أُلغي التحديث.",
    ),
    "Update for a different app or platform.": (
        "Dieses Update gehört zu einer anderen App oder Plattform.",
        "Farklı bir uygulama veya platform için güncelleme.",
        "التحديث لتطبيق أو منصة أخرى.",
    ),
    "Unknown version.": (
        "Unbekannte Version.",
        "Bilinmeyen sürüm.",
        "إصدار غير معروف.",
    ),
    "Update is older than the installed version.": (
        "Dieses Update ist älter als die installierte Version.",
        "Güncelleme kurulu sürümden eski.",
        "التحديث أقدم من الإصدار المثبّت.",
    ),
    "Package incomplete.": (
        "Paket ist unvollständig.",
        "Paket eksik.",
        "الحزمة غير مكتملة.",
    ),
    "Signed package has changed.": (
        "Das signierte Paket wurde verändert.",
        "İmzalı paket değişmiş.",
        "عُدّلت الحزمة الموقّعة.",
    ),
    "No local installation record": (
        "Kein lokaler Installationsnachweis",
        "Yerel kurulum kaydı yok",
        "لا يوجد سجل تثبيت محلي",
    ),
    "Installation check": ("Bestandsprüfung", "Kurulum denetimi", "فحص التثبيت"),
    "Last installation record is for another version": (
        "Letzter Installationsstand betrifft eine andere Version",
        "Son kurulum kaydı başka bir sürüme ait",
        "سجل التثبيت الأخير لإصدار آخر",
    ),
    "· EXE matches the last installation": (
        "· EXE stimmt mit der letzten Installation überein",
        "· EXE son kurulumla eşleşiyor",
        "· ملف EXE يطابق آخر تثبيت",
    ),
    "EXE differs from the last installation": (
        "Andere EXE als bei der letzten Installation",
        "EXE son kurulumdan farklı",
        "ملف EXE يختلف عن آخر تثبيت",
    ),
    "Installation record unreadable": (
        "Installationsnachweis nicht lesbar",
        "Kurulum kaydı okunamıyor",
        "تعذّرت قراءة سجل التثبيت",
    ),
    "Only stable updates are supported.": (
        "Nur stabile Updates werden unterstützt.",
        "Yalnızca kararlı güncellemeler desteklenir.",
        "تُدعم التحديثات المستقرة فقط.",
    ),
    "Reviewed target and explicit confirmation required.": (
        "Geprüftes Ziel und ausdrückliche Bestätigung erforderlich.",
        "İncelenmiş hedef ve açık onay gerekli.",
        "يلزم اختيار إصدار مُراجع وتأكيد صريح.",
    ),
    "Offer changed. Check again.": (
        "Das Angebot hat sich geändert. Bitte erneut prüfen.",
        "Teklif değişti. Yeniden denetleyin.",
        "تغيّر العرض. أعد الفحص.",
    ),
    "GitHub unreachable. Check your connection and retry.": (
        "GitHub nicht erreichbar. Verbindung prüfen und erneut versuchen.",
        "GitHub’a ulaşılamıyor. Bağlantıyı denetleyip yeniden deneyin.",
        "تعذّر الوصول إلى GitHub. تحقق من الاتصال وحاول مجددًا.",
    ),
    "Invalid update response.": (
        "Ungültige Antwort beim Update.",
        "Geçersiz güncelleme yanıtı.",
        "استجابة التحديث غير صالحة.",
    ),
    "Signed version or checksum does not match the offer.": (
        "Signierte Version oder Prüfsumme passt nicht zum Angebot.",
        "İmzalı sürüm veya sağlama toplamı teklifle eşleşmiyor.",
        "الإصدار الموقّع أو قيمة التحقق لا تطابق العرض.",
    ),
    "Updater opened. Confirm installation there.": (
        "Updater geöffnet. Installation dort bestätigen.",
        "Güncelleyici açıldı. Kurulumu orada onaylayın.",
        "فُتح برنامج التحديث. أكّد التثبيت فيه.",
    ),
    "General": ("Allgemein", "Genel", "عام"),
    "Language": ("Sprache", "Dil", "اللغة"),
    "Interface language": ("Oberflächensprache", "Arayüz dili", "لغة الواجهة"),
    "Invalid language": ("Ungültige Sprache", "Geçersiz dil", "لغة غير صالحة"),
    "of": ("von", "/", "من"),
    "New installation": ("Neuinstallation", "Yeni kurulum", "تثبيت جديد"),
    "Upgrade": ("Aktualisierung", "Yükseltme", "ترقية"),
    "No newer update. Installed {0} · GitHub {1}": (
        "Kein neueres Update. Installiert {0} · GitHub {1}",
        "Yeni güncelleme yok. Kurulu {0} · GitHub {1}",
        "لا يوجد تحديث أحدث. المثبّت {0} · GitHub {1}",
    ),
    "Version {0} found. No unique Windows x64 update available.": (
        "Version {0} gefunden. Kein eindeutiges Windows-x64-Update verfügbar.",
        "{0} sürümü bulundu. Uygun tek bir Windows x64 güncellemesi yok.",
        "عُثر على الإصدار {0}. تعذّر تحديد تحديث واحد لنظام Windows x64.",
    ),
    "Update {0} available · {1:.1f} MiB · Windows x64": (
        "Update {0} verfügbar · {1:.1f} MiB · Windows x64",
        "{0} güncellemesi var · {1:.1f} MiB · Windows x64",
        "يتوفر التحديث {0} · {1:.1f} MiB · Windows x64",
    ),
    "Installed {0} · GitHub Releases · {1}": (
        "Installiert {0} · GitHub Releases · {1}",
        "Kurulu {0} · GitHub Releases · {1}",
        "المثبّت {0} · إصدارات GitHub · {1}",
    ),
    "GitHub returned HTTP {0}. Try later.": (
        "GitHub meldet HTTP {0}. Später erneut versuchen.",
        "GitHub HTTP {0} döndürdü. Sonra tekrar deneyin.",
        "أعاد GitHub حالة HTTP {0}. حاول لاحقًا.",
    ),
    "Auto": ("Automatisch", "Otomatik", "تلقائي"),
    "Generate": ("Erstellen", "Oluştur", "توليد"),
    "Summarize": ("Zusammenfassen", "Özetle", "تلخيص"),
    "Rewrite": ("Umschreiben", "Yeniden yaz", "إعادة صياغة"),
    "Structured output": (
        "Strukturierte Ausgabe",
        "Yapılandırılmış çıktı",
        "مخرجات منظّمة",
    ),
    "Table": ("Tabelle", "Tablo", "جدول"),
    "Context": ("Kontext", "Bağlam", "السياق"),
    "Prompt length": ("Eingabelänge", "İstem uzunluğu", "طول المدخل"),
    "Stream": ("Fortlaufende Ausgabe", "Akış", "بثّ"),
    "Transcribe": ("Transkribieren", "Yazıya dök", "تفريغ الصوت"),
    "Remove background": (
        "Hintergrund entfernen",
        "Arka planı kaldır",
        "إزالة الخلفية",
    ),
    "Enlarge image": ("Bild vergrößern", "Görüntüyü büyüt", "تكبير الصورة"),
    "Erase area": ("Bereich entfernen", "Alanı sil", "مسح منطقة"),
    "Embedding": ("Einbettung", "Vektörleştirme", "التضمين"),
}


def path():
    return (
        Path(os.environ.get("LOCALAPPDATA", Path.home()))
        / "App-Verbund"
        / "Phi"
        / "language.txt"
    )


def language():
    try:
        code = path().read_text("utf-8-sig").strip()
        return code if code in LANGUAGES else "en"
    except (OSError, UnicodeError):
        return "en"


def select(language):
    if language not in LANGUAGES:
        raise ValueError(t("Invalid language"))
    dest = path()
    dest.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=dest.parent, delete=False) as f:
        tmp = Path(f.name)
        f.write(language.encode("ascii"))
    try:
        os.replace(tmp, dest)
    finally:
        tmp.unlink(missing_ok=True)
    return {"language": language}


def t(source):
    code = language()
    return (
        MESSAGES[source][LANGUAGES.index(code) - 1]
        if source in MESSAGES and code != "en"
        else source
    )
