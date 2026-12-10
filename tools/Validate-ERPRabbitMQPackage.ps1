[CmdletBinding()]
param()
$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $PSScriptRoot
function Assert-True { param([bool]$Condition,[string]$Message) if(-not $Condition){throw $Message} }

$xmlFiles=@(
 "Configuration.xml",
 "DataProcessors/ЗагрузкаПроизводственнойНСИ.xml",
 "InformationRegisters/ERP_ЗапросыРегистрацииEOR.xml",
 "InformationRegisters/ERP_СвязиEOR.xml",
 "InformationRegisters/ERP_ВходящиеСобытияEOR.xml",
 "InformationRegisters/ERP_ВходящиеСобытияPDM.xml",
 "CommonModules/ERP_RabbitMQТранспорт.xml",
 "CommonModules/ERP_RabbitMQOutbox.xml",
 "CommonModules/ERP_RabbitMQInbox.xml",
 "CommonModules/ERP_RabbitMQConsumer.xml"
)
foreach($relative in $xmlFiles){
 $path=Join-Path $Root $relative
 Assert-True (Test-Path -LiteralPath $path -PathType Leaf) "Missing: $relative"
 try{[xml](Get-Content -LiteralPath $path -Raw -Encoding UTF8)|Out-Null}catch{throw "Invalid XML: $relative"}
}
$config=Get-Content -LiteralPath (Join-Path $Root "Configuration.xml") -Raw -Encoding UTF8
foreach($n in @("ERP_RabbitMQТранспорт","ERP_RabbitMQOutbox","ERP_RabbitMQInbox","ERP_RabbitMQConsumer")){
 Assert-True $config.Contains("<CommonModule>$n</CommonModule>") "Configuration.xml does not register $n"
}
foreach($n in @("ERP_ЗапросыРегистрацииEOR","ERP_СвязиEOR","ERP_ВходящиеСобытияEOR","ERP_ВходящиеСобытияPDM")){
 Assert-True $config.Contains("<InformationRegister>$n</InformationRegister>") "Configuration.xml does not register $n"
}
Assert-True $config.Contains("<DataProcessor>ЗагрузкаПроизводственнойНСИ</DataProcessor>") "Native ERP import processor is not registered"
Assert-True (-not $config.Contains("<ScheduledJob>ERP_RabbitMQConsumer</ScheduledJob>")) "ERP Consumer must not be scheduled"
$transport=Get-Content -LiteralPath (Join-Path $Root "CommonModules/ERP_RabbitMQТранспорт/Ext/Module.bsl") -Raw -Encoding UTF8
$outbox=Get-Content -LiteralPath (Join-Path $Root "CommonModules/ERP_RabbitMQOutbox/Ext/Module.bsl") -Raw -Encoding UTF8
$inbox=Get-Content -LiteralPath (Join-Path $Root "CommonModules/ERP_RabbitMQInbox/Ext/Module.bsl") -Raw -Encoding UTF8
$consumer=Get-Content -LiteralPath (Join-Path $Root "CommonModules/ERP_RabbitMQConsumer/Ext/Module.bsl") -Raw -Encoding UTF8
Assert-True ($transport.Contains("BasicPublishConfirmed") -and $transport.Contains("BasicConsume") -and $transport.Contains("BasicAck") -and $transport.Contains("BasicCancel")) "PinkRabbitMQ publish/consume/ACK/cancel API is missing"
Assert-True (-not [regex]::IsMatch($transport, "\.\s*DeclareQueue\s*\(") -and -not [regex]::IsMatch($transport, "\.\s*DeclareExchange\s*\(")) "Transport must not modify topology"
Assert-True ($outbox.Contains("ERPSourceObjectRegistrationRequested") -and $outbox.Contains("erp_to_eor_events")) "ERP registration request producer/route is missing"
Assert-True ($outbox.Contains("ЗаписатьЗапросРегистрацииEORВТранзакции") -and $outbox.Contains("ВладелецАренды") -and $outbox.Contains("АрендаДоUTC") -and $outbox.Contains("ОпубликоватьПодтвержденно")) "ERP Outbox lease/confirm path is missing"
$producerStart = $outbox.IndexOf("Функция ЗаписатьЗапросРегистрацииEORВТранзакции")
$producerEnd = $outbox.IndexOf("КонецФункции", $producerStart)
$producerCode = if ($producerStart -ge 0 -and $producerEnd -gt $producerStart) { $outbox.Substring($producerStart, $producerEnd - $producerStart) } else { "" }
Assert-True (-not $producerCode.Contains("НачатьТранзакцию") -and -not $producerCode.Contains("ЗафиксироватьТранзакцию")) "ERP Outbox insertion must participate in the caller's import transaction"
Assert-True ($inbox.Contains("ERPSourceObjectRegistrationConfirmed") -and $inbox.Contains("ERP_СвязиEOR.СоздатьМенеджерЗаписи") -and $inbox.Contains("ERP_ВходящиеСобытияEOR.СоздатьМенеджерЗаписи")) "ERP confirmation Inbox/mapping is missing"
Assert-True ($inbox.Contains("ЗафиксироватьТранзакцию()") -and $inbox.Contains("ОтменитьТранзакцию()")) "ERP Inbox transaction is missing"
Assert-True ($consumer.Contains("eor_to_erp_events") -and $consumer.Contains("ERP_RabbitMQInbox.ОбработатьСобытиеRabbitMQ") -and $consumer.Contains("ERP_RabbitMQТранспорт.ПодтвердитьСообщение")) "ERP EOR confirmation Consumer/ACK path is missing"
Assert-True ($consumer.Contains("pdm_to_erp_events") -and $consumer.Contains("ERP_RabbitMQOutbox.ЗаписатьЗапросРегистрацииEORВТранзакции") -and $consumer.Contains("ERP_ВходящиеСобытияPDM.СоздатьМенеджерЗаписи")) "PDM snapshot import/Inbox/ERP registration Outbox path is missing"
Assert-True ($consumer.Contains("PDMSystemInstance <> Настройки.PDMSystemInstance") -and $consumer.Contains("NomenclatureSnapshotPublished")) "PDM snapshot source/event validation is missing"
Assert-True ($transport.Contains("Процедура ОстановитьПотребление") -and $consumer.Contains("ERP_RabbitMQТранспорт.ОстановитьПотребление(Брокер)")) "Consumer cancellation/release path is missing"
$importer=Get-Content -LiteralPath (Join-Path $Root "DataProcessors/ЗагрузкаПроизводственнойНСИ/Ext/ObjectModule.bsl") -Raw -Encoding UTF8
Assert-True ($importer.Contains("Функция ВыполнитьЗагрузкуНоменклатурыИзJSON(") -and $importer.Contains("Знач СсылкаИсточникаДанных,") -and $importer.Contains("Знач PDMSourceObjectId,") -and $importer.Contains("Знач Снимок) Экспорт")) "The native ERP PDM JSON importer contract is missing"
Assert-True ($consumer.Contains("ВыполнитьЗагрузкуНоменклатурыИзJSON(") -and $consumer.Contains("Сообщение.Body") -and $consumer.Contains("СсылкаИсточникаДанных")) "PDM consumer is not wired to the native ERP importer"
Assert-True ($importer.Contains('СнимокДляЗагрузки.Вставить("Идентификатор", PDMSourceObjectId)') -and $importer.Contains("ERPObjectId")) "Native importer must preserve the PDM source identity and return the ERP nomenclature reference"
$pdmInboxXml=Get-Content -LiteralPath (Join-Path $Root "InformationRegisters/ERP_ВходящиеСобытияPDM.xml") -Raw -Encoding UTF8
$uuidValues=[regex]::Matches($pdmInboxXml,'\buuid="([^"]+)"') | ForEach-Object { $_.Groups[1].Value }
Assert-True ($uuidValues.Count -gt 0 -and @($uuidValues | Select-Object -Unique).Count -eq $uuidValues.Count) "ERP_ВходящиеСобытияPDM contains duplicate or missing metadata UUIDs"
$settingsExample=Join-Path $Root "settings/RabbitMQ.example.json"
Assert-True (Test-Path -LiteralPath $settingsExample -PathType Leaf) "Missing settings/RabbitMQ.example.json"
try { $example=Get-Content -LiteralPath $settingsExample -Raw -Encoding UTF8 | ConvertFrom-Json } catch { throw "Invalid settings/RabbitMQ.example.json" }
foreach($key in @("Server","Port","Username","Password","VirtualHost","SourceSystemInstance","PDMSystemCode","PDMSystemInstance","ERPSystemCode","EORSystemInstance")){
 Assert-True ($null -ne $example.PSObject.Properties[$key]) "RabbitMQ settings example misses key $key"
}
Assert-True ($outbox.Contains("ERP_EOR_OUTBOX_SNAPSHOT_CONFLICT")) "ERP registration Outbox must reject changed snapshot for a repeated source request"
Write-Host "ERP EOR RabbitMQ package: static checks passed."
