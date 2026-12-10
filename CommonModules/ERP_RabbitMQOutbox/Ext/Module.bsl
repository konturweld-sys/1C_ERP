#Область ПрограммныйИнтерфейс

// ERP Outbox. Вызывается импортёром PDM после фиксации ERP-объекта.
// Сама постановка не публикует сообщение; dispatcher работает отдельно.

Функция ЗаписатьЗапросРегистрацииEORВТранзакции(
    Знач СсылкаНоменклатуры,
    Знач EntityId,
    Знач ERPSystemInstance,
    Знач PDMSystemInstance,
    Знач PDMSourceObjectId,
    Знач PDMRequestMessageId,
    Знач CorrelationId,
    Знач EntityVersion,
    Знач InitialSnapshot) Экспорт

    // ВАЖНО: функция не открывает и не фиксирует транзакцию.
    // Вызывать внутри транзакции, которая сохраняет импортированный ERP-объект.

    Если ТипЗнч(СсылкаНоменклатуры) <> Тип("СправочникСсылка.Номенклатура")
        Или Не ЗначениеЗаполнено(СсылкаНоменклатуры)
        Или Не ЭтоGUID(EntityId)
        Или ТипЗнч(ERPSystemInstance) <> Тип("Строка")
        Или ПустаяСтрока(ERPSystemInstance)
        Или СтрДлина(ERPSystemInstance) > 50
        Или ТипЗнч(PDMSystemInstance) <> Тип("Строка")
        Или ПустаяСтрока(PDMSystemInstance)
        Или СтрДлина(PDMSystemInstance) > 50
        Или Не ЭтоGUID(PDMSourceObjectId)
        Или Не ЭтоGUID(PDMRequestMessageId)
        Или ТипЗнч(EntityVersion) <> Тип("Число")
        Или EntityVersion < 1
        Или ТипЗнч(InitialSnapshot) <> Тип("Структура") Тогда
        ВызватьИсключение "INVALID_REGISTRATION_ARGUMENTS";
    КонецЕсли;

    Если ТипЗнч(CorrelationId) <> Тип("Строка") Или ПустаяСтрока(CorrelationId) Тогда
        CorrelationId = PDMRequestMessageId;
    КонецЕсли;
    Если СтрДлина(CorrelationId) > 64 Тогда
        ВызватьИсключение "INVALID_CORRELATION_ID";
    КонецЕсли;

    ERPSourceObjectId = Строка(СсылкаНоменклатуры.УникальныйИдентификатор());

    ЗапросОбъекта = Новый Запрос;
    ЗапросОбъекта.Текст =
    "ВЫБРАТЬ ПЕРВЫЕ 1
    |   Номенклатура.Ссылка
    |ИЗ
    |   Справочник.Номенклатура КАК Номенклатура
    |ГДЕ
    |   Номенклатура.Ссылка = &Ссылка";
    ЗапросОбъекта.УстановитьПараметр("Ссылка", СсылкаНоменклатуры);
    Если ЗапросОбъекта.Выполнить().Пустой() Тогда
        ВызватьИсключение "ERP_NOMENCLATURE_NOT_FOUND";
    КонецЕсли;

    Блокировка = Новый БлокировкаДанных;
    БлокировкаEntity = Блокировка.Добавить("РегистрСведений.ERP_ЗапросыРегистрацииEOR");
    БлокировкаEntity.УстановитьЗначение("EntityId", EntityId);
    БлокировкаObject = Блокировка.Добавить("РегистрСведений.ERP_ЗапросыРегистрацииEOR");
    БлокировкаObject.УстановитьЗначение("ERPSourceObjectId", ERPSourceObjectId);
    Блокировка.Заблокировать();

    ЗапросСуществующих = Новый Запрос;
    ЗапросСуществующих.Текст =
    "ВЫБРАТЬ
    |   Outbox.EntityId КАК EntityId,
    |   Outbox.ERPSourceObjectId КАК ERPSourceObjectId,
    |   Outbox.MessageId КАК MessageId,
    |   Outbox.PDMSystemInstance КАК PDMSystemInstance,
    |   Outbox.PDMSourceObjectId КАК PDMSourceObjectId,
    |   Outbox.PDMRequestMessageId КАК PDMRequestMessageId,
    |   Outbox.EnvelopeJSON КАК EnvelopeJSON
    |ИЗ
    |   РегистрСведений.ERP_ЗапросыРегистрацииEOR КАК Outbox
    |ГДЕ
    |   Outbox.EntityId = &EntityId
    |   ИЛИ Outbox.ERPSourceObjectId = &ERPSourceObjectId";
    ЗапросСуществующих.УстановитьПараметр("EntityId", EntityId);
    ЗапросСуществующих.УстановитьПараметр("ERPSourceObjectId", ERPSourceObjectId);
    ВыборкаСуществующих = ЗапросСуществующих.Выполнить().Выбрать();

    Пока ВыборкаСуществующих.Следующий() Цикл
        Если ВыборкаСуществующих.EntityId <> EntityId
            Или ВыборкаСуществующих.ERPSourceObjectId <> ERPSourceObjectId
            Или ВыборкаСуществующих.PDMSystemInstance <> PDMSystemInstance
            Или ВыборкаСуществующих.PDMSourceObjectId <> PDMSourceObjectId
            Или ВыборкаСуществующих.PDMRequestMessageId <> PDMRequestMessageId Тогда
            ВызватьИсключение "ERP_EOR_OUTBOX_IDENTITY_CONFLICT";
        КонецЕсли;

        ЧтениеСуществующегоJSON = Новый ЧтениеJSON;
        ЧтениеСуществующегоJSON.УстановитьСтроку(ВыборкаСуществующих.EnvelopeJSON);
        СуществующийEnvelope = ПрочитатьJSON(ЧтениеСуществующегоJSON);
        ЧтениеСуществующегоJSON.Закрыть();
        СуществующийPayload = Неопределено;
        СуществующийСнимок = Неопределено;
        Если ТипЗнч(СуществующийEnvelope) <> Тип("Структура")
            Или Не СуществующийEnvelope.Свойство("Payload", СуществующийPayload)
            Или ТипЗнч(СуществующийPayload) <> Тип("Структура")
            Или Не СуществующийPayload.Свойство("InitialSnapshot", СуществующийСнимок)
            Или ТипЗнч(СуществующийСнимок) <> Тип("Структура")
            Или СериализоватьJSON(СуществующийСнимок) <> СериализоватьJSON(InitialSnapshot) Тогда
            ВызватьИсключение "ERP_EOR_OUTBOX_SNAPSHOT_CONFLICT";
        КонецЕсли;

        Возврат ВыборкаСуществующих.MessageId;
    КонецЦикла;

    MessageId = Строка(Новый УникальныйИдентификатор());
    ДатаUTC = ТекущаяУниверсальнаяДата();
    ДатаСтрокойUTC = Формат(ДатаUTC, "ДФ=yyyy-MM-dd'T'HH:mm:ss'Z'");

    Payload = Новый Структура;
    Payload.Вставить("EntityId", EntityId);
    Payload.Вставить("ERPSourceObjectId", ERPSourceObjectId);
    Payload.Вставить("ERPSourceObjectType", "Nomenclature");
    Payload.Вставить("EntityVersion", EntityVersion);
    Payload.Вставить("InitialSnapshot", InitialSnapshot);

    Envelope = Новый Структура;
    Envelope.Вставить("MessageId", MessageId);
    Envelope.Вставить("CreatedAtUtc", ДатаСтрокойUTC);
    Envelope.Вставить("EventTimestampUtc", ДатаСтрокойUTC);
    Envelope.Вставить("SourceSystemInstance", ERPSystemInstance);
    Envelope.Вставить("SourceObjectId", ERPSourceObjectId);
    Envelope.Вставить("EntityType", "Nomenclature");
    Envelope.Вставить("EventType", "ERPSourceObjectRegistrationRequested");
    Envelope.Вставить("EntityVersion", EntityVersion);
    Envelope.Вставить("SchemaVersion", "1.0");
    Envelope.Вставить("CorrelationId", CorrelationId);
    Envelope.Вставить("CausationId", PDMRequestMessageId);
    Envelope.Вставить("Payload", Payload);

    ЗаписьOutbox = РегистрыСведений.ERP_ЗапросыРегистрацииEOR.СоздатьМенеджерЗаписи();
    ЗаписьOutbox.EntityId = EntityId;
    ЗаписьOutbox.ERPSourceObjectId = ERPSourceObjectId;
    ЗаписьOutbox.MessageId = MessageId;
    ЗаписьOutbox.EnvelopeJSON = СериализоватьJSON(Envelope);
    ЗаписьOutbox.Статус = "Pending";
    ЗаписьOutbox.КоличествоПопыток = 0;
    ЗаписьOutbox.СледующаяПопыткаUTC = ДатаUTC;
    ЗаписьOutbox.ВладелецАренды = "";
    ЗаписьOutbox.АрендаДоUTC = Дата(1, 1, 1);
    ЗаписьOutbox.ПоследняяОшибка = "";
    ЗаписьOutbox.PDMSystemInstance = PDMSystemInstance;
    ЗаписьOutbox.PDMSourceObjectId = PDMSourceObjectId;
    ЗаписьOutbox.PDMRequestMessageId = PDMRequestMessageId;
    ЗаписьOutbox.CorrelationId = CorrelationId;
    ЗаписьOutbox.ДатаСозданияUTC = ДатаUTC;
    ЗаписьOutbox.Записать();

    Возврат MessageId;

КонецФункции


Функция ОпубликоватьПакетИзФайла(Знач Лимит = 20) Экспорт

    Если Лимит < 1 Или Лимит > 100 Тогда
        ВызватьИсключение "Лимит ERP Outbox должен быть от 1 до 100.";
    КонецЕсли;

    Настройки = ERP_RabbitMQТранспорт.ПрочитатьНастройки();
    Брокер = ERP_RabbitMQТранспорт.СоздатьБрокер(
        Настройки.Сервер, Настройки.Порт, Настройки.Пользователь,
        Настройки.Пароль, Настройки.ВиртуальныйХост
    );

    ВладелецОбработки = Строка(Новый УникальныйИдентификатор());
    СейчасUTC = ТекущаяУниверсальнаяДата();

    Запрос = Новый Запрос;
    Запрос.Текст =
    "ВЫБРАТЬ ПЕРВЫЕ 100
    |   Outbox.EntityId КАК EntityId,
    |   Outbox.ERPSourceObjectId КАК ERPSourceObjectId,
    |   Outbox.MessageId КАК MessageId,
    |   Outbox.EnvelopeJSON КАК EnvelopeJSON,
    |   Outbox.CorrelationId КАК CorrelationId
    |ИЗ
    |   РегистрСведений.ERP_ЗапросыРегистрацииEOR КАК Outbox
    |ГДЕ
    |   (Outbox.Статус = &Pending И Outbox.СледующаяПопыткаUTC <= &СейчасUTC
    |       И Outbox.АрендаДоUTC <= &СейчасUTC)
    |   ИЛИ (Outbox.Статус = &InProgress И Outbox.АрендаДоUTC <= &СейчасUTC)";
    Запрос.УстановитьПараметр("Pending", "Pending");
    Запрос.УстановитьПараметр("InProgress", "InProgress");
    Запрос.УстановитьПараметр("СейчасUTC", СейчасUTC);
    Выборка = Запрос.Выполнить().Выбрать();

    Опубликовано = 0;
    Попыток = 0;

    Пока Выборка.Следующий() И Попыток < Лимит Цикл

        Попыток = Попыток + 1;
        EntityId = Выборка.EntityId;
        ERPSourceObjectId = Выборка.ERPSourceObjectId;
        MessageId = Выборка.MessageId;
        EnvelopeJSON = Выборка.EnvelopeJSON;
        CorrelationId = Выборка.CorrelationId;

        Захвачено = Ложь;
        НачатьТранзакцию();
        Попытка
            Блокировка = Новый БлокировкаДанных;
            Элемент = Блокировка.Добавить("РегистрСведений.ERP_ЗапросыРегистрацииEOR");
            Элемент.УстановитьЗначение("EntityId", EntityId);
            Элемент.УстановитьЗначение("ERPSourceObjectId", ERPSourceObjectId);
            Блокировка.Заблокировать();

            Запись = РегистрыСведений.ERP_ЗапросыРегистрацииEOR.СоздатьМенеджерЗаписи();
            Запись.EntityId = EntityId;
            Запись.ERPSourceObjectId = ERPSourceObjectId;
            Запись.Прочитать();

            Если Запись.АрендаДоUTC <= СейчасUTC
                И ((Запись.Статус = "Pending" И Запись.СледующаяПопыткаUTC <= СейчасUTC)
                    Или Запись.Статус = "InProgress") Тогда
                Запись.Статус = "InProgress";
                Запись.ВладелецАренды = ВладелецОбработки;
                Запись.АрендаДоUTC = ДобавитьКДате(СейчасUTC, Секунда, 300);
                Запись.Записать();
                Захвачено = Истина;
            КонецЕсли;

            ЗафиксироватьТранзакцию();
        Исключение
            ОтменитьТранзакцию();
            ЗаписьЖурналаРегистрации(
                "ERP_RabbitMQOutbox", УровеньЖурналаРегистрации.Ошибка, , ,
                "Outbox lease acquisition failed: " + КраткоеПредставлениеОшибки(ИнформацияОбОшибке())
            );
        КонецПопытки;

        Если Не Захвачено Тогда
            Продолжить;
        КонецЕсли;

        УспехПубликации = Ложь;
        ТекстОшибки = "";
        Попытка
            ERP_RabbitMQТранспорт.ОпубликоватьПодтвержденно(
                Брокер, "", "erp_to_eor_events", EnvelopeJSON, MessageId, CorrelationId
            );
            УспехПубликации = Истина;
        Исключение
            ТекстОшибки = КраткоеПредставлениеОшибки(ИнформацияОбОшибке());
        КонецПопытки;

        НачатьТранзакцию();
        Попытка
            Блокировка = Новый БлокировкаДанных;
            Элемент = Блокировка.Добавить("РегистрСведений.ERP_ЗапросыРегистрацииEOR");
            Элемент.УстановитьЗначение("EntityId", EntityId);
            Элемент.УстановитьЗначение("ERPSourceObjectId", ERPSourceObjectId);
            Блокировка.Заблокировать();

            Запись = РегистрыСведений.ERP_ЗапросыРегистрацииEOR.СоздатьМенеджерЗаписи();
            Запись.EntityId = EntityId;
            Запись.ERPSourceObjectId = ERPSourceObjectId;
            Запись.Прочитать();

            Если Запись.ВладелецАренды = ВладелецОбработки Тогда
                Запись.КоличествоПопыток = Запись.КоличествоПопыток + 1;
                Если УспехПубликации Тогда
                    Запись.Статус = "Delivered";
                    Запись.ПоследняяОшибка = "";
                    Запись.СледующаяПопыткаUTC = Дата(1, 1, 1);
                    Опубликовано = Опубликовано + 1;
                Иначе
                    ЗадержкаСекунд = Мин(300, 5 * Запись.КоличествоПопыток);
                    Запись.Статус = "Pending";
                    Запись.ПоследняяОшибка = Лев(ТекстОшибки, 2000);
                    Запись.СледующаяПопыткаUTC = ДобавитьКДате(ТекущаяУниверсальнаяДата(), Секунда, ЗадержкаСекунд);
                КонецЕсли;
                Запись.ВладелецАренды = "";
                Запись.АрендаДоUTC = Дата(1, 1, 1);
                Запись.Записать();
            КонецЕсли;

            ЗафиксироватьТранзакцию();
        Исключение
            ОтменитьТранзакцию();
            ЗаписьЖурналаРегистрации(
                "ERP_RabbitMQOutbox", УровеньЖурналаРегистрации.Ошибка, , ,
                "Outbox result finalization failed: " + КраткоеПредставлениеОшибки(ИнформацияОбОшибке())
            );
            Брокер = Неопределено;
            Прервать;
        КонецПопытки;

        Если Не УспехПубликации Тогда
            Брокер = Неопределено;
            Прервать;
        КонецЕсли;

    КонецЦикла;

    Брокер = Неопределено;
    Возврат Опубликовано;

КонецФункции


Функция СериализоватьJSON(Значение)
    ЗаписьJSON = Новый ЗаписьJSON;
    ЗаписьJSON.УстановитьСтроку();
    ЗаписатьJSON(ЗаписьJSON, Значение);
    Возврат ЗаписьJSON.Закрыть();
КонецФункции


Функция ЭтоGUID(Знач Значение)
    Если ТипЗнч(Значение) <> Тип("Строка") Или СтрДлина(Значение) <> 36 Тогда
        Возврат Ложь;
    КонецЕсли;
    Попытка
        ПроверенныйИдентификатор = Новый УникальныйИдентификатор(Значение);
        Возврат Истина;
    Исключение
        Возврат Ложь;
    КонецПопытки;
КонецФункции

#КонецОбласти
