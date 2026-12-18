Nonterminals
program statements statement cond_line iter_stmt route_stmt expr call_args expr_list
struct_def impl_def impl_funcs impl_func block_elements multi_exprs
import_stmt wildcard_all import_items import_item.

Terminals
integer float boolean string identifier 'and' 'or' 'not' '_' '===' '!==' '==' '!=' '>=' '<=' '<' '>' '<<' '>>' 'band' 'bor' 'bxor' '=' '++' '+' '-' '**' '*' '/' '%' '..' '(' ')' '{' '}' '[' ']' '|' ',' 'struct' 'impl' 'self' '.' ';' ':' '!' '&' '?' '?_post' 'in' 'import' 'from' 'as' 'tudo'.

Rootsymbol program.

%% Ordem de precedência matemática, bitwise, lógica e estrutural (seguindo Erlang Reference Manual)
Left 95 '?' '?_post'.
Left 100 'or'.
Left 110 'and'.
Right 115 'not'.
Left 120 '===' '!==' '==' '!=' '>=' '<=' '<' '>'.
Nonassoc 122 '..'.
Right 125 '++'.
Left 128 'bor' 'bxor'.
Left 129 'band' '<<' '>>'.
Left 130 '+' '-'.
Left 140 '*' '/' '%'.
Right 145 '**'.
Nonassoc 150 identifier.
Nonassoc 160 '(' '[' 'in' string.

%% Um programa é uma lista de instruções lidas de cima para baixo
program -> statements : '$1'.

statements -> statement statements : ['$1' | '$2'].
statements -> statement : ['$1'].

%% ==========================================
%% INSTRUÇÕES UNIFICADAS (FUNÇÕES, VARIÁVEIS, CONDICIONAIS, LISTAS E BLOCOS)
%% ==========================================
statement -> expr '=' expr : construir_atribuicao('$1', '$3').
statement -> expr '=' expr ';' : construir_atribuicao('$1', '$3').

%% Recebendo múltiplos retornos (ex: a, b = func())
statement -> multi_exprs '=' expr : {assign_multi, extrair_nomes('$1'), '$3'}.
statement -> multi_exprs '=' expr ';' : {assign_multi, extrair_nomes('$1'), '$3'}.

%% Função Unificada (suporta variáveis locais, subfunções recursivas, auto-execução '!' e condicionais ':' no mesmo bloco!)
statement -> expr '=' '{' block_elements '}' : construir_bloco('$1', '$4').

%% Regra condicional unificada, Iteração de listas ('in'/'em') e Rotas HTTP (API Web)
statement -> cond_line : '$1'.
statement -> iter_stmt : '$1'.
statement -> route_stmt : '$1'.

%% Retorno múltiplo (tupla) ou expressão isolada
statement -> multi_exprs ';' : {tuple_ret, '$1'}.
statement -> expr : {expr_stmt, '$1'}.
statement -> expr ';' : {expr_stmt, '$1'}.

%% Declarações de Structs, Impl e Importação de Módulos
statement -> struct_def : '$1'.
statement -> impl_def : '$1'.
statement -> import_stmt : '$1'.

%% ==========================================
%% REGRAS DE API WEB (VERBOS HTTP: GET, POST, PUT, PATCH, DELETE)
%% ==========================================
route_stmt -> identifier string ':' expr :
    construir_rota(unwrap('$1'), limpar_string(unwrap('$2')), [{expr_stmt, '$4'}]).
route_stmt -> identifier string ':' expr ';' :
    construir_rota(unwrap('$1'), limpar_string(unwrap('$2')), [{expr_stmt, '$4'}]).
route_stmt -> identifier string ':' '{' block_elements '}' :
    construir_rota(unwrap('$1'), limpar_string(unwrap('$2')), '$5').

%% ==========================================
%% REGRAS DE ITERAÇÃO RECURSIVA DE LISTAS (IN / EM)
%% ==========================================
iter_stmt -> expr 'in' expr ':' expr :
    {list_iter, extrair_nomes(['$1']), ['$3'], [{expr_stmt, '$5'}]}.
iter_stmt -> expr 'in' expr ':' expr ';' :
    {list_iter, extrair_nomes(['$1']), ['$3'], [{expr_stmt, '$5'}]}.
iter_stmt -> expr 'in' expr ':' '{' block_elements '}' :
    {list_iter, extrair_nomes(['$1']), ['$3'], '$6'}.

iter_stmt -> multi_exprs 'in' expr ':' expr :
    {list_iter, extrair_nomes('$1'), ['$3'], [{expr_stmt, '$5'}]}.
iter_stmt -> multi_exprs 'in' expr ':' expr ';' :
    {list_iter, extrair_nomes('$1'), ['$3'], [{expr_stmt, '$5'}]}.
iter_stmt -> multi_exprs 'in' expr ':' '{' block_elements '}' :
    {list_iter, extrair_nomes('$1'), ['$3'], '$6'}.

iter_stmt -> multi_exprs 'in' multi_exprs ':' expr :
    {list_iter, extrair_nomes('$1'), '$3', [{expr_stmt, '$5'}]}.
iter_stmt -> multi_exprs 'in' multi_exprs ':' expr ';' :
    {list_iter, extrair_nomes('$1'), '$3', [{expr_stmt, '$5'}]}.
iter_stmt -> multi_exprs 'in' multi_exprs ':' '{' block_elements '}' :
    {list_iter, extrair_nomes('$1'), '$3', '$6'}.

%% ==========================================
%% REGRAS DE IMPORTAÇÃO DE MÓDULOS (IMPORT / IMPORTAR)
%% ==========================================
import_stmt -> 'import' string :
    {import_mod, limpar_string(unwrap('$2')), all, default}.
import_stmt -> 'import' string 'as' identifier :
    {import_mod, limpar_string(unwrap('$2')), all, unwrap('$4')}.
import_stmt -> 'import' string wildcard_all :
    {import_mod, limpar_string(unwrap('$2')), all, default}.
import_stmt -> 'import' wildcard_all 'from' string :
    {import_mod, limpar_string(unwrap('$4')), all, default}.
import_stmt -> 'import' wildcard_all 'from' string 'as' identifier :
    {import_mod, limpar_string(unwrap('$4')), all, unwrap('$6')}.
import_stmt -> 'import' string '{' import_items '}' :
    {import_mod, limpar_string(unwrap('$2')), '$4', default}.
import_stmt -> 'import' '{' import_items '}' 'from' string :
    {import_mod, limpar_string(unwrap('$6')), '$3', default}.
import_stmt -> 'import' import_items 'from' string :
    {import_mod, limpar_string(unwrap('$4')), '$2', default}.

wildcard_all -> '*' : all.
wildcard_all -> 'tudo' : all.

import_items -> import_item ',' import_items : ['$1' | '$3'].
import_items -> import_item : ['$1'].

import_item -> identifier : {unwrap('$1'), unwrap('$1')}.
import_item -> identifier 'as' identifier : {unwrap('$1'), unwrap('$3')}.

%% ==========================================
%% REGRAS CONDICIONAIS (SINTAXE ':' COM ESCOPO {}) E BLOCOS
%% ==========================================
cond_line -> expr ':' expr : {clause, '$1', '$3'}.
cond_line -> expr ':' expr ';' : {clause, '$1', '$3'}.
cond_line -> expr ':' '{' block_elements '}' : {clause_block, '$1', '$4'}.
cond_line -> expr ':' '{' '}' : {clause_block, '$1', []}.
cond_line -> '_' ':' expr : {clause, default, '$3'}.
cond_line -> '_' ':' expr ';' : {clause, default, '$3'}.
cond_line -> '_' ':' '{' block_elements '}' : {clause_block, default, '$4'}.
cond_line -> '_' ':' '{' '}' : {clause_block, default, []}.

%% Elementos de um bloco (qualquer sequência de instruções, subfunções, condicionais, iterações ou retornos)
block_elements -> statements : '$1'.

%% Múltiplas expressões de retorno ou variáveis à esquerda do '=' / 'in'
multi_exprs -> expr ',' expr : ['$1', '$3'].
multi_exprs -> expr ',' multi_exprs : ['$1' | '$3'].

%% ==========================================
%% REGRAS DE STRUCTS E IMPL (Orientação a Dados)
%% ==========================================
struct_def -> 'struct' identifier '{' expr_list '}' :
    {struct_def, unwrap('$2'), extrair_nomes('$4')}.

impl_def -> 'impl' identifier '{' impl_funcs '}' :
    {impl_def, unwrap('$2'), '$4'}.

impl_funcs -> impl_func impl_funcs : ['$1' | '$2'].
impl_funcs -> impl_func : ['$1'].

impl_func -> expr '=' expr : construir_atribuicao('$1', '$3').
impl_func -> expr '=' expr ';' : construir_atribuicao('$1', '$3').
impl_func -> expr '=' '{' block_elements '}' : construir_bloco('$1', '$4').

%% ==========================================
%% EXPRESSÕES (MATEMÁTICA, LISTAS E VALORES)
%% ==========================================
expr -> integer : unwrap('$1').
expr -> float   : unwrap('$1').
expr -> '-' integer : -unwrap('$2').
expr -> '-' float   : -unwrap('$2').
expr -> boolean : unwrap('$1').
expr -> string  : unwrap('$1').
expr -> 'self'  : {var, self}.
expr -> identifier : {var, unwrap('$1')}.
expr -> identifier '(' call_args ')' : {call, unwrap('$1'), '$3'}.
expr -> 'in' '(' call_args ')' : {call, 'in', '$3'}.

%% Listas Dinâmicas: Vazia [], Com Elementos [a, b, c] e Inserção no Topo [x | lista]
expr -> '[' ']' : {list_lit, []}.
expr -> '[' expr_list ']' : {list_lit, '$2'}.
expr -> '[' expr '|' expr ']' : {list_cons, '$2', '$4'}.

%% Busca por Índice (Positivo e Negativo) e Fatiamento de Listas (Slice com ':')
expr -> identifier '[' expr ']' : {list_index, {var, unwrap('$1')}, '$3'}.
expr -> identifier '[' expr ':' expr ']' : {list_slice, {var, unwrap('$1')}, '$3', '$5'}.
expr -> identifier '[' ':' expr ']' : {list_slice, {var, unwrap('$1')}, start, '$4'}.
expr -> identifier '[' expr ':' ']' : {list_slice, {var, unwrap('$1')}, '$3', 'end'}.

%% Chamada ou definição com auto-execução usando '!' ou execução paralela (spawn) usando '&' antes do nome da função
expr -> '!' identifier : {auto_call, unwrap('$2'), []}.
expr -> '!' identifier '(' call_args ')' : {auto_call, unwrap('$2'), '$4'}.
expr -> '&' identifier : {spawn_call, unwrap('$2'), []}.
expr -> '&' identifier '(' call_args ')' : {spawn_call, unwrap('$2'), '$4'}.

%% Acesso a propriedades, métodos de Struct/Lista e funções de alta ordem (.map / .filter com ':')
expr -> 'self' '.' identifier : {dot_access, self, unwrap('$3')}.
expr -> identifier '.' identifier : {dot_access, unwrap('$1'), unwrap('$3')}.
expr -> 'self' '.' identifier '(' call_args ')' : {method_call, self, unwrap('$3'), '$5'}.
expr -> identifier '.' identifier '(' call_args ')' : {method_call, unwrap('$1'), unwrap('$3'), '$5'}.
expr -> identifier '.' identifier '(' identifier ':' expr ')' :
    {list_hof, unwrap('$1'), unwrap('$3'), unwrap('$5'), '$7'}.
expr -> identifier '.' identifier '(' expr ',' identifier ':' expr ')' :
    {list_reduce, unwrap('$1'), unwrap('$3'), extrair_nome('$5'), unwrap('$7'), '$9'}.

expr -> 'not' expr : {unary_op, 'not', '$2'}.
expr -> expr '..' expr : {op, '..', '$1', '$3'}.
expr -> expr '++' expr : {op, '++', '$1', '$3'}.
expr -> expr '+' expr : {op, '+', '$1', '$3'}.
expr -> expr '-' expr : {op, '-', '$1', '$3'}.
expr -> expr '**' expr : {op, '**', '$1', '$3'}.
expr -> expr '*' expr : {op, '*', '$1', '$3'}.
expr -> expr '/' expr : {op, '/', '$1', '$3'}.
expr -> expr '%' expr : {op, '%', '$1', '$3'}.
expr -> expr 'band' expr : {op, 'band', '$1', '$3'}.
expr -> expr 'bor' expr  : {op, 'bor', '$1', '$3'}.
expr -> expr 'bxor' expr : {op, 'bxor', '$1', '$3'}.
expr -> expr '<<' expr   : {op, '<<', '$1', '$3'}.
expr -> expr '>>' expr   : {op, '>>', '$1', '$3'}.
expr -> expr '===' expr : {op, '===', '$1', '$3'}.
expr -> expr '!==' expr : {op, '!==', '$1', '$3'}.
expr -> expr '==' expr : {op, '==', '$1', '$3'}.
expr -> expr '!=' expr : {op, '!=', '$1', '$3'}.
expr -> expr '>=' expr : {op, '>=', '$1', '$3'}.
expr -> expr '<=' expr : {op, '<=', '$1', '$3'}.
expr -> expr '<' expr  : {op, '<', '$1', '$3'}.
expr -> expr '>' expr  : {op, '>', '$1', '$3'}.
expr -> expr 'and' expr : {op, 'and', '$1', '$3'}.
expr -> expr 'or' expr  : {op, 'or', '$1', '$3'}.
expr -> expr '?' expr   : {try_or, '$1', '$3'}.
expr -> expr '?_post'   : {try_rust, '$1'}.
expr -> '(' expr ')'    : '$2'.

%% Argumentos ao chamar uma função ou criar Struct
call_args -> expr_list : '$1'.
call_args -> '$empty' : [].
expr_list -> expr ',' expr_list : ['$1' | '$3'].
expr_list -> expr : ['$1'].


%% ==========================================
%% CÓDIGO ERLANG (O MOTOR DE TRANSFORMAÇÃO)
%% ==========================================
Erlang code.

unwrap({_, _, V}) -> V;
unwrap({_, V}) -> V.

limpar_string(Bin) when is_binary(Bin) ->
    string:trim(binary_to_list(Bin), both, "\"").

construir_rota(VerboAtom, CaminhoStr, BlockElements) ->
    VerboUpper = list_to_binary(string:uppercase(atom_to_list(VerboAtom))),
    CaminhoBin = list_to_binary(CaminhoStr),
    {http_route, VerboUpper, CaminhoBin, BlockElements}.

%% Transforma atribuições e funções simples (incluindo auto-execução com '!' e execução paralela com '&')
construir_atribuicao({var, Nome}, Valor) ->
    {assign, Nome, Valor};
construir_atribuicao({call, Nome, Args}, Valor) ->
    Params = extrair_nomes(Args),
    {fun_def, Nome, Params, Valor};
construir_atribuicao({auto_call, Nome, Args}, Valor) ->
    {Params, InitArgs} = extrair_params_e_inits(Args),
    {fun_auto_def, Nome, Params, InitArgs, [{expr_stmt, Valor}]};
construir_atribuicao({spawn_call, Nome, Args}, Valor) ->
    {Params, InitArgs} = extrair_params_e_inits(Args),
    {fun_spawn_def, Nome, Params, InitArgs, [{expr_stmt, Valor}]}.

%% Transforma função unificada com bloco (suporta variáveis, subfunções, condicionais, auto-execução '!' e paralelo '&')
construir_bloco({var, Nome}, BlockElements) ->
    {fun_block_def, Nome, [], BlockElements};
construir_bloco({call, Nome, Args}, BlockElements) ->
    Params = extrair_nomes(Args),
    {fun_block_def, Nome, Params, BlockElements};
construir_bloco({auto_call, Nome, Args}, BlockElements) ->
    {Params, InitArgs} = extrair_params_e_inits(Args),
    {fun_auto_def, Nome, Params, InitArgs, BlockElements};
construir_bloco({spawn_call, Nome, Args}, BlockElements) ->
    {Params, InitArgs} = extrair_params_e_inits(Args),
    {fun_spawn_def, Nome, Params, InitArgs, BlockElements}.

%% Extrai variáveis da AST
extrair_nome({var, Nome}) -> Nome.

extrair_nomes([]) -> [];
extrair_nomes([{var, Nome} | Resto]) -> 
    [Nome | extrair_nomes(Resto)].

extrair_params_e_inits([]) -> {[], []};
extrair_params_e_inits([{var, Nome} | Resto]) ->
    {Ps, Is} = extrair_params_e_inits(Resto),
    {[Nome | Ps], [{var, Nome} | Is]};
extrair_params_e_inits([ValorLiteral | Resto]) ->
    NomeGerado = list_to_atom("arg_" ++ integer_to_list(length(Resto) + 1)),
    {Ps, Is} = extrair_params_e_inits(Resto),
    {[NomeGerado | Ps], [ValorLiteral | Is]}.
