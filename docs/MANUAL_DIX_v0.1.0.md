# Manual Oficial da Linguagem de Programação DIX

> **Linguagem de Programação DIX — Versão `0.1.0`**  
> **Manual Oficial — Versão `0.1.0`**  
> **Criador:** Anderson Roberto de Aguiar  
> **Slogan:** *"Uma linguagem que 'fala' de forma clara e direta o que o hardware deve fazer."*

---

## 1. Visão Geral e Pré-requisitos

A **DIX (`v0.1.0`)** é uma linguagem de programação funcional, concisa e com **verificação estática de tipos**, compilada para a máquina virtual **BEAM (Erlang/OTP)** no Desktop/Servidor/Raspberry Pi Linux e para a **AtomVM** em microcontroladores (**Raspberry Pi Pico / Pico W**, **família ESP32** e **STM32**).

### Pré-requisito Único na Máquina
- **Erlang/OTP 29** (ou superior) instalado e disponível no `PATH`:
  - Download oficial: https://www.erlang.org/downloads
  - Verificação no terminal: `erl -version`
- **Opcional (recomendado):** Visual Studio Code + extensão `dix-language-1.0.0.vsix` (realce de sintaxe `.dix`).

---

## 2. Arquitetura do Motor DIX (`v0.1.0`)

### 2.1. Núcleo de Desenvolvimento (Código-Fonte)
| Arquivo | Responsabilidade |
| :--- | :--- |
| `dix_lexer.xrl` | Analisador Léxico (`leex`) — tokens, operadores, strings e comentários `//` / `/* */` |
| `dix_parser.yrl` | Analisador Sintático (`yecc`) — construção da AST |
| `dix_verificador.erl` | Verificador estático e inferência de tipos (`erro[E010]`) |
| `dix_interpretador.erl` | Motor de execução imediata (`-i`) e simulador de hardware no PC |
| `dix_compilador.erl` | CLI (`dix`), REPL (`--repl`), diagnósticos estilo Rust (`E000`..`E007`), transpilador BEAM e empacotador `.avm` / `.uf2` |

### 2.2. Kit de Distribuição Fechado para Alunos (`DIX-LANG/`)
Para distribuir a linguagem sem expor o código-fonte do compilador, utiliza-se a pasta `DIX-LANG/`:

```text
DIX-LANG/
├── dix.bat / dix.ps1          # CLI oficial (executa via bin/)
├── README.md                  # Guia rápido e trilha de estudos
├── bin/                       # Somente os 5 .beam compilados sem debug_info (stripped)
│   ├── dix_lexer.beam
│   ├── dix_parser.beam
│   ├── dix_verificador.beam
│   ├── dix_interpretador.beam
│   └── dix_compilador.beam
├── build/                     # Criada automaticamente ao compilar (.beam, .avm, .uf2)
├── src/                       # Trilha progressiva (hello-dix.dix + 01 a 17)
├── BIBLIOTECAS/               # Bibliotecas nativas em DIX (DHT e BMP180)
├── firmware_pico_w/           # Firmwares AtomVM 0.6.6 (DIX e Oficial) para Pico W e Pico comum
├── firmware_esp32/            # Firmwares oficiais AtomVM 0.6.6 para toda a família ESP32
├── extensao_vscode/           # Extensão .vsix para VS Code
└── docs/                      # Manuais da linguagem (MANUAL_DIX_v0.1.0.md)
```

---

## 3. Comandos da CLI (`dix.bat` / `dix.ps1`)

```bat
:: Verificar versão da linguagem (v0.1.0)
.\dix.bat -v

:: Executar no interpretador (com verificação estática de tipos)
.\dix.bat -i src\hello-dix.dix

:: Compilar para bytecode BEAM (gera em build\<nome>.beam)
.\dix.bat -c src\hello-dix.dix

:: Compilar e executar direto da pasta build\
.\dix.bat -c -r src\hello-dix.dix

:: Gerar pacote embarcado AtomVM (.avm) para ESP32 / STM32 em build\
.\dix.bat -c --avm src\06_hardware_gpio_pwm_adc.dix

:: Gerar pacote AtomVM (.avm) e imagem RP2040 (.uf2) para Pico / Pico W em build\
.\dix.bat -c --uf2 src\09_iot_wifi_http_pico_w.dix

:: Abrir o Terminal Interativo (REPL)
.\dix.bat --repl

:: Flags extras de verificação de tipos e compilação
.\dix.bat -i --show-types src\hello-dix.dix   :: Exibe tabela de tipos inferidos
.\dix.bat -i --warn-types src\hello-dix.dix   :: Mostra avisos sem bloquear
.\dix.bat -i --no-typecheck src\hello-dix.dix :: Desativa checagem estática
.\dix.bat -c -erl src\hello-dix.dix           :: Mantém o arquivo build\<nome>.erl
```

---

## 4. Guia Completo da Sintaxe DIX (`v0.1.0`)

### 4.1. Olá Mundo, Variáveis, Operadores e Inspeção de Tipos
- **Aritméticos:** `+`, `-`, `*`, `/` (inteira entre inteiros, real quando há float), `%`, `**`
- **Bitwise:** `band`, `bor`, `bxor`, `bnot` / `inv_bits`, `bsl` (`<<`), `bsr` (`>>`)
- **Relacionais e Lógicos:** `==`, `!=` (compara valor), `===`, `!==` (estrito: valor **e** tipo exato), `<`, `>`, `<=`, `>=`, `and`, `or`, `not`
- **Inspeção de Tipos:** `typeof(x)` / `tipo(x)` (`"int"`, `"float"`, `"string"`, `"bool"`, `"list"`, `"map"`, `"pid"`, `"struct"`), `is_int`, `is_float`, `is_num`, `is_str`, `is_bool`, `is_list`, `is_map` (com aliases em português `eh_int`, `eh_float`, `eh_num`, `eh_str`, `eh_bool`, `eh_lista`, `eh_mapa`)

```dix
// Entrada e saída de console: out(...) / print(...) e in(...) / input(...)
nome = "DIX"
idade = 20
temp = 24.5
ativo = true

out("Ola, {nome}! Temp={temp}C | Ativo={ativo}")

// Aritmética básica e divisão inteira vs decimal
a = 15
b = 4
out("soma={a + b} | sub={a - b} | mult={a * b} | div_int={a / b} | div_real={15.0 / 4} | resto={a % b}")

// Igualdade por valor vs igualdade estrita (valor e tipo)
out("10 == 10.0  -> {10 == 10.0}")    // true  (mesmo valor numérico)
out("10 === 10.0 -> {10 === 10.0}")   // false (int != float)
out("10 !== 10.0 -> {10 !== 10.0}")   // true

// Inspeção de tipos e conversões em tempo de execução
out("Tipos -> idade:{tipo(idade)} | temp:{typeof(temp)} | nome:{tipo(nome)}")
out("Checagem -> is_int={is_int(idade)} | is_float={is_float(temp)} | is_str={is_str(nome)} | is_bool={is_bool(ativo)}")

n_int   = to_int("42")           // 42  (alias: para_int / para_inteiro)
n_float = to_float("3.14")       // 3.14 (alias: para_float / para_decimal / para_real)
n_str   = to_str(255)            // "255" (alias: para_str / para_texto)
n_bool  = to_bool(1)             // true  (alias: para_bool / para_logico)
lim     = constrain(150, 0, 100) // 100   (alias: limitar)
esc     = map(512, 0, 1023, 0, 100) // 50 (regra de escala)
out("conv: {n_int}, {n_float}, {n_str}, {n_bool} | lim={lim} | esc={esc} | hex={hex(255)} | bin={bin(10)}")
```

### 4.2. Porcentagens (`pct` / `porcentagem`) e Regra de 3 (`regra3` / `regra3_composta`)
A função `pct(a, op, b)` (ou `porcentagem(a, op, b)`) cobre todas as **7 regras de porcentagem**, enquanto `regra3` e `regra3_composta` resolvem proporções diretas, inversas e múltiplas grandezas:

```dix
// === 7 Regras de Porcentagem ===
out("15% de 200              = {pct(15, "de", 200)}")            // 30.0
out("200 com +15%            = {pct(200, "+", 15)}")             // 230.0 (ou "mais")
out("200 com -15%            = {pct(200, "-", 15)}")             // 170.0 (ou "menos")
out("30 em 200 (%)           = {pct(30, "em", 200)}%")           // 15.0%
out("Variacao de 200 para 250= {pct(200, "para", 250)}%")        // 25.0%
out("Original antes de +20%  = {pct(120, "reverso+", 20)}")      // 100.0
out("Original antes de -20%  = {pct(80, "reverso-", 20)}")       // 100.0

// === Regra de 3 Simples Direta e Inversa ===
// Se 4 metros custam R$ 60, quanto custam 10 metros?
preco = regra3(4, 60, 10)                       // 150.0 (padrão: "direta")

// Se 6 operários levam 12 dias, quantos dias levam 9 operários?
dias = regra3(6, 12, 9, "inversa")              // 8.0

// === Regra de 3 Composta ===
// 4 máquinas trabalhando 6h/dia produzem 120 peças.
// Quantas peças produzem 6 máquinas trabalhando 8h/dia?
pecas = regra3_composta(120, [[4, 6, "direta"], [6, 8, "direta"]])  // 240.0

// Proteção contra divisão por zero com ?
seguro = regra3(0, 60, 10) ? 0.0
out("preco={preco} | dias={dias} | pecas={pecas} | seguro={seguro}")
```

### 4.3. Exponenciação e Radiciação (Sem Funções e Com Funções)
É possível calcular potências e raízes tanto **sem funções** (usando o operador `**`) quanto **com funções dedicadas** (`pow`/`potencia`, `sqrt`/`raiz(x)` e `raiz(x, n)`/`root(x, n)`):

```dix
// === 1. SEM FUNÇÕES (Operador **) ===
p_int  = 2 ** 10                   // 1024  (int)
p_dec  = 2.5 ** 2                  // 6.25  (float)
p_neg  = 2 ** -3                   // 0.125 (float)
quads  = [2, 3, 4, 5] ** 2         // [4, 9, 16, 25] (vetorial em listas)

// Raízes via expoente fracionário (use 1.0 / n para divisão real!)
r2_op  = 25 ** 0.5                 // 5.0   (raiz quadrada)
r3_op  = 27 ** (1.0 / 3.0)         // 3.0   (raiz cúbica)
r4_op  = 81 ** (1.0 / 4.0)         // 3.0   (raiz quarta)
r_frac = 8 ** (2.0 / 3.0)          // 4.0   (8 elevado a 2/3)
raizes = [4, 9, 16, 25] ** 0.5     // [2.0, 3.0, 4.0, 5.0]

// === 2. COM FUNÇÕES DEDICADAS ===
f_pow  = pow(2, 10)                // 1024
f_pot  = potencia(3, 4)            // 81
rq1    = sqrt(144)                 // 12.0
rq2    = raiz(49)                  // 7.0
rc1    = raiz(27, 3)               // 3.0
rc2    = root(81, 4)               // 3.0

// Vantagem de raiz(x, n): suporta raiz ímpar de número negativo!
r_neg3 = raiz(-27, 3)              // -3.0
r_neg5 = raiz(-32, 5)              // -2.0

// Proteção de erro com operador ? (raiz par de negativo ou índice 0)
seg1 = raiz(-9) ? 0.0              // 0.0
seg2 = raiz(-16, 4) ? -1.0         // -1.0
seg3 = raiz(25, 0) ? 0.0           // 0.0

// Exemplo prático: Hipotenusa (Pitágoras) e Juros Compostos
hip_op = (3 ** 2 + 4 ** 2) ** 0.5
hip_fn = raiz(pow(3, 2) + pow(4, 2))
montante = 1000.0 * potencia(1.0 + 0.05, 12)
out("hip={hip_op}/{hip_fn} | montante={montante} | r_neg3={r_neg3}")
```

### 4.4. Funções, Guardas, Auto-execução (`!`), Paralelismo (`&`) e Módulos (`import`)
```dix
// Função simples de expressão única
dobro(x) = x * 2

// Condicionais por guardas (equivalente a if / else if / else)
classificar(v) = {
    v >= 30 : "ALTO"
    v >= 15 : "MEDIO"
    _       : "BAIXO"
}

// Recursão em cauda
fatorial(n, acc) = {
    n <= 1 : acc
    _      : fatorial(n - 1, acc * n)
}

// Função auto-executável (!): define e já executa imediatamente
!boas_vindas() = out("Sistema DIX iniciado!")

// Função concorrente (&): define e já dispara em processo paralelo na BEAM
&tarefa_fundo() = {
    sleep(100)
    out("Processo paralelo concluido!")
}

// Importação de módulos (todas as formas suportadas)
// import "dht"
// import "dht" as sensor
// import { ler_temp, ler_umid as u } from "dht"
// import * from "dht"
```

### 4.5. Tuplas e Retornos Múltiplos
Em DIX, **tuplas** são usadas para retornar dois ou mais valores de uma mesma função e desempacotá-los diretamente em variáveis. A sintaxe de retorno múltiplo usa vírgulas terminadas por ponto e vírgula (`a, b ;` ou `{ a, b ; }` dentro de guardas):

```dix
// Retornando 2 valores (tupla) com guardas
min_max(a, b) = {
    a < b : { a, b ; }
    _     : { b, a ; }
}

// Retornando 3 valores em bloco sequencial
estatisticas(a, b) = {
    soma = a + b
    dif  = a - b
    prod = a * b
    soma, dif, prod ;
}

// Desempacotamento direto em variáveis
menor, maior = min_max(42, 17)
s, d, p = estatisticas(10, 4)
out("menor={menor}, maior={maior} | soma={s}, dif={d}, prod={p}")
```

### 4.6. Listas, Fatiamento, Iteração (`in`/`em`), Funcional e Protocolos Binários
As listas em DIX são imutáveis, aceitam operações vetoriais diretas, indexação positiva/negativa, fatiamento (`slice`), iteração nativa (`in` / `em`) e 16 métodos embutidos (com aliases em português):

- **Métodos de Lista:** `.len()`/`.tamanho()`, `.sum()`/`.somar()`, `.avg()`/`.media()`, `.max()`/`.maior()`, `.min()`/`.menor()`, `.sort()`/`.ordenar()`, `.reverse()`/`.inverter()`, `.unique()`/`.unicos()`, `.head()`/`.primeiro()`, `.tail()`/`.resto()`, `.contains(v)`/`.contem(v)`, `.join(sep)`/`.juntar(sep)`, `.add(v)`/`.adicionar(v)`, `.push(v)`/`.prefixar(v)`, `.remove(v)`/`.remover(v)`, `.remove_at(i)`/`.remover_em(i)`

```dix
// Criação, inserção no topo (cons) e intervalos (range)
vazia    = []
leituras = [10, 20, 30, 40, 50]
com_zero = [0 | leituras]          // [0, 10, 20, 30, 40, 50]
faixa    = 1..5                    // [1, 2, 3, 4, 5]

// Indexação (positiva e negativa) e Fatiamento (Slice com ':')
primeiro = leituras[0]             // 10
ultimo   = leituras[-1]            // 50
meio     = leituras[1:4]           // [20, 30, 40]
inicio   = leituras[:3]            // [10, 20, 30]
final    = leituras[2:]            // [30, 40, 50]

// Operações vetoriais e concatenação
dobradas = leituras * 2            // [20, 40, 60, 80, 100]
juntas   = leituras ++ [60, 70]
texto    = ["GP14", "GP15"].join(", ")

// Métodos estatísticos e de manipulação
out("len={leituras.len()} | sum={leituras.sum()} | avg={leituras.avg()} | min={leituras.min()} | max={leituras.max()}")
ordenadas = [30, 10, 20, 10].unique().sort()   // [10, 20, 30]
tem_20    = leituras.contains(20)              // true

// Iteração nativa de listas com 'in' (ou 'em')
x in [10, 20, 30] : out("Item: {x}")
i, v in ["A", "B", "C"] : out("Indice {i} = {v}")
a, b in [1, 2, 3], [10, 20, 30] : out("{a} + {b} = {a + b}")

// Programação funcional inline (.map / .filter / .reduce) e por nome de função
triplos = leituras.map(x : x * 3)
maiores = leituras.filter(x : x > 20)
total   = leituras.reduce(acc, x : acc + x)

dobro(x) = x * 2
acima_20(x) = x > 20
somar(acc, x) = acc + x
altas = filter(leituras, "acima_20")
novas = map_list(altas, "dobro")
soma  = reduce(novas, 0, "somar")

// Protocolos binários (Modbus, LoRa, CAN, UART, I2C)
// Formatos: u8, i8, u16be, u16le, i16be, i16le, u32be, u32le
frame = bytes_pack("u8,u16be,u8", [170, 1024, 170])
hex   = bytes_hex(frame)                    // "AA0400AA"
orig  = hex_bytes(hex)                      // reconverte hex para bytes
vals  = bytes_unpack("u8,u16be,u8", orig)   // [170, 1024, 170]
out("total={total} | soma={soma} | hex={hex} | vals={vals}")
```

### 4.7. Mapas e JSON Completo (PC e Pico W)
- **Métodos de Mapa:** `.len()`/`.tamanho()`, `.keys()`/`.chaves()`, `.values()`/`.valores()`, `.get(chave)`/`.obter(chave)`, `.has(chave)`/`.tem(chave)`, `.put(chave, valor)`/`.definir(chave, valor)`, `.remove(chave)`/`.remover(chave)`

```dix
dados  = mapa("porta", "aberta", "status", 200, "temp", 26.5, "ativo", true)
dados2 = dados.put("local", "sala")
chaves = dados2.keys()
tem_st = dados2.has("status")
st_val = dados2.get("status")

txt    = json_encode(dados2)
porta  = json_str(txt, "porta", "fechada")
status = json_int(txt, "status", 0)         // ou json_get(txt, "status", 0)
temp   = json_float(txt, "temp", 0.0)
ativo  = json_bool(txt, "ativo", false)
out("JSON={txt} | chaves={chaves} | tem_st={tem_st} | st={st_val} | porta={porta} | temp={temp}")
```

### 4.8. Structs (`struct` / `impl`) e Exceções Estilo Rust (`?`)
```dix
struct Sensor { nome, pino, fator }

impl Sensor {
    ler(bruto) = bruto * self.fator
}

dividir_seguro(a, b) = {
    b == 0 : erro("divisao_por_zero")
    _      : a / b
}

s = Sensor("NTC", 26, 0.1)
out("Leitura {s.nome}: {s.ler(245)}")

// Fallback em 1 linha
seguro = (100 / 0) ? 0

// Captura explícita (valor, erro)
val, err = dividir_seguro(10, 0)?
out("seguro={seguro} | val={val} | err={err}")
```

### 4.9. Arquivos, Diretórios, Textos e Expressões Regulares
```dix
dir_create("logs")
file_write("logs/app.csv", "data,valor\n")
file_append("logs/app.csv", "2026-12-04,26.5\n")
conteudo = file_read("logs/app.csv")
linhas = file_lines("logs/app.csv")
existe = file_exists("logs/app.csv")
arqs   = dir_list("logs")
file_rename("logs/app.csv", "logs/bkp.csv")
file_delete("logs/bkp.csv")

// Métodos de String
s = "  sensor:DHT22;OK  ".trim()
u = s.upper()                 // "SENSOR:DHT22;OK"
l = s.lower()                 // "sensor:dht22;ok"
r = s.replace(";", " | ")     // "sensor:DHT22 | OK"
ini = s.starts_with("sensor:")// true
fim = s.ends_with("OK")       // true
ped = s.slice(7, 5)           // "DHT22"
pos = s.index_of("DHT")       // 7
pts = s.split(";")            // ["sensor:DHT22", "OK"]

// Regex (PCRE nativo BEAM)
email_ok = regex_match("aluno@senai.br", "^[a-zA-Z0-9._-]+@[a-zA-Z0-9.-]+$")
so_num   = regex_replace("Temp: 26C", "[^0-9]", "")
out("linhas={linhas} | ped={ped} | email_ok={email_ok} | so_num={so_num}")
```

### 4.10. Concorrência, OTP, ETS e Clustering BEAM
```dix
worker(pai) = {
    msg = recv(2000)
    send(pai, "ECO:" ++ msg)
}

// Processos leves, registro por nome, timers assíncronos e monitores
pid = spawn(worker(self_pid()))
register("led_sala", pid)
alvo = whereis("led_sala")
monitor(alvo)
send_after(100, "led_sala", "ligar")
resp = recv(2000)

// Banco concorrente em memória (ETS)
ets_new("telemetria")
ets_set("telemetria", "temp", 26.5)
t = ets_get("telemetria", "temp", 0.0)
ets_del("telemetria", "temp")

// Distribuição BEAM entre máquinas / Raspberry Pis
out("No atual: {node_name()} | resp={resp} | ets_temp={t}")
// node_start("pi_sala@192.168.1.10", "segredo_dix")
// node_connect("pc_prof@192.168.1.20")
// send_remote("pc_prof@192.168.1.20", "coletor", 42)
```

### 4.11. Hardware Embarcado Completo (GPIO, Pulso/Ultrassônico, PWM, ADC e Barramentos)
- **GPIO e Sensores Digitais:** `pin_mode(p, "saida"|"entrada" [, pull])`, `pull_up(p)`, `pull_down(p)`, `pin_write(p, 0|1)` / `digital_write(p, 0|1)`, `pin_read(p)` / `digital_read(p)`, `pin_toggle(p)`, `pin_debounce(p [, ms])`, `pin_edge(p [, borda])`, `pin_sim(p, v)`, `board_led(0|1)`, `pin_interrupt(p, "subida"|"descida"|"ambas", pid)`
- **Pulso, Ultrassônico e DHT Nativo:** `pulse_in(p, nivel [, timeout_us])`, `pulse_sim(p, us)`, `ultrasonic_cm(trig, echo)`, `dht_read_raw(pino, start_low_ms)` *(NIF nativo `pico:dht_read/2` no firmware `-dix` com precisão de microssegundos para DHT11/DHT22)*
- **PWM Completo:** `pwm_init(p [, freq])`, `pwm_freq(p, hz)`, `pwm_range(p, max)`, `pwm_write(p, duty)`, `pwm_read(p)`, `pwm_pct(p [, pct])`, `pwm_servo(p, angulo)`, `pwm_tone(p, hz [, ms])`, `pwm_fade(p, ini, fim, ms [, passos])`, `pwm_stop(p)`
- **ADC Completo (nativo + MCP3008 / ADS1115):** `adc_init(p)`, `adc_res([p,] bits)`, `adc_vref([p,] v)`, `adc_atten(p, db)`, `adc_read(p)`, `adc_mv(p)`, `adc_volts(p)` / `adc_voltage(p)`, `adc_pct(p)`, `adc_avg(p [, n])` / `adc_read_avg(p [, n])`, `adc_map(v, d1, d2, p1, p2)`, `adc_calibrate(p, r1, r2, o1, o2)`, `adc_read_cal(p)`, `adc_read_multi(lista_pinos)`, `adc_threshold(p, lim [, hist])`, `adc_watch(p, delta)`, `adc_info(p)`, `adc_temp([u])` / `chip_temp([u])`, `adc_sim(p, v)` / `adc_sim_write(p, v)`, `adc_chip(chip [, bus])`, `adc_attach(pv, chip, ch [, bus])`
- **Barramentos e Bibliotecas:** `i2c_init`, `i2c_scan`, `i2c_read`, `i2c_write`, `spi_init`, `spi_transfer`, `uart_init`, `uart_send`, `uart_recv`, `import "dht"` *(inclui `dht.read_int_x10(sensor)` 100% inteiro para RP2040/AtomVM)*, `import "bmp180"`, `import "bme280"` *(temperatura, umidade e pressão I2C com algoritmo Bosch oficial `read()` e `read_int_x100()`)*

```dix
// GPIO digital, debounce, toggle e sensor ultrassônico HC-SR04
pin_mode(15, "saida")
pin_mode(14, "entrada", "pull_up")
pin_write(15, 1)
pin_toggle(15)
botao = pin_debounce(14, 30)
dist_cm = ultrasonic_cm(2, 3)
board_led(1)

// PWM (brilho, servo e buzzer)
pwm_init(16, 1000)
pwm_range(16, 1000)
pwm_pct(16, 50)
pwm_servo(17, 90)
pwm_tone(18, 440, 200)
pwm_stop(16)

// ADC avançado (média, calibração, múltiplos canais e temperatura do chip)
adc_init(26)
adc_res(26, 12)
adc_vref(26, 3.3)
media  = adc_read_avg(26, 10)
mv     = adc_mv(26)
volts  = adc_volts(26)
canais = adc_read_multi([26, 27, 28])
t_chip = chip_temp("C")
out("btn={botao} | dist={dist_cm}cm | adc={media} ({mv}mV / {volts}V) | chip={t_chip}C | canais={canais}")
```

### 4.12. Rede IoT, API Web Nativa, MQTT, Flash NVS, Watchdog e Sistema
- **Wi-Fi, HTTP Cliente, RTC e Crypto:** `wifi_connect(ssid, psk)`, `wifi_ap(ssid, psk)`, `wifi_status()`, `wifi_ip()`, `wifi_mac()` / `mac_wifi()`, `wifi_rssi()`, `wifi_disconnect()`, `http_get(url)`, `http_post(url, dados)`, `http_put(url, dados)`, `http_delete(url)`, `sntp_sync(host)`, `rtc_now()`, `rtc_timestamp()`, `hash_sha256(txt)`, `hmac_sha256(chave, txt)`
- **API Web Nativa (Servidor HTTP):** rotas declarativas `GET`, `POST`, `PUT`, `PATCH`, `DELETE`, leitura do corpo com `req_body()`, inicialização com `api_start(porta)` / `server(porta)` / `listen(porta)` e teste local com `api_test(verbo, rota [, corpo])`
- **MQTT (IoT):** `mqtt_connect(broker, porta [, client_id])`, `mqtt_sub(topico)`, `mqtt_pub(topico, payload)`, `mqtt_recv()`, `mqtt_disconnect()`
- **Flash NVS (Persistência Chave-Valor):** `flash_write(k, v)` / `kv_set(k, v)`, `flash_read(k, padrao)` / `kv_get(k, padrao)`, `flash_erase(k)` / `kv_del(k)`, `flash_clear()`
- **Watchdog e Diagnóstico de Sistema:** `wdt_init(ms)`, `wdt_feed()`, `wdt_ok()`, `time_ms()`, `hw_uptime([u])`, `hw_cores()`, `hw_mem()`, `hw_heap()`, `hw_free()`, `hw_procs()`, `hw_arch()`, `hw_gc()`, `hw_auto_gc(limite)`, `sys_reboot()` / `hw_reboot()`

```dix
// 1. API Web nativa com rotas declarativas
GET "/status" : json_encode(mapa("ok", true, "uptime_s", hw_uptime("s")))
POST "/comando" : {
    corpo = req_body()
    out("Recebido: {corpo}")
    json_encode(mapa("recebido", true))
}
resp_teste = api_test("GET", "/status")
// api_start(8080)  // Inicia servidor HTTP na porta 8080

// 2. Cliente MQTT IoT
mqtt_connect("broker.hivemq.com", 1883, "dix_node_01")
mqtt_sub("dix/comandos")
mqtt_pub("dix/telemetria", json_encode(mapa("temp", 25.4, "rssi", wifi_rssi(), "mac", wifi_mac())))
msg_mqtt = mqtt_recv()
mqtt_disconnect()

// 3. Memória persistente Flash / NVS + Watchdog + Diagnóstico
flash_write("wifi_ssid", "MinhaRede")
ssid_salvo = flash_read("wifi_ssid", "padrao")
wdt_init(5000)
wdt_feed()
out("API={resp_teste} | SSID={ssid_salvo} | WDT={wdt_ok()} | Arch={hw_arch()} | Procs={hw_procs()} | Free={hw_free()} | t={time_ms()}ms")
```

> **Aliases em Português (PT-BR):** Praticamente todas as funções nativas e métodos aceitam aliases em português (ex.: `para_int`, `para_str`, `escrever_pino`, `ler_pino`, `ler_adc`, `conectar_wifi`, `obter_http`, `enviar_http`, `conectar_mqtt`, `publicar_mqtt`, `escrever_flash`, `ler_flash`, `iniciar_watchdog`, `alimentar_watchdog`, `reiniciar_hw`, `tempo_ms`, `iniciar_api`, `filtrar`, `mapear_lista`, `reduzir`).

---

## 5. Diagnósticos Amigáveis de Erro (Estilo Rust / Python)

A partir da **v0.1.0**, erros de arquivo, léxico, sintaxe, aridade, escopo e tipos exibem localização exata, seta apontando o token e sugestão de correção — sem gerar `erl_crash.dump`:
- `erro[E000]` — Erro ao abrir arquivo `.dix`
- `erro[E001]` — Erro léxico (caractere/string inválida)
- `erro[E002]` — Erro de sintaxe (com inspeção cirúrgica da linha anterior para `)`/`]` abertos e sugestão da linha corrigida)
- `erro[E003]` — Parâmetro inválido na definição de função
- `erro[E004]` — Aridade incorreta na chamada de função
- `erro[E005]` — Variável não definida no escopo
- `erro[E007]` — Erro aritmético em tempo de execução
- `erro[E010]` — Erro de verificação estática de tipos

---

## 6. Preparação de Microcontroladores (AtomVM v0.6.6)

### 6.1. Raspberry Pi Pico W e Raspberry Pi Pico (`firmware_pico_w/`)
Grave uma única vez via modo `BOOTSEL` → unidade `RPI-RP2` (combine sempre o par da mesma edição):
- **Pico W (edição DIX — recomendada, com `wifi_reconnect`, `CYW43_PERFORMANCE_PM`, Watchdog de hardware, `dht_read` nativo e `otp_socket.c` blindado):**
  1. `firmware_pico_w/AtomVM-pico_w-0.6.6-dix.uf2` *(região `0x10000000`)*
  2. `firmware_pico_w/atomvmlib-0.6.6-dix.uf2` *(região `0x10100000`)*
- **Pico W (edição Oficial AtomVM v0.6.6):**
  1. `firmware_pico_w/AtomVM-pico_w-v0.6.6.uf2` *(região `0x10000000`)*
  2. `firmware_pico_w/atomvmlib-v0.6.6.uf2` *(região `0x10100000`)*
- **Pico comum (sem Wi-Fi, edição Oficial):**
  1. `firmware_pico_w/AtomVM-pico-v0.6.6.uf2` *(região `0x10000000`)*
  2. `firmware_pico_w/atomvmlib-v0.6.6.uf2` *(região `0x10100000`)*

Depois, compile qualquer projeto com `.\dix.bat -c -pico src\arquivo.dix` e arraste `build\arquivo.uf2` *(região `0x10180000`)* para `RPI-RP2`. Consulte o guia completo em `firmware_pico_w/README_PICO_W.md`.

### 6.2. Família ESP32 (`firmware_esp32/`)
Estão incluídas todas as imagens oficiais v0.6.6 (`esp32`, `esp32s2`, `esp32s3`, `esp32c2`, `esp32c3`, `esp32c6`, `esp32h2`, `esp32p4`) + `atomvmlib-v0.6.6.avm`:
1. Instale o gravador oficial (`pip install esptool pyserial`) e grave o firmware base uma única vez com `python -m esptool --chip esp32 --port COM3 write-flash 0x1000 firmware_esp32\AtomVM-esp32-v0.6.6.img` *(offset `0x1000` para ESP32/S2, `0x0` para S3/C2/C3/C6/H2, `0x2000` para P4)*.
2. Compile o script DIX com `.\dix.bat -c -esp32 src\arquivo.dix` e grave `build\arquivo.avm` no offset `0x210000` (`python -m esptool --chip esp32 --port COM3 write-flash 0x210000 build\arquivo.avm`).
3. Consulte a rotina completa de testes e solução de problemas em `docs/ROTINA_TESTES_ESP32.md` e `firmware_esp32/README_ESP32.md`.

---

## 7. Perda de Rede Wi-Fi, Reconexão Segura e Operação 24/7 na DIX

Um dos maiores desafios em sistemas embarcados IoT (especialmente no **Raspberry Pi Pico W** com chip **CYW43439 + LwIP + AtomVM**) é lidar com **quedas de Wi-Fi, troca de IP, falhas de DNS e conexões TCP interrompidas no meio de uma requisição HTTP** — sem travar a placa e sem recorrer à gambiarra de reiniciar o microcontrolador inteiro.

### 7.1. Por que sistemas embarcados comuns falham ao perder o Wi-Fi?
| Problema clássico | Sintoma na placa | Como a DIX (`v0.1.0` + Firmware `-dix`) resolve 100% na raiz |
| :--- | :--- | :--- |
| **Estados negativos do CYW43439 ignorados** | Quando o roteador cai (`CYW43_LINK_FAIL`, `NONET`, `BADAUTH`), o driver oficial não notifica a aplicação e nunca tenta reconectar | O firmware `AtomVM-pico_w-0.6.6-dix.uf2` trata `link_status <= 0` como desconexão real e notifica imediatamente o runtime DIX |
| **Desabilitar o chip Wi-Fi na reconexão** | Chamar `disable_sta_mode` + `enable_sta_mode` trava o barramento SPI do CYW43 (`STALL`) | A NIF `pico:wifi_reconnect/2` executa a sequência oficial e *thread-safe* do Pico SDK (`cyw43_arch_lwip_begin/end` → `dhcp_release_and_stop` → `cyw43_wifi_leave` → `cyw43_arch_wifi_connect_async` → `dhcp_start`) **sem desligar o chip e sem reiniciar a placa** |
| **Power Save Wi-Fi congelando após ~20–30 min** | No Pico SDK padrão (`CYW43_DEFAULT_PM`), o rádio entra em modo *sleep* e trava o barramento SPI após ~20–30 minutos | O firmware `AtomVM-pico_w-0.6.6-dix.uf2` força **`CYW43_PERFORMANCE_PM`** no boot e na reconexão (Wi-Fi sempre ativo, zero congelamento) |
| **HardFault / lock preso no fechamento de sockets (`otp_socket.c`)** | Na AtomVM v0.6.6 oficial, `socket_dtor` podia chamar `tcp_close(NULL)` e `nif_socket_close` podia sair com erro sem liberar o PCB/lock | O firmware `-dix` protege `socket_dtor` e `socket_down` com `tcp_pcb != NULL` / `udp_pcb != NULL` e faz fallback seguro com `tcp_abort` + `SMP_RWLOCK_UNLOCK` em `nif_socket_close` |
| **DNS, TCP ou `sta_rssi` travando no meio de uma queda** | Se o Wi-Fi cai durante `http_get`/`http_post` ou `sta_rssi`, chamadas sem timeout congelam a aplicação | Cliente HTTP estilo **`urequests`** (`HTTP/1.0` + `Connection: close` + leitura até `EOF` + **1 único Worker HTTP permanente** com controle `{busy, Ref}` sem abrir 2º socket concorrente), cache DNS com timeout de 4 s, HTTP com timeout de 10 s, dreno de mensagens atrasadas e `wifi_rssi()` com timeout de 500 ms |
| **Colisão de mensagens em processos paralelos (`recv` vs Wi-Fi)** | Um `recv(ms)` no processo principal podia consumir eventos internos do Wi-Fi/HTTP | O runtime DIX filtra automaticamente eventos internos (`dix_wifi_*` e `{Ref, _}`) em `recv(ms)` e permite proteção extra com `expr ?? padrao` (ou `expr ? padrao`) |
| **Acúmulo de sockets em `TIME_WAIT` e falta de RAM** | Rajadas duplas (`GET`+`POST` juntos) esgotam PCBs do LwIP ou o heap C | `HTTP/1.0` + `Connection: close`, alternância **ciclo ímpar = `GET` / ciclo par = `POST`** (1 socket por ciclo), acúmulo em binário `[Data \| Acc]` e `hw_gc()` mantendo a SRAM estável 24/7 |
| **Travamento de silício vs queda de Wi-Fi** | Reiniciar a placa ao cair o Wi-Fi perde o estado dos pinos; mas sem Watchdog de silício um HardFault trava a placa para sempre | **Queda de Wi-Fi nunca reinicia a placa** (preserva GPIOs, PWM e processos paralelos reais como `&proc_batimento()` e `&proc_botao()`). Já **`wdt_init(8000)` / `wdt_feed()`** ativa o **Watchdog de Hardware real do RP2040** (máx. 8,3 s, protegido se não ativado) com alimentação automática a cada 2 s durante `sleep`, DNS e HTTP |

### 7.2. Requisitos para 100% de Estabilidade no Pico W
1. Utilize o par de firmware **edição DIX**: `AtomVM-pico_w-0.6.6-dix.uf2` (`0x10000000`) + `atomvmlib-0.6.6-dix.uf2` (`0x10100000`).
2. Conecte-se a uma rede **Wi-Fi 2,4 GHz** *(o chip CYW43439 do Pico W não opera em 5 GHz)*.
3. Use um loop de **recursão em cauda** verificando `wifi_status() == "CONECTADO"`, chamando `wifi_connect(SSID, SENHA)` no ramo offline e `hw_gc()` ao final de cada ciclo online.

### 7.3. Código Oficial Completo — Conexão Rápida, Reconexão Segura e Operação 24/7
Este modelo foi **validado em hardware real (Raspberry Pi Pico W)** conectando rapidamente no boot, tolerando quedas no meio de requisições HTTP, reconectando automaticamente com novo IP sem reiniciar a placa e mantendo a memória 100% estável:

```dix
// ============================================================================
// REDE WI-FI + HTTP (/receber e /enviar) - 100% SEGURO E RECONEXAO AUTOMATICA
// ============================================================================

WIFI_SSID   = "SuaRede_2.4G"
WIFI_SENHA  = "SuaSenha"
URL_RECEBER = "http://seu-servidor.com/receber"
URL_ENVIAR  = "http://seu-servidor.com/enviar"

// 1. Configuracao inicial dos pinos (preservados mesmo se o Wi-Fi cair!)
pin_mode(14, "saida")
pin_mode(15, "saida")
pin_mode(16, "saida")
digital_write(14, 0)
digital_write(15, 0)
digital_write(16, 0)
board_led(0)

// Processo paralelo REAL na AtomVM: batimento cardiaco continuo no GP16
// (nao pausa durante http_get, http_post ou reconexao Wi-Fi!)
proc_batimento() = {
    digital_write(16, 1)
    sleep(500)
    digital_write(16, 0)
    sleep(500)
    proc_batimento()
}

texto_porta(v) = {
    v == 1 : "aberta"
    _      : "fechada"
}

// 2. Loop principal em recursao em cauda (zero acumulo de pilha)
loop_rede(ciclo) = {
    wdt_feed()
    wifi_status() == "CONECTADO" : {
        board_led(1)
        out("[#{ciclo} ONLINE] IP={wifi_ip()} | Enviando GET/POST...")

        // GET /receber: busca comandos remotos e aplica nos GPIOs
        resp_get = http_get(URL_RECEBER)
        sleep(200)
        led1 = json_int(resp_get, "led1", 0)
        led2 = json_int(resp_get, "led2", 0)
        digital_write(14, led1)
        digital_write(15, led2)

        // POST /enviar: envia telemetria JSON ao servidor
        p16 = ciclo % 2
        porta = texto_porta(p16)
        resp_post = http_post(URL_ENVIAR, mapa("porta", porta, "pino_16", p16, "led1", led1, "led2", led2))
        st_post = json_int(resp_post, "status", 0)

        out("[#{ciclo} OK] IP={wifi_ip()} | RSSI={wifi_rssi()}dBm | Porta={porta} | LED1={led1} LED2={led2} | POST={st_post}")

        // Limpa memoria temporaria ao fim do ciclo (operacao 24/7 estavel)
        hw_gc()
        sleep(30000)
        loop_rede(ciclo + 1)
    }
    _ : {
        // Queda detectada: NAO reinicia a placa; reconecta de forma limpa!
        board_led(0)
        out("[#{ciclo} OFFLINE] Tentando reconectar...")
        wifi_connect(WIFI_SSID, WIFI_SENHA)
        sleep(2000)
        loop_rede(ciclo + 1)
    }
}

// 3. Boot: exibe o MAC, conecta no Wi-Fi, ativa o Watchdog de Hardware (8s) e sobe os processos
out("[BOOT] MAC={wifi_mac()} | Conectando em '{WIFI_SSID}'...")
wifi_connect(WIFI_SSID, WIFI_SENHA)
wdt_init(8000)
&proc_batimento()
loop_rede(1)
```

> **Como funciona na prática:**  
> - Se o Wi-Fi cair, após 1 ciclo de falha (`GET` + `POST`) o runtime muda `wifi_status()` para `"DESCONECTADO"`.  
> - O ramo `_ :` chama `wifi_connect(WIFI_SSID, WIFI_SENHA)`, que aciona `pico:wifi_reconnect/2` + `dhcp_start` imediatamente.  
> - Assim que o roteador voltar, o Pico W obtém o novo IP via DHCP, acende `board_led(1)` e retoma `GET` e `POST` automaticamente — **com o contador `ciclo` e os pinos GPIO preservados, sem reiniciar a placa**.

### 7.4. Boas Práticas Avançadas na Pico W (DHT11 Nativo, Botão Paralelo `&` e `??`)
1. **Alternância Par/Ímpar (`POST` / `GET`):** para intervalos curtos (`5000 ms`), alternar **ciclo ímpar = `GET /receber`** e **ciclo par = `POST /enviar`** evita rajadas duplas de TCP e multiplica a estabilidade do LwIP.
2. **Sensor DHT11 / DHT22 físico sem `float` (`dht.read_int_x10`):** o RP2040 (ARM Cortex-M0+) não possui FPU de hardware e a AtomVM v0.6.6 tem suporte limitado a opcodes modernos de ponto flutuante gerados pelo OTP 29. Na Pico W com firmware `-dix`, use `import "dht"` + `dht.read_int_x10(sensor)` — ele usa o NIF nativo `pico:dht_read/2` (precisão em microssegundos via `time_us_32()`) e devolve um mapa 100% inteiro/string (`ok`, `status`, `temp_x10`, `umid_x10`, `temp_str`, `umid_str`).
3. **Botão físico em processo paralelo (`&proc_botao()`):** dispare um processo dedicado usando `register("botao_gp13", self_pid())` e `recv(40)` para detectar cliques com `pull_up` e debounce em `< 40 ms`, comunicando-se com o `loop_rede` via `whereis("botao_gp13")` + `send`/`recv`.
4. **Fallback contra exceções (`??` ou `?`):** em loops 24/7, proteja `send(...)`, `.get(...)` e leituras de sensor com `expr ?? padrao` (sinônimo exato de `expr ? padrao`) para impedir que uma exceção de software encerre o processo principal e acione o Watchdog.

```dix
import "dht"

// Exemplo resumido: leitura DHT11 nativa sem float + fallback ??
sensor_dht = dht.init(17, "DHT11")
sleep(1200)
leitura = dht.read_int_x10(sensor_dht) ?? mapa("ok", false, "status", "erro", "temp_str", "0.0", "umid_str", "0.0")
temp_c = leitura.get("temp_str") ?? "0.0"
umid   = leitura.get("umid_str") ?? "0.0"
dht_st = leitura.get("status") ?? "erro"
out("DHT11 -> Temp={temp_c}C | Umid={umid}% | Status={dht_st}")
```

---

## 8. Trilha Progressiva de Projetos (`DIX-LANG/src/`)

| Nível | Arquivo | Conteúdo |
| :---: | :--- | :--- |
| 0 | `hello-dix.dix` | Olá mundo ultraclean em 2 linhas |
| 1 | `01_variaveis_e_operadores.dix` | Variáveis, tipos básicos, `typeof`/`is_*`, `===`/`!==`, aritmética e lógica |
| 2 | `02_funcoes_e_condicoes.dix` | Funções, guardas (`:`), tuplas e recursão em cauda |
| 3 | `03_listas_e_mapas.dix` | Listas, ranges, operações vetorizadas e mapas |
| 4 | `04_structs_e_excecoes.dix` | `struct`, `impl` e operador `?` estilo Rust |
| 5 | `05_concorrencia_e_processos.dix` | `spawn`, `send`, `recv` e `self_pid` |
| 6 | `06_hardware_gpio_pwm_adc.dix` | GPIO, `board_led`, PWM e ADC |
| 7 | `07_biblioteca_dht.dix` | `import "dht"` (temperatura, umidade, orvalho) |
| 8 | `08_biblioteca_bmp180.dix` | `import "bmp180"` (pressão e altitude I2C) |
| 9 | `09_iot_wifi_http_pico_w.dix` | IoT completo: Wi-Fi + HTTP REST + LEDs + Porta |
| 10 | `10_arquivos_e_textos.dix` | Arquivos, diretórios, métodos de string e Regex |
| 11 | `11_json_completo.dix` | `json_encode`, `json_str`, `json_int`, `json_float`, `json_bool` |
| 12 | `12_rede_avancada_e_crypto.dix` | `wifi_ap`, `wifi_rssi`, SNTP/RTC, `pin_interrupt` e SHA-256/HMAC |
| 13 | `13_otp_processos_e_timers.dix` | `register`, `send` por nome, `send_after` e `monitor` |
| 14 | `14_ets_e_cluster_beam.dix` | Banco concorrente `ETS` e nó distribuído BEAM |
| 15 | `15_funcional_e_protocolo_binario.dix` | `filter`/`map_list`/`reduce` e frames binários (`bytes_pack`/`bytes_unpack`) |
| 16 | `16_porcentagem_e_regra3.dix` | `pct` (todas as 7 regras de porcentagem), `regra3` (direta/inversa) e `regra3_composta` |
| 17 | `17_potencia_e_raizes.dix` | Exponenciação e radiciação sem funções (`**`) e com funções (`pow`/`potencia`, `sqrt`/`raiz`, `root`) |
| 18 | `18_biblioteca_bme280.dix` | `import "bme280"` (temperatura, umidade e pressão barométrica I2C — `read()` e `read_int_x100()`) |
| 19 | `19_seguranca_dominio.dix` | Segurança nativa IoT: pasta `SECURITY/`, `import "SECURITY/regras"`, faixa segura, histerese e `fail_safe` |

---

## 9. Segurança Nativa para IoT e Sistemas Embarcados

A linguagem **DIX** incorpora segurança defensiva diretamente no compilador, no empacotador de firmware e no runtime embarcado — mantendo a experiência leve no dia a dia (`dev`) e rigorosa em produção (`--prod` ou `SECURITY/policy.conf`).

### 9.1. Arquitetura de Segurança em Camadas

A DIX separa rigorosamente **drivers de hardware** (`BIBLIOTECAS/`) de **regras de domínio e segurança do projeto** (`SECURITY/`):

```text
+-------------------------------------------------------------------------+
| 1. PROJETO DO USUARIO                                                   |
|    BIBLIOTECAS/  -> Apenas drivers de hardware (MFRC522, DHT, BME280)   |
|    SECURITY/     -> Criada automaticamente pela DIX no projeto:         |
|                     - policy.conf        (politica: modo=dev|prod)      |
|                     - regras.dix         (utilitarios de faixa segura)  |
|                     - <dominio>_seguranca.dix (regras isoladas por uso) |
+-------------------------------------------------------------------------+
                                   |
                                   v
+-------------------------------------------------------------------------+
| 2. COMPILADOR DIX (dix_lexer -> dix_parser -> dix_verificador)          |
|    -> dix_sec_lint.erl (Auditoria Estatica na AST)                      |
|       - Modo dev  (padrao): avisa sem bloquear                          |
|       - Modo prod (--prod ou policy.conf): bloqueia SEC001-SEC003       |
+-------------------------------------------------------------------------+
                                   |
                                   v
+-------------------------------------------------------------------------+
| 3. EMPACOTAMENTO & FLASH (dix_compilador -> flash_esp32.bat)            |
|    - Gera build/<app>.avm + build/<app>.avm.sha256 (SHA-256)            |
|    - flash_esp32.bat valida o hash SHA-256 antes de gravar no ESP32     |
+-------------------------------------------------------------------------+
                                   |
                                   v
+-------------------------------------------------------------------------+
| 4. RUNTIME EMBARCADO (AtomVM-DIX / ESP32 / Pico W)                      |
|    - Portal Web nativo com portal_pin opcional (NVS) + HTTP 403         |
|    - Headers: X-Content-Type-Options: nosniff | Cache-Control: no-store |
|    - Processos paralelos (&proc), fallback ??, Watchdog (wdt_init)      |
+-------------------------------------------------------------------------+
```

### 9.2. Pasta `SECURITY/` do Projeto (Criação Automática e Domínios Isolados)

Sempre que um projeto DIX é executado (`-i`) ou compilado (`-c`), o compilador garante automaticamente a criação da pasta `SECURITY/` no diretório do projeto (sem sobrescrever arquivos já existentes):

- **`SECURITY/policy.conf`:** define a política de auditoria daquele projeto:
  ```ini
  # modo = dev  -> exibe avisos educativos sem bloquear o build
  # modo = prod -> bloqueia o build em falhas criticas (SEC001-SEC003)
  # modo = off  -> desativa o lint de seguranca neste projeto
  modo=dev
  exigir_wdt=true
  ```
- **`SECURITY/regras.dix`:** template inicial com `dentro_da_faixa(valor, min, max)` e `validar_faixa(valor, min, max, padrao)`.
- **Módulos de domínio isolados:** para projetos maiores, recomenda-se criar um arquivo específico dentro de `SECURITY/` para cada problema/sensor (ex.: `SECURITY/dht11_seguranca.dix`, `SECURITY/acesso_seguranca.dix`). O compilador e o verificador resolvem automaticamente `import "SECURITY/<modulo>"` (ou `import "<modulo>"`).

### 9.3. Lint Estático na AST (`dix_sec_lint`) e Flags da CLI

| Comando / Flag | Comportamento |
| :--- | :--- |
| `.\dix.bat -c -esp32 src\app.dix` | Usa `SECURITY/policy.conf` (padrão `dev`: exibe avisos educativos e compila normalmente) |
| `.\dix.bat -c -esp32 --prod src\app.dix` | Ativa modo produção (`--strict-sec` é sinônimo): **bloqueia o build** em `SEC001`, `SEC002` ou `SEC003` |
| `.\dix.bat -c -esp32 --no-sec-lint src\app.dix` | Desativa o lint de segurança temporariamente |

#### Regras Auditadas Automaticamente

| Código | Severidade em `--prod` | O que detecta |
| :---: | :---: | :--- |
| **`SEC001`** | **Erro (bloqueia)** | Credenciais literais não vazias em variáveis sensíveis (`*SENHA*`, `*PASS*`, `*API_KEY*`, `*TOKEN*`, `*SECRET*`) |
| **`SEC002`** | **Erro (bloqueia)** | URL `http://` apontando para internet externa sem TLS *(IPs de rede local `10.*`, `192.168.*`, `172.16–31.*` e `localhost` geram apenas aviso informativo e não bloqueiam)* |
| **`SEC003`** | **Erro (bloqueia)** | `wifi_ap(ssid, senha)` com senha vazia ou menor que 8 caracteres (requisito WPA2) |
| **`SEC101`** | Aviso | Bloco de guardas condicionais (`:`) sem cláusula fallback `_ :` |
| **`SEC102`** | Aviso | Chamadas críticas de rede/hardware (`http_get`, `http_post`, `wifi_connect`, `wifi_ap`, `dht_read_raw`, `ir_send_saved`) sem operador de fallback `??` |
| **`SEC103`** | Aviso (MCU) | Firmware embarcado com `digital_write` sem `wdt_init(...)` declarado no módulo |

### 9.4. Integridade Criptográfica `SHA-256` no Build e no Flash

Ao compilar para ESP32 ou Pico W, o compilador calcula o hash `SHA-256` do pacote `.avm` e grava automaticamente `build/<app>.avm.sha256`:

```text
 -> SHA-256 (meu_app.avm): 7380b3ab4be813713bc1636ad1cb39e8cdcd8ca93d2ded9987dbea1d56849a3d
```

Ao gravar com `.\flash_esp32.bat COM9 build\meu_app.avm`, o script verifica automaticamente o arquivo `.sha256` antes de acionar o `esptool` — abortando imediatamente a gravação se houver qualquer bit corrompido ou adulterado.

### 9.5. Endurecimento do Portal Web Nativo (`portal_pin`)

O servidor HTTP embarcado (`portal_web_start/2`) inclui:
- Headers defensivos automáticos: `X-Content-Type-Options: nosniff` e `Cache-Control: no-store`.
- **Proteção opcional por `portal_pin` na NVS:** se o campo *Novo PIN Portal* for preenchido no formulário web, as rotas críticas (`/salvar`, `/esquecer`, `/ir/aprender_on`, `/ir/aprender_off`) passam a exigir o PIN correto, retornando **HTTP `403 Forbidden`** para tentativas não autorizadas. Se o PIN ficar vazio, o portal mantém o acesso livre padrão.

### 9.6. Exemplos Práticos de Domínio Seguro

#### Exemplo A — Domínio isolado para sensor DHT11 (`SECURITY/dht11_seguranca.dix`)

```dix
TEMP_MIN_DHT11() = 0
TEMP_MAX_DHT11() = 55
UMID_MIN_DHT11() = 10
UMID_MAX_DHT11() = 99

temperatura_valida(temp) = {
    temp < TEMP_MIN_DHT11() : false
    temp > TEMP_MAX_DHT11() : false
    _ : true
}

umidade_valida(umid) = {
    umid < UMID_MIN_DHT11() : false
    umid > UMID_MAX_DHT11() : false
    _ : true
}

validar_frame(bytes) = {
    bytes.len() != 5 : false
    _ : {
        b0 = bytes[0]
        b1 = bytes[1]
        b2 = bytes[2]
        b3 = bytes[3]
        b4 = bytes[4]
        chk = ((b0 + b1) + (b2 + b3)) band 255
        (b0 == 0 and b1 == 0 and b2 == 0 and b3 == 0 and b4 == 0) : false
        chk == (b4 band 255) : true
        _ : false
    }
}

leitura_valida(bytes) = {
    validar_frame(bytes) == false : false
    _ : {
        temperatura_valida(bytes[2]) == true and umidade_valida(bytes[0]) == true : true
        _ : false
    }
}
```

#### Exemplo B — Proteção de Setpoint, Histerese e Fail-Safe (`src/19_seguranca_dominio.dix`)

```dix
import "SECURITY/regras"

struct ControladorTermico {
    setpoint_atual, temp_min, temp_max, histerese, estado_atuador, em_fail_safe
}

termico_atualizar_setpoint(ctrl, novo_alvo) = {
    regras.dentro_da_faixa(novo_alvo, ctrl.temp_min, ctrl.temp_max) == true : {
        ControladorTermico(novo_alvo, ctrl.temp_min, ctrl.temp_max,
                           ctrl.histerese, ctrl.estado_atuador, ctrl.em_fail_safe)
    }
    _ : ctrl
}

termico_avaliar(ctrl, temp_atual) = {
    ctrl.em_fail_safe == true : ctrl
    regras.dentro_da_faixa(temp_atual, -50, 120) == false : {
        ControladorTermico(ctrl.setpoint_atual, ctrl.temp_min, ctrl.temp_max,
                           ctrl.histerese, "seguro", true)
    }
    temp_atual >= (ctrl.setpoint_atual + ctrl.histerese) : {
        ControladorTermico(ctrl.setpoint_atual, ctrl.temp_min, ctrl.temp_max,
                           ctrl.histerese, "ligado", false)
    }
    temp_atual <= (ctrl.setpoint_atual - ctrl.histerese) : {
        ControladorTermico(ctrl.setpoint_atual, ctrl.temp_min, ctrl.temp_max,
                           ctrl.histerese, "desligado", false)
    }
    _ : ctrl
}
```

### 9.7. Suíte Automatizada de Testes de Segurança

Para validar todas as garantias de segurança da linguagem DIX (`SECURITY/`, `dev`/`--prod`, `SHA-256` e `19_seguranca_dominio.dix`), execute:

```powershell
powershell -ExecutionPolicy Bypass -File testes\testar_seguranca.ps1
```
