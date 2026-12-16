# Especificação Oficial da Linguagem DIX (`v0.1.0`) para IAs Generativas (IAG / LLMs)

> **Propósito deste documento:** Fornecer contexto completo, formal e sem ambiguidades para que qualquer IA Generativa (Gemini, ChatGPT, Claude, Copilot, DeepSeek, Llama, etc.) escreva código **DIX v0.1.0** válido na primeira tentativa, com **100% de acurácia sintática, semântica e de tipos**, tanto para Desktop/BEAM quanto para Microcontroladores (Raspberry Pi Pico / Pico W e ESP32 via AtomVM).
>
> **Versão da Linguagem:** `0.1.0`  
> **Como usar:** Anexe este arquivo ou cole seu conteúdo no *System Prompt* / contexto da IA antes de pedir código em DIX.

---

## 1. REGRAS CRÍTICAS ANTI-ALUCINAÇÃO (LEIA ANTES DE GERAR QUALQUER CÓDIGO)

A linguagem **DIX** tem sintaxe própria e **NÃO** é Python, JavaScript, Rust, C ou Elixir. Siga rigorosamente estas proibições:

| ❌ PROIBIDO (causa erro de compilação) | ✅ CORRETO EM DIX (`v0.1.0`) |
| :--- | :--- |
| `if (x > 0) { ... } else { ... }` | Use **guardas**: `{ x > 0 : expr1  _ : expr2 }` |
| `for i in range(10):` ou `while (cond)` | Use iteração nativa `x in lista : ...` / `i, x in lista : ...`, **recursão em cauda**, `.map`/`.filter`/`.reduce`, ou operações vetoriais (`[1,2,3] * 2`) |
| `def f(x):`, `fn f(x)`, `function f(x)` | `f(x) = expr` ou `f(x) = { ... }` |
| `let x = 1`, `var x = 1`, `const X = 1` | `x = 1` (atribuição direta; variáveis começam com letra minúscula ou `_`) |
| `return valor` | **Não existe `return`**. A última expressão do bloco `{ ... }` é o valor retornado |
| `&&`, `\|\|`, `!` | Use `and`, `or`, `not` |
| `//` para divisão inteira | `//` é **comentário de linha**. O operador `/` já faz divisão inteira entre `int` (`15 / 4 == 3`) e divisão real quando há `float` (`15.0 / 4 == 3.75`) |
| `1 / 3` para expoente fracionário | `1 / 3` resulta em `0` (inteiro)! Para raízes, use `1.0 / 3.0` ou a função `raiz(x, 3)` |
| `\"` dentro de string `"{\"a\":1}"` | **Proibido no lexer!** Nunca coloque `\"` em strings. Para JSON, use `json_encode(mapa("a", 1))` |
| Mapa literal `{a: 1, b: 2}` | Use `mapa("a", 1, "b", 2)` (ou `map("a", 1, "b", 2)`) |
| Ponto e vírgula `;` no fim de instruções | **Não use `;`** ao final de linhas (o `;` só existe dentro de tuplas `{ a, b ; }`) |
| Variável começando com Maiúscula (`Temp = 1`) | Nomes iniciados com Maiúscula são reservados para **`struct`** (`Sensor`, `Ponto`). Variáveis e funções usam `snake_case` minúsculo |
| `import dht` sem aspas | Sempre com aspas: `import "dht"` |
| Duas funções com o mesmo nome no arquivo | **Proibido (`erro[E010]`)** — cada função (e cada método dentro de uma `struct`) deve ter nome único |

---

## 2. GRAMÁTICA FORMAL (EBNF COMPACTA)

```ebnf
programa       ::= { declaracao | instrucao }

declaracao     ::= import_stmt | struct_def | impl_def | fun_def

import_stmt    ::= "import" STRING [ "as" IDENT ]
                 | "import" "{" ident_list "}" "from" STRING

struct_def     ::= "struct" UIDENT "{" [ ident_list ] "}"
impl_def       ::= "impl" UIDENT "{" { fun_def } "}"

fun_def        ::= IDENT "(" [ ident_list ] ")" "=" expr
                 | IDENT "(" [ ident_list ] ")" "=" bloco_ou_guardas

bloco_ou_guardas ::= "{" { instrucao } expr "}"
                   | "{" { guarda_ramo } "}"

guarda_ramo    ::= ( expr | "_" ) ( ":" | "->" ) expr

instrucao      ::= IDENT "=" expr
                 | IDENT "," IDENT "=" expr       (* desempacotamento de tupla ou valor, err = fn()? *)
                 | expr

tupla          ::= "{" expr "," expr { "," expr } ";" "}"
lista          ::= "[" [ expr { "," expr } ] "]"
intervalo      ::= expr ".." expr
interpolacao   ::= "\"" { texto | "{" expr "}" } "\""
comentario     ::= "//" ... "\n" | "/*" ... "*/"
```

### Regras de Bloco vs Guardas
- **Função de expressão única:**
  ```dix
  dobro(x) = x * 2
  ```
- **Função com bloco sequencial** (várias instruções; a última é o retorno):
  ```dix
  calcular_area(larg, alt) = {
      area = larg * alt
      out("Area calculada: {area}")
      area
  }
  ```
- **Função com guardas condicionais** (equivalente a `if / else if / else`; `_` é o caso padrão obrigatório quando não exaustivo):
  ```dix
  classificar(temp) = {
      temp >= 35.0 : "CRITICO"
      temp >= 25.0 : "MORNO"
      _            : "NORMAL"
  }
  ```
- **Guardas com múltiplas ações em um ramo:** chame uma função auxiliar no ramo ou envolva em bloco `{ ... }`.

---

## 3. TIPOS E OPERADORES

### 3.1. Tipos Estáticos Inferidos
`int`, `float`, `string`, `bool` (`true` / `false`), `list`, `map`, `pid`, `struct`, `tuple`.

> O verificador estático (`dix_verificador`) infere todos os tipos automaticamente. Não existem anotações de tipo na sintaxe.

### 3.2. Operadores (por categoria)
- **Aritméticos:** `+`, `-`, `*`, `/` (inteira entre `int`, real com `float`), `%` (resto inteiro), `**` (exponenciação; suporta escalares e listas!)
- **Bitwise:** `band`, `bor`, `bxor`, `bnot` (`inv_bits`), `bsl` (ou `<<`), `bsr` (ou `>>`)
- **Relacionais:**
  - `==`, `!=` — igualdade/diferença por **valor** (`10 == 10.0` é `true`)
  - `===`, `!==` — igualdade/diferença **estrita: valor E tipo** (`10 === 10.0` é `false`, `10 !== 10.0` é `true`)
  - `<`, `>`, `<=`, `>=`
- **Lógicos:** `and`, `or`, `not`
- **Concatenação:** `++` (concatena strings ou listas: `"Oi " ++ nome`, `[1, 2] ++ [3, 4]`)
- **Intervalo:** `a..b` (gera lista inclusiva de inteiros, ex.: `1..5` -> `[1, 2, 3, 4, 5]`)
- **Tratamento de Erro (`?`):**
  - **Fallback em 1 linha:** `expr ? valor_padrao` (se `expr` lançar erro/exceção, retorna `valor_padrao`)
  - **Captura explícita:** `val, err = chamada()?` (em sucesso: `err == "ok"`; em erro: `val == "erro"` e `err` recebe a mensagem)

---

## 4. CATÁLOGO COMPLETO DE FUNÇÕES NATIVAS E MÉTODOS (`v0.1.0`)

### 4.1. Entrada, Saída e Conversão
| Função (e aliases PT-BR) | Assinatura | Retorno |
| :--- | :--- | :--- |
| `out` / `print` / `saida` / `escreva` | `out(valor)` | imprime com suporte a `"{var}"` |
| `in` / `input` / `entrada` / `leia` | `in("Prompt: ")` | `string` |
| `to_int` / `para_int` | `to_int(x)` | `int` |
| `to_float` / `para_float` | `to_float(x)` | `float` |
| `to_str` / `para_str` | `to_str(x)` | `string` |
| `to_bool` / `para_bool` | `to_bool(x)` | `bool` |
| `sleep` / `esperar` / `delay` | `sleep(ms)` | pausa em milissegundos |
| `erro` / `error` | `erro("motivo")` | lança exceção capturável por `?` |

### 4.2. Inspeção de Tipos
| Função (e alias PT-BR) | Retorno |
| :--- | :--- |
| `typeof(x)` / `tipo(x)` | `"int"`, `"float"`, `"string"`, `"bool"`, `"list"`, `"map"`, `"pid"`, `"struct"` |
| `is_int(x)` / `eh_int(x)` | `bool` |
| `is_float(x)` / `eh_float(x)` | `bool` |
| `is_num(x)` / `eh_num(x)` | `bool` (`int` ou `float`) |
| `is_str(x)` / `eh_str(x)` | `bool` |
| `is_bool(x)` / `eh_bool(x)` | `bool` |
| `is_list(x)` / `eh_lista(x)` | `bool` |
| `is_map(x)` / `eh_mapa(x)` | `bool` |

### 4.3. Matemática, Porcentagens, Regra de 3, Potências e Raízes
| Função | Assinatura e Comportamento |
| :--- | :--- |
| `pow` / `potencia` | `pow(a, b)` — igual a `a ** b` (`int` se `a,b` inteiros e `b >= 0`, senão `float`) |
| `sqrt` / `raiz` (1 arg) | `sqrt(x)` / `raiz(x)` — raiz quadrada (`float`; erro `badarith` se `x < 0`) |
| `raiz` / `root` (2 args) | `raiz(x, n)` / `root(x, n)` — raiz $n$-ésima (`float`; suporta `x < 0` com `n` ímpar inteiro, ex.: `raiz(-27, 3) == -3.0`; erro `badarith` se `n == 0` ou `x < 0` com `n` par) |
| `pct` / `porcentagem` | `pct(a, op, b)` -> `float`. Modos de `op`: `"de"` (`a%` de `b`), `"+"`/`"mais"` (`a` com `+b%`), `"-"`/`"menos"` (`a` com `-b%`), `"em"` (quantos `%` `a` é de `b`), `"para"` (variação `%` de `a` para `b`), `"reverso+"` (original antes de `+b%`), `"reverso-"` (original antes de `-b%`) |
| `regra3` | `regra3(a, b, c)` (direta: `(b*c)/a`) ou `regra3(a, b, c, "inversa")` (`(a*b)/c`) -> `float` |
| `regra3_composta` | `regra3_composta(base, [[antes, depois, "direta"\|"inversa"], ...])` -> `float` |
| `abs`, `round`, `min`, `max` | `abs(x)`, `round(x)`, `min(a, b)`, `max(a, b)` |
| `constrain` / `limitar` | `constrain(val, minimo, maximo)` |
| `map` (5 args numéricos) | `map(val, de_min, de_max, para_min, para_max)` (regra de escala estilo Arduino) |
| `hex`, `bin` | `hex(n)` / `bin(n)` -> `string` |

### 4.4. Tuplas, Listas, Mapas, Strings, Funcional, Regex e Binários
- **Tuplas (retornos múltiplos):** `a, b ;` (ou `{ a, b ; }` em guardas). Desempacotamento: `x, y = minha_fn()` ou `a, b, c = stats(10, 4)`.
- **Listas — criação, indexação, slice e iteração:**
  - Literais: `[]`, `[1, 2, 3]`, inserção no topo `[x | lista]`, range `1..5`
  - Indexação: `xs[0]`, `xs[-1]` | Slice: `xs[1:4]`, `xs[:3]`, `xs[2:]` | Concatenação: `xs ++ ys` | Vetorial: `xs + 1`, `xs * 2`, `xs ** 2`
  - Iteração nativa (`in` / `em`): `x in xs : out(x)` | `i, x in xs : out("{i}:{x}")` | `a, b in xs, ys : out("{a},{b}")`
  - **16 Métodos de Lista (`xs`):** `.len()`/`.tamanho()`, `.sum()`/`.somar()`, `.avg()`/`.media()`, `.max()`/`.maior()`, `.min()`/`.menor()`, `.sort()`/`.ordenar()`, `.reverse()`/`.inverter()`, `.unique()`/`.unicos()`, `.head()`/`.primeiro()`, `.tail()`/`.resto()`, `.contains(v)`/`.contem(v)`, `.join(sep)`/`.juntar(sep)`, `.add(v)`/`.adicionar(v)`, `.push(v)`/`.prefixar(v)`, `.remove(v)`/`.remover(v)`, `.remove_at(i)`/`.remover_em(i)`
  - **Alta ordem inline:** `xs.map(x : x * 2)`, `xs.filter(x : x > 10)`, `xs.reduce(acc, x : acc + x)`
  - **Alta ordem por nome de função:** `filter(xs, "fn")`, `map_list(xs, "fn")`, `reduce(xs, valor_inicial, "fn")` *(nome como string!)*
- **Mapas — 7 Métodos (`m`):** `m = mapa("k1", v1, "k2", v2)`, `m.len()`, `m.keys()`, `m.values()`, `m.get("k1")`, `m.has("k1")`, `m.put("k1", novo)`, `m.remove("k1")`
- **Strings — 11 Métodos (`s`):** `s.trim()`, `s.upper()`, `s.lower()`, `s.len()`, `s.replace(velho, novo)`, `s.starts_with(pref)`, `s.ends_with(suf)`, `s.slice(inicio, tam)`, `s.index_of(sub)`, `s.split(sep)`, `s.contains(sub)`
- **Auto-execução e Paralelismo:** `!f() = ...` (auto-executa ao definir) e `&f() = ...` (dispara em processo paralelo na BEAM)
- **JSON (PC e MCU):** `json_encode(mapa_ou_lista)`, `json_str(txt, chave, padrao)`, `json_int(txt, chave, padrao)` / `json_get(txt, chave, padrao)`, `json_float(txt, chave, padrao)`, `json_bool(txt, chave, padrao)`
- **Regex (PCRE):** `regex_match(texto, padrao)` -> `bool`, `regex_replace(texto, padrao, subst)` -> `string`
- **Binários:** `bytes_pack(fmt, lista)` (`u8,i8,u16be,u16le,i16be,i16le,u32be,u32le`), `bytes_unpack(fmt, bin)`, `bytes_hex(bin)`, `hex_bytes(hex_str)`

### 4.5. Arquivos e Diretórios (Desktop / Linux)
`file_write(caminho, conteudo)`, `file_read(caminho)`, `file_append(caminho, conteudo)`, `file_lines(caminho)`, `file_exists(caminho)`, `file_delete(caminho)`, `file_rename(origem, destino)`, `dir_list(caminho)`, `dir_create(caminho)`

### 4.6. Concorrência, OTP, ETS e Cluster BEAM
- **Processos:** `pid = spawn(funcao(args))`, `self_pid()`, `send(pid_ou_nome, msg)`, `send_after(ms, pid_ou_nome, msg)`, `recv(timeout_ms)`
- **OTP:** `register("nome", pid)`, `whereis("nome")`, `monitor(pid)`, `link(pid)`
- **ETS:** `ets_new("tab")`, `ets_set("tab", chave, val)`, `ets_get("tab", chave, padrao)`, `ets_del("tab", chave)`
- **Cluster:** `node_name()`, `node_start("nome@ip", "cookie")`, `node_connect("outro@ip")`, `send_remote("outro@ip", "reg", msg)`

### 4.7. Hardware Embarcado, Rede IoT, API Web, MQTT, Flash NVS e Watchdog
- **GPIO e Pulso/Ultrassônico:** `pin_mode(p, "saida"|"entrada" [, pull])`, `pull_up(p)`, `pull_down(p)`, `pin_write(p, 0|1)` / `digital_write(p, 0|1)`, `pin_read(p)` / `digital_read(p)`, `pin_toggle(p)`, `pin_debounce(p [, ms])`, `pin_edge(p [, borda])`, `pin_sim(p, v)`, `board_led(0|1)`, `pin_interrupt(p, "subida"|"descida"|"ambas", pid)`, `pulse_in(p, nivel [, to_us])`, `pulse_sim(p, us)`, `ultrasonic_cm(trig, echo)`
- **PWM Completo:** `pwm_init(p [, freq])`, `pwm_freq(p, hz)`, `pwm_range(p, max)`, `pwm_write(p, duty)`, `pwm_read(p)`, `pwm_pct(p [, pct])`, `pwm_servo(p, ang)`, `pwm_tone(p, hz [, ms])`, `pwm_fade(p, a, b, ms [, passos])`, `pwm_stop(p)`
- **ADC Completo:** `adc_init(p)`, `adc_res([p,] bits)`, `adc_vref([p,] v)`, `adc_atten(p, db)`, `adc_read(p)`, `adc_mv(p)`, `adc_volts(p)` / `adc_voltage(p)`, `adc_pct(p)`, `adc_avg(p [, n])` / `adc_read_avg(p [, n])`, `adc_map(v, d1, d2, p1, p2)`, `adc_calibrate(p, r1, r2, o1, o2)`, `adc_read_cal(p)`, `adc_read_multi(lista)`, `adc_threshold(p, lim [, hist])`, `adc_watch(p, delta)`, `adc_info(p)`, `adc_temp([u])` / `chip_temp([u])`, `adc_sim(p, v)` / `adc_sim_write(p, v)`, `adc_chip(chip [, bus])`, `adc_attach(pv, chip, ch [, bus])`
- **Barramentos e Bibliotecas:** `i2c_init(sda, scl [, freq])`, `i2c_scan()`, `i2c_read(addr, reg)`, `i2c_write(addr, reg, val)`, `spi_init(sck, mosi, miso, cs)`, `spi_transfer(cs, dados)`, `uart_init([porta,] tx, rx, baud)`, `uart_send(porta, txt)`, `uart_recv(porta)`, `import "dht"`, `import "bmp180"`
- **Wi-Fi / HTTP Cliente / RTC / Crypto:** `wifi_connect(ssid, psk)`, `wifi_ap(ssid, psk)`, `wifi_status()`, `wifi_ip()`, `wifi_mac()` / `mac_wifi()`, `wifi_rssi()`, `wifi_disconnect()`, `http_get(url)`, `http_post(url, dados)`, `http_put(url, dados)`, `http_delete(url)`, `sntp_sync(host)`, `rtc_now()`, `rtc_timestamp()`, `hash_sha256(txt)`, `hmac_sha256(chave, txt)`
- **API Web Nativa (Servidor HTTP):** rotas `GET "/rota" : expr`, `POST "/rota" : { ... }` (também `PUT`, `PATCH`, `DELETE`), `req_body()`, `api_start(porta)` / `server(porta)` / `listen(porta)`, `api_test(verbo, rota [, corpo])`
- **MQTT (IoT):** `mqtt_connect(broker, porta [, id])`, `mqtt_sub(topico)`, `mqtt_pub(topico, payload)`, `mqtt_recv()`, `mqtt_disconnect()`
- **Flash NVS (Persistência):** `flash_write(k, v)` / `kv_set(k, v)`, `flash_read(k, padrao)` / `kv_get(k, padrao)`, `flash_erase(k)` / `kv_del(k)`, `flash_clear()`
- **Watchdog e Sistema:** `wdt_init(ms)`, `wdt_feed()`, `wdt_ok()`, `time_ms()`, `hw_uptime([u])`, `hw_cores()`, `hw_mem()`, `hw_heap()`, `hw_free()`, `hw_procs()`, `hw_arch()`, `hw_gc()`, `hw_auto_gc(lim)`, `sys_reboot()` / `hw_reboot()`

---

## 5. PADRÕES CANÔNICOS DE CÓDIGO (TEMPLATES PARA A IAG)

### Template 1 — Loop com contador (em vez de `for` / `while`)
```dix
contar(atual, limite) = {
    atual > limite : "fim"
    _              : {
        out("Passo {atual}")
        contar(atual + 1, limite)
    }
}

contar(1, 5)
```

### Template 2 — Loop infinito em Microcontrolador (Piscar LED)
```dix
piscar(estado) = {
    board_led(estado)
    sleep(500)
    piscar(1 - estado)
}

piscar(1)
```

### Template 3 — Struct + Métodos + Proteção `?`
```dix
struct Produto { nome, preco }

impl Produto {
    com_desconto(p) = pct(self.preco, "-", p)
}

item = Produto("Sensor DHT22", 45.0)
final = item.com_desconto(10)
seguro = raiz(-9) ? 0.0
out("{item.nome}: R$ {final} | seguro={seguro}")
```

### Template 4 — Concorrência + JSON + HTTP + Reconexão Wi-Fi Segura 24/7 (Pico W / ESP32)
```dix
WIFI_SSID   = "MinhaRede_2.4G"
WIFI_SENHA  = "MinhaSenha"
URL_RECEBER = "http://meu-servidor.com/receber"
URL_ENVIAR  = "http://meu-servidor.com/enviar"

pin_mode(14, "saida")
pin_mode(16, "saida")
digital_write(14, 0)
digital_write(16, 0)
board_led(0)

// Processo paralelo real (batimento cardiaco no GP16)
proc_batimento() = {
    digital_write(16, 1)
    sleep(500)
    digital_write(16, 0)
    sleep(500)
    proc_batimento()
}

loop_iot(ciclo) = {
    wdt_feed()
    wifi_status() == "CONECTADO" : {
        board_led(1)
        resp_get = http_get(URL_RECEBER)
        sleep(200)
        led1 = json_int(resp_get, "led1", 0)
        digital_write(14, led1)

        resp_post = http_post(URL_ENVIAR, mapa("ciclo", ciclo, "led1", led1, "mac", wifi_mac()))
        st_post = json_int(resp_post, "status", 0)
        out("[#{ciclo} OK] IP={wifi_ip()} | RSSI={wifi_rssi()}dBm | POST={st_post}")

        hw_gc()
        sleep(30000)
        loop_iot(ciclo + 1)
    }
    _ : {
        board_led(0)
        out("[#{ciclo} OFFLINE] Reconectando...")
        wifi_connect(WIFI_SSID, WIFI_SENHA)
        sleep(2000)
        loop_iot(ciclo + 1)
    }
}

out("[BOOT] MAC={wifi_mac()} | Conectando...")
wifi_connect(WIFI_SSID, WIFI_SENHA)
wdt_init(8000)
&proc_batimento()
loop_iot(1)
```

---

## 6. CHECKLIST DE AUTO-VERIFICAÇÃO PARA A IAG

Antes de devolver qualquer código DIX ao usuário, verifique mentalmente todos os 10 itens:
1. Não usei `if`, `else`, `for`, `while`, `def`, `fn`, `let`, `var`, `const` nem `return`.
2. Não usei `;` no final das linhas (apenas em tuplas `{ a, b ; }`).
3. Não usei `\"` dentro de strings (usei `mapa(...)` + `json_encode(...)` para JSON).
4. Usei `and` / `or` / `not` (nunca `&&` / `||` / `!`).
5. Usei `1.0 / n` (com decimal) ou `raiz(x, n)` quando precisei de divisão real ou raiz.
6. Em `filter`, `map_list` e `reduce`, passei o nome da função entre aspas (`"minha_fn"`).
7. Todo bloco de guardas tem caso padrão `_ : ...` e toda variável começa com letra minúscula.
8. Para comparação estrita de valor e tipo usei `===` / `!==`; para checagem de tipo usei `typeof(x)` / `is_*`.
9. Para **DHT11/DHT22** e **BME280** físicos na Pico W (RP2040 / AtomVM v0.6.6-dix), usei `import "dht"` + `dht.read_int_x10(sensor)` ou `import "bme280"` + `bme280.read_int_x100(sensor)` (100% inteiro/string, evitando aritmética `float` no Cortex-M0+).
10. Em loops embarcados 24/7 com processos paralelos (`&func()`, `register`/`whereis`, `send`/`recv`), usei `expr ?? padrao` (ou `expr ? padrao`) para fallback seguro e respeitei o limite físico do Watchdog do RP2040 (`wdt_init(8000)`, máx. `8300 ms`).
11. **Segurança IoT (`SECURITY/` e `--prod`):**
    - `BIBLIOTECAS/` contém apenas drivers de hardware; regras de domínio específicas do projeto ficam em arquivos dedicados dentro de `SECURITY/` (ex.: `SECURITY/dht11_seguranca.dix`, importado via `import "SECURITY/dht11_seguranca"`).
    - A pasta `SECURITY/` (`policy.conf` + `regras.dix`) é criada automaticamente pela DIX.
    - Para passar em `--prod` (`dix_sec_lint`), não deixar senhas/tokens literais hardcoded (`SEC001`), não usar `http://` externo sem TLS (`SEC002`), usar senha `>= 8` chars em `wifi_ap` (`SEC003`), incluir `_ :` em guardas (`SEC101`), proteger chamadas de rede/hardware com `??` (`SEC102`) e inicializar `wdt_init(...)` em projetos MCU (`SEC103`).
    - Pacotes `.avm` geram automaticamente `.avm.sha256`, validado pelo `flash_esp32.bat` antes da gravação.
