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

### PDM → ERP snapshot import

- Queue: `pdm_to_erp_events`.
- Event: `NomenclatureSnapshotPublished`.
- Schema: `1.0`; entity type: `Nomenclature`.
- The consumer validates the configured PDM instance, PDM source object ID, EOR EntityId, causation/request MessageId, entity version, AMQP MessageId and payload identity.
- The consumer resolves the PDM import source by `PDMSystemCode` in `Справочник.ИсточникиЗагрузкиПроизводственнойНСИ`; the source must be active, pass `ПроверитьЗаполнение()`, and use JSON format.
- The existing ERP importer `ЗагрузкаПроизводственнойНСИ.ВыполнитьЗагрузкуНоменклатурыИзJSON` imports the snapshot using the PDM source object ID as the stable source identifier.
- After import, ERP writes `ERPSourceObjectRegistrationRequested` to its Outbox and records the original event in the dedicated `ERP_ВходящиеСобытияPDM` register. Inbox and ERP Outbox are committed in one transaction; ACK follows that commit.
- Repeated delivery with the same PDM instance, MessageId and exact envelope returns the saved result without re-import. Reuse of MessageId with changed content is rejected. The Outbox also rejects a changed snapshot for an existing EOR registration identity.
- The importer's own object write and the subsequent Inbox/Outbox transaction are separate transactions. If the process stops between them, the broker message remains unacknowledged; redelivery reuses the PDM source mapping and completes the missing Outbox/Inbox step. This is an intentional recoverable boundary, not a claim of one cross-module transaction.

Manual consumer entry point:

`ERP_RabbitMQConsumer.ОбработатьПакетPDMИзФайла(Лимит)`

Only one manual PDM consumer invocation should be run at a time. No scheduled job or automatic consumer startup is added.

## EOR → ERP confirmation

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
- `PDMSystemCode` — code of the configured PDM import source in ERP catalog `ИсточникиЗагрузкиПроизводственнойНСИ`
- `PDMSystemInstance` — exact PDM instance identifier accepted from `SourceSystemInstance` in incoming events
- `ERPSystemCode` — ERP information-system code
- `EORSystemInstance` — EOR instance code used to validate confirmations

PinkRabbitMQ component path:

`C:\1C\ExternalComponents\PinkRabbitMQ\PinkRabbitMQ64.dll`

No credentials are stored in source control. The transport does not declare or modify exchanges, queues, or bindings.

## Remaining integration dependency

The manual PDM → ERP Consumer is now wired to the existing production NSI importer. The remaining gates are platform metadata import/compile, configuration of the exact PDM instance and source code in the protected settings, and non-production end-to-end verification.

## Verification status

Repository-level static checks only. Not yet compiled/imported in ERP, not tested against the installed PinkRabbitMQ DLL, and not exercised against a live RabbitMQ broker. No production changes and no automatic jobs.


## Test deployment package

- Settings template: `settings/RabbitMQ.example.json` (credentials must be replaced outside Git).
- Test installation and acceptance procedure: `docs/deployment/erp-rabbitmq-test-installation-v1.md`.
- The ERP PDM consumer is wired to the exported native importer method `ЗагрузкаПроизводственнойНСИ.ВыполнитьЗагрузкуНоменклатурыИзJSON(Источник, PDMSourceObjectId, Snapshot)`; the signature and the PDM snapshot field contract have been checked against the repository sources.
- Consumer shutdown calls PinkRabbitMQ `BasicCancel` before releasing the AddIn object. The connection must be dropped to return unacknowledged deliveries to RabbitMQ.
