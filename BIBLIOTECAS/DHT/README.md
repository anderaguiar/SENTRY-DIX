# Biblioteca Oficial DIX — Sensores DHT11 e DHT22 (AM2302)

Driver oficial em **DIX-LANG** para os sensores de temperatura e umidade relativa **DHT11** e **DHT22 / AM2302** via barramento **Single-Wire**, atualizado e auditado com base nos datasheets oficiais [DHT11.PDF](DHT11.PDF) e [DHT22.PDF](DHT22.PDF).

Compatível com:
- **Raspberry Pi Pico W** (RP2040 / AtomVM)
- **ESP32 / STM32** (AtomVM)
- **Raspberry Pi Linux** (Pi Zero 2W, Pi 3, Pi 4, Pi 5)
- **PC (Interpretador e Compilador BEAM)** com modo de simulação determinística (`init_sim`).

---

## Comparativo Técnico (Datasheets Oficiais)

| Especificação | DHT11 | DHT22 / AM2302 |
|---|---|---|
| Alimentação (`VDD`) | `3.0 V` a `5.5 V` | `3.3 V` a `6.0 V` |
| Estabilização pós-power-up | `>= 1 segundo` | `>= 1 segundo` |
| Pull-up no pino `DATA` | `~5 kΩ` (ativado no `init`) | `~5 kΩ` (ativado no `init`) |
| Pulso de início (`start_low_ms`) | `>= 18 ms` (driver usa `20 ms`) | `>= 1 ms` (driver usa `2 ms`) |
| Período mínimo entre leituras | `>= 1 s` (driver usa `1050 ms`) | `> 2 s` (driver usa `2100 ms`) |
| Faixa de Umidade | `20..90 %RH` (`±5 %RH`) | `0..100 %RH` (`±2 %RH`) |
| Faixa de Temperatura | `0..50 °C` (`±2 °C`) | `-40..80 °C` (`±0.5 °C`, bit 15 = sinal) |
| Resolução | `1 °C` / `1 %RH` | `0.1 °C` / `0.1 %RH` |

---

## Pinagem (Sensor de 4 Pinos — esquerda para direita)

| Pino | Função | Conexão Pico W |
|---|---|---|
| `1` | `VDD` | `3V3` (pino 36) |
| `2` | `DATA` | Qualquer GPIO (ex.: `GP15`) + resistor pull-up `4.7 kΩ / 5 kΩ` para `3V3` |
| `3` | `NC` (Null) | Não conectar |
| `4` | `GND` | `GND` |

> **Nota dos datasheets:** aguarde pelo menos **1 segundo** (`sleep(1000)`) após ligar o microcontrolador antes da primeira leitura real.

---

## Exemplo Rápido

```dix
import "dht"

// Em hardware real (ex.: Pico W no GP15):
// sensor = dht.init(15, "DHT22")
// sleep(1000)

// Em simulacao no PC:
sensor = dht.init_sim(15, "DHT22")
leitura = sensor.read()

leitura.ok : {
    tc = leitura.temp_c
    rh = leitura.humidity
    hi = leitura.heat_index_c
    dp = leitura.dew_point_c
    out("Temp: {tc} C | Umidade: {rh} % | Sensacao: {hi} C | Orvalho: {dp} C")
}
_ : {
    err = leitura.status
    out("Erro DHT: {err}")
}
```

---

## API Completa

| Função / Método | Retorno | Descrição |
|---|---|---|
| `dht.init(pin, model)` | `SensorDHT` | Inicializa GPIO em modo entrada com `pull_up` para `"DHT11"` ou `"DHT22"` / `"AM2302"` (hardware real). |
| `dht.init_sim(pin, model)` | `SensorDHT` | Instância simulada determinística para testes no PC. |
| `sensor.read()` / `dht.read(sensor)` | `LeituraDHT` | Executa leitura Single-Wire (ou simulada) com validação de checksum e faixa física. |
| `sensor.read_temperature()` | `float` | Retorna apenas a temperatura em `°C`. |
| `sensor.read_humidity()` | `float` | Retorna apenas a umidade relativa em `%RH`. |
| `sensor.read_raw(b0, b1, b2, b3, chk)` | `LeituraDHT` | Decodifica e valida diretamente um frame bruto de 5 bytes (40 bits). |
| `dht.calc_heat_index_c(temp_c, hum)` | `float` | Calcula o Índice de Calor (Steadman / Rothfusz NOAA) em `°C`. |
| `dht.calc_dew_point_c(temp_c, hum)` | `float` | Calcula o Ponto de Orvalho aproximado em `°C`. |
| `sensor.start_worker()` | `pid` | Inicia processo dedicado BEAM respeitando o intervalo mínimo (`1050 ms` / `2100 ms`). |
| `dht.read_cached(worker_pid)` | `LeituraDHT` | Obtém instantaneamente a última leitura válida em cache. |

### Códigos de Erro Explícitos (`leitura.status`)
- `ok`: leitura válida.
- `error_invalid_pin`: pino fora da faixa `0..39`.
- `error_invalid_model`: modelo diferente de `DHT11` / `DHT22` / `AM2302`.
- `error_timeout`: sensor não respondeu ao sinal de início.
- `error_checksum`: falha na verificação `(B0+B1+B2+B3) & 0xFF == B4`.
- `error_out_of_range`: valor fora da faixa física do datasheet (`0..50 °C` no DHT11, `-40..80 °C` no DHT22, `0..100 %RH`).
- `error_worker_timeout`: processo worker não respondeu dentro do limite.

---

## Executando o Projeto de Exemplo

```powershell
# Interpretado + tabela de tipos inferidos
erl -noshell -s meu_compilador cli -s init stop -extra src/teste_dht.dix -i --show-types

# Compilado e executado no PC (BEAM)
erl -noshell -s meu_compilador cli -s init stop -extra src/teste_dht.dix -c -r

# Compilado para Raspberry Pi Pico W (.uf2)
erl -noshell -s meu_compilador cli -s init stop -extra src/teste_dht.dix -target pico -uf2 -c
```
