# ERP ↔ EOR RabbitMQ package v1

## Implemented on ERP main

This package adds the ERP side of the registration request/confirmation cycle. It does not alter existing ERP nomenclature attributes or standard exchange registers.

### ERP → EOR request

- Queue: `erp_to_eor_events`.
- Event: `ERPSourceObjectRegistrationRequested`.
- Schema: `1.0`.
- Entity type: `Nomenclature`.
- Envelope `SourceSystemInstance` is the configured ERP instance code used by EOR to resolve an active ERP instance.
- Payload contains `EntityId`, `ERPSourceObjectId`, `ERPSourceObjectType=Nomenclature`, `EntityVersion`, and `InitialSnapshot`.
- `CausationId` is the PDM → ERP request MessageId.
- `MessageId` is generated once and retained in Outbox for all retries.

The public producer entry point is:

`ERP_RabbitMQOutbox.ЗаписатьЗапросРегистрацииEORВТранзакции(...)`

It must be called by the ERP PDM-import handler **inside the same transaction** that writes the ERP nomenclature object, after its reference and the PDM envelope's `EntityId` are available. The function deliberately does not begin or commit a transaction; it writes the Outbox row into the caller's transaction. The caller supplies the ERP instance code, imported PDM identifiers, entity version and ERP snapshot. It does not create or rewrite the ERP nomenclature object.

### Outbox

Register `ERP_ЗапросыРегистрацииEOR` stores the immutable envelope and request identifiers, status, attempt count, next-attempt time, lease owner and lease deadline. The manual dispatcher:

`ERP_RabbitMQOutbox.ОпубликоватьПакетИзФайла(Лимит)`

uses PinkRabbitMQ Publisher Confirms, persistent delivery and mandatory routing. Success requires the strict confirmed/routed/outcomeCertain result. Retry uses the same MessageId. The dispatcher uses a database lease and fenced finalization. No scheduled job is registered.

### EOR → ERP confirmation

- Queue: `eor_to_erp_events`.
- Event: `ERPSourceObjectRegistrationConfirmed`.
- The Inbox validates EOR instance, ERP instance, EntityId, ERP source object ID, request MessageId, CausationId, version and Linked=true.
- The response must match a previously stored ERP Outbox request. Unknown or mismatched confirmations are not ACKed.
- `ERP_СвязиEOR` stores the immutable mapping between ERP `Справочник.Номенклатура` and EOR EntityId, together with PDM lineage.
- `ERP_ВходящиеСобытияEOR` stores the original JSON and idempotency key.
- Mapping and Inbox are committed in one transaction. Broker ACK follows commit.

Manual consumer entry point:

`ERP_RabbitMQConsumer.ОбработатьПакетEORИзФайла(Лимит)`

No automatic consumer startup or scheduled job is added.

## Protected settings

File: `C:\1C\ERP\RabbitMQ.json`

Required keys:

- `Server`, `Port`, `Username`, `Password`, `VirtualHost`
- `SourceSystemInstance` — ERP instance code known to EOR
- `PDMSystemCode` — PDM information-system code
- `ERPSystemCode` — ERP information-system code
- `EORSystemInstance` — EOR instance code used to validate confirmations

PinkRabbitMQ component path:

`C:\1C\ExternalComponents\PinkRabbitMQ\PinkRabbitMQ64.dll`

No credentials are stored in source control. The transport does not declare or modify exchanges, queues, or bindings.

## Remaining integration dependency

The current ERP main did not contain a RabbitMQ PDM importer. Therefore this package provides the Outbox producer API and confirmation consumer, but it does not yet automatically invoke the producer after PDM snapshot import. The next ERP step is to connect the API to the agreed `pdm_to_erp_events` import handler without replacing or guessing existing nomenclature import rules.

## Verification status

Repository-level static checks only. Not yet compiled/imported in ERP, not tested against the installed PinkRabbitMQ DLL, and not exercised against a live RabbitMQ broker. No production changes and no automatic jobs.
