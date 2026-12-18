Definitions.

D = [0-9]
L = [a-zA-Z]
WS = [\s\t\n\r]

Rules.

%% Números Decimais e Inteiros
{D}+\.{D}+ : {token, {float, TokenLine, list_to_float(TokenChars)}}.
{D}+ : {token, {integer, TokenLine, list_to_integer(TokenChars)}}.

%% Strings (Textos entre aspas)
\"[^\"]*\" : {token, {string, TokenLine, list_to_binary(TokenChars)}}.

%% Palavras-chave lógicas, estruturais, módulos e curinga (Inglês e Português / Portugol)
import      : {token, {'import', TokenLine}}.
importar    : {token, {'import', TokenLine}}.
from        : {token, {'from', TokenLine}}.
de          : {token, {'from', TokenLine}}.
as          : {token, {'as', TokenLine}}.
apelido     : {token, {'as', TokenLine}}.
tudo        : {token, {'tudo', TokenLine}}.
and         : {token, {'and', TokenLine}}.
e           : {token, {'and', TokenLine}}.
or          : {token, {'or', TokenLine}}.
ou          : {token, {'or', TokenLine}}.
not         : {token, {'not', TokenLine}}.
nao         : {token, {'not', TokenLine}}.
mod         : {token, {'%', TokenLine}}.
rem         : {token, {'%', TokenLine}}.
band        : {token, {'band', TokenLine}}.
bor         : {token, {'bor', TokenLine}}.
bxor        : {token, {'bxor', TokenLine}}.
bsl         : {token, {'<<', TokenLine}}.
bsr         : {token, {'>>', TokenLine}}.
true        : {token, {boolean, TokenLine, true}}.
True        : {token, {boolean, TokenLine, true}}.
verdadeiro  : {token, {boolean, TokenLine, true}}.
false       : {token, {boolean, TokenLine, false}}.
False       : {token, {boolean, TokenLine, false}}.
falso       : {token, {boolean, TokenLine, false}}.
in          : {token, {'in', TokenLine}}.
em          : {token, {'in', TokenLine}}.
struct      : {token, {'struct', TokenLine}}.
estrutura   : {token, {'struct', TokenLine}}.
impl        : {token, {'impl', TokenLine}}.
implementar : {token, {'impl', TokenLine}}.
self        : {token, {'self', TokenLine}}.
proprio     : {token, {'self', TokenLine}}.
este        : {token, {'self', TokenLine}}.
_           : {token, {'_', TokenLine}}.

%% Variáveis e Nomes de Funções (Letras seguidas de letras, números ou underline)
{L}({L}|{D}|_)* : {token, {identifier, TokenLine, list_to_atom(TokenChars)}}.

%% Operadores Lógicos, Bitwise e Comparação
=== : {token, {'===', TokenLine}}.
!== : {token, {'!==', TokenLine}}.
== : {token, {'==', TokenLine}}.
!= : {token, {'!=', TokenLine}}.
<> : {token, {'!=', TokenLine}}.
>= : {token, {'>=', TokenLine}}.
<= : {token, {'<=', TokenLine}}.
<< : {token, {'<<', TokenLine}}.
>> : {token, {'>>', TokenLine}}.
<  : {token, {'<', TokenLine}}.
>  : {token, {'>', TokenLine}}.

%% Símbolo de Mapeamento/Atribuição
=  : {token, {'=', TokenLine}}.

%% Símbolos especiais (':' substitui '->', mantendo '->' compatível, '..' para intervalos, '!' para auto-execução e '&' para execução paralela/spawn)
:    : {token, {':', TokenLine}}.
\-\> : {token, {':', TokenLine}}.
!    : {token, {'!', TokenLine}}.
&    : {token, {'&', TokenLine}}.
\?[\s\t]*[\r\n]+      : {token, {'?_post', TokenLine}}.
\?[\s\t]*//[^\n\r]*   : {token, {'?_post', TokenLine}}.
\?[\s\t]*\;           : {token, {'?_post', TokenLine}}.
\?\?                  : {token, {'?', TokenLine}}.
\?                    : {token, {'?', TokenLine}}.
\;   : {token, {';', TokenLine}}.
\.\. : {token, {'..', TokenLine}}.
\.   : {token, {'.', TokenLine}}.

%% Ignorar Comentários de múltiplas linhas (/* ... */) e de linha única (// ...)
/\*([^*]|\*+[^*/])*\*+/ : skip_token.
//[^\n\r]*              : skip_token.

%% Operadores Matemáticos, Listas e Estruturais
\+\+ : {token, {'++', TokenLine}}.
\+   : {token, {'+', TokenLine}}.
-    : {token, {'-', TokenLine}}.
\*\* : {token, {'**', TokenLine}}.
\*   : {token, {'*', TokenLine}}.
/    : {token, {'/', TokenLine}}.
\%   : {token, {'%', TokenLine}}.
\(   : {token, {'(', TokenLine}}.
\)   : {token, {')', TokenLine}}.
\{   : {token, {'{', TokenLine}}.
\}   : {token, {'}', TokenLine}}.
\[   : {token, {'[', TokenLine}}.
\]   : {token, {']', TokenLine}}.
\|   : {token, {'|', TokenLine}}.
,    : {token, {',', TokenLine}}.

%% Ignorar Espaços em branco
{WS}+ : skip_token.

Erlang code.