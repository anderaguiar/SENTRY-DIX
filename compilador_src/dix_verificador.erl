-module(dix_verificador).
-export([verificar/1, verificar/2, formatar_tipo/1]).

%% ============================================================================
%% DIX STATIC TYPE CHECKER & TYPE INFERENCE ENGINE (Zero Mudança de Sintaxe!)
%% ============================================================================
%% Realiza inferência de tipos e segurança estática rigorosa sobre a AST da
%% linguagem DIX ANTES da interpretação (-i) ou compilação (-c / -target pico).
%% ============================================================================

verificar(AST) ->
    Modo = case application:get_env(kernel, dix_typecheck_mode) of
        {ok, M} -> M;
        _       -> strict
    end,
    verificar(AST, Modo).

verificar(_AST, off) ->
    ok;
verificar(ASTOriginal, Modo) ->
    limpar_estado_verif(),
    AST = expandir_imports_verif(ASTOriginal),
    %% 1. Pré-registra Structs, Métodos (impl) e Funções do topo (com aridade e tvars)
    {Structs0, Metodos0, Funs0} = coletar_definicoes_topo(AST, #{}, #{}, #{}),
    put(verif_structs, Structs0),
    put(verif_metodos, Metodos0),
    put(verif_funs, Funs0),

    %% 2. Analisa instruções de topo (variáveis globais e expressões globais)
    {EnvGlobal, _} = analisar_stmts_topo(AST, #{}),
    put(verif_gvars, EnvGlobal),

    %% 3. Analisa corpo de todas as funções de topo e métodos de Struct
    analisar_todas_funcoes_topo(AST),
    analisar_todos_metodos(AST),
    analisar_rotas_http(AST),

    %% 4. Exibe relatório de tipos inferidos se --show-types estiver ativo
    case application:get_env(kernel, dix_show_types) of
        {ok, true} -> imprimir_relatorio_tipos(EnvGlobal);
        _          -> ok
    end,

    %% 5. Reporta erros encontrados conforme o modo (strict ou warn)
    Erros = lists:reverse(get_erros()),
    case Erros of
        [] ->
            ok;
        _ ->
            imprimir_erros_tipo(Erros, Modo),
            case Modo of
                warn -> ok;
                _    -> {error, Erros}
            end
    end.

%% ============================================================================
%% GESTÃO DE ESTADO, SUBSTITUIÇÃO E ERROS
%% ============================================================================
limpar_estado_verif() ->
    put(verif_erros, []),
    put(verif_tvar_id, 1),
    put(verif_subst, #{}),
    put(verif_structs, #{}),
    put(verif_metodos, #{}),
    put(verif_funs, #{}),
    put(verif_gvars, #{}),
    put(verif_ctx, script_global).

novo_tvar() ->
    Id = get(verif_tvar_id),
    put(verif_tvar_id, Id + 1),
    {tvar, Id}.

add_erro(Msg) ->
    Ctx = get(verif_ctx),
    Erros = get(verif_erros),
    Entrada = {Ctx, lists:flatten(Msg)},
    case lists:member(Entrada, Erros) of
        true  -> ok;
        false -> put(verif_erros, [Entrada | Erros])
    end.

get_erros() ->
    case get(verif_erros) of undefined -> []; E -> E end.

imprimir_erros_tipo(Erros, Modo) ->
    {Prefixo, Cod} = case Modo of
        warn -> {"aviso", "W010"};
        _    -> {"erro", "E010"}
    end,
    io:format("~n"),
    lists:foreach(fun({Ctx, Msg}) ->
        io:format("~s[~s]: ~s~n", [Prefixo, Cod, Msg]),
        io:format("  --> escopo: ~s~n", [Ctx]),
        io:format("   = ajuda: Verifique os tipos dos argumentos, variaveis ou retornos neste escopo.~n~n")
    end, Erros).

imprimir_relatorio_tipos(EnvGlobal) ->
    io:format("~n--- [INFERENCIA DE TIPOS DIX] ---~n"),
    lists:foreach(fun({Nome, Tipo}) ->
        io:format("  global ~s : ~s~n", [Nome, formatar_tipo(resolver(Tipo))])
    end, lists:sort(maps:to_list(EnvGlobal))),
    Funs = get(verif_funs),
    lists:foreach(fun
        ({{{mod, Mod, Fun}, _Ar}, {ParamsT, RetT}}) ->
            PTxt = string:join([formatar_tipo(resolver(T)) || T <- ParamsT], ", "),
            io:format("  funcao ~s.~s(~s) -> ~s~n", [Mod, Fun, PTxt, formatar_tipo(resolver(RetT))]);
        ({{Nome, _Ar}, {ParamsT, RetT}}) ->
            PTxt = string:join([formatar_tipo(resolver(T)) || T <- ParamsT], ", "),
            io:format("  funcao ~s(~s) -> ~s~n", [Nome, PTxt, formatar_tipo(resolver(RetT))]);
        (_) -> ok
    end, lists:sort(maps:to_list(Funs))),
    io:format("---------------------------------~n").

%% ============================================================================
%% UNIFICAÇÃO E COMPATIBILIDADE DE TIPOS (Hindley-Milner Adaptado para DIX)
%% ============================================================================
resolver({tvar, Id}) ->
    Subst = get(verif_subst),
    case maps:get(Id, Subst, undefined) of
        undefined -> {tvar, Id};
        T         -> resolver(T)
    end;
resolver({list, T}) -> {list, resolver(T)};
resolver({map, K, V}) -> {map, resolver(K), resolver(V)};
resolver({tuple, Ts}) -> {tuple, [resolver(T) || T <- Ts]};
resolver({result, T}) -> {result, resolver(T)};
resolver(T) -> T.

vincular_tvar(Id, Tipo) ->
    Subst = get(verif_subst),
    put(verif_subst, maps:put(Id, Tipo, Subst)),
    Tipo.

eh_numerico(int)    -> true;
eh_numerico(float)  -> true;
eh_numerico(number) -> true;
eh_numerico(_)      -> false.

unificar(T1Raw, T2Raw, ContextoMsg) ->
    T1 = resolver(T1Raw),
    T2 = resolver(T2Raw),
    case {T1, T2} of
        {any, _} -> T2;
        {_, any} -> T1;
        {T, T}   -> T;
        {{tvar, Id}, Outro} -> vincular_tvar(Id, Outro);
        {Outro, {tvar, Id}} -> vincular_tvar(Id, Outro);
        {int, number}       -> int;
        {number, int}       -> int;
        {float, number}     -> float;
        {number, float}     -> float;
        {int, float}        -> float;
        {float, int}        -> float;
        {num_or_bool, int}  -> int;
        {num_or_bool, bool} -> bool;
        {int, num_or_bool}  -> int;
        {bool, num_or_bool} -> bool;
        {num_or_str, int}   -> int;
        {num_or_str, float} -> float;
        {num_or_str, number}-> number;
        {num_or_str, string}-> string;
        {int, num_or_str}   -> int;
        {float, num_or_str} -> float;
        {number, num_or_str}-> number;
        {string, num_or_str}-> string;
        {map_or_str, {map, _, _} = M} -> M;
        {map_or_str, string} -> string;
        {{map, _, _} = M, map_or_str} -> M;
        {string, map_or_str} -> string;
        {string, {list, int}} -> string;
        {{list, int}, string} -> string;
        {string, {list, {tvar, Id}}} -> vincular_tvar(Id, int), string;
        {{list, {tvar, Id}}, string} -> vincular_tvar(Id, int), string;
        {{list, A}, {list, B}} ->
            {list, unificar(A, B, ContextoMsg)};
        {{map, K1, V1}, {map, K2, V2}} ->
            {map, unificar(K1, K2, ContextoMsg), unificar(V1, V2, ContextoMsg)};
        {{tuple, L1}, {tuple, L2}} when length(L1) == length(L2) ->
            {tuple, [unificar(A, B, ContextoMsg) || {A, B} <- lists:zip(L1, L2)]};
        {{result, A}, {result, B}} ->
            {result, unificar(A, B, ContextoMsg)};
        {{result, A}, B} ->
            {result, unificar(A, B, ContextoMsg)};
        {A, {result, B}} ->
            {result, unificar(A, B, ContextoMsg)};
        {void, Outro} -> Outro;
        {Outro, void} -> Outro;
        _ ->
            add_erro(io_lib:format("~s: esperado ~s, mas recebeu ~s",
                                   [ContextoMsg, formatar_tipo(T1), formatar_tipo(T2)])),
            any
    end.

exigir_tipo(Esperado, Recebido, ContextoMsg) ->
    unificar(Esperado, Recebido, ContextoMsg).

formatar_tipo(int) -> "int";
formatar_tipo(float) -> "float";
formatar_tipo(number) -> "number (int|float)";
formatar_tipo(string) -> "string";
formatar_tipo(bool) -> "bool";
formatar_tipo(pid) -> "pid";
formatar_tipo(void) -> "void";
formatar_tipo(any) -> "any";
formatar_tipo(num_or_bool) -> "int|bool";
formatar_tipo(num_or_str) -> "int|string";
formatar_tipo(map_or_str) -> "map|string";
formatar_tipo({tvar, Id}) -> "T" ++ integer_to_list(Id);
formatar_tipo({list, T}) -> "list(" ++ formatar_tipo(T) ++ ")";
formatar_tipo({map, K, V}) -> "map(" ++ formatar_tipo(K) ++ ", " ++ formatar_tipo(V) ++ ")";
formatar_tipo({struct, Nome}) -> "struct " ++ atom_to_list(Nome);
formatar_tipo({result, T}) -> "result(" ++ formatar_tipo(T) ++ ")";
formatar_tipo({tuple, Ts}) ->
    "(" ++ string:join([formatar_tipo(T) || T <- Ts], ", ") ++ ")";
formatar_tipo(Outro) ->
    lists:flatten(io_lib:format("~p", [Outro])).

%% ============================================================================
%% EXPANSÃO DE IMPORTS E PRÉ-REGISTRO DE DEFINIÇÕES
%% ============================================================================
expandir_imports_verif([]) -> [];
expandir_imports_verif([{import_mod, CaminhoMod, Selecao, ApelidoMod} | Resto]) ->
    CaminhoReal = resolver_caminho_verif(CaminhoMod),
    case file:read_file(CaminhoReal) of
        {ok, Binario} ->
            Codigo = binary_to_list(Binario) ++ "\n",
            case dix_lexer:string(Codigo) of
                {ok, Tokens, _} ->
                    case dix_parser:parse(Tokens) of
                        {ok, ASTMod0} ->
                            ASTMod = expandir_imports_verif(ASTMod0),
                            Defs = [N || N <- ASTMod, eh_def_verif(N)],
                            NomeBase = list_to_atom(filename:basename(CaminhoReal, ".dix")),
                            Aliases = case ApelidoMod of default -> [NomeBase]; _ -> [ApelidoMod, NomeBase] end,
                            Wrappers = criar_wrappers_verif(Defs, Aliases, Selecao),
                            Defs ++ Wrappers ++ expandir_imports_verif(Resto);
                        _ -> expandir_imports_verif(Resto)
                    end;
                _ -> expandir_imports_verif(Resto)
            end;
        _ ->
            expandir_imports_verif(Resto)
    end;
expandir_imports_verif([N | Resto]) ->
    [N | expandir_imports_verif(Resto)].

eh_def_verif(N) when is_tuple(N) ->
    Tag = element(1, N),
    lists:member(Tag, [fun_def, fun_cond_def, fun_block_def, fun_auto_def, fun_spawn_def, struct_def, impl_def]);
eh_def_verif(_) -> false.

criar_wrappers_verif(Defs, Aliases, Selecao) ->
    ModWraps = lists:append([
        case D of
            {T, NF, Params, _} when T == fun_def; T == fun_cond_def; T == fun_block_def ->
                [{mod_alias_fun, Al, NF, length(Params)} || Al <- Aliases];
            {struct_def, NS, Campos} ->
                [{mod_alias_struct, Al, NS, Campos} || Al <- Aliases];
            _ -> []
        end || D <- Defs
    ]),
    SelWraps = case Selecao of
        all -> [];
        Itens when is_list(Itens) ->
            lists:append([
                case buscar_aridade_def(Orig, Defs) of
                    undefined -> [];
                    Ar -> [{alias_fun, Apel, Orig, Ar}]
                end || {Orig, Apel} <- Itens, Apel =/= Orig
            ])
    end,
    ModWraps ++ SelWraps.

buscar_aridade_def(_Nome, []) -> undefined;
buscar_aridade_def(Nome, [{T, Nome, Params, _} | _])
  when T == fun_def; T == fun_cond_def; T == fun_block_def -> length(Params);
buscar_aridade_def(Nome, [_ | R]) -> buscar_aridade_def(Nome, R).

resolver_caminho_verif(CaminhoMod) ->
    CaminhoStr = if is_binary(CaminhoMod) -> binary_to_list(CaminhoMod); true -> CaminhoMod end,
    NomeBase = filename:basename(CaminhoStr, ".dix"),
    NomeUpper = string:uppercase(NomeBase),
    Candidatos = [
        CaminhoStr,
        filename:join("src", CaminhoStr),
        filename:join("SECURITY", CaminhoStr),
        filename:join("BIBLIOTECAS", CaminhoStr),
        CaminhoStr ++ ".dix",
        filename:join("src", CaminhoStr ++ ".dix"),
        filename:join("SECURITY", CaminhoStr ++ ".dix"),
        filename:join("BIBLIOTECAS", CaminhoStr ++ ".dix"),
        filename:join(["BIBLIOTECAS", NomeUpper, NomeBase ++ ".dix"]),
        filename:join(["BIBLIOTECAS", NomeBase, NomeBase ++ ".dix"])
    ] ++ filelib:wildcard(filename:join(["BIBLIOTECAS", "*", NomeBase ++ ".dix"])),
    buscar_arq(Candidatos, CaminhoStr).

buscar_arq([], Padrao) -> Padrao;
buscar_arq([C | R], Padrao) ->
    case filelib:is_regular(C) of true -> C; false -> buscar_arq(R, Padrao) end.

coletar_definicoes_topo([], Structs, Metodos, Funs) ->
    {Structs, Metodos, Funs};
coletar_definicoes_topo([{struct_def, Nome, Campos} | R], Structs, Metodos, Funs) ->
    CamposMap = maps:from_list([{C, novo_tvar()} || C <- Campos]),
    ParamsT = [maps:get(C, CamposMap) || C <- Campos],
    Funs1 = maps:put({Nome, length(Campos)}, {ParamsT, {struct, Nome}}, Funs),
    coletar_definicoes_topo(R, maps:put(Nome, {Campos, CamposMap}, Structs), Metodos, Funs1);
coletar_definicoes_topo([{impl_def, NomeStruct, Funcs} | R], Structs, Metodos, Funs) ->
    Metodos1 = lists:foldl(fun(F, Acc) ->
        {NomeM, Params} = extrair_nome_params_fun(F),
        ParamsExt = case Params of [self | RestoP] -> RestoP; _ -> Params end,
        JaExisteM = lists:any(fun
            ({NS, NM, _}) when NS == NomeStruct, NM == NomeM -> true;
            (_) -> false
        end, maps:keys(Acc)),
        case JaExisteM of
            true ->
                add_erro(io_lib:format(
                    "metodo '~s' ja foi definido na struct '~s' (nao e permitido duplicar nomes)",
                    [NomeM, NomeStruct]
                ));
            false -> ok
        end,
        ParamsT = [novo_tvar() || _ <- ParamsExt],
        maps:put({NomeStruct, NomeM, length(ParamsExt)}, {ParamsT, novo_tvar()}, Acc)
    end, Metodos, Funcs),
    coletar_definicoes_topo(R, Structs, Metodos1, Funs);
coletar_definicoes_topo([{Tag, Nome, Params, _} | R], Structs, Metodos, Funs)
  when Tag == fun_def; Tag == fun_cond_def; Tag == fun_block_def ->
    verificar_funcao_duplicada(Nome, Funs),
    ParamsT = [novo_tvar() || _ <- Params],
    Funs1 = maps:put({Nome, length(Params)}, {ParamsT, novo_tvar()}, Funs),
    coletar_definicoes_topo(R, Structs, Metodos, Funs1);
coletar_definicoes_topo([{Tag, Nome, Params, _Init, _Corpo} | R], Structs, Metodos, Funs)
  when Tag == fun_auto_def; Tag == fun_spawn_def ->
    verificar_funcao_duplicada(Nome, Funs),
    ParamsT = [novo_tvar() || _ <- Params],
    Funs1 = maps:put({Nome, length(Params)}, {ParamsT, novo_tvar()}, Funs),
    coletar_definicoes_topo(R, Structs, Metodos, Funs1);
coletar_definicoes_topo([{mod_alias_fun, Al, NF, Ar} | R], Structs, Metodos, Funs) ->
    Sig = maps:get({NF, Ar}, Funs, {[novo_tvar() || _ <- lists:seq(1, Ar)], novo_tvar()}),
    Funs1 = maps:put({{mod, Al, NF}, Ar}, Sig, Funs),
    coletar_definicoes_topo(R, Structs, Metodos, Funs1);
coletar_definicoes_topo([{mod_alias_struct, Al, NS, Campos} | R], Structs, Metodos, Funs) ->
    Sig = maps:get({NS, length(Campos)}, Funs, {[novo_tvar() || _ <- Campos], {struct, NS}}),
    Funs1 = maps:put({{mod, Al, NS}, length(Campos)}, Sig, Funs),
    coletar_definicoes_topo(R, Structs, Metodos, Funs1);
coletar_definicoes_topo([{alias_fun, Apel, Orig, Ar} | R], Structs, Metodos, Funs) ->
    Sig = maps:get({Orig, Ar}, Funs, {[novo_tvar() || _ <- lists:seq(1, Ar)], novo_tvar()}),
    Funs1 = maps:put({Apel, Ar}, Sig, Funs),
    coletar_definicoes_topo(R, Structs, Metodos, Funs1);
coletar_definicoes_topo([_ | R], Structs, Metodos, Funs) ->
    coletar_definicoes_topo(R, Structs, Metodos, Funs).

extrair_nome_params_fun({fun_def, Nome, Params, _})       -> {Nome, Params};
extrair_nome_params_fun({fun_cond_def, Nome, Params, _})  -> {Nome, Params};
extrair_nome_params_fun({fun_block_def, Nome, Params, _}) -> {Nome, Params}.

verificar_funcao_duplicada(Nome, Funs) ->
    JaExiste = lists:any(fun
        ({N, _Ar}) when N == Nome -> true;
        (_) -> false
    end, maps:keys(Funs)),
    case JaExiste of
        true ->
            add_erro(io_lib:format(
                "funcao '~s' ja foi definida anteriormente (nao e permitido criar duas funcoes com o mesmo nome)",
                [Nome]
            ));
        false ->
            ok
    end.

%% ============================================================================
%% ANÁLISE DO TOPO, FUNÇÕES, MÉTODOS E ROTAS HTTP
%% ============================================================================
analisar_stmts_topo([], Env) -> {Env, void};
analisar_stmts_topo([Node | Resto], Env) ->
    put(verif_ctx, script_global),
    case Node of
        {Tag, _, _, _} when Tag == fun_def; Tag == fun_cond_def; Tag == fun_block_def ->
            analisar_stmts_topo(Resto, Env);
        {struct_def, _, _} -> analisar_stmts_topo(Resto, Env);
        {impl_def, _, _}   -> analisar_stmts_topo(Resto, Env);
        {http_route, _, _, _} -> analisar_stmts_topo(Resto, Env);
        {mod_alias_fun, _, _, _} -> analisar_stmts_topo(Resto, Env);
        {mod_alias_struct, _, _, _} -> analisar_stmts_topo(Resto, Env);
        {alias_fun, _, _, _} -> analisar_stmts_topo(Resto, Env);
        {Tag, Nome, _Params, InitArgs, _Corpo} when Tag == fun_auto_def; Tag == fun_spawn_def ->
            _ = inferir_chamada(Nome, InitArgs, Env),
            analisar_stmts_topo(Resto, Env);
        _ ->
            {_, Env1} = analisar_stmt(Node, Env, false),
            analisar_stmts_topo(Resto, Env1)
    end.

analisar_todas_funcoes_topo([]) -> ok;
analisar_todas_funcoes_topo([{fun_def, Nome, Params, Expr} | R]) ->
    analisar_def_funcao(Nome, Params, [{expr_stmt, Expr}]),
    analisar_todas_funcoes_topo(R);
analisar_todas_funcoes_topo([{Tag, Nome, Params, Corpo} | R])
  when Tag == fun_cond_def; Tag == fun_block_def ->
    analisar_def_funcao(Nome, Params, Corpo),
    analisar_todas_funcoes_topo(R);
analisar_todas_funcoes_topo([{Tag, Nome, Params, _Init, Corpo} | R])
  when Tag == fun_auto_def; Tag == fun_spawn_def ->
    analisar_def_funcao(Nome, Params, Corpo),
    analisar_todas_funcoes_topo(R);
analisar_todas_funcoes_topo([_ | R]) ->
    analisar_todas_funcoes_topo(R).

analisar_def_funcao(Nome, Params, CorpoStmts) ->
    put(verif_ctx, Nome),
    Funs = get(verif_funs),
    {ParamsT, RetT} = maps:get({Nome, length(Params)}, Funs, {[novo_tvar() || _ <- Params], novo_tvar()}),
    EnvLocal0 = maps:from_list(lists:zip(Params, ParamsT)),
    {TipoCorpo, _EnvFinal} = analisar_bloco(CorpoStmts, EnvLocal0, true),
    _ = unificar(RetT, TipoCorpo, io_lib:format("retorno da funcao '~s'", [Nome])),
    ok.

analisar_todos_metodos([]) -> ok;
analisar_todos_metodos([{impl_def, NomeStruct, Funcs} | R]) ->
    lists:foreach(fun(F) ->
        {NomeM, Params} = extrair_nome_params_fun(F),
        ParamsExt = case Params of [self | RestoP] -> RestoP; _ -> Params end,
        Corpo = case F of
            {fun_def, _, _, E} -> [{expr_stmt, E}];
            {_, _, _, B}       -> B
        end,
        put(verif_ctx, list_to_atom(atom_to_list(NomeStruct) ++ "." ++ atom_to_list(NomeM))),
        Metodos = get(verif_metodos),
        {ParamsT, RetT} = maps:get({NomeStruct, NomeM, length(ParamsExt)}, Metodos,
                                   {[novo_tvar() || _ <- ParamsExt], novo_tvar()}),
        Env0 = maps:put(self, {struct, NomeStruct}, maps:from_list(lists:zip(ParamsExt, ParamsT))),
        {TipoCorpo, _} = analisar_bloco(Corpo, Env0, true),
        _ = unificar(RetT, TipoCorpo, io_lib:format("retorno do metodo '~s.~s'", [NomeStruct, NomeM]))
    end, Funcs),
    analisar_todos_metodos(R);
analisar_todos_metodos([_ | R]) ->
    analisar_todos_metodos(R).

analisar_rotas_http([]) -> ok;
analisar_rotas_http([{http_route, Verbo, Caminho, BlockElements} | R]) ->
    put(verif_ctx, list_to_atom(binary_to_list(Verbo) ++ " " ++ binary_to_list(Caminho))),
    EnvRota = #{req => {map, string, any}, body => string, corpo => string},
    _ = analisar_bloco(BlockElements, EnvRota, true),
    analisar_rotas_http(R);
analisar_rotas_http([_ | R]) ->
    analisar_rotas_http(R).

%% ============================================================================
%% ANÁLISE DE BLOCOS E INSTRUÇÕES
%% ============================================================================
analisar_bloco([], Env, _InFun) ->
    {void, Env};
analisar_bloco([Stmt], Env, InFun) ->
    analisar_stmt(Stmt, Env, InFun);
analisar_bloco([{assign, NomeVar, {try_rust, InnerExpr}} | Resto], Env, InFun) ->
    TInner = resolver(inferir_expr(InnerExpr, Env)),
    TVal = case TInner of {result, T} -> T; T -> T end,
    Env1 = atribuir_var_env(NomeVar, TVal, Env),
    {TResto, Env2} = analisar_bloco(Resto, Env1, InFun),
    {{result, unwrap_result_type(TResto)}, Env2};
analisar_bloco([Stmt | Resto], Env, InFun) ->
    {TStmt, Env1} = analisar_stmt(Stmt, Env, InFun),
    {TResto, Env2} = analisar_bloco(Resto, Env1, InFun),
    case resolver(TStmt) of
        {result, _} -> {{result, unwrap_result_type(TResto)}, Env2};
        _           -> {TResto, Env2}
    end.

unwrap_result_type({result, T}) -> T;
unwrap_result_type(T)           -> T.

atribuir_var_env(NomeVar, NovoTipo, Env) ->
    case maps:get(NomeVar, Env, undefined) of
        undefined ->
            maps:put(NomeVar, NovoTipo, Env);
        TipoAnterior ->
            TUnif = unificar(TipoAnterior, NovoTipo,
                             io_lib:format("reatribuicao da variavel '~s'", [NomeVar])),
            maps:put(NomeVar, TUnif, Env)
    end.

analisar_stmt({assign, NomeVar, Expr}, Env, _InFun) ->
    TExpr = inferir_expr(Expr, Env),
    Env1 = atribuir_var_env(NomeVar, TExpr, Env),
    {TExpr, Env1};

analisar_stmt({assign_multi, NomesVars, {try_rust, InnerExpr}}, Env, _InFun) ->
    TInner = resolver(inferir_expr(InnerExpr, Env)),
    TVal = case TInner of {result, T} -> T; T -> T end,
    case NomesVars of
        [V1, V2] ->
            Env1 = atribuir_var_env(V1, TVal, Env),
            Env2 = atribuir_var_env(V2, string, Env1),
            {{tuple, [TVal, string]}, Env2};
        _ ->
            add_erro(io_lib:format("desempacotamento '?' espera 2 variaveis (valor, erro), mas recebeu ~p",
                                   [length(NomesVars)])),
            {any, Env}
    end;

analisar_stmt({assign_multi, NomesVars, Expr}, Env, _InFun) ->
    TExpr = resolver(inferir_expr(Expr, Env)),
    case {TExpr, length(NomesVars)} of
        {{tuple, Tipos}, N} when length(Tipos) == N ->
            EnvFinal = lists:foldl(fun({V, T}, Acc) ->
                atribuir_var_env(V, T, Acc)
            end, Env, lists:zip(NomesVars, Tipos)),
            {TExpr, EnvFinal};
        {{tuple, Tipos}, N} ->
            add_erro(io_lib:format("atribuicao multipla espera ~p valores, mas a expressao retorna ~p (~s)",
                                   [N, length(Tipos), formatar_tipo(TExpr)])),
            {any, Env};
        {{result, TVal}, 2} ->
            [V1, V2] = NomesVars,
            Env1 = atribuir_var_env(V1, TVal, Env),
            Env2 = atribuir_var_env(V2, string, Env1),
            {{tuple, [TVal, string]}, Env2};
        {any, _} ->
            EnvFinal = lists:foldl(fun(V, Acc) -> atribuir_var_env(V, any, Acc) end, Env, NomesVars),
            {any, EnvFinal};
        {{tvar, _}, _} ->
            TiposNovos = [novo_tvar() || _ <- NomesVars],
            _ = unificar(TExpr, {tuple, TiposNovos}, "atribuicao multipla"),
            EnvFinal = lists:foldl(fun({V, T}, Acc) -> atribuir_var_env(V, T, Acc) end,
                                   Env, lists:zip(NomesVars, TiposNovos)),
            {{tuple, TiposNovos}, EnvFinal};
        {TUnico, 2} ->
            %% Suporte ao desempacotamento automatico 'valor, erro = func()'
            [V1, V2] = NomesVars,
            Env1 = atribuir_var_env(V1, TUnico, Env),
            Env2 = atribuir_var_env(V2, string, Env1),
            {{tuple, [TUnico, string]}, Env2};
        _ ->
            add_erro(io_lib:format("atribuicao multipla para ~p variaveis recebeu tipo nao-tupla: ~s",
                                   [length(NomesVars), formatar_tipo(TExpr)])),
            {any, Env}
    end;

analisar_stmt({tuple_ret, Exprs}, Env, _InFun) ->
    Tipos = [inferir_expr(E, Env) || E <- Exprs],
    {{tuple, Tipos}, Env};

analisar_stmt({clause, default, ResultExpr}, Env, _InFun) ->
    {inferir_expr(ResultExpr, Env), Env};

analisar_stmt({clause_block, default, SubBlock}, Env, InFun) ->
    {T, _EnvSub} = analisar_bloco(SubBlock, Env, InFun),
    {T, Env};

analisar_stmt({clause, CondExpr, ResultExpr}, Env, _InFun) ->
    TCond = inferir_expr(CondExpr, Env),
    _ = exigir_tipo(bool, TCond, "condicao antes de ':'"),
    {inferir_expr(ResultExpr, Env), Env};

analisar_stmt({clause_block, CondExpr, SubBlock}, Env, InFun) ->
    TCond = inferir_expr(CondExpr, Env),
    _ = exigir_tipo(bool, TCond, "condicao antes de ':'"),
    {T, _EnvSub} = analisar_bloco(SubBlock, Env, InFun),
    {T, Env};

analisar_stmt({list_iter, Vars, ListasExprs, CorpoBlock}, Env, InFun) ->
    TiposListas = [begin
        TL = inferir_expr(LE, Env),
        ElemT = novo_tvar(),
        _ = exigir_tipo({list, ElemT}, TL, "iteracao 'in/em'"),
        resolver(ElemT)
    end || LE <- ListasExprs],
    EnvIter = if
        length(Vars) == length(TiposListas) ->
            maps:merge(Env, maps:from_list(lists:zip(Vars, TiposListas)));
        length(Vars) == length(TiposListas) + 1 ->
            [VarIdx | RestoV] = Vars,
            maps:merge(Env, maps:from_list([{VarIdx, int} | lists:zip(RestoV, TiposListas)]));
        true ->
            add_erro(io_lib:format("quantidade invalida de variaveis (~p) na iteracao sobre ~p lista(s)",
                                   [length(Vars), length(TiposListas)])),
            Env
    end,
    _ = analisar_bloco(CorpoBlock, EnvIter, InFun),
    {void, Env};

analisar_stmt({fun_def, NomeF, ParamsF, ExprF}, Env, _InFun) ->
    Funs0 = get(verif_funs),
    ParamsT = [novo_tvar() || _ <- ParamsF],
    RetT = novo_tvar(),
    put(verif_funs, maps:put({NomeF, length(ParamsF)}, {ParamsT, RetT}, Funs0)),
    EnvSub = maps:merge(Env, maps:from_list(lists:zip(ParamsF, ParamsT))),
    TCorpo = inferir_expr(ExprF, EnvSub),
    _ = unificar(RetT, TCorpo, io_lib:format("subfuncao '~s'", [NomeF])),
    {void, Env};

analisar_stmt({fun_block_def, NomeF, ParamsF, BlockF}, Env, _InFun) ->
    Funs0 = get(verif_funs),
    ParamsT = [novo_tvar() || _ <- ParamsF],
    RetT = novo_tvar(),
    put(verif_funs, maps:put({NomeF, length(ParamsF)}, {ParamsT, RetT}, Funs0)),
    EnvSub = maps:merge(Env, maps:from_list(lists:zip(ParamsF, ParamsT))),
    {TCorpo, _} = analisar_bloco(BlockF, EnvSub, true),
    _ = unificar(RetT, TCorpo, io_lib:format("subfuncao '~s'", [NomeF])),
    {void, Env};

analisar_stmt({fun_auto_def, NomeF, ParamsF, InitArgs, BlockF}, Env, InFun) ->
    _ = analisar_stmt({fun_block_def, NomeF, ParamsF, BlockF}, Env, InFun),
    {inferir_chamada(NomeF, InitArgs, Env), Env};

analisar_stmt({fun_spawn_def, NomeF, ParamsF, InitArgs, BlockF}, Env, InFun) ->
    _ = analisar_stmt({fun_block_def, NomeF, ParamsF, BlockF}, Env, InFun),
    _ = inferir_chamada(NomeF, InitArgs, Env),
    {pid, Env};

analisar_stmt({expr_stmt, Expr}, Env, _InFun) ->
    {inferir_expr(Expr, Env), Env};

analisar_stmt(Expr, Env, _InFun) ->
    {inferir_expr(Expr, Env), Env}.

%% ============================================================================
%% INFERÊNCIA DE EXPRESSÕES
%% ============================================================================
inferir_expr(N, _Env) when is_integer(N) -> int;
inferir_expr(F, _Env) when is_float(F)   -> float;
inferir_expr(B, _Env) when is_boolean(B) -> bool;
inferir_expr(S, Env) when is_binary(S) ->
    %% Valida expressões interpoladas dentro de strings "{expr}"
    validar_interpolacao_str(binary_to_list(S), Env),
    string;

inferir_expr({var, Nome}, Env) ->
    case maps:get(Nome, Env, undefined) of
        undefined ->
            GVars = get(verif_gvars),
            case maps:get(Nome, GVars, undefined) of
                undefined ->
                    add_erro(io_lib:format("variavel '~s' nao definida neste escopo", [Nome])),
                    any;
                TG -> TG
            end;
        TL -> TL
    end;

inferir_expr({try_or, Expr, PadraoExpr}, Env) ->
    TExpr = resolver(inferir_expr(Expr, Env)),
    TPadrao = resolver(inferir_expr(PadraoExpr, Env)),
    TVal = case TExpr of {result, T} -> T; T -> T end,
    unificar(TVal, TPadrao, "operador fallback '?'");

inferir_expr({try_rust, Expr}, Env) ->
    TExpr = resolver(inferir_expr(Expr, Env)),
    case TExpr of
        {result, _} -> TExpr;
        T           -> {result, T}
    end;

inferir_expr({list_lit, []}, _Env) ->
    {list, novo_tvar()};
inferir_expr({list_lit, [Primeiro | Resto]}, Env) ->
    T0 = inferir_expr(Primeiro, Env),
    TFinal = lists:foldl(fun(E, Acc) ->
        TE = inferir_expr(E, Env),
        case compat_lista(resolver(Acc), resolver(TE)) of
            {ok, TNov} -> TNov;
            mixed      -> any
        end
    end, T0, Resto),
    {list, TFinal};

inferir_expr({list_cons, HeadExpr, TailExpr}, Env) ->
    TH = inferir_expr(HeadExpr, Env),
    TT = inferir_expr(TailExpr, Env),
    ElemT = novo_tvar(),
    _ = exigir_tipo({list, ElemT}, TT, "cauda do operador cons [H | T]"),
    _ = unificar(TH, ElemT, "cabeca e cauda do operador cons [H | T]"),
    {list, resolver(TH)};

inferir_expr({list_index, TargetExpr, IndexExpr}, Env) ->
    TTarget = resolver(inferir_expr(TargetExpr, Env)),
    TIdx = inferir_expr(IndexExpr, Env),
    _ = exigir_tipo(int, TIdx, "indice de lista [...]"),
    case TTarget of
        string ->
            int;
        _ ->
            ElemT = novo_tvar(),
            _ = exigir_tipo({list, ElemT}, TTarget, "acesso por indice [...]"),
            resolver(ElemT)
    end;

inferir_expr({list_slice, TargetExpr, StartSpec, EndSpec}, Env) ->
    TTarget = inferir_expr(TargetExpr, Env),
    case StartSpec of start -> ok; _ -> _ = exigir_tipo(int, inferir_expr(StartSpec, Env), "inicio do slice") end,
    case EndSpec of 'end' -> ok; _ -> _ = exigir_tipo(int, inferir_expr(EndSpec, Env), "fim do slice") end,
    ElemT = novo_tvar(),
    _ = exigir_tipo({list, ElemT}, TTarget, "fatiamento (slice) de lista"),
    {list, resolver(ElemT)};

inferir_expr({list_hof, NomeLista, Metodo, VarLambda, ExprCorpo}, Env) ->
    TLista = inferir_expr({var, NomeLista}, Env),
    ElemT = novo_tvar(),
    _ = exigir_tipo({list, ElemT}, TLista, io_lib:format("metodo '.~s'", [Metodo])),
    EnvLambda = maps:put(VarLambda, resolver(ElemT), Env),
    TCorpo = inferir_expr(ExprCorpo, EnvLambda),
    if
        Metodo == filter; Metodo == filtrar ->
            _ = exigir_tipo(bool, TCorpo, io_lib:format("predicado de '.~s'", [Metodo])),
            {list, resolver(ElemT)};
        true ->
            {list, resolver(TCorpo)}
    end;

inferir_expr({list_reduce, NomeLista, _Metodo, VarAcc, VarElem, ExprCorpo}, Env) ->
    TLista = inferir_expr({var, NomeLista}, Env),
    ElemT = novo_tvar(),
    _ = exigir_tipo({list, ElemT}, TLista, "metodo '.reduce/.reduzir'"),
    EnvRed = maps:put(VarElem, resolver(ElemT), maps:put(VarAcc, resolver(ElemT), Env)),
    inferir_expr(ExprCorpo, EnvRed);

inferir_expr({dot_access, Alvo, Campo}, Env) ->
    TAlvo = resolver(inferir_expr({var, Alvo}, Env)),
    case TAlvo of
        {struct, NomeStruct} ->
            Structs = get(verif_structs),
            case maps:get(NomeStruct, Structs, undefined) of
                {_, CamposMap} ->
                    case maps:get(Campo, CamposMap, undefined) of
                        undefined ->
                            add_erro(io_lib:format("campo '~s' nao existe na struct '~s'", [Campo, NomeStruct])),
                            any;
                        TC -> resolver(TC)
                    end;
                _ -> any
            end;
        any -> any;
        {tvar, _} -> any;
        Outro ->
            add_erro(io_lib:format("tentativa de acessar campo '.~s' em tipo nao-struct: ~s",
                                   [Campo, formatar_tipo(Outro)])),
            any
    end;

inferir_expr({method_call, Alvo, Metodo, ArgsExpr}, Env) ->
    %% Verifica se Alvo é um apelido de módulo importado
    Funs = get(verif_funs),
    case maps:get({{mod, Alvo, Metodo}, length(ArgsExpr)}, Funs, undefined) of
        {ParamsT, RetT} ->
            ArgsT = [inferir_expr(A, Env) || A <- ArgsExpr],
            lists:foreach(fun({P, A}) ->
                _ = unificar(P, A, io_lib:format("argumento de '~s.~s'", [Alvo, Metodo]))
            end, lists:zip(ParamsT, ArgsT)),
            resolver(RetT);
        undefined ->
            TAlvo = resolver(inferir_expr({var, Alvo}, Env)),
            ArgsT = [inferir_expr(A, Env) || A <- ArgsExpr],
            verificar_metodo_tipo(TAlvo, Metodo, ArgsT)
    end;

%% Operadores Unários, Intervalos, Aritmética, Bitwise, Comparação e Lógica
inferir_expr({unary_op, 'not', Expr}, Env) ->
    _ = exigir_tipo(bool, inferir_expr(Expr, Env), "operador logico 'not/nao'"),
    bool;

inferir_expr({op, '..', Esq, Dir}, Env) ->
    _ = exigir_tipo(int, inferir_expr(Esq, Env), "inicio do intervalo '..'"),
    _ = exigir_tipo(int, inferir_expr(Dir, Env), "fim do intervalo '..'"),
    {list, int};

inferir_expr({op, '++', Esq, Dir}, Env) ->
    TE = inferir_expr(Esq, Env),
    TD = inferir_expr(Dir, Env),
    ElemT = novo_tvar(),
    _ = exigir_tipo({list, ElemT}, TE, "lado esquerdo de '++' (concatenacao de listas)"),
    _ = exigir_tipo({list, ElemT}, TD, "lado direito de '++' (concatenacao de listas)"),
    {list, resolver(ElemT)};

inferir_expr({op, Op, Esq, Dir}, Env) when Op == '+'; Op == '-'; Op == '*'; Op == '/'; Op == '%'; Op == '**' ->
    TE = resolver(inferir_expr(Esq, Env)),
    TD = resolver(inferir_expr(Dir, Env)),
    verificar_op_aritmetico(Op, TE, TD);

inferir_expr({op, Op, Esq, Dir}, Env) when Op == 'band'; Op == 'bor'; Op == 'bxor'; Op == '<<'; Op == '>>' ->
    _ = exigir_tipo(int, inferir_expr(Esq, Env), io_lib:format("lado esquerdo de '~s'", [Op])),
    _ = exigir_tipo(int, inferir_expr(Dir, Env), io_lib:format("lado direito de '~s'", [Op])),
    int;

inferir_expr({op, Op, Esq, Dir}, Env) when Op == 'and'; Op == 'or' ->
    _ = exigir_tipo(bool, inferir_expr(Esq, Env), io_lib:format("lado esquerdo de '~s'", [Op])),
    _ = exigir_tipo(bool, inferir_expr(Dir, Env), io_lib:format("lado direito de '~s'", [Op])),
    bool;

inferir_expr({op, Op, Esq, Dir}, Env) when Op == '=='; Op == '!='; Op == '==='; Op == '!==' ->
    _ = inferir_expr(Esq, Env),
    _ = inferir_expr(Dir, Env),
    bool;

inferir_expr({op, Op, Esq, Dir}, Env) when Op == '>'; Op == '<'; Op == '>='; Op == '<=' ->
    TE = resolver(inferir_expr(Esq, Env)),
    TD = resolver(inferir_expr(Dir, Env)),
    case {TE, TD} of
        {string, string} -> bool;
        _ ->
            _ = exigir_tipo(number, TE, io_lib:format("comparacao '~s'", [Op])),
            _ = exigir_tipo(number, TD, io_lib:format("comparacao '~s'", [Op])),
            bool
    end;

inferir_expr({call, NomeSpawn, [FuncAst | RestoArgs]}, Env) when NomeSpawn == spawn; NomeSpawn == paralelo ->
    {NomeFunc, ArgsExpr} = case FuncAst of
        {var, NF} -> {NF, RestoArgs};
        {call, NF, CallArgs} -> {NF, CallArgs ++ RestoArgs}
    end,
    _ = inferir_chamada(NomeFunc, ArgsExpr, Env),
    pid;

inferir_expr({spawn_call, NomeFunc, ArgsExpr}, Env) ->
    _ = inferir_chamada(NomeFunc, ArgsExpr, Env),
    pid;

inferir_expr({auto_call, Nome, ArgsExpr}, Env) ->
    inferir_chamada(Nome, ArgsExpr, Env);

inferir_expr({call, Nome, ArgsExpr}, Env) ->
    inferir_chamada(Nome, ArgsExpr, Env);

inferir_expr(_, _Env) ->
    any.

compat_lista(T, T) -> {ok, T};
compat_lista(int, float) -> {ok, float};
compat_lista(float, int) -> {ok, float};
compat_lista(any, T) -> {ok, T};
compat_lista(T, any) -> {ok, T};
compat_lista(_, _) -> mixed.

verificar_op_aritmetico(Op, TE, TD) ->
    case {TE, TD} of
        {any, _} -> any;
        {_, any} -> any;
        {{tvar, Id}, R} ->
            case eh_numerico(R) of
                true  -> vincular_tvar(Id, number), R;
                false ->
                    case R of
                        {list, _} -> R;
                        {tvar, _} -> vincular_tvar(Id, number), number;
                        _ -> add_erro(io_lib:format("operador '~s' nao suporta tipo ~s", [Op, formatar_tipo(R)])), any
                    end
            end;
        {L, {tvar, Id}} ->
            case eh_numerico(L) of
                true  -> vincular_tvar(Id, number), L;
                false ->
                    case L of
                        {list, _} -> L;
                        _ -> add_erro(io_lib:format("operador '~s' nao suporta tipo ~s", [Op, formatar_tipo(L)])), any
                    end
            end;
        {int, int} -> int;
        {float, _} when TD == int; TD == float; TD == number -> float;
        {_, float} when TE == int; TE == float; TE == number -> float;
        {number, _} when TD == int; TD == number -> number;
        {_, number} when TE == int; TE == number -> number;
        {{list, E1}, {list, E2}} ->
            {list, verificar_op_aritmetico(Op, resolver(E1), resolver(E2))};
        {{list, E1}, Escal} ->
            {list, verificar_op_aritmetico(Op, resolver(E1), Escal)};
        {Escal, {list, E2}} ->
            {list, verificar_op_aritmetico(Op, Escal, resolver(E2))};
        _ ->
            add_erro(io_lib:format("operador aritmetico '~s' incompativel entre ~s e ~s",
                                   [Op, formatar_tipo(TE), formatar_tipo(TD)])),
            any
    end.

validar_interpolacao_str(Texto, Env) ->
    Limpo = string:trim(Texto, both, "\""),
    case re:run(Limpo, "\\{([^\\}]+)\\}", [global, {capture, all_but_first, list}]) of
        nomatch -> ok;
        {match, ExprsTxt} ->
            lists:foreach(fun([ExprStr]) ->
                case dix_lexer:string(ExprStr) of
                    {ok, Tokens, _} ->
                        case dix_parser:parse(Tokens) of
                            {ok, [{expr_stmt, ExprAST}]} ->
                                _ = inferir_expr(ExprAST, Env),
                                ok;
                            _ -> ok
                        end;
                    _ -> ok
                end
            end, ExprsTxt)
    end.

%% ============================================================================
%% VERIFICAÇÃO DE MÉTODOS POR TIPO (LISTA, STRING, MAPA, STRUCT)
%% ============================================================================
verificar_metodo_tipo(any, _Metodo, _ArgsT) -> any;
verificar_metodo_tipo({tvar, _}, _Metodo, _ArgsT) -> any;

verificar_metodo_tipo({list, ElemT}, Metodo, ArgsT) ->
    case {Metodo, length(ArgsT)} of
        {M, 0} when M == len; M == tamanho -> int;
        {M, 0} when M == sum; M == somar; M == avg; M == media; M == max; M == maior; M == min; M == menor ->
            _ = exigir_tipo(number, ElemT, io_lib:format("metodo numerico '.~s' de lista", [M])),
            resolver(ElemT);
        {M, 0} when M == sort; M == ordenar; M == reverse; M == inverter; M == unique; M == unicos; M == tail; M == resto ->
            {list, resolver(ElemT)};
        {M, 0} when M == head; M == primeiro -> resolver(ElemT);
        {M, 1} when M == contains; M == contem -> bool;
        {M, 1} when M == join; M == juntar ->
            [ArgT] = ArgsT,
            case resolver(ArgT) of
                string -> string;
                _      -> {list, resolver(ElemT)}
            end;
        {M, 1} when M == add; M == adicionar; M == push; M == prefixar; M == remove; M == remover ->
            {list, resolver(ElemT)};
        {M, 1} when M == remove_at; M == remover_em ->
            [IdxT] = ArgsT,
            _ = exigir_tipo(int, IdxT, "indice de '.remove_at/.remover_em'"),
            {list, resolver(ElemT)};
        _ ->
            add_erro(io_lib:format("metodo '.~s/~p' nao existe para o tipo ~s",
                                   [Metodo, length(ArgsT), formatar_tipo({list, ElemT})])),
            any
    end;

verificar_metodo_tipo(string, Metodo, ArgsT) ->
    case {Metodo, length(ArgsT)} of
        {M, 0} when M == len; M == tamanho -> int;
        {M, 0} when M == upper; M == maiusculo; M == lower; M == minusculo; M == trim; M == limpar -> string;
        {M, 1} when M == split; M == dividir ->
            [SepT] = ArgsT,
            _ = exigir_tipo(string, SepT, "separador de '.split/.dividir'"),
            {list, string};
        {M, 1} when M == contains; M == contem; M == starts_with; M == comeca_com; M == ends_with; M == termina_com ->
            [SubT] = ArgsT,
            _ = exigir_tipo(string, SubT, io_lib:format("argumento de '.~s'", [M])),
            bool;
        {M, 1} when M == index_of; M == indice_de ->
            [SubT] = ArgsT,
            _ = exigir_tipo(string, SubT, "substring de '.index_of/.indice_de'"),
            int;
        {M, 2} when M == replace; M == substituir ->
            [DeT, ParaT] = ArgsT,
            _ = exigir_tipo(string, DeT, "argumento 1 de '.replace/.substituir'"),
            _ = exigir_tipo(string, ParaT, "argumento 2 de '.replace/.substituir'"),
            string;
        {M, 2} when M == slice; M == fatiar ->
            [IniT, TamT] = ArgsT,
            _ = exigir_tipo(int, IniT, "inicio de '.slice/.fatiar'"),
            _ = exigir_tipo(int, TamT, "tamanho de '.slice/.fatiar'"),
            string;
        _ ->
            add_erro(io_lib:format("metodo '.~s/~p' nao existe para o tipo string", [Metodo, length(ArgsT)])),
            any
    end;

verificar_metodo_tipo({map, K, V}, Metodo, ArgsT) ->
    case {Metodo, length(ArgsT)} of
        {M, 0} when M == len; M == tamanho -> int;
        {M, 0} when M == keys; M == chaves -> {list, K};
        {M, 0} when M == values; M == valores -> {list, V};
        {M, 1} when M == get; M == obter -> V;
        {M, 1} when M == has; M == tem -> bool;
        {M, 1} when M == remove; M == remover -> {map, K, V};
        {M, 2} when M == put; M == definir -> {map, K, V};
        _ ->
            add_erro(io_lib:format("metodo '.~s/~p' nao existe para o tipo map", [Metodo, length(ArgsT)])),
            any
    end;

verificar_metodo_tipo({struct, NomeStruct}, Metodo, ArgsT) ->
    Metodos = get(verif_metodos),
    case maps:get({NomeStruct, Metodo, length(ArgsT)}, Metodos, undefined) of
        undefined ->
            add_erro(io_lib:format("metodo '~s/~p' nao definido na struct '~s'",
                                   [Metodo, length(ArgsT), NomeStruct])),
            any;
        {ParamsT, RetT} ->
            lists:foreach(fun({P, A}) ->
                _ = unificar(P, A, io_lib:format("argumento de '~s.~s'", [NomeStruct, Metodo]))
            end, lists:zip(ParamsT, ArgsT)),
            resolver(RetT)
    end;

verificar_metodo_tipo(OutroTipo, Metodo, ArgsT) ->
    add_erro(io_lib:format("metodo '.~s/~p' nao e suportado pelo tipo ~s",
                           [Metodo, length(ArgsT), formatar_tipo(OutroTipo)])),
    any.

%% ============================================================================
%% CHAMADAS DE FUNÇÕES NATIVAS (ASSINATURAS RIGOROSAS) E DO USUÁRIO
%% ============================================================================
inferir_chamada(Nome, ArgsExpr, Env) ->
    ArgsT = [inferir_expr(A, Env) || A <- ArgsExpr],
    case assinatura_nativa(Nome, ArgsT) of
        {nativa, RetT} ->
            RetT;
        nao_nativa ->
            Funs = get(verif_funs),
            Ar = length(ArgsT),
            case maps:get({Nome, Ar}, Funs, undefined) of
                {ParamsT, RetT} ->
                    lists:foreach(fun({Idx, {P, A}}) ->
                        _ = unificar(P, A, io_lib:format("argumento ~p de '~s'", [Idx, Nome]))
                    end, lists:zip(lists:seq(1, Ar), lists:zip(ParamsT, ArgsT))),
                    resolver(RetT);
                undefined ->
                    %% Permite chamada sem args f() quando há default params
                    case Ar == 0 andalso existe_funcao_qualquer_aridade(Nome, Funs) of
                        true ->
                            any;
                        false ->
                            add_erro(io_lib:format("funcao '~s/~p' nao existe ou foi chamada com numero errado de argumentos",
                                                   [Nome, Ar])),
                            any
                    end
            end
    end.

existe_funcao_qualquer_aridade(Nome, Funs) ->
    lists:any(fun
        ({{N, _}, _}) when N == Nome -> true;
        (_) -> false
    end, maps:to_list(Funs)).

checar_args(Nome, Esperados, Recebidos, RetT) ->
    lists:foreach(fun({Idx, {Esp, Rec}}) ->
        _ = exigir_tipo(Esp, Rec, io_lib:format("argumento ~p de '~s'", [Idx, Nome]))
    end, lists:zip(lists:seq(1, length(Esperados)), lists:zip(Esperados, Recebidos))),
    {nativa, RetT}.

%% --- Tabela Completa de Assinaturas Estáticas Nativas da Linguagem DIX ---
assinatura_nativa(Nome, [_]) when Nome == err; Nome == erro; Nome == falha; Nome == error ->
    {nativa, {result, any}};
assinatura_nativa(Nome, [_]) when Nome == del; Nome == deletar ->
    {nativa, void};
assinatura_nativa(Nome, ArgsT) when (Nome == out orelse Nome == print orelse Nome == saida orelse Nome == escreva orelse Nome == imprimir), length(ArgsT) >= 1 ->
    {nativa, case ArgsT of [T] -> T; _ -> string end};
assinatura_nativa(Nome, [T]) when Nome == 'in'; Nome == input; Nome == entrada; Nome == leia ->
    checar_args(Nome, [string], [T], string);

%% Conversões e Formatação
assinatura_nativa(Nome, [_]) when Nome == to_int; Nome == para_int; Nome == para_inteiro -> {nativa, int};
assinatura_nativa(Nome, [_]) when Nome == to_float; Nome == para_float; Nome == para_decimal; Nome == para_real -> {nativa, float};
assinatura_nativa(Nome, [_]) when Nome == to_bool; Nome == para_bool; Nome == para_logico -> {nativa, bool};
assinatura_nativa(Nome, [_]) when Nome == to_str; Nome == para_str; Nome == para_texto -> {nativa, string};
assinatura_nativa(Nome, [_]) when Nome == typeof; Nome == tipo -> {nativa, string};
assinatura_nativa(Nome, [_]) when Nome == is_int; Nome == eh_int; Nome == is_float; Nome == eh_float;
                                  Nome == is_num; Nome == eh_num; Nome == is_str; Nome == eh_str;
                                  Nome == is_bool; Nome == eh_bool; Nome == is_list; Nome == eh_lista;
                                  Nome == is_map; Nome == eh_mapa -> {nativa, bool};
assinatura_nativa(Nome, [A, Op, B]) when Nome == pct; Nome == porcentagem ->
    checar_args(Nome, [number, string, number], [A, Op, B], float);
assinatura_nativa(Nome, [A, B, C]) when Nome == regra3 ->
    checar_args(Nome, [number, number, number], [A, B, C], float);
assinatura_nativa(Nome, [A, B, C, Modo]) when Nome == regra3 ->
    checar_args(Nome, [number, number, number, string], [A, B, C, Modo], float);
assinatura_nativa(Nome, [Base, Grandezas]) when Nome == regra3_composta ->
    checar_args(Nome, [number, {list, any}], [Base, Grandezas], float);
assinatura_nativa(Nome, [X]) when Nome == sqrt; Nome == raiz ->
    checar_args(Nome, [number], [X], float);
assinatura_nativa(Nome, [X, N]) when Nome == raiz; Nome == root ->
    checar_args(Nome, [number, number], [X, N], float);
assinatura_nativa(Nome, [A, B]) when Nome == pow; Nome == potencia ->
    checar_args(Nome, [number, number], [A, B], number);
assinatura_nativa(Nome, [T]) when Nome == hex; Nome == bin -> checar_args(Nome, [int], [T], string);
assinatura_nativa(Nome, [T]) when Nome == 'bnot'; Nome == inv_bits -> checar_args(Nome, [int], [T], int);
assinatura_nativa(Nome, [V, Min, Max]) when Nome == constrain; Nome == limitar ->
    checar_args(Nome, [number, number, number], [V, Min, Max], V);
assinatura_nativa(Nome, [V, D1, D2, P1, P2]) when Nome == map; Nome == mapa ->
    case eh_numerico(resolver(V)) of
        true  -> checar_args(Nome, [number, number, number, number, number], [V, D1, D2, P1, P2], P1);
        false -> {nativa, {map, any, any}}
    end;
assinatura_nativa(Nome, _ArgsT) when Nome == map; Nome == mapa ->
    {nativa, {map, any, any}};

%% Tempo, Concorrência, Arquivos e Diagnóstico HW
assinatura_nativa(Nome, [T]) when Nome == sleep; Nome == esperar -> checar_args(Nome, [number], [T], void);
assinatura_nativa(Nome, []) when Nome == time_ms; Nome == tempo_ms -> {nativa, int};
assinatura_nativa(Nome, []) when Nome == hw_cores; Nome == nucleos_hw; Nome == hw_mem; Nome == memoria_hw;
                                 Nome == hw_heap; Nome == heap_hw; Nome == hw_procs; Nome == processos_hw;
                                 Nome == hw_free; Nome == memoria_livre_hw; Nome == hw_gc; Nome == limpar_memoria_hw ->
    {nativa, int};
assinatura_nativa(Nome, [T]) when Nome == hw_auto_gc; Nome == auto_gc_hw -> checar_args(Nome, [int], [T], int);
assinatura_nativa(Nome, []) when Nome == hw_arch; Nome == arquitetura_hw -> {nativa, string};
assinatura_nativa(Nome, []) when Nome == hw_uptime; Nome == tempo_ativo -> {nativa, int};
assinatura_nativa(Nome, [T]) when Nome == hw_uptime; Nome == tempo_ativo -> checar_args(Nome, [string], [T], int);
assinatura_nativa(Nome, []) when Nome == sys_reboot; Nome == hw_reboot; Nome == reiniciar_hw -> {nativa, bool};
assinatura_nativa(Nome, []) when Nome == self_pid; Nome == meu_pid -> {nativa, pid};
assinatura_nativa(Nome, [P, M]) when Nome == send; Nome == enviar -> checar_args(Nome, [any, any], [P, M], M);
assinatura_nativa(Nome, [Ms, Dest, M]) when Nome == send_after; Nome == enviar_apos -> checar_args(Nome, [number, any, any], [Ms, Dest, M], bool);
assinatura_nativa(Nome, [N, P]) when Nome == register; Nome == registrar -> checar_args(Nome, [string, pid], [N, P], bool);
assinatura_nativa(Nome, [N]) when Nome == whereis; Nome == buscar_pid -> checar_args(Nome, [string], [N], pid);
assinatura_nativa(Nome, [P]) when Nome == monitor; Nome == monitorar; Nome == link; Nome == vincular -> checar_args(Nome, [pid], [P], any);
assinatura_nativa(Nome, []) when Nome == recv; Nome == receber -> {nativa, any};
assinatura_nativa(Nome, [T]) when Nome == recv; Nome == receber -> checar_args(Nome, [number], [T], any);
assinatura_nativa(Nome, [N]) when Nome == ets_new; Nome == nova_tabela -> checar_args(Nome, [string], [N], bool);
assinatura_nativa(Nome, [T, K, V]) when Nome == ets_set; Nome == tabela_definir -> checar_args(Nome, [string, any, any], [T, K, V], V);
assinatura_nativa(Nome, [T, K, P]) when Nome == ets_get; Nome == tabela_obter -> checar_args(Nome, [string, any, any], [T, K, P], P);
assinatura_nativa(Nome, [T, K]) when Nome == ets_del; Nome == tabela_apagar -> checar_args(Nome, [string, any], [T, K], bool);
assinatura_nativa(Nome, []) when Nome == node_name; Nome == nome_no -> {nativa, string};
assinatura_nativa(Nome, [N, C]) when Nome == node_start; Nome == iniciar_no -> checar_args(Nome, [string, string], [N, C], bool);
assinatura_nativa(Nome, [N]) when Nome == node_connect; Nome == conectar_no -> checar_args(Nome, [string], [N], bool);
assinatura_nativa(Nome, [No, Proc, M]) when Nome == send_remote; Nome == enviar_remoto -> checar_args(Nome, [string, string, any], [No, Proc, M], M);
assinatura_nativa(Nome, [A, C]) when Nome == file_write; Nome == escrever_arquivo -> checar_args(Nome, [string, any], [A, C], bool);
assinatura_nativa(Nome, [A, C]) when Nome == file_append; Nome == anexar_arquivo -> checar_args(Nome, [string, any], [A, C], bool);
assinatura_nativa(Nome, [A]) when Nome == file_read; Nome == ler_arquivo -> checar_args(Nome, [string], [A], string);
assinatura_nativa(Nome, [A]) when Nome == file_lines; Nome == linhas_arquivo -> checar_args(Nome, [string], [A], {list, string});
assinatura_nativa(Nome, [A]) when Nome == file_exists; Nome == arquivo_existe -> checar_args(Nome, [string], [A], bool);
assinatura_nativa(Nome, [A]) when Nome == file_delete; Nome == apagar_arquivo -> checar_args(Nome, [string], [A], bool);
assinatura_nativa(Nome, [A, B]) when Nome == file_rename; Nome == renomear_arquivo -> checar_args(Nome, [string, string], [A, B], bool);
assinatura_nativa(Nome, [D]) when Nome == dir_list; Nome == listar_pasta -> checar_args(Nome, [string], [D], {list, string});
assinatura_nativa(Nome, [D]) when Nome == dir_create; Nome == criar_pasta -> checar_args(Nome, [string], [D], bool);
assinatura_nativa(Nome, [T, P]) when Nome == regex_match -> checar_args(Nome, [string, string], [T, P], bool);
assinatura_nativa(Nome, [T, P, S]) when Nome == regex_replace -> checar_args(Nome, [string, string, string], [T, P, S], string);
assinatura_nativa(Nome, [L, F]) when Nome == filter; Nome == filtrar -> checar_args(Nome, [{list, any}, string], [L, F], L);
assinatura_nativa(Nome, [L, F]) when Nome == map_list; Nome == mapear_lista -> checar_args(Nome, [{list, any}, string], [L, F], {list, any});
assinatura_nativa(Nome, [L, Init, F]) when Nome == reduce; Nome == reduzir -> checar_args(Nome, [{list, any}, any, string], [L, Init, F], Init);
assinatura_nativa(Nome, [Fmt, Vals]) when Nome == bytes_pack; Nome == empacotar_bytes -> checar_args(Nome, [string, {list, int}], [Fmt, Vals], string);
assinatura_nativa(Nome, [Fmt, Bin]) when Nome == bytes_unpack; Nome == desempacotar_bytes -> checar_args(Nome, [string, string], [Fmt, Bin], {list, int});
assinatura_nativa(Nome, [Bin]) when Nome == bytes_hex -> checar_args(Nome, [string], [Bin], string);
assinatura_nativa(Nome, [Hex]) when Nome == hex_bytes -> checar_args(Nome, [string], [Hex], string);

%% Watchdog & Flash NVS
assinatura_nativa(Nome, [T]) when Nome == wdt_init; Nome == iniciar_watchdog -> checar_args(Nome, [int], [T], int);
assinatura_nativa(Nome, []) when Nome == wdt_feed; Nome == alimentar_watchdog; Nome == wdt_ok; Nome == status_watchdog; Nome == wdt_disable; Nome == desligar_watchdog -> {nativa, int};
assinatura_nativa(Nome, [K, V]) when Nome == flash_write; Nome == kv_set; Nome == escrever_flash ->
    checar_args(Nome, [string, any], [K, V], V);
assinatura_nativa(Nome, [K, Padrao]) when Nome == flash_read; Nome == kv_get; Nome == ler_flash ->
    checar_args(Nome, [string, any], [K, Padrao], Padrao);
assinatura_nativa(Nome, [K]) when Nome == flash_erase; Nome == kv_del; Nome == apagar_flash ->
    checar_args(Nome, [string], [K], bool);
assinatura_nativa(Nome, []) when Nome == flash_clear; Nome == limpar_flash -> {nativa, bool};

%% GPIO Digital & HC-SR04
assinatura_nativa(Nome, [P, M]) when Nome == pin_mode; Nome == modo_pino -> checar_args(Nome, [int, string], [P, M], void);
assinatura_nativa(Nome, [P, M, Pu]) when Nome == pin_mode; Nome == modo_pino -> checar_args(Nome, [int, string, string], [P, M, Pu], void);
assinatura_nativa(Nome, [P]) when Nome == pull_up; Nome == resistor_pull_up; Nome == pull_down; Nome == resistor_pull_down ->
    checar_args(Nome, [int], [P], void);
assinatura_nativa(Nome, [P, V]) when Nome == pin_write; Nome == escrever_pino; Nome == digital_write; Nome == pin_sim; Nome == simular_pino ->
    checar_args(Nome, [int, num_or_bool], [P, V], int);
assinatura_nativa(Nome, [P]) when Nome == pin_read; Nome == ler_pino; Nome == digital_read; Nome == pin_toggle; Nome == alternar_pino;
                                  Nome == pin_debounce; Nome == debounce_pino; Nome == pin_edge; Nome == borda_pino ->
    checar_args(Nome, [int], [P], int);
assinatura_nativa(Nome, [P, Ms]) when Nome == pin_debounce; Nome == debounce_pino -> checar_args(Nome, [int, int], [P, Ms], int);
assinatura_nativa(Nome, [P, B]) when Nome == pin_edge; Nome == borda_pino -> checar_args(Nome, [int, string], [P, B], int);
%% Botao Nativo (anti-bounce, anti-ruido, borda, long-press e duplo clique)
assinatura_nativa(Nome, [P]) when Nome == btn_init; Nome == iniciar_botao -> checar_args(Nome, [int], [P], int);
assinatura_nativa(Nome, [P, M]) when Nome == btn_init; Nome == iniciar_botao -> checar_args(Nome, [int, string], [P, M], int);
assinatura_nativa(Nome, [P, M, D]) when Nome == btn_init; Nome == iniciar_botao -> checar_args(Nome, [int, string, int], [P, M, D], int);
assinatura_nativa(Nome, [P]) when Nome == btn_read; Nome == ler_botao;
                                  Nome == btn_pressed; Nome == botao_pressionado;
                                  Nome == btn_released; Nome == botao_solto ->
    checar_args(Nome, [int], [P], bool);
assinatura_nativa(Nome, [P]) when Nome == btn_event; Nome == evento_botao -> checar_args(Nome, [int], [P], string);
assinatura_nativa(Nome, [P]) when Nome == btn_held_ms; Nome == tempo_botao -> checar_args(Nome, [int], [P], int);
%% Concorrencia avancada, Deep Sleep e Testes Unitarios (v0.2.0)
assinatura_nativa(spv, [F]) ->
    checar_args(spv, [any], [F], pid);
assinatura_nativa(spv, [F, M]) ->
    checar_args(spv, [any, int], [F, M], pid);
assinatura_nativa(Nome, [Dest, Tag, Msg]) when Nome == send_tag; Nome == enviar_tag ->
    checar_args(Nome, [any, string, any], [Dest, Tag, Msg], any);
assinatura_nativa(Nome, [Tag]) when Nome == recv_tag; Nome == receber_tag ->
    checar_args(Nome, [string], [Tag], any);
assinatura_nativa(Nome, [Tag, To]) when Nome == recv_tag; Nome == receber_tag ->
    checar_args(Nome, [string, int], [Tag, To], any);
assinatura_nativa(Nome, [Ms]) when Nome == deep_sleep; Nome == sono_profundo ->
    checar_args(Nome, [int], [Ms], int);
assinatura_nativa(Nome, []) when Nome == wake_reason; Nome == motivo_acordar ->
    {nativa, string};
assinatura_nativa(Nome, [A, B]) when Nome == assert_eq; Nome == afirmar_igual ->
    checar_args(Nome, [any, any], [A, B], bool);
assinatura_nativa(Nome, [A, B, M]) when Nome == assert_eq; Nome == afirmar_igual ->
    checar_args(Nome, [any, any, string], [A, B, M], bool);
assinatura_nativa(Nome, [C]) when Nome == assert_true; Nome == afirmar_verdade ->
    checar_args(Nome, [bool], [C], bool);
assinatura_nativa(Nome, [C, M]) when Nome == assert_true; Nome == afirmar_verdade ->
    checar_args(Nome, [bool, string], [C, M], bool);
assinatura_nativa(Nome, []) when Nome == test_summary; Nome == resumo_testes ->
    {nativa, int};
assinatura_nativa(Nome, [P, Us]) when Nome == pulse_sim; Nome == simular_pulso -> checar_args(Nome, [int, number], [P, Us], int);
assinatura_nativa(Nome, [P, N]) when Nome == pulse_in; Nome == medir_pulso -> checar_args(Nome, [int, num_or_bool], [P, N], int);
assinatura_nativa(Nome, [P, N, To]) when Nome == pulse_in; Nome == medir_pulso -> checar_args(Nome, [int, num_or_bool, number], [P, N, To], int);
assinatura_nativa(dht_read_raw, [P, Ms]) -> checar_args(dht_read_raw, [int, int], [P, Ms], {list, int});
assinatura_nativa(Nome, [Tr, Ec]) when Nome == ultrasonic_cm; Nome == ultrassonico_cm -> checar_args(Nome, [int, int], [Tr, Ec], int);
assinatura_nativa(Nome, [V]) when Nome == board_led; Nome == led_placa -> checar_args(Nome, [num_or_bool], [V], int);

%% ADC + MCP3008 + ADS1115
assinatura_nativa(Nome, [C]) when Nome == adc_chip; Nome == chip_adc -> checar_args(Nome, [string], [C], string);
assinatura_nativa(Nome, [C, B]) when Nome == adc_chip; Nome == chip_adc -> checar_args(Nome, [string, num_or_str], [C, B], string);
assinatura_nativa(Nome, [Pv, C, Ch]) when Nome == adc_attach; Nome == vincular_adc -> checar_args(Nome, [int, string, int], [Pv, C, Ch], int);
assinatura_nativa(Nome, [Pv, C, Ch, B]) when Nome == adc_attach; Nome == vincular_adc -> checar_args(Nome, [int, string, int, num_or_str], [Pv, C, Ch, B], int);
assinatura_nativa(Nome, [P]) when Nome == adc_init; Nome == iniciar_adc; Nome == adc_read; Nome == ler_adc;
                                  Nome == adc_mv; Nome == mv_adc; Nome == adc_avg; Nome == adc_read_avg; Nome == media_adc ->
    checar_args(Nome, [int], [P], int);
assinatura_nativa(Nome, [B]) when Nome == adc_res; Nome == resolucao_adc -> checar_args(Nome, [int], [B], int);
assinatura_nativa(Nome, [P, B]) when Nome == adc_res; Nome == resolucao_adc -> checar_args(Nome, [int, int], [P, B], int);
assinatura_nativa(Nome, [V]) when Nome == adc_vref; Nome == vref_adc -> checar_args(Nome, [number], [V], float);
assinatura_nativa(Nome, [P, V]) when Nome == adc_vref; Nome == vref_adc -> checar_args(Nome, [int, number], [P, V], float);
assinatura_nativa(Nome, [P, A]) when Nome == adc_atten; Nome == atenuacao_adc -> checar_args(Nome, [int, string], [P, A], void);
assinatura_nativa(Nome, [P, N]) when Nome == adc_avg; Nome == adc_read_avg; Nome == media_adc -> checar_args(Nome, [int, int], [P, N], int);
assinatura_nativa(Nome, [P]) when Nome == adc_volts; Nome == adc_voltage; Nome == volts_adc -> checar_args(Nome, [int], [P], float);
assinatura_nativa(Nome, [P]) when Nome == adc_pct; Nome == pct_adc -> checar_args(Nome, [int], [P], number);
assinatura_nativa(Nome, [V, D1, D2, P1, P2]) when Nome == adc_map; Nome == mapear_adc ->
    checar_args(Nome, [number, number, number, number, number], [V, D1, D2, P1, P2], P1);
assinatura_nativa(Nome, [P, V]) when Nome == adc_sim; Nome == adc_sim_write; Nome == simular_adc -> checar_args(Nome, [int, number], [P, V], int);
assinatura_nativa(Nome, [L]) when Nome == adc_read_multi; Nome == ler_adc_multi -> checar_args(Nome, [{list, int}], [L], {list, int});
assinatura_nativa(Nome, [P, R1, R2, O1, O2]) when Nome == adc_calibrate; Nome == calibrar_adc ->
    checar_args(Nome, [int, number, number, number, number], [P, R1, R2, O1, O2], bool);
assinatura_nativa(Nome, [P]) when Nome == adc_read_cal; Nome == ler_adc_cal -> checar_args(Nome, [int], [P], number);
assinatura_nativa(Nome, [P, L]) when Nome == adc_threshold; Nome == limiar_adc -> checar_args(Nome, [int, number], [P, L], int);
assinatura_nativa(Nome, [P, L, H]) when Nome == adc_threshold; Nome == limiar_adc -> checar_args(Nome, [int, number, number], [P, L, H], int);
assinatura_nativa(Nome, [P, D]) when Nome == adc_watch; Nome == monitorar_adc -> checar_args(Nome, [int, number], [P, D], int);
assinatura_nativa(Nome, [P]) when Nome == adc_info; Nome == info_adc -> checar_args(Nome, [int], [P], {map, string, any});
assinatura_nativa(Nome, []) when Nome == chip_temp; Nome == temp_chip; Nome == adc_temp -> {nativa, number};
assinatura_nativa(Nome, [U]) when Nome == chip_temp; Nome == temp_chip; Nome == adc_temp -> checar_args(Nome, [string], [U], number);

%% PWM
assinatura_nativa(Nome, [P]) when Nome == pwm_init; Nome == iniciar_pwm; Nome == pwm_read; Nome == ler_pwm;
                                  Nome == pwm_pct; Nome == pct_pwm; Nome == pwm_stop; Nome == parar_pwm ->
    checar_args(Nome, [int], [P], int);
assinatura_nativa(Nome, [P, V]) when Nome == pwm_init; Nome == iniciar_pwm; Nome == pwm_freq; Nome == freq_pwm;
                                     Nome == pwm_range; Nome == escala_pwm; Nome == pwm_write; Nome == escrever_pwm;
                                     Nome == pwm_pct; Nome == pct_pwm; Nome == pwm_servo; Nome == servo_pwm;
                                     Nome == pwm_tone; Nome == tom_pwm ->
    checar_args(Nome, [int, number], [P, V], int);
assinatura_nativa(Nome, [P, F, D]) when Nome == pwm_tone; Nome == tom_pwm -> checar_args(Nome, [int, number, number], [P, F, D], int);
assinatura_nativa(Nome, [P, A, B, D]) when Nome == pwm_fade; Nome == transicao_pwm -> checar_args(Nome, [int, number, number, number], [P, A, B, D], int);
assinatura_nativa(Nome, [P, A, B, St, D]) when Nome == pwm_fade; Nome == transicao_pwm -> checar_args(Nome, [int, number, number, number, number], [P, A, B, St, D], int);

%% I2C, SPI, UART, Wi-Fi, HTTP, JSON, Web API e MQTT
assinatura_nativa(Nome, [S, C]) when Nome == i2c_init; Nome == iniciar_i2c -> checar_args(Nome, [int, int], [S, C], bool);
assinatura_nativa(Nome, [S, C, F]) when Nome == i2c_init; Nome == iniciar_i2c -> checar_args(Nome, [int, int, int], [S, C, F], bool);
assinatura_nativa(Nome, []) when Nome == i2c_scan; Nome == escanear_i2c -> {nativa, {list, int}};
assinatura_nativa(Nome, [E, R, V]) when Nome == i2c_write; Nome == escrever_i2c -> checar_args(Nome, [int, int, int], [E, R, V], int);
assinatura_nativa(Nome, [E, R]) when Nome == i2c_read; Nome == ler_i2c -> checar_args(Nome, [int, int], [E, R], int);
assinatura_nativa(Nome, [S, Mo, Mi, Cs]) when Nome == spi_init; Nome == iniciar_spi -> checar_args(Nome, [int, int, int, int], [S, Mo, Mi, Cs], bool);
assinatura_nativa(Nome, [Cs, D]) when Nome == spi_transfer; Nome == transferir_spi -> checar_args(Nome, [int, any], [Cs, D], D);
assinatura_nativa(Nome, [Tx, Rx, B]) when Nome == uart_init; Nome == iniciar_uart -> checar_args(Nome, [int, int, int], [Tx, Rx, B], bool);
assinatura_nativa(Nome, [Po, Tx, Rx, B]) when Nome == uart_init; Nome == iniciar_uart -> checar_args(Nome, [int, int, int, int], [Po, Tx, Rx, B], bool);
assinatura_nativa(Nome, [Po, Txt]) when Nome == uart_send; Nome == enviar_uart -> checar_args(Nome, [int, any], [Po, Txt], bool);
assinatura_nativa(Nome, [Po]) when Nome == uart_recv; Nome == receber_uart -> checar_args(Nome, [int], [Po], string);
assinatura_nativa(Nome, [S, P]) when Nome == wifi_connect; Nome == conectar_wifi -> checar_args(Nome, [string, string], [S, P], string);
assinatura_nativa(Nome, [S, P]) when Nome == wifi_ap -> checar_args(Nome, [string, string], [S, P], string);
assinatura_nativa(Nome, [Po, Ti]) when Nome == portal_web_start; Nome == iniciar_portal_web -> checar_args(Nome, [int, string], [Po, Ti], bool);
assinatura_nativa(Nome, [P, F, D]) when Nome == ir_send_raw; Nome == enviar_ir -> checar_args(Nome, [int, int, any], [P, F, D], bool);
assinatura_nativa(Nome, [P, T]) when Nome == ir_recv_raw; Nome == capturar_ir -> checar_args(Nome, [int, int], [P, T], any);
assinatura_nativa(Nome, [P, F, K]) when Nome == ir_send_saved; Nome == enviar_ir_salvo -> checar_args(Nome, [int, int, string], [P, F, K], bool);
assinatura_nativa(Nome, [Ip, Po, Tm]) when Nome == tcp_probe; Nome == sondar_tcp -> checar_args(Nome, [string, int, int], [Ip, Po, Tm], int);
assinatura_nativa(Nome, [Pref, L, Po, Tm]) when Nome == tcp_probe_lote; Nome == sondar_tcp_lote -> checar_args(Nome, [string, any, int, int], [Pref, L, Po, Tm], int);
assinatura_nativa(Nome, [U]) when Nome == ip_prefixo -> checar_args(Nome, [string], [U], string);
assinatura_nativa(Nome, [U, P]) when Nome == ip_octeto -> checar_args(Nome, [string, int], [U, P], int);
assinatura_nativa(Nome, [U, P]) when Nome == url_porta -> checar_args(Nome, [string, int], [U, P], int);
assinatura_nativa(Nome, []) when Nome == wifi_rssi -> {nativa, int};
assinatura_nativa(Nome, []) when Nome == wifi_mac; Nome == mac_wifi -> {nativa, string};
assinatura_nativa(Nome, [H]) when Nome == sntp_sync -> checar_args(Nome, [string], [H], bool);
assinatura_nativa(Nome, []) when Nome == rtc_now -> {nativa, string};
assinatura_nativa(Nome, []) when Nome == rtc_timestamp -> {nativa, int};
assinatura_nativa(Nome, [P, B, Pid]) when Nome == pin_interrupt; Nome == interrupcao_pino -> checar_args(Nome, [int, string, pid], [P, B, Pid], bool);
assinatura_nativa(Nome, [T]) when Nome == hash_sha256 -> checar_args(Nome, [string], [T], string);
assinatura_nativa(Nome, [K, T]) when Nome == hmac_sha256 -> checar_args(Nome, [string, string], [K, T], string);
assinatura_nativa(Nome, []) when Nome == wifi_ip; Nome == ip_wifi; Nome == wifi_status; Nome == status_wifi -> {nativa, string};
assinatura_nativa(Nome, []) when Nome == wifi_disconnect; Nome == desconectar_wifi -> {nativa, bool};
assinatura_nativa(Nome, [U]) when Nome == http_get; Nome == obter_http; Nome == http_delete; Nome == deletar_http ->
    checar_args(Nome, [string], [U], string);
assinatura_nativa(Nome, [U, H]) when Nome == http_get; Nome == obter_http; Nome == http_get_headers; Nome == http_delete; Nome == deletar_http ->
    checar_args(Nome, [string, any], [U, H], string);
assinatura_nativa(Nome, [U, D]) when Nome == http_post; Nome == enviar_http; Nome == http_put; Nome == atualizar_http ->
    checar_args(Nome, [string, map_or_str], [U, D], string);
assinatura_nativa(Nome, [U, D, H]) when Nome == http_post; Nome == enviar_http; Nome == http_post_headers; Nome == http_put; Nome == atualizar_http ->
    checar_args(Nome, [string, map_or_str, any], [U, D, H], string);
assinatura_nativa(Nome, [J, K]) when Nome == json_get; Nome == obter_json -> checar_args(Nome, [string, string], [J, K], int);
assinatura_nativa(Nome, [J, K, P]) when Nome == json_int; Nome == int_json; Nome == json_get; Nome == obter_json ->
    checar_args(Nome, [string, string, int], [J, K, P], int);
assinatura_nativa(Nome, [J, K, P]) when Nome == json_str; Nome == str_json ->
    checar_args(Nome, [string, string, string], [J, K, P], string);
assinatura_nativa(Nome, [J, K, P]) when Nome == json_float; Nome == float_json ->
    checar_args(Nome, [string, string, number], [J, K, P], float);
assinatura_nativa(Nome, [J, K, P]) when Nome == json_bool; Nome == bool_json ->
    checar_args(Nome, [string, string, bool], [J, K, P], bool);
assinatura_nativa(Nome, [M]) when Nome == json_encode; Nome == para_json ->
    checar_args(Nome, [any], [M], string);
assinatura_nativa(Nome, [P]) when Nome == server; Nome == servidor; Nome == api_start; Nome == iniciar_api; Nome == listen; Nome == escutar ->
    checar_args(Nome, [int], [P], void);
assinatura_nativa(Nome, [V, C]) when Nome == api_test; Nome == testar_api -> checar_args(Nome, [string, string], [V, C], string);
assinatura_nativa(Nome, [V, C, B]) when Nome == api_test; Nome == testar_api -> checar_args(Nome, [string, string, any], [V, C, B], string);
assinatura_nativa(Nome, []) when Nome == req_body; Nome == corpo_req -> {nativa, string};
assinatura_nativa(Nome, [B, P]) when Nome == mqtt_connect; Nome == conectar_mqtt -> checar_args(Nome, [string, int], [B, P], bool);
assinatura_nativa(Nome, [B, P, Id]) when Nome == mqtt_connect; Nome == conectar_mqtt -> checar_args(Nome, [string, int, string], [B, P, Id], bool);
assinatura_nativa(Nome, [T, Pl]) when Nome == mqtt_pub; Nome == publicar_mqtt -> checar_args(Nome, [string, any], [T, Pl], any);
assinatura_nativa(Nome, [T]) when Nome == mqtt_sub; Nome == assinar_mqtt -> checar_args(Nome, [string], [T], bool);
assinatura_nativa(Nome, []) when Nome == mqtt_recv; Nome == receber_mqtt -> {nativa, string};
assinatura_nativa(Nome, []) when Nome == mqtt_disconnect; Nome == desconectar_mqtt -> {nativa, bool};

assinatura_nativa(_, _) ->
    nao_nativa.
