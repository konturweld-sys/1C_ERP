#Область ПрограммныйИнтерфейс

// EOR → ERP confirmation Inbox. Связь, Inbox и проверка Outbox фиксируются
// одной транзакцией. Бизнес-реквизиты номенклатуры не изменяются.

Функция ОбработатьСобытиеRabbitMQ(
    Знач ТелоСообщенияJSON,
    Знач Настройки,
    Знач ИдентификаторБрокера = "") Экспорт

    Результат = Новый Структура("Успех,КодОшибки,Повтор", Ложь, "", Ложь);
    ТранзакцияНачата = Ложь;

    Попытка
        ЧтениеJSON = Новый ЧтениеJSON;
        ЧтениеJSON.УстановитьСтроку(ТелоСообщенияJSON);
        Envelope = ПрочитатьJSON(ЧтениеJSON);
        ЧтениеJSON.Закрыть();

        Если ТипЗнч(Envelope) <> Тип("Структура") Тогда
            ВызватьИсключение "INVALID_ENVELOPE";
        КонецЕсли;

        MessageId = "";
        EORSystemInstance = "";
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
            Или Не Envelope.Свойство("SourceSystemInstance", EORSystemInstance)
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

        Если EventType <> "ERPSourceObjectRegistrationConfirmed"
            Или SchemaVersion <> "1.0"
            Или EntityType <> "Nomenclature"
            Или EORSystemInstance <> Настройки.EORSystemInstance
            Или ТипЗнч(CreatedAtUtc) <> Тип("Строка")
            Или ПустаяСтрока(CreatedAtUtc)
            Или ТипЗнч(EventTimestampUtc) <> Тип("Строка")
            Или ПустаяСтрока(EventTimestampUtc)
            Или ТипЗнч(CorrelationId) <> Тип("Строка")
            Или ПустаяСтрока(CorrelationId)
            Или ТипЗнч(CausationId) <> Тип("Строка")
            Или ПустаяСтрока(CausationId)
            Или ТипЗнч(EntityVersion) <> Тип("Число")
            Или EntityVersion < 1 Тогда
            ВызватьИсключение "UNSUPPORTED_EVENT_OR_SOURCE";
        КонецЕсли;

        Если Не ЭтоGUID(MessageId) Или Не ЭтоGUID(EntityId) Или Не ЭтоGUID(SourceObjectId) Тогда
            ВызватьИсключение "INVALID_ENVELOPE_GUID";
        КонецЕсли;

        Если Не ПустаяСтрока(ИдентификаторБрокера)
            И ИдентификаторБрокера <> MessageId Тогда
            ВызватьИсключение "AMQP_MESSAGE_ID_MISMATCH";
        КонецЕсли;

        Если ТипЗнч(Payload) <> Тип("Структура") Тогда
            ВызватьИсключение "INVALID_PAYLOAD";
        КонецЕсли;

        RequestMessageId = "";
        PayloadEntityId = "";
        ERPSystemInstance = "";
        ERPSourceObjectId = "";
        PayloadEntityType = "";
        PayloadEntityVersion = 0;
        Linked = Ложь;

        Если Не Payload.Свойство("RequestMessageId", RequestMessageId)
            Или Не Payload.Свойство("EntityId", PayloadEntityId)
            Или Не Payload.Свойство("SourceSystemInstance", ERPSystemInstance)
            Или Не Payload.Свойство("ERPSourceObjectId", ERPSourceObjectId)
            Или Не Payload.Свойство("EntityType", PayloadEntityType)
            Или Не Payload.Свойство("EntityVersion", PayloadEntityVersion)
            Или Не Payload.Свойство("Linked", Linked) Тогда
            ВызватьИсключение "CONFIRMATION_PAYLOAD_REQUIRED_FIELD_MISSING";
        КонецЕсли;

        Если Не ЭтоGUID(RequestMessageId)
            Или RequestMessageId <> CausationId
            Или PayloadEntityId <> EntityId
            Или ERPSystemInstance <> Настройки.SourceSystemInstance
            Или ERPSourceObjectId <> SourceObjectId
            Или PayloadEntityType <> EntityType
            Или ТипЗнч(PayloadEntityVersion) <> Тип("Число")
            Или PayloadEntityVersion <> EntityVersion
            Или Linked <> Истина Тогда
            ВызватьИсключение "CONFIRMATION_PAYLOAD_MISMATCH";
        КонецЕсли;

        СсылкаНоменклатуры = Справочники.Номенклатура.ПолучитьСсылку(
            Новый УникальныйИдентификатор(SourceObjectId)
        );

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
            ВызватьИсключение "ERP_SOURCE_OBJECT_NOT_FOUND";
        КонецЕсли;

        НачатьТранзакцию();
        ТранзакцияНачата = Истина;

        БлокировкаInbox = Новый БлокировкаДанных;
        ЭлементInbox = БлокировкаInbox.Добавить("РегистрСведений.ERP_ВходящиеСобытияEOR");
        ЭлементInbox.УстановитьЗначение("EORSystemInstance", EORSystemInstance);
        ЭлементInbox.УстановитьЗначение("MessageId", MessageId);
        БлокировкаInbox.Заблокировать();

        ЗапросInbox = Новый Запрос;
        ЗапросInbox.Текст =
        "ВЫБРАТЬ ПЕРВЫЕ 1
        |   Inbox.EnvelopeJSON КАК EnvelopeJSON,
        |   Inbox.Статус КАК Статус
        |ИЗ
        |   РегистрСведений.ERP_ВходящиеСобытияEOR КАК Inbox
        |ГДЕ
        |   Inbox.EORSystemInstance = &EORSystemInstance
        |   И Inbox.MessageId = &MessageId";
        ЗапросInbox.УстановитьПараметр("EORSystemInstance", EORSystemInstance);
        ЗапросInbox.УстановитьПараметр("MessageId", MessageId);
        ВыборкаInbox = ЗапросInbox.Выполнить().Выбрать();

        Если ВыборкаInbox.Следующий() Тогда
            Если ВыборкаInbox.EnvelopeJSON <> ТелоСообщенияJSON
                Или ВыборкаInbox.Статус <> "Processed" Тогда
                ВызватьИсключение "INBOX_MESSAGE_ID_CONFLICT";
            КонецЕсли;
            ЗафиксироватьТранзакцию();
            ТранзакцияНачата = Ложь;
            Результат.Успех = Истина;
            Результат.Повтор = Истина;
            Возврат Результат;
        КонецЕсли;

        БлокировкаСвязей = Новый БлокировкаДанных;
        БлокировкаОбъекта = БлокировкаСвязей.Добавить("РегистрСведений.ERP_СвязиEOR");
        БлокировкаОбъекта.УстановитьЗначение("ОбъектERP", СсылкаНоменклатуры);
        БлокировкаEntity = БлокировкаСвязей.Добавить("РегистрСведений.ERP_СвязиEOR");
        БлокировкаEntity.УстановитьЗначение("EntityId", EntityId);
        БлокировкаСвязей.Заблокировать();

        ЗапросOutbox = Новый Запрос;
        ЗапросOutbox.Текст =
        "ВЫБРАТЬ ПЕРВЫЕ 1
        |   Outbox.MessageId КАК MessageId,
        |   Outbox.PDMSystemInstance КАК PDMSystemInstance,
        |   Outbox.PDMSourceObjectId КАК PDMSourceObjectId
        |ИЗ
        |   РегистрСведений.ERP_ЗапросыРегистрацииEOR КАК Outbox
        |ГДЕ
        |   Outbox.EntityId = &EntityId
        |   И Outbox.ERPSourceObjectId = &ERPSourceObjectId";
        ЗапросOutbox.УстановитьПараметр("EntityId", EntityId);
        ЗапросOutbox.УстановитьПараметр("ERPSourceObjectId", SourceObjectId);
        ВыборкаOutbox = ЗапросOutbox.Выполнить().Выбрать();
        Если Не ВыборкаOutbox.Следующий()
            Или ВыборкаOutbox.MessageId <> RequestMessageId Тогда
            ВызватьИсключение "ERP_REGISTRATION_REQUEST_NOT_FOUND";
        КонецЕсли;

        PDMSystemInstance = ВыборкаOutbox.PDMSystemInstance;
        PDMSourceObjectId = ВыборкаOutbox.PDMSourceObjectId;

        ЗапросСвязи = Новый Запрос;
        ЗапросСвязи.Текст =
        "ВЫБРАТЬ
        |   Связи.ОбъектERP КАК ОбъектERP,
        |   Связи.EntityId КАК EntityId
        |ИЗ
        |   РегистрСведений.ERP_СвязиEOR КАК Связи
        |ГДЕ
        |   Связи.ОбъектERP = &ОбъектERP
        |   ИЛИ Связи.EntityId = &EntityId";
        ЗапросСвязи.УстановитьПараметр("ОбъектERP", СсылкаНоменклатуры);
        ЗапросСвязи.УстановитьПараметр("EntityId", EntityId);
        ВыборкаСвязей = ЗапросСвязи.Выполнить().Выбрать();

        СвязьУжеЕсть = Ложь;
        Пока ВыборкаСвязей.Следующий() Цикл
            Если ВыборкаСвязей.ОбъектERP <> СсылкаНоменклатуры
                Или ВыборкаСвязей.EntityId <> EntityId Тогда
                ВызватьИсключение "ERP_EOR_LINK_CONFLICT";
            КонецЕсли;
            СвязьУжеЕсть = Истина;
        КонецЦикла;

        Если Не СвязьУжеЕсть Тогда
            ЗаписьСвязи = РегистрыСведений.ERP_СвязиEOR.СоздатьМенеджерЗаписи();
            ЗаписьСвязи.ОбъектERP = СсылкаНоменклатуры;
            ЗаписьСвязи.EntityId = EntityId;
            ЗаписьСвязи.PDMSystemInstance = PDMSystemInstance;
            ЗаписьСвязи.PDMSourceObjectId = PDMSourceObjectId;
            ЗаписьСвязи.RequestMessageId = RequestMessageId;
            ЗаписьСвязи.ДатаРегистрацииUTC = ТекущаяУниверсальнаяДата();
            ЗаписьСвязи.Записать();
        КонецЕсли;

        ЗаписьInbox = РегистрыСведений.ERP_ВходящиеСобытияEOR.СоздатьМенеджерЗаписи();
        ЗаписьInbox.EORSystemInstance = EORSystemInstance;
        ЗаписьInbox.MessageId = MessageId;
        ЗаписьInbox.EnvelopeJSON = ТелоСообщенияJSON;
        ЗаписьInbox.EntityId = EntityId;
        ЗаписьInbox.SourceObjectId = SourceObjectId;
        ЗаписьInbox.RequestMessageId = RequestMessageId;
        ЗаписьInbox.Статус = "Processed";
        ЗаписьInbox.ДатаОбработкиUTC = ТекущаяУниверсальнаяДата();
        ЗаписьInbox.Записать();

        ЗафиксироватьТранзакцию();
        ТранзакцияНачата = Ложь;
        Результат.Успех = Истина;

    Исключение
        Если ТранзакцияНачата Тогда
            ОтменитьТранзакцию();
        КонецЕсли;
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
