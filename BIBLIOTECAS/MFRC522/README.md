# Biblioteca Oficial DIX: RFID MFRC522 (`mfrc522.dix`)

Driver **100% em linguagem DIX (`v0.1.0`)** para módulos leitores RFID 13,56 MHz **NXP MFRC522 (ISO/IEC 14443A)** via barramento **SPI** no **ESP32 (AtomVM-DIX)**.

## Recursos

- Inicialização completa (`PCD_Init` + reset físico + configuração do timer interno + antena ativa).
- Leitura de versão do chip (`VersionReg 0x37`: `145` = `0x91` v1.0, `146` = `0x92` v2.0).
- Leitura de novos cartões (`mfrc522.read_uid(leitor)` via `REQA 0x26` + Anti-colisão CL1 + verificação de checksum BCC).
- Monitoramento contínuo de presença (`mfrc522.check_present(leitor)` via `WUPA 0x52` + `HALT 0x50`), ideal para sistemas tipo porta-cartão de hotel.
- **100% aritmética inteira** (sem floats — seguro no AtomVM `v0.6.6`).

## Exemplo Rápido

```dix
import "mfrc522"

// Pinout SENTRY ESP32: SCK=14, MOSI=12, MISO=13, CS=27, RST=5
leitor = mfrc522.init(14, 12, 13, 27, 5)
print("Versao MFRC522:", mfrc522.version(leitor))

uid = mfrc522.read_uid(leitor)
print("UID:", uid)
```
