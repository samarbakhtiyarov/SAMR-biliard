/* KlubPos Biliard — Mukammal UZ / RU i18n tizimi */
(function () {
  const STORAGE_KEY = 'klubpos_lang';

  window.getLang = function () {
    const v = localStorage.getItem(STORAGE_KEY);
    return v === 'ru' ? 'ru' : 'uz';
  };

  window.L = function (uz, ru) {
    return window.getLang() === 'ru' ? ru : uz;
  };

  const UZ_TO_RU = {
    // App & Login
    "SAMR Biliard — Boshqaruv Tizimi": "SAMR Biliard — Система управления",
    "Smart Avtomatlashtirish — Mukammal Rivojlanish": "Умная автоматизация — Совершенное развитие",
    "Biliardxona avtomatlashtirish tizimi": "Система автоматизации бильярдного клуба",
    "5 xonali Klub ID raqami": "5-значный ID клуба",
    "Davom etish →": "Продолжить →",
    "Boshqa klub": "Другой клуб",
    "PIN kod": "ПИН-код",
    "Login / Parol": "Логин / Пароль",
    "4 xonali PIN kodingizni kiriting": "Введите 4-значный ПИН-код",
    "Tozalash": "Очистить",
    "Login": "Логин",
    "Parol": "Пароль",
    "Kirish": "Войти",
    "· Kassir PIN:": "· ПИН кассира:",
    "| Admin:": "| Админ:",
    "Kirish orqali 📜 Ommaviy oferta shartlariga rozilik bildirasiz": "Входя в систему, вы соглашаетесь с условиями 📜 Публичной оферты",

    // Sidebar & Navigation
    "Stollar": "Столы",
    "Jonli nazorat": "Живой контроль",
    "Bar": "Бар",
    "Bronlar": "Брони",
    "Qarzdorlar": "Должники",
    "Arxiv": "Архив",
    "Kassa smenasi": "Кассовая смена",
    "Hisobotlar & Smenalar": "Отчёты и смены",
    "Bar & Ombor": "Бар и склад",
    "Chiroq & Rele": "Свет и реле",
    "Xodimlar": "Сотрудники",
    "Tariflar & Stollar": "Тарифы и столы",
    "Chek & Printer": "Чек и принтер",
    "Obuna & To'lov": "Подписка и оплата",
    "Obuna & To‘lov": "Подписка и оплата",
    "Klublar (SaaS)": "Клубы (SaaS)",
    "Klublar (SaaS Boshqaruv)": "Клубы (SaaS управление)",
    "SaaS Tariflar": "SaaS тарифы",
    "To'lovlar (SaaS)": "Платежи (SaaS)",
    "Arizalar (samr.uz)": "Заявки (samr.uz)",
    "Yo'nalish": "Направление",
    "Ism": "Имя",
    "↻ Yangilash": "↻ Обновить",
    "Barchasi": "Все",
    "Yangi": "Новые",
    "Bog'lanildi": "Связались",
    "Ulandi": "Подключён",
    "VIP Mijozlar": "VIP клиенты",
    "VIP Mijozlar va Chegirmalar": "VIP клиенты и скидки",
    "+ Yangi VIP mijoz": "+ Новый VIP клиент",
    "Karta": "Карта",
    "Tashriflar": "Визиты",
    "Jami sarf": "Всего потрачено",
    "Kassir": "Кассир",
    "Smena yopiq": "Смена закрыта",
    "Smena ochiq": "Смена открыта",
    "🔑 Parol": "🔑 Пароль",
    "🔒 Qulflash": "🔒 Блокировка",
    "🚪 Chiqish": "🚪 Выйти",
    "⬅ SuperAdmin ga qaytish": "⬅ Вернуться в SuperAdmin",
    "jonli holat": "живой статус",
    "▷ Yangi o'yin": "▷ Новая игра",
    "💳 Obunani uzaytirish": "💳 Продлить подписку",
    "Biliard stollari": "Бильярдные столы",

    // Bar POS
    "Kategoriyalar": "Категории",
    "Savat": "Корзина",
    "Jami:": "Итого:",
    "To'lov turi": "Способ оплаты",
    "Naqd pul": "Наличные",
    "Plastik karta": "Банковская карта",
    "Click / Payme": "Click / Payme",
    "Qarzga yozish": "В долг",
    "Qarzdor ismi": "Имя должника",
    "Telefon": "Телефон",
    "💳 Sotish": "💳 Продать",

    // Reservations
    "Stol bronlari": "Бронирование столов",
    "+ Yangi bron": "+ Новая бронь",
    "Stol": "Стол",
    "Mijoz ismi": "Имя клиента",
    "Vaqt": "Время",
    "Davomiyligi": "Длительность",
    "Oldindan to'lov": "Предоплата",
    "Holat": "Статус",
    "Amallar": "Действия",

    // Debtors
    "Qarzdorlar ro'yxati": "Список должников",
    "Excel (CSV) yuklash": "Скачать Excel (CSV)",
    "+ Qarz qo'shish": "+ Добавить долг",
    "F.I.Sh.": "Ф.И.О.",
    "Qolgan qarz": "Остаток долга",
    "Izoh": "Примечание",
    "Amal": "Действие",

    // Archive & Reports
    "O'yinlar": "Игры",
    "Bar savdolari": "Продажи бара",
    "Qarz to'lovlari": "Погашение долгов",
    "Smenalar": "Смены",
    "Ombor harakatlari": "Движение склада",
    "Harakatlar jurnali": "Журнал действий",
    "Tezkor sana": "Быстрая дата",
    "Bugun": "Сегодня",
    "Kecha": "Вчера",
    "7 kun": "7 дней",
    "Shu oy": "Этот месяц",
    "Barchasi": "Все",
    "Dan": "От",
    "Gacha": "До",
    "Naqd": "Наличные",
    "Karta": "Карта",
    "Qarzga": "В долг",
    "Bekor qilingan": "Отменённые",
    "Joriy smena arxivi": "Архив текущей смены",
    "Bu yerda faqat hozirgi ochiq smenangizdagi yakunlangan o'yinlar, bar savdolari va qarz to'lovlari ko'rinadi.": "Здесь отображаются только завершённые игры, продажи бара и погашения долгов за текущую открытую смену.",
    "Oxirgi yakunlangan o'yinlar": "Последние завершённые игры",
    "Stol haqi": "За стол",
    "Jami": "Итого",
    "To'lov": "Оплата",
    "Kassa smenalari tarixi": "История кассовых смен",
    "Smena": "Смена",
    "Ochgan": "Открыл",
    "Ochilgan vaqt": "Время открытия",
    "Stol tushumi": "Выручка столов",
    "Bar tushumi": "Выручка бара",
    "Jami tushum": "Общая выручка",
    "Kassa farqi": "Разница кассы",

    // Bar & Inventory
    "Bar va Ombor boshqaruvi": "Управление баром и складом",
    "+ Kategoriya": "+ Категория",
    "+ Yangi mahsulot": "+ Новый товар",
    "Kategoriya": "Категория",
    "Mahsulot": "Товар",
    "Tannarx": "Себестоимость",
    "Sotuv narxi": "Цена продажи",
    "Foyda": "Прибыль",
    "Qoldiq": "Остаток",
    "Ombor kirim-chiqim jurnali": "Журнал прихода и расхода склада",
    "Turi": "Тип",
    "Soni": "Количество",
    "Kelish narxi": "Закупочная цена",
    "Xodim": "Сотрудник",

    // Relays & Lights
    "💡 Simulyatsiya rejimi": "💡 Режим симуляции",
    "Hozircha jismoniy rele ulanmagan — chiroqlar ekranda sinab ko'riladi.": "Физическое реле пока не подключено — свет тестируется на экране.",
    "⚙ Tuya hisobini ulash": "⚙ Подключить аккаунт Tuya",
    "⏻ Hammasini o'chirish": "⏻ Выключить все",
    "Stol chiroqlari": "Освещение столов",
    "Oxirgi chiroq harakatlari": "Последние действия со светом",
    "Harakat": "Действие",
    "Sabab": "Причина",

    // Employees
    "Xodimlar va Rollar (Admin / Kassir)": "Сотрудники и роли (Админ / Кассир)",
    "+ Yangi xodim": "+ Новый сотрудник",
    "Roli": "Роль",

    // SuperAdmin & Billing
    "Barcha klublar": "Все клубы",
    "Faol klublar": "Активные клубы",
    "Blok / Muddati tugagan": "Заблок. / Истёк срок",
    "🤖 Auto-Backup": "🤖 Авто-бэкап",
    "💾 Zaxira nusxa": "💾 Резервная копия",
    "+ Yangi klub ochish": "+ Открыть новый клуб",
    "💎 SaaS Obuna Tariflari": "💎 SaaS тарифы подписки",
    "Biliardxonalar uchun oylik obuna paketlari, stol/xodim limitlari va funksiyalar": "Ежемесячные пакеты подписки для бильярдных клубов, лимиты столов/сотрудников и функции",
    "+ Yangi tarif": "+ Новый тариф",
    "💳 Obunani avtomatik uzaytirish": "💳 Автоматическое продление подписки",
    "Muddatni tanlang va Click, Payme yoki karta orqali to'lang": "Выберите срок и оплатите через Click, Payme или картой",
    "Obuna muddati": "Срок подписки",
    "1 oy (30 kun)": "1 месяц (30 дней)",
    "3 oy (90 kun)": "3 месяца (90 дней)",
    "6 oy (180 kun)": "6 месяцев (180 дней)",
    "1 yil (360 kun)": "1 год (360 дней)",
    "To'lov usuli": "Способ оплаты",
    "Tezcheck (Click / Payme / Uzum / Karta)": "Tezcheck (Click / Payme / Uzum / Карта)",
    "Karta raqamga o'tkazma": "Перевод на карту",
    "Izoh (ixtiyoriy, masalan chek raqami)": "Примечание (необязательно, напр. номер чека)",
    "To'lov hisobini yaratish": "Создать счёт на оплату",
    "To‘lov qilish orqali": "Оплачивая, вы соглашаетесь с условиями",
    "Ommaviy oferta shartlari": "Публичной оферты",
    "ga rozilik bildirasiz.": ".",
    "To'lovlar tarixi": "История платежей",
    "Hisob": "Счёт",
    "Summa": "Сумма",
    "Usul": "Способ",
    "💳 SaaS Obuna To'lovlari": "💳 Платежи за подписку SaaS",
    "Click / Payme webhook avtomatik tasdiqlaydi; karta o'tkazmalarini bu yerdan tasdiqlang": "Webhook Click / Payme подтверждает автоматически; переводы на карту подтверждайте здесь",
    "⚙ Click / Payme / Karta sozlamalari": "⚙ Настройки Click / Payme / Карты",
    "Muddat": "Срок",
    "Sana": "Дата",

    // Tariffs & Tables & Receipts Settings
    "Tariflar (Kunduzgi / Tungi)": "Тарифы (Дневной / Ночной)",
    "Stollar uchun soatbay narxlar va kun/tun vaqt chegaralari": "Почасовые цены для столов и границы дневного/ночного времени",
    "Stollar va Rele manzillari": "Столы и адреса реле",
    "Har bir stolning turi, biriktirilgan tarifi va chiroq boshqaruvi": "Тип каждого стола, привязанный тариф и управление светом",
    "+ Yangi stol": "+ Новый стол",
    "🖨 Chek va Printer qurilmasi sozlamalari": "🖨 Настройки чека и принтера",
    "Termal printer kengligi, avtomatik chop etish va chek matnlari": "Ширина термопринтера, автопечать и тексты чека",
    "🖨 Sinov cheki": "🖨 Пробный чек",
    "Qog'oz kengligi": "Ширина бумаги",
    "80mm (Katta termal printer)": "80мм (Большой термопринтер)",
    "58mm (Kichik termal printer)": "58мм (Малый термопринтер)",
    "Yopilganda chek oynasi": "Окно чека при закрытии",
    "Avtomatik ochilsin": "Открывать автоматически",
    "Ochilmasin (faqat Arxivda)": "Не открывать (только в Архиве)",
    "Avtomatik printerga yuborish": "Автоотправка на принтер",
    "Yo'q (oldin ekranda ko'rsat)": "Нет (сначала показать на экране)",
    "Ha (darhol chop etish)": "Да (печатать сразу)",
    "Printer nomi (izoh)": "Название принтера (заметка)",
    "Chek tepasi (Manzil / Tel)": "Шапка чека (Адрес / Тел)",
    "Chek pasti (Tilak / Wi-Fi)": "Низ чека (Пожелание / Wi-Fi)",
    "Sozlamalarni saqlash": "Сохранить настройки",
    "Jonli Chek Ko'rinishi": "Предпросмотр чека",

    // Modals
    "O'yinni boshlash": "Начать игру",
    "Rejim": "Режим",
    "Ochiq vaqt (cheklanmagan)": "Открытое время (безлимит)",
    "Belgilangan vaqt (daqiqa)": "Фиксированное время (минуты)",
    "Daqiqa": "Минуты",
    "Izoh (ixtiyoriy)": "Примечание (необязательно)",
    "Bekor qilish": "Отмена",
    "Boshlash & Chiroqni yoqish": "Начать и включить свет",
    "Stolga bar buyurtmasi": "Заказ бара на стол",
    "Joriy buyurtmalar": "Текущие заказы",
    "🎱 Partiyalar (Yutqazgan to‘laydi)": "🎱 Партии (Платит проигравший)",
    "+1 Yutqazdi": "+1 Проиграл",
    "Yutqazishlar ketma-ketligi:": "История проигрышей:",
    "Hisob-kitob va Chek": "Расчёт и чек",
    "Plastik karta (Terminal)": "Банковская карта (Терминал)",
    "Click / Payme o'tkazma": "Перевод Click / Payme",
    "Telefon raqami": "Номер телефона",
    "O'yinni bekor qilish": "Отменить игру",
    "Orqaga": "Назад",
    "Yakunlash": "Завершить",
    "Boshqa stolga ko'chirish": "Перенести на другой стол",
    "Bo'sh stolni tanlang": "Выберите свободный стол",
    "Ko'chirish": "Перенести",
    "Yangi bron yaratish": "Создать новую бронь",
    "Sana va vaqt": "Дата и время",
    "Davomiyligi (daqiqa)": "Длительность (минуты)",
    "Oldindan to'lov (so'm)": "Предоплата (сум)",
    "Bron qilish": "Забронировать",
    "Yangi xodim qo'shish": "Добавить сотрудника",
    "Administrator": "Администратор",
    "4–6 xonali PIN kod (ixtiyoriy)": "4–6 значный ПИН-код (необязательно)",
    "🔒 Administrator xavfsizlik uchun faqat Login va Parol orqali kiradi.": "🔒 Администратор в целях безопасности входит только по логину и паролю.",
    "Saqlash": "Сохранить",
    "Yangi bar kategoriyasi": "Новая категория бара",
    "Kategoriya nomi": "Название категории",
    "Kategoriya rasmi havolasi (URL, ixtiyoriy)": "Ссылка на фото категории (URL, необяз.)",
    "Kategoriyani tahrirlash": "Редактировать категорию",
    "Kategoriya rasmi havolasi (URL)": "Ссылка на фото категории (URL)",
    "O'chirish": "Удалить",
    "Yangi bar mahsuloti": "Новый товар бара",
    "Mahsulot nomi": "Название товара",
    "Guruh nomi (ixtiyoriy)": "Название группы (необяз.)",
    "Variant (ixtiyoriy)": "Вариант (необяз.)",
    "Mahsulot rasmi havolasi (URL, ixtiyoriy)": "Ссылка на фото товара (URL, необяз.)",
    "Kelish narxi / Tannarx (so'm)": "Цена закупки / Себестоимость (сум)",
    "Sotuv narxi (so'm)": "Цена продажи (сум)",
    "Ombordagi soni": "Количество на складе",
    "Minimal qoldiq (ogohlantirish)": "Минимальный остаток (предупреждение)",
    "Yangi tarif": "Новый тариф",
    "Tarif nomi": "Название тарифа",
    "Kunduzgi narx (soatiga so'm)": "Дневная цена (сум/час)",
    "Tungi narx (soatiga so'm)": "Ночная цена (сум/час)",
    "Kunduzgi boshlanish soati (0-23)": "Час начала дня (0-23)",
    "Tungi boshlanish soati (0-23)": "Час начала ночи (0-23)",
    "Yangi stol qo'shish": "Добавить новый стол",
    "Stol nomi": "Название стола",
    "Rus biliardi": "Русский бильярд",
    "Amerikanka (Pool)": "Американка (Пул)",
    "Snuker": "Снукер",
    "VIP Kabina": "VIP Кабина",
    "Tarif": "Тариф",
    "Tuya Device ID (ixtiyoriy)": "Tuya Device ID (необяз.)",
    "Rele HTTP URL (ixtiyoriy)": "HTTP URL реле (необяз.)",
    "Yangı qarz yozish": "Записать новый долг",
    "Yangi qarz yozish": "Записать новый долг",
    "Qarz summasi (so'm)": "Сумма долга (сум)",
    "Qarzni to'lash": "Погасить долг",
    "To'lov summasi (so'm)": "Сумма оплаты (сум)",
    "To'lovni qabul qilish": "Принять оплату",
    "Xodimni tahrirlash": "Редактировать сотрудника",
    "Holati": "Статус",
    "Faol": "Активен",
    "Bloklangan": "Заблокирован",
    "Yangi parol (o'zgartirmasangiz bo'sh qoldiring)": "Новый пароль (оставьте пустым, если не меняете)",
    "Yangi PIN kod (4–6 raqam, ixtiyoriy)": "Новый ПИН-код (4–6 цифр, необяз.)",
    "PIN kodni o'chirib tashlash": "Удалить ПИН-код",
    "Mahsulotni tahrirlash": "Редактировать товар",
    "Mahsulot rasmi havolasi (URL)": "Ссылка на фото товара (URL)",
    "Minimal qoldiq": "Минимальный остаток",
    "Nofaol": "Неактивен",
    "Tarifni tahrirlash": "Редактировать тариф",
    "Stolni tahrirlash": "Редактировать стол",
    "Ombor harakati": "Движение склада",
    "Soni (dona)": "Количество (шт.)",
    "Kelish narxi (1 donasi, so'm)": "Цена закупки (за 1 шт., сум)",
    "🔌 Tuya Wi-Fi Rele hisobini ulash": "🔌 Подключение аккаунта Tuya Wi-Fi Реле",
    "Relelarni telefoningizdagi": "После подключения реле в приложении",
    "ilovasiga ulagandan so'ng,": "на вашем телефоне,",
    "saytidan olingan 2 ta kalitni shu yerga kiriting.": "введите сюда 2 ключа с сайта",
    "1-kalit (Access ID)": "1-й ключ (Access ID)",
    "2-kalit (Access Secret)": "2-й ключ (Access Secret)",
    "Server hududi": "Регион сервера",
    "Yevropa (O'zbekiston uchun tavsiya etiladi)": "Европа (рекомендуется для Узбекистана)",
    "Amerika": "Америка",
    "Xitoy": "Китай",
    "Ishlash rejimi": "Режим работы",
    "Haqiqiy relelar yoqilgan": "Реальные реле включены",
    "Simulyatsiya (test rejimi)": "Симуляция (тестовый режим)",
    "Stolga rele ulash": "Привязать реле к столу",
    "Smart Life ilovasida ushbu stol rele qurilmasining sozlamalaridan": "Скопируйте",
    "(qurilma kodi) ni ko'chirib yozing.": "(код устройства) из настроек реле этого стола в приложении Smart Life.",
    "Tuya qurilma kodi (Device ID)": "Код устройства Tuya (Device ID)",
    "Ulash": "Подключить",
    "📊 Klub tafsilotlari": "📊 Детали клуба",
    "🏢 Klubni sozlash": "🏢 Настройка клуба",
    "5-xonali ID": "5-значный ID",
    "Klub nomi": "Название клуба",
    "Egasi telefoni": "Телефон владельца",
    "Manzil": "Адрес",
    "SaaS Obuna Tarifi": "Тариф подписки SaaS",
    "Obuna muddatini uzaytirish (+kun)": "Продлить подписку (+дней)",
    "+30k": "+30д",
    "+90k": "+90д",
    "+1yil": "+1год",
    "Yoki bugundan boshlab aniq kun belgilash (0 = tugatish)": "Или указать точное кол-во дней с сегодняшнего дня (0 = завершить)",
    "Admin parolini tiklash (ixtiyoriy)": "Сброс пароля админа (необяз.)",
    "🏢 Yangi biliardxona ochish": "🏢 Открыть новый бильярдный клуб",
    "Stollar soni": "Количество столов",
    "Obuna muddati (kun)": "Срок подписки (дней)",
    "Admin logini / paroli": "Логин / пароль админа",
    "Kassir logini / paroli": "Логин / пароль кассира",
    "Yaratish (5-xonali ID beriladi)": "Создать (будет выдан 5-значный ID)",

    // Public Offer
    "📜 Ommaviy oferta (Foydalanuvchi shartnomasi)": "📜 Публичная оферта (Пользовательское соглашение)",
    "«SAMR Biliard» SaaS avtomatlashtirish tizimidan foydalanish bo‘yicha rasmiy ommaviy oferta": "Официальная публичная оферта об использовании SaaS-системы автоматизации «SAMR Biliard»",
    "Tahrir sanasi: 2026-yil 20-dekabr · Manzil: samr.uz": "Дата редакции: 20 декабря 2026 г. · Адрес: samr.uz",
    "1. ATAMALAR VA UMUMIY QOIDALAR": "1. ТЕРМИНЫ И ОБЩИЕ ПОЛОЖЕНИЯ",
    "1.1. Ushbu Ommaviy oferta (keyingi o‘rinlarda — «Shartnoma») «SAMR Biliard» dasturiy majmuasining huquq egasi (keyingi o‘rinlarda — «Ijrochi», aloqa:": "1.1. Настоящая Публичная оферта (далее — «Договор») регулирует правовые отношения между правообладателем программного комплекса «SAMR Biliard» (далее — «Исполнитель», контакты:",
    ") hamda tizimdan foydalanuvchi biliard klubi egasi yoki vakolatli shaxsi (keyingi o‘rinlarda — «Buyurtmachi») o‘rtasidagi huquqiy munosabatlarni tartibga soladi.": ") и владельцем бильярдного клуба или уполномоченным лицом, использующим систему (далее — «Заказчик»).",
    "1.2. Buyurtmachi tomonidan 5 xonali Klub ID olinishi, tizimga kirish, undan foydalanish yoki obuna to‘lovini amalga oshirish ushbu Shartnoma shartlarini to‘liq va so‘zsiz qabul qilish (aksept) hisoblanadi.": "1.2. Получение Заказчиком 5-значного ID клуба, вход в систему, её использование или оплата подписки является полным и безоговорочным принятием (акцептом) условий настоящего Договора.",
    "1.3. «SAMR Biliard» tizimi bulutli SaaS (Software-as-a-Service) modeli asosida «boricha» («AS IS») tamoyilida taqdim etiladi va biliardxona ishini avtomatlashtirish, taymer, bar, ombor hamda hisob-kitoblarni yuritish uchun yordamchi vosita hisoblanadi.": "1.3. Система «SAMR Biliard» предоставляется по облачной модели SaaS на принципе «как есть» («AS IS») и является вспомогательным инструментом для автоматизации клуба, таймера, бара, склада и расчётов.",
    "2. SHARTNOMA PREDMETI": "2. ПРЕДМЕТ ДОГОВОРА",
    "2.1. Ijrochi Buyurtmachiga o‘zining alohida ajratilgan virtual bo‘limi (5 xonali Klub ID) orqali stollar taymeri, bar savdosi, ombor nazorati, qarzdorlar ro‘yxati, kassa smenasi, arxiv va Tuya Wi-Fi rele boshqaruvi funksiyalaridan foydalanish huquqini beradi.": "2.1. Исполнитель предоставляет Заказчику через его изолированный виртуальный раздел (5-значный ID клуба) право использования функций таймера столов, продаж бара, контроля склада, списка должников, кассовой смены, архива и управления Wi-Fi реле Tuya.",
    "2.2. Buyurtmachi tizimdan foydalanish uchun ushbu Shartnomaning 4-bo‘limida belgilangan tartibda obuna haqini o‘z vaqtida to‘lash majburiyatini oladi.": "2.2. Заказчик обязуется своевременно оплачивать стоимость подписки в порядке, установленном разделом 4 настоящего Договора.",
    "3. TOMONLARNING HUQUQ VA MAJBURIYATLARI": "3. ПРАВА И ОБЯЗАННОСТИ СТОРОН",
    "3.1. Buyurtmachi o‘z klubiga biriktirilgan Administrator va Kassir hisoblarining login, parol hamda PIN kodlari maxfiyligini saqlashga shaxsan javobgardir.": "3.1. Заказчик несёт личную ответственность за сохранность и конфиденциальность логинов, паролей и ПИН-кодов учётных записей Администратора и Кассира своего клуба.",
    "3.2. Buyurtmachi va uning xodimlari (kassirlar) tomonidan tizimga kiritilgan barcha ma’lumotlar, narxlar, chegirmalar, bar qoldiqlari, naqd/karta tushumlari hamda mijozlar bilan qarz munosabatlarining haqqoniyligi va qonuniyligi uchun faqat Buyurtmachi javobgardir.": "3.2. Исключительно Заказчик несёт ответственность за достоверность и законность всех данных, цен, скидок, остатков бара, наличных/безналичных поступлений и долговых отношений с клиентами, вносимых в систему.",
    "3.3. Ijrochi tizimning uzluksiz ishlashini ta’minlash, ma’lumotlar bazasini muntazam zaxiralash (backup) va texnik yangilanishlarni kiritish choralarini ko‘radi.": "3.3. Исполнитель принимает меры для обеспечения бесперебойной работы системы, регулярного резервного копирования базы данных и внесения технических обновлений.",
    "3.4. Ijrochi texnik xizmat ko‘rsatish yoki xavfsizlikni yangilash maqsadida oldindan ogohlantirgan yoki zarur hollarda ogohlantirmasdan qisqa muddatli profilaktika ishlarini o‘tkazish huquqiga ega.": "3.4. Исполнитель имеет право проводить кратковременные профилактические работы с предварительным уведомлением или без него при необходимости.",
    "4. TO‘LOVLAR VA OBUNA TARTIBI": "4. ПОРЯДОК ОПЛАТЫ И ПОДПИСКИ",
    "4.1. Tizimdan foydalanish narxi Buyurtmachi klubidagi faol stollar soniga qarab (har bir stol uchun oylik belgilangan tarif asosida) hisoblanadi.": "4.1. Стоимость использования системы рассчитывается исходя из количества активных столов в клубе Заказчика (по установленному месячному тарифу за каждый стол).",
    "4.2. To‘lovlar elektron to‘lov tizimlari (Tezcheck, Click, Payme) yoki kelishilgan karta/hisob raqam orqali oldindan to‘lov shaklida amalga oshiriladi.": "4.2. Оплата производится в форме предоплаты через электронные платёжные системы (Tezcheck, Click, Payme) или согласованный перевод на карту/счёт.",
    "4.3. Obuna muddati tugagan taqdirda tizimga kirish va o‘yinlarni boshqarish avtomatik ravishda vaqtincha cheklanadi; to‘lov amalga oshirilgan zahoti kirish darhol tiklanadi. Foydalanilgan davr uchun va obuna muddatidan oldin bekor qilinganda to‘langan obuna mablag‘lari qaytarilmaydi.": "4.3. По истечении срока подписки доступ к системе и управление играми автоматически временно ограничиваются; сразу после оплаты доступ восстанавливается. Средства за использованный период и при досрочном отказе от подписки возврату не подлежат.",
    "5. JAVOBGARLIK CHEGARASI (MUHIM SHART)": "5. ОГРАНИЧЕНИЕ ОТВЕТСТВЕННОСТИ (ВАЖНОЕ УСЛОВИЕ)",
    "5.1. «SAMR Biliard» faqat hisob-kitob va boshqaruvni yengillashtiruvchi dasturiy vosita bo‘lib, Buyurtmachi mijozlarining qarzdorliklari, kassa kamomadi, ma’lumotlarning noto‘g‘ri yoki kechikib kiritilishi, xodimlarning halol yoki nohalol harakatlari, shuningdek uchinchi shaxslar oldidagi moliyaviy majburiyatlari uchun Ijrochi hech qanday moddiy yoki huquqiy javobgarlikni o‘z zimmasiga olmaydi.": "5.1. «SAMR Biliard» является исключительно программным инструментом учёта и управления; Исполнитель не несёт никакой материальной или юридической ответственности за долги клиентов Заказчика, недостачи в кассе, ошибочный или несвоевременный ввод данных, действия сотрудников, а также финансовые обязательства перед третьими лицами.",
    "5.2. Buyurtmachi o‘z qarzdorlar ro‘yxati va moliyaviy hisobotlarini tizimdagi Excel (CSV) eksport funksiyasi orqali muntazam ravishda o‘z qurilmasiga saqlab borishi tavsiya etiladi.": "5.2. Заказчику рекомендуется регулярно сохранять список должников и финансовые отчёты на своё устройство через функцию экспорта в Excel (CSV).",
    "5.3. Elektr energiyasi uzilishi, mahalliy internet provayder nosozligi, Tuya / Smart Life bulut xizmati yoki to‘lov agregatorlari (Tezcheck, Click, Payme) tomonidagi texnik uzilishlar uchun Ijrochi javobgar emas.": "5.3. Исполнитель не несёт ответственности за отключение электроэнергии, сбои местного интернет-провайдера, облачного сервиса Tuya / Smart Life или платёжных агрегаторов (Tezcheck, Click, Payme).",
    "5.4. Har qanday holatda ham, shu jumladan texnik nosozlik, ma’lumot yo‘qolishi yoki tizimning vaqtincha ishlamay qolishi oqibatida yuzaga kelgan da’volar bo‘yicha Ijrochining jami maksimal moddiy javobgarligi Buyurtmachi tomonidan oxirgi to‘langan 1 (bir) oylik obuna summasi miqdori bilan qat’iy cheklanadi. Boy berilgan foyda va bilvosita zararlar qoplanmaydi.": "5.4. В любом случае совокупная максимальная материальная ответственность Исполнителя по любым претензиям строго ограничивается суммой последнего оплаченного Заказчиком 1 (одного) месяца подписки. Упущенная выгода и косвенные убытки возмещению не подлежат.",
    "6. MAXFIYLIK VA MA’LUMOTLAR XAVFSIZLIGI": "6. КОНФИДЕНЦИАЛЬНОСТЬ И БЕЗОПАСНОСТЬ ДАННЫХ",
    "6.1. Har bir klubning ma’lumotlari alohida mantiqiy izolyatsiyada saqlanadi va boshqa klublarga oshkor etilmaydi.": "6.1. Данные каждого клуба хранятся в отдельной логической изоляции и не раскрываются другим клубам.",
    "6.2. Qonunchilikda nazarda tutilgan vakolatli davlat organlarining rasmiy so‘rovidan tashqari hollarda Buyurtmachining tijorat ma’lumotlari uchinchi shaxslarga berilmaydi.": "6.2. Коммерческие данные Заказчика не передаются третьим лицам, за исключением официальных запросов уполномоченных государственных органов в порядке, предусмотренном законом.",
    "7. FORS-MAJOR HOLATLARI": "7. ФОРС-МАЖОРНЫЕ ОБСТОЯТЕЛЬСТВА",
    "7.1. Tomonlar o‘z nazoratidan tashqaridagi yengib bo‘lmas kuchlar (tabiiy ofatlar, yong‘in, elektr va magistral aloqa tarmoqlarining ommaviy uzilishi, kiberhujumlar, davlat organlari qarorlari) oqibatida majburiyatlarni bajara olmagan taqdirda javobgarlikdan ozod qilinadilar.": "7.1. Стороны освобождаются от ответственности при невозможности исполнения обязательств вследствие обстоятельств непреодолимой силы (стихийные бедствия, пожар, массовые сбои электросетей и связи, кибератаки, решения госорганов).",
    "8. YAKUNIY QOIDALAR": "8. ЗАКЛЮЧИТЕЛЬНЫЕ ПОЛОЖЕНИЯ",
    "8.1. Ijrochi ushbu Shartnomaga bir tomonlama o‘zgartirish va qo‘shimchalar kiritish huquqiga ega; yangi tahrir tizimda e’lon qilingan paytdan boshlab kuchga kiradi.": "8.1. Исполнитель вправе в одностороннем порядке вносить изменения и дополнения в настоящий Договор; новая редакция вступает в силу с момента публикации в системе.",
    "8.2. Ushbu Shartnoma bo‘yicha yuzaga keladigan barcha nizolar avvalo muzokaralar yo‘li bilan, kelishuvga erishilmagan taqdirda esa O‘zbekiston Respublikasining amaldagi qonunchiligiga muvofiq hal etiladi.": "8.2. Все споры по настоящему Договору разрешаются путём переговоров, а при недостижении согласия — в соответствии с действующим законодательством Республики Узбекистан.",
    "Tanishdim va roziman": "Ознакомлен и согласен",

    // Backup, SaaS, Password, Cancel, Receipt Modals
    "🤖 Avtomatik Zaxira (Telegram & Kompyuter Sync)": "🤖 Авто-бэкап (Telegram и синхронизация с ПК)",
    "Telegram Bot Token (o'zgartirmasangiz bo'sh)": "Токен Telegram-бота (оставьте пустым, если не меняете)",
    "Telegram Chat / Kanal ID": "ID чата / канала Telegram",
    "Har 24 soatda avtomatik Telegramga yuborish": "Автоматически отправлять в Telegram каждые 24 часа",
    "Kompyuterga tortish kaliti (X-Backup-Key)": "Ключ для скачивания на ПК (X-Backup-Key)",
    "Kompyuterda:": "На компьютере:",
    "📤 Hozir Telegramga yuborish": "📤 Отправить в Telegram сейчас",
    "Yopish": "Закрыть",
    "Karta raqami": "Номер карты",
    "Karta egasi": "Владелец карты",
    "Click Secret Key (o'zgartirmasangiz bo'sh)": "Click Secret Key (оставьте пустым, если не меняете)",
    "Payme Key (ixtiyoriy)": "Payme Key (необяз.)",
    "⚡ Tezcheck.uz (Yagona Agregat API)": "⚡ Tezcheck.uz (Единый агрегатор API)",
    "Kassa kodi (X-Cash-Desk-Code)": "Код кассы (X-Cash-Desk-Code)",
    "Webhook Secret (ixtiyoriy)": "Webhook Secret (необяз.)",
    "Tezcheck API Token (Bearer)": "Tezcheck API Token (Bearer)",
    "💎 SaaS Tarifi": "💎 Тариф SaaS",
    "1 stol narxi (so'm / oy)": "Цена за 1 стол (сум / мес)",
    "Baza to'lov (ixtiyoriy, so'm)": "Базовый платёж (необяз., сум)",
    "Maksimal stollar": "Макс. столов",
    "Maksimal xodimlar": "Макс. сотрудников",
    "Qisqa tavsif": "Краткое описание",
    "💡 Tuya Wi-Fi chiroq nazorati": "💡 Управление Wi-Fi светом Tuya",
    "📊 Excel (CSV) eksport": "📊 Экспорт в Excel (CSV)",
    "🔑 Parolni o'zgartirish": "🔑 Сменить пароль",
    "Hozirgi parol": "Текущий пароль",
    "Yangi parol (kamida 6 belgi)": "Новый пароль (минимум 6 символов)",
    "Parolni yangilash": "Обновить пароль",
    "Adashib bosildi": "Нажато по ошибке",
    "Mijoz ketib qoldi": "Клиент ушёл",
    "Texnik nosozlik": "Техническая неисправность",
    "Elektr o'chdi": "Отключили свет",
    "Sabab (izoh)": "Причина (примечание)",
    "Bekor qilishni tasdiqlash": "Подтвердить отмену",
    "Variantni tanlang": "Выберите вариант",
    "Chek": "Чек",
    "🖨 Chop etish": "🖨 Печать",

    // Placeholders & Titles
    "Mahsulot qidirish...": "Поиск товара...",
    "Ism yoki telefon bo'yicha qidirish...": "Поиск по имени или телефону...",
    "🔍 Klub nomi, 5-xonali ID yoki telefon...": "🔍 Название клуба, 5-значный ID или телефон...",
    "To'lov izohi...": "Примечание к оплате...",
    "Masalan: Xprinter XP-80": "Например: Xprinter XP-80",
    "Masalan: Toshkent · +998 90 123 45 67": "Например: Ташкент · +998 90 123 45 67",
    "Tashrifingiz uchun rahmat!": "Спасибо за визит!",
    "Masalan: 2 kishi": "Например: 2 человека",
    "O‘yinchi ismi (masalan: Javlon)": "Имя игрока (например: Джавлон)",
    "Masalan: Jasur": "Например: Джасур",
    "https://...": "https://...",
    "Masalan: Coca-Cola 0.5L": "Например: Coca-Cola 0.5L",
    "Masalan: Coca-Cola": "Например: Coca-Cola",
    "Masalan: 0.5L": "Например: 0.5L",
    "Stol #7": "Стол №7",
    "Kamida 4 belgi": "Минимум 4 символа",
    "Masalan: Yangi partiya / Singan": "Например: Новая партия / Разбито",
    "O'zgartirish uchun kiriting": "Введите для изменения",
    "Masalan: 30": "Например: 30",
    "Ixtiyoriy: masalan 0 yoki 15": "Необяз.: например 0 или 15",
    "O'zgartirmasangiz bo'sh qoldiring": "Оставьте пустым, если не меняете",
    "Masalan: Royal Billiard": "Например: Royal Billiard",
    "Toshkent, Chilonzor": "Ташкент, Чиланзар",
    "-100... yoki 123456789": "-100... или 123456789",
    "O'zgartirmasangiz bo'sh": "Оставьте пустым, если не меняете",
    "Masalan: Business": "Например: Business",
    "Tarif imkoniyatlari haqida...": "О возможностях тарифа...",
    "Bekor qilish sababini yozing...": "Укажите причину отмены...",
    "Ekranni PIN bilan qulflash": "Заблокировать экран ПИН-кодом",
    "Hisobdan chiqish": "Выйти из аккаунта",
    "Yutqazganlar hisobi": "Учёт проигравших",
    "Oxirgisini olib tashlash": "Удалить последний",
    "Rele ulash": "Подключить реле",
    "Klubni o'chirish": "Удалить клуб",
    "✅ Yopilgan": "✅ Закрыт",
    "⏳ Qarzdor": "⏳ Должник",
    "Bloklash": "Заблокировать",
    "Faollashtirish": "Активировать",
    "✎ Tahrirlash": "✎ Изменить",
    "💡 Chiroqni yoqish": "💡 Включить свет",
    "🌑 Chiroqni o'chirish": "🌑 Выключить свет",
    "💡 Yoqildi": "💡 Включён",
    "🌑 O'chirildi": "🌑 Выключен",
    "O'yin boshlandi": "Игра началась",
    "O'yin yopildi": "Игра закрыта",
    "Qo'lda": "Вручную",
    "Simulyatsiya": "Симуляция",
    "HTTP Rele": "HTTP Реле",
    "Bor": "Есть",
    "Yo'q": "Нет",
    "✅ Ruxsat bor": "✅ Разрешено",
    "❌ Yo'q": "❌ Нет",
    "Muddati tugagan": "Истёк срок",
    "Blok": "Блок",
    "🔒 Login/Parol": "🔒 Логин/Пароль",
    "🔒 Parol": "🔒 Пароль",
    "Yutqazgan": "Проигравший",
    "Platforma egasi": "Владелец платформы",
    "Boshqa": "Ещё",
    "Hisobotlar": "Отчёты",
    "Tilni tanlash": "Выбор языка",
    "🛒 Savat": "🛒 Корзина",
    "🌐 Tilni tanlash": "🌐 Выбор языка",
    "Savat bo'sh": "Корзина пуста",
    "Mahsulot tanlang": "Выберите товар",
    "Savatni ochish →": "Открыть корзину →",
    "💳 Rasmiylashtirish": "💳 Оформить заказ",
    "← Orqaga": "← Назад",
    "✓ Sotish": "✓ Продать",
  };

  let observer = null;
  let applying = false;
  const pendingRoots = new Set();
  let rafScheduled = false;

  function flushPendingI18n() {
    rafScheduled = false;
    if (window.getLang() !== 'ru' || pendingRoots.size === 0) {
      pendingRoots.clear();
      return;
    }
    const roots = Array.from(pendingRoots);
    pendingRoots.clear();
    for (const r of roots) {
      if (r && r.isConnected) window.applyI18n(r);
    }
  }

  function translateNode(node) {
    const lang = window.getLang();
    if (node.nodeType === Node.TEXT_NODE) {
      const parent = node.parentElement;
      if (!parent) return;
      const tag = parent.tagName;
      if (tag === 'SCRIPT' || tag === 'STYLE' || tag === 'CODE' || tag === 'PRE') return;
      if (parent.closest('[data-no-i18n]')) return;

      if (node._uzText === undefined) {
        node._uzText = node.nodeValue;
      }
      const orig = node._uzText;
      if (lang === 'uz') {
        if (node.nodeValue !== orig) node.nodeValue = orig;
        return;
      }
      const trimmed = orig.trim();
      if (!trimmed) return;
      const ru = UZ_TO_RU[trimmed];
      if (ru) {
        const leading = orig.match(/^\s*/)[0];
        const trailing = orig.match(/\s*$/)[0];
        const nextVal = leading + ru + trailing;
        node._ruText = nextVal;
        if (node.nodeValue !== nextVal) node.nodeValue = nextVal;
      }
    } else if (node.nodeType === Node.ELEMENT_NODE) {
      if (node.hasAttribute('data-no-i18n')) return;
      if (node.hasAttribute('placeholder')) {
        if (node.dataset.uzPlaceholder === undefined) {
          node.dataset.uzPlaceholder = node.getAttribute('placeholder');
        }
        const origPh = node.dataset.uzPlaceholder;
        const nextPh = lang === 'ru' ? (UZ_TO_RU[origPh] || origPh) : origPh;
        if (node.getAttribute('placeholder') !== nextPh) node.setAttribute('placeholder', nextPh);
      }
      if (node.hasAttribute('title')) {
        if (node.dataset.uzTitle === undefined) {
          node.dataset.uzTitle = node.getAttribute('title');
        }
        const origTitle = node.dataset.uzTitle;
        const nextTitle = lang === 'ru' ? (UZ_TO_RU[origTitle] || origTitle) : origTitle;
        if (node.getAttribute('title') !== nextTitle) node.setAttribute('title', nextTitle);
      }
    }
  }

  window.applyI18n = function (root) {
    if (applying) return;
    applying = true;
    if (observer) observer.disconnect();
    try {
      const target = root || document.body;
      if (!target) return;

      if (document._uzDocTitle === undefined) {
        document._uzDocTitle = document.title;
      }
      const origDocTitle = document._uzDocTitle;
      document.title = window.getLang() === 'ru' ? (UZ_TO_RU[origDocTitle] || origDocTitle) : origDocTitle;
      document.documentElement.lang = window.getLang();

      const walker = document.createTreeWalker(target, NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT, null);
      let curr = walker.currentNode;
      while (curr) {
        translateNode(curr);
        curr = walker.nextNode();
      }
      updateLangButtons();
    } finally {
      applying = false;
      if (observer && document.body) {
        observer.observe(document.body, { childList: true, subtree: true });
      }
    }
  };

  function updateLangButtons() {
    const lang = window.getLang();
    document.querySelectorAll('.lang-btn').forEach((btn) => {
      btn.classList.toggle('active', btn.dataset.lang === lang);
    });
  }

  window.setLang = function (lang) {
    const next = lang === 'ru' ? 'ru' : 'uz';
    localStorage.setItem(STORAGE_KEY, next);
    if (typeof window.refreshActiveViewForLang === 'function') {
      window.refreshActiveViewForLang();
    }
    window.applyI18n(document.body);
  };

  document.addEventListener('DOMContentLoaded', () => {
    window.applyI18n(document.body);
    if (!observer && document.body) {
      observer = new MutationObserver((mutations) => {
        if (applying || window.getLang() !== 'ru') return;
        for (const m of mutations) {
          if (m.type === 'childList' && m.addedNodes.length) {
            for (const n of m.addedNodes) {
              if (n.nodeType === Node.ELEMENT_NODE) {
                const id = n.id || '';
                if (id.startsWith('timer-') || id.startsWith('price-') || id.startsWith('plbl-')) continue;
                pendingRoots.add(n);
              }
            }
          }
        }
        if (pendingRoots.size > 0 && !rafScheduled) {
          rafScheduled = true;
          requestAnimationFrame(flushPendingI18n);
        }
      });
      observer.observe(document.body, { childList: true, subtree: true });
    }
  });
})();
