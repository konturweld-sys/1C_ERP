#Область ПрограммныйИнтерфейс

// Ручной EOR → ERP Consumer. Не включается регламентным заданием.

Функция ОбработатьПакетEORИзФайла(Знач Лимит = 10) Экспорт

    Если Лимит < 1 Или Лимит > 100 Тогда
        ВызватьИсключение "Лимит ERP Consumer должен быть от 1 до 100.";
    КонецЕсли;

    Настройки = ERP_RabbitMQТранспорт.ПрочитатьНастройки();
    Брокер = ERP_RabbitMQТранспорт.СоздатьБрокер(
        Настройки.Сервер,
        Настройки.Порт,
        Настройки.Пользователь,
        Настройки.Пароль,
        Настройки.ВиртуальныйХост
    );

    ИдентификаторПотребителя = "erp-eor-"
        + НРег(Строка(Новый УникальныйИдентификатор()));

    ERP_RabbitMQТранспорт.НачатьПотребление(
        Брокер,
        "eor_to_erp_events",
        ИдентификаторПотребителя,
        10
    );

    Обработано = 0;

    Пока Обработано < Лимит Цикл
        Сообщение = ERP_RabbitMQТранспорт.ПолучитьСледующееСообщение(
            Брокер,
            "eor_to_erp_events",
            1000
        );

        Если Сообщение = Неопределено Тогда
            Прервать;
        КонецЕсли;

        Результат = ERP_RabbitMQInbox.ОбработатьСобытиеRabbitMQ(
            Сообщение.Body,
            Настройки,
            Сообщение.MessageId
        );

        Если Не Результат.Успех Тогда
            ЗаписьЖурналаРегистрации(
                "ERP_RabbitMQConsumer",
                УровеньЖурналаРегистрации.Ошибка,
                ,
                ,
                "EOR confirmation left unacked. MessageId="
                    + Строка(Сообщение.MessageId)
                    + "; code="
                    + Результат.КодОшибки
            );
            Попытка
                ERP_RabbitMQТранспорт.ОстановитьПотребление(Брокер);
            Исключение
                ЗаписьЖурналаРегистрации("ERP_RabbitMQConsumer", УровеньЖурналаРегистрации.Предупреждение, , ,
                    "Не удалось отменить EOR Consumer перед освобождением соединения: "
                    + КраткоеПредставлениеОшибки(ИнформацияОбОшибке()));
            КонецПопытки;
            Брокер = Неопределено;
            ВызватьИсключение "EOR confirmation was not ACKed: " + Результат.КодОшибки;
        КонецЕсли;

        ERP_RabbitMQТранспорт.ПодтвердитьСообщение(
            Брокер,
            Сообщение.DeliveryTag
        );

        Обработано = Обработано + 1;
    КонецЦикла;

    ERP_RabbitMQТранспорт.ОстановитьПотребление(Брокер);
    Брокер = Неопределено;
    Возврат Обработано;

КонецФункции


// Ручной PDM → ERP Consumer. Импортирует полный снимок и только после
// успешного импорта ставит ERPSourceObjectRegistrationRequested в Outbox.
// Регламентное задание намеренно не создаётся и не включается.
Функция ОбработатьПакетPDMИзФайла(Знач Лимит = 10) Экспорт

    Если Лимит < 1 Или Лимит > 100 Тогда
        ВызватьИсключение "Лимит PDM Consumer должен быть от 1 до 100.";
    КонецЕсли;

    Настройки = ERP_RabbitMQТранспорт.ПрочитатьНастройки();

    ЗапросИсточника = Новый Запрос;
    ЗапросИсточника.Текст =
    "ВЫБРАТЬ ПЕРВЫЕ 2
    |   Источники.Ссылка КАК Ссылка
    |ИЗ
    |   Справочник.ИсточникиЗагрузкиПроизводственнойНСИ КАК Источники
    |ГДЕ
    |   Источники.Код = &Код
    |   И НЕ Источники.ПометкаУдаления";
    ЗапросИсточника.УстановитьПараметр("Код", Настройки.PDMSystemCode);
    ВыборкаИсточника = ЗапросИсточника.Выполнить().Выбрать();

    Если Не ВыборкаИсточника.Следующий() Тогда
        ВызватьИсключение "PDM_DATA_SOURCE_NOT_CONFIGURED";
    КонецЕсли;

    СсылкаИсточникаДанных = ВыборкаИсточника.Ссылка;
    Если ВыборкаИсточника.Следующий() Тогда
        ВызватьИсключение "PDM_DATA_SOURCE_CODE_NOT_UNIQUE";
    КонецЕсли;

    ИсточникДанныхОбъект = СсылкаИсточникаДанных.ПолучитьОбъект();
    Если ИсточникДанныхОбъект.ФорматОбмена <> Перечисления.ЗагрузкаНСИФорматы.JSON
        Или Не ИсточникДанныхОбъект.ПроверитьЗаполнение() Тогда
        ВызватьИсключение "PDM_DATA_SOURCE_INVALID";
    КонецЕсли;

    Брокер = ERP_RabbitMQТранспорт.СоздатьБрокер(
        Настройки.Сервер,
        Настройки.Порт,
        Настройки.Пользователь,
        Настройки.Пароль,
        Настройки.ВиртуальныйХост
    );

    ИдентификаторПотребителя = "erp-pdm-"
        + НРег(Строка(Новый УникальныйИдентификатор()));

    ERP_RabbitMQТранспорт.НачатьПотребление(
        Брокер,
        "pdm_to_erp_events",
        ИдентификаторПотребителя,
        10
    );

    Обработано = 0;

    Пока Обработано < Лимит Цикл

        Сообщение = ERP_RabbitMQТранспорт.ПолучитьСледующееСообщение(
            Брокер,
            "pdm_to_erp_events",
            1000
        );

        Если Сообщение = Неопределено Тогда
            Прервать;
        КонецЕсли;

        Результат = ОбработатьСобытиеPDM(
            Сообщение.Body,
            Настройки,
            СсылкаИсточникаДанных,
            Сообщение.MessageId
        );

        Если Не Результат.Успех Тогда
            ЗаписьЖурналаРегистрации(
                "ERP_RabbitMQConsumer",
                УровеньЖурналаРегистрации.Ошибка,
                ,
                ,
                "PDM snapshot left unacked. MessageId="
                    + Строка(Сообщение.MessageId)
                    + "; code="
                    + Результат.КодОшибки
            );
            // Отменяем consumer; освобождение AddIn-объекта ниже/при выходе
            // закрывает соединение, и RabbitMQ повторно ставит delivery в очередь.
            Попытка
                ERP_RabbitMQТранспорт.ОстановитьПотребление(Брокер);
            Исключение
                ЗаписьЖурналаРегистрации("ERP_RabbitMQConsumer", УровеньЖурналаРегистрации.Предупреждение, , ,
                    "Не удалось отменить PDM Consumer перед освобождением соединения: "
                    + КраткоеПредставлениеОшибки(ИнформацияОбОшибке()));
            КонецПопытки;
            Брокер = Неопределено;
            ВызватьИсключение "PDM snapshot was not ACKed: " + Результат.КодОшибки;
        КонецЕсли;

        ERP_RabbitMQТранспорт.ПодтвердитьСообщение(
            Брокер,
            Сообщение.DeliveryTag
        );

        Обработано = Обработано + 1;

    КонецЦикла;

    ERP_RabbitMQТранспорт.ОстановитьПотребление(Брокер);
    Брокер = Неопределено;
    Возврат Обработано;

КонецФункции


Функция ОбработатьСобытиеPDM(
    Знач ТелоСообщенияJSON,
    Знач Настройки,
    Знач СсылкаИсточникаДанных,
    Знач ИдентификаторБрокера = "") Экспорт

    Результат = Новый Структура("Успех,КодОшибки,Повтор,ERPObjectId", Ложь, "", Ложь, Неопределено);

    Попытка

        ЧтениеJSON = Новый ЧтениеJSON;
        ЧтениеJSON.УстановитьСтроку(ТелоСообщенияJSON);
        Envelope = ПрочитатьJSON(ЧтениеJSON);
        ЧтениеJSON.Закрыть();

        Если ТипЗнч(Envelope) <> Тип("Структура") Тогда
            ВызватьИсключение "INVALID_ENVELOPE";
        КонецЕсли;

        MessageId = "";
        PDMSystemInstance = "";
        EntityId = "";
        SourceObjectId = "";
        EntityType = "";
        EventType = "";
        SchemaVersion = "";
        CreatedAtUtc = "";
        EventTimestampUtc = "";
        CorrelationId = "";
        CausationId = "";
        EntityVersion = 0;
        Payload = Неопределено;

        Если Не Envelope.Свойство("MessageId", MessageId)
            Или Не Envelope.Свойство("SourceSystemInstance", PDMSystemInstance)
            Или Не Envelope.Свойство("EntityId", EntityId)
            Или Не Envelope.Свойство("SourceObjectId", SourceObjectId)
            Или Не Envelope.Свойство("EntityType", EntityType)
            Или Не Envelope.Свойство("EventType", EventType)
            Или Не Envelope.Свойство("SchemaVersion", SchemaVersion)
            Или Не Envelope.Свойство("CreatedAtUtc", CreatedAtUtc)
            Или Не Envelope.Свойство("EventTimestampUtc", EventTimestampUtc)
            Или Не Envelope.Свойство("CorrelationId", CorrelationId)
            Или Не Envelope.Свойство("CausationId", CausationId)
            Или Не Envelope.Свойство("EntityVersion", EntityVersion)
            Или Не Envelope.Свойство("Payload", Payload) Тогда
            ВызватьИсключение "ENVELOPE_REQUIRED_FIELD_MISSING";
        КонецЕсли;

        Если EventType <> "NomenclatureSnapshotPublished"
            Или SchemaVersion <> "1.0"
            Или EntityType <> "Nomenclature"
            Или PDMSystemInstance <> Настройки.PDMSystemInstance
            Или ТипЗнч(PDMSystemInstance) <> Тип("Строка")
            Или ПустаяСтрока(PDMSystemInstance)
            Или СтрДлина(PDMSystemInstance) > 50
            Или ТипЗнч(CreatedAtUtc) <> Тип("Строка")
            Или ПустаяСтрока(CreatedAtUtc)
            Или ТипЗнч(EventTimestampUtc) <> Тип("Строка")
            Или ПустаяСтрока(EventTimestampUtc)
            Или ТипЗнч(CorrelationId) <> Тип("Строка")
            Или ПустаяСтрока(CorrelationId)
            Или ТипЗнч(EntityVersion) <> Тип("Число")
            Или EntityVersion < 1 Тогда
            ВызватьИсключение "UNSUPPORTED_EVENT_OR_SOURCE";
        КонецЕсли;

        Если Не ЭтоGUID(MessageId)
            Или Не ЭтоGUID(EntityId)
            Или Не ЭтоGUID(SourceObjectId)
            Или Не ЭтоGUID(CausationId) Тогда
            ВызватьИсключение "INVALID_ENVELOPE_GUID";
        КонецЕсли;

        Если Не ПустаяСтрока(ИдентификаторБрокера)
            И ИдентификаторБрокера <> MessageId Тогда
            ВызватьИсключение "AMQP_MESSAGE_ID_MISMATCH";
        КонецЕсли;

        Если ТипЗнч(Payload) <> Тип("Структура") Тогда
            ВызватьИсключение "INVALID_PAYLOAD";
        КонецЕсли;

        PayloadEntityId = "";
        PayloadSourceObjectId = "";
        PayloadEntityType = "";
        PayloadEntityVersion = 0;
        Snapshot = Неопределено;

        Если Не Payload.Свойство("EntityId", PayloadEntityId)
            Или Не Payload.Свойство("SourceObjectId", PayloadSourceObjectId)
            Или Не Payload.Свойство("EntityType", PayloadEntityType)
            Или Не Payload.Свойство("EntityVersion", PayloadEntityVersion)
            Или Не Payload.Свойство("Snapshot", Snapshot) Тогда
            ВызватьИсключение "SNAPSHOT_PAYLOAD_REQUIRED_FIELD_MISSING";
        КонецЕсли;

        Если PayloadEntityId <> EntityId
            Или PayloadSourceObjectId <> SourceObjectId
            Или PayloadEntityType <> EntityType
            Или ТипЗнч(PayloadEntityVersion) <> Тип("Число")
            Или PayloadEntityVersion <> EntityVersion
            Или ТипЗнч(Snapshot) <> Тип("Структура") Тогда
            ВызватьИсключение "SNAPSHOT_PAYLOAD_MISMATCH";
        КонецЕсли;

        Если СсылкаИсточникаДанных.Код <> Настройки.PDMSystemCode
            Или СсылкаИсточникаДанных.ПометкаУдаления Тогда
            ВызватьИсключение "PDM_DATA_SOURCE_NOT_AUTHORIZED";
        КонецЕсли;

        // Быстрый Inbox check до импорта: повтор завершённого сообщения
        // не должен повторно менять ERP-объект.
        НачатьТранзакцию();
        Попытка
            БлокировкаInbox = Новый БлокировкаДанных;
            ЭлементInbox = БлокировкаInbox.Добавить("РегистрСведений.ERP_ВходящиеСобытияPDM");
            ЭлементInbox.УстановитьЗначение("PDMSystemInstance", PDMSystemInstance);
            ЭлементInbox.УстановитьЗначение("MessageId", MessageId);
            БлокировкаInbox.Заблокировать();

            ЗапросInbox = Новый Запрос;
            ЗапросInbox.Текст =
            "ВЫБРАТЬ ПЕРВЫЕ 1
            |   Inbox.EnvelopeJSON КАК EnvelopeJSON,
            |   Inbox.Статус КАК Статус
            |ИЗ
            |   РегистрСведений.ERP_ВходящиеСобытияPDM КАК Inbox
            |ГДЕ
            |   Inbox.PDMSystemInstance = &PDMSystemInstance
            |   И Inbox.MessageId = &MessageId";
            ЗапросInbox.УстановитьПараметр("PDMSystemInstance", PDMSystemInstance);
            ЗапросInbox.УстановитьПараметр("MessageId", MessageId);
            ВыборкаInbox = ЗапросInbox.Выполнить().Выбрать();

            Если ВыборкаInbox.Следующий() Тогда
                Если ВыборкаInbox.EnvelopeJSON <> ТелоСообщенияJSON
                    Или ВыборкаInbox.Статус <> "Processed" Тогда
                    ВызватьИсключение "INBOX_MESSAGE_ID_CONFLICT";
                КонецЕсли;
                ЗафиксироватьТранзакцию();
                Результат.Успех = Истина;
                Результат.Повтор = Истина;
                Возврат Результат;
            КонецЕсли;

            ЗафиксироватьТранзакцию();
        Исключение
            ОтменитьТранзакцию();
            ВызватьИсключение;
        КонецПопытки;

        РезультатИмпорта = Обработки.ЗагрузкаПроизводственнойНСИ.Создать().ВыполнитьЗагрузкуНоменклатурыИзJSON(
            СсылкаИсточникаДанных,
            SourceObjectId,
            Snapshot
        );

        Если Не РезультатИмпорта.Успех Тогда
            Результат.КодОшибки = РезультатИмпорта.КодОшибки;
            Возврат Результат;
        КонецЕсли;

        // Outbox и Inbox фиксируются одной транзакцией после успешного импорта.
        // Повторная доставка с тем же MessageId и тем же envelope безопасна.
        НачатьТранзакцию();
        Попытка
            БлокировкаInbox = Новый БлокировкаДанных;
            ЭлементInbox = БлокировкаInbox.Добавить("РегистрСведений.ERP_ВходящиеСобытияPDM");
            ЭлементInbox.УстановитьЗначение("PDMSystemInstance", PDMSystemInstance);
            ЭлементInbox.УстановитьЗначение("MessageId", MessageId);
            БлокировкаInbox.Заблокировать();

            ЗапросInbox = Новый Запрос;
            ЗапросInbox.Текст =
            "ВЫБРАТЬ ПЕРВЫЕ 1
            |   Inbox.EnvelopeJSON КАК EnvelopeJSON,
            |   Inbox.Статус КАК Статус
            |ИЗ
            |   РегистрСведений.ERP_ВходящиеСобытияPDM КАК Inbox
            |ГДЕ
            |   Inbox.PDMSystemInstance = &PDMSystemInstance
            |   И Inbox.MessageId = &MessageId";
            ЗапросInbox.УстановитьПараметр("PDMSystemInstance", PDMSystemInstance);
            ЗапросInbox.УстановитьПараметр("MessageId", MessageId);
            ВыборкаInbox = ЗапросInbox.Выполнить().Выбрать();

            Если ВыборкаInbox.Следующий() Тогда
                Если ВыборкаInbox.EnvelopeJSON <> ТелоСообщенияJSON
                    Или ВыборкаInbox.Статус <> "Processed" Тогда
                    ВызватьИсключение "INBOX_MESSAGE_ID_CONFLICT";
                КонецЕсли;
                ЗафиксироватьТранзакцию();
                Результат.Успех = Истина;
                Результат.Повтор = Истина;
                Возврат Результат;
            КонецЕсли;

            ERP_RabbitMQOutbox.ЗаписатьЗапросРегистрацииEORВТранзакции(
                РезультатИмпорта.ERPObjectId,
                EntityId,
                Настройки.SourceSystemInstance,
                PDMSystemInstance,
                SourceObjectId,
                CausationId,
                CorrelationId,
                EntityVersion,
                Snapshot
            );

            ЗаписьInbox = РегистрыСведений.ERP_ВходящиеСобытияPDM.СоздатьМенеджерЗаписи();
            ЗаписьInbox.PDMSystemInstance = PDMSystemInstance;
            ЗаписьInbox.MessageId = MessageId;
            ЗаписьInbox.EnvelopeJSON = ТелоСообщенияJSON;
            ЗаписьInbox.EntityId = EntityId;
            ЗаписьInbox.SourceObjectId = SourceObjectId;
            ЗаписьInbox.RequestMessageId = CausationId;
            ЗаписьInbox.Статус = "Processed";
            ЗаписьInbox.ДатаОбработкиUTC = ТекущаяУниверсальнаяДата();
            ЗаписьInbox.Записать();

            ЗафиксироватьТранзакцию();
        Исключение
            ОтменитьТранзакцию();
            ВызватьИсключение;
        КонецПопытки;

        Результат.Успех = Истина;
        Результат.ERPObjectId = РезультатИмпорта.ERPObjectId;

    Исключение
        Результат.КодОшибки = КраткоеПредставлениеОшибки(ИнформацияОбОшибке());
    КонецПопытки;

    Возврат Результат;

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
