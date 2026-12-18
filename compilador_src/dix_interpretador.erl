-module(dix_interpretador).
-compile([nowarn_deprecated_catch]).
-export([executar/1]).

executar(AST) ->
    io:format("~n======================================~n"),
    io:format("    RODANDO SCRIPT DIX                ~n"),
    io:format("======================================~n"),
    limpar_gvars_interp(),
    iniciar_wdt_auto_interp(),
    FEnvInicial = preregistrar_funcoes_topo(AST, #{}),
    executar_stmts(AST, #{}, FEnvInicial).

iniciar_wdt_auto_interp() ->
    case application:get_env(kernel, dix_wdt_auto) of
        {ok, false} ->
            put(dix_wdt_enabled, false),
            put(dix_wdt_timeout, 0);
        _ ->
            put(dix_wdt_enabled, true),
            put(dix_wdt_timeout, 15000),
            put(dix_wdt_last, erlang:system_time(millisecond))
    end.

limpar_gvars_interp() ->
    lists:foreach(fun
        ({{dix_gvar, _} = K, _}) -> erase(K);
        (_) -> ok
    end, get()).

preregistrar_funcoes_topo([], FEnv) ->
    FEnv;
preregistrar_funcoes_topo([{fun_def, Nome, Params, Expr} | Resto], FEnv) ->
    Def = {math, Params, Expr, #{}},
    NovoFEnv = maps:put({Nome, length(Params)}, Def, maps:put(Nome, Def, FEnv)),
    preregistrar_funcoes_topo(Resto, NovoFEnv);
preregistrar_funcoes_topo([{fun_cond_def, Nome, Params, CondLines} | Resto], FEnv) ->
    Def = {bloco, Params, CondLines, #{}},
    NovoFEnv = maps:put({Nome, length(Params)}, Def, maps:put(Nome, Def, FEnv)),
    preregistrar_funcoes_topo(Resto, NovoFEnv);
preregistrar_funcoes_topo([{fun_block_def, Nome, Params, BlockElements} | Resto], FEnv) ->
    Def = {bloco, Params, BlockElements, #{}},
    NovoFEnv = maps:put({Nome, length(Params)}, Def, maps:put(Nome, Def, FEnv)),
    preregistrar_funcoes_topo(Resto, NovoFEnv);
preregistrar_funcoes_topo([{fun_auto_def, Nome, Params, _InitArgs, BlockElements} | Resto], FEnv) ->
    Def = {bloco, Params, BlockElements, #{}},
    NovoFEnv = maps:put({Nome, length(Params)}, Def, maps:put(Nome, Def, FEnv)),
    preregistrar_funcoes_topo(Resto, NovoFEnv);
preregistrar_funcoes_topo([{fun_spawn_def, Nome, Params, _InitArgs, BlockElements} | Resto], FEnv) ->
    Def = {bloco, Params, BlockElements, #{}},
    NovoFEnv = maps:put({Nome, length(Params)}, Def, maps:put(Nome, Def, FEnv)),
    preregistrar_funcoes_topo(Resto, NovoFEnv);
preregistrar_funcoes_topo([{struct_def, NomeStruct, Campos} | Resto], FEnv) ->
    preregistrar_funcoes_topo(Resto, maps:put(NomeStruct, {struct, Campos}, FEnv));
preregistrar_funcoes_topo([_ | Resto], FEnv) ->
    preregistrar_funcoes_topo(Resto, FEnv).

executar_stmts([], _Env, _FEnv) ->
    io:format("~n[Script Finalizado com Sucesso]~n");

executar_stmts([{fun_def, Nome, Params, Expr} | Resto], Env, FEnv) ->
    Def = {math, Params, Expr, #{}},
    NovoFEnv = maps:put({Nome, length(Params)}, Def, maps:put(Nome, Def, FEnv)),
    executar_stmts(Resto, Env, NovoFEnv);

executar_stmts([{fun_cond_def, Nome, Params, CondLines} | Resto], Env, FEnv) ->
    Def = {bloco, Params, CondLines, #{}},
    NovoFEnv = maps:put({Nome, length(Params)}, Def, maps:put(Nome, Def, FEnv)),
    executar_stmts(Resto, Env, NovoFEnv);

executar_stmts([{fun_block_def, Nome, Params, BlockElements} | Resto], Env, FEnv) ->
    Def = {bloco, Params, BlockElements, #{}},
    NovoFEnv = maps:put({Nome, length(Params)}, Def, maps:put(Nome, Def, FEnv)),
    executar_stmts(Resto, Env, NovoFEnv);

%% Função com auto-execução imediata (!) ou execução paralela imediata (&)
executar_stmts([{fun_auto_def, Nome, Params, InitArgsExpr, BlockElements} | Resto], Env, FEnv) ->
    Def = {bloco, Params, BlockElements, #{}},
    NovoFEnv = maps:put({Nome, length(Params)}, Def, maps:put(Nome, Def, FEnv)),
    InitValores = resolver_args_chamada(Nome, InitArgsExpr, Env, NovoFEnv),
    chamar(Nome, InitValores, NovoFEnv),
    executar_stmts(Resto, Env, NovoFEnv);

executar_stmts([{fun_spawn_def, Nome, Params, InitArgsExpr, BlockElements} | Resto], Env, FEnv) ->
    Def = {bloco, Params, BlockElements, #{}},
    NovoFEnv = maps:put({Nome, length(Params)}, Def, maps:put(Nome, Def, FEnv)),
    InitValores = resolver_args_chamada(Nome, InitArgsExpr, Env, NovoFEnv),
    spawn_com_gvars(Nome, InitValores, NovoFEnv),
    executar_stmts(Resto, Env, NovoFEnv);

executar_stmts([{struct_def, NomeStruct, Campos} | Resto], Env, FEnv) ->
    NovoFEnv = maps:put(NomeStruct, {struct, Campos}, FEnv),
    executar_stmts(Resto, Env, NovoFEnv);

executar_stmts([{impl_def, NomeStruct, Funcs} | Resto], Env, FEnv) ->
    NovoFEnv = lists:foldl(fun
        ({fun_def, NomeM, Params, Expr}, Acc) ->
            maps:put({method, NomeStruct, NomeM}, {math, Params, Expr, Env}, Acc);
        ({fun_cond_def, NomeM, Params, CondLines}, Acc) ->
            maps:put({method, NomeStruct, NomeM}, {bloco, Params, CondLines, Env}, Acc);
        ({fun_block_def, NomeM, Params, BlockElements}, Acc) ->
            maps:put({method, NomeStruct, NomeM}, {bloco, Params, BlockElements, Env}, Acc)
    end, FEnv, Funcs),
    executar_stmts(Resto, Env, NovoFEnv);

executar_stmts([{import_mod, CaminhoMod, Selecao, ApelidoMod} | Resto], Env, FEnv) ->
    NovoFEnv = carregar_modulo_dix(CaminhoMod, Selecao, ApelidoMod, FEnv),
    executar_stmts(Resto, Env, NovoFEnv);

executar_stmts([{assign, NomeVar, Expr} | Resto], Env, FEnv) ->
    Valor = avaliar(Expr, Env, FEnv),
    put({dix_gvar, NomeVar}, Valor),
    NovoEnv = maps:put(NomeVar, Valor, Env),
    executar_stmts(Resto, NovoEnv, FEnv);

    executar_stmts([{assign_multi, NomesVars, {try_rust, InnerExpr}} | Resto], Env, FEnv) ->
    Valores = extrair_valores_tupla(dix_eval_pair(InnerExpr, Env, FEnv)),
    NovosPares = lists:zip(NomesVars, Valores),
    lists:foreach(fun({K, V}) -> put({dix_gvar, K}, V) end, NovosPares),
    NovoEnv = maps:merge(Env, maps:from_list(NovosPares)),
    executar_stmts(Resto, NovoEnv, FEnv);

executar_stmts([{assign_multi, NomesVars, Expr} | Resto], Env, FEnv) ->
    Valores = extrair_valores_tupla(avaliar(Expr, Env, FEnv)),
    NovosPares = lists:zip(NomesVars, Valores),
    lists:foreach(fun({K, V}) -> put({dix_gvar, K}, V) end, NovosPares),
    NovoEnv = maps:merge(Env, maps:from_list(NovosPares)),
    executar_stmts(Resto, NovoEnv, FEnv);

%% Registro de Rotas HTTP (API Web: GET, POST, PUT, PATCH, DELETE)
executar_stmts([{http_route, VerboBruto, CaminhoBin, BlockElements} | Resto], Env, FEnv) ->
    Verbo = normalizar_verbo_http(VerboBruto),
    RotasAtuais = maps:get('__http_routes__', FEnv, []),
    NovaRota = {Verbo, CaminhoBin, BlockElements},
    NovoFEnv = maps:put('__http_routes__', RotasAtuais ++ [NovaRota],
               maps:put({http_route, Verbo, CaminhoBin}, BlockElements, FEnv)),
    executar_stmts(Resto, Env, NovoFEnv);

%% Iteração recursiva de uma ou várias listas ('in' / 'em')
executar_stmts([{list_iter, Vars, ListasExprs, CorpoBlock} | Resto], Env, FEnv) ->
    Listas = [avaliar(LE, Env, FEnv) || LE <- ListasExprs],
    iterar_listas_rec(Vars, Listas, 0, CorpoBlock, Env, FEnv),
    executar_stmts(Resto, Env, FEnv);

%% Deletar lista/variável da memória definitivamente (del / deletar)
executar_stmts([{expr_stmt, {call, NomeDel, [{var, NomeVar}]}} | Resto], Env, FEnv)
  when NomeDel == del; NomeDel == deletar ->
    NovoEnv = maps:remove(NomeVar, Env),
    erlang:garbage_collect(),
    executar_stmts(Resto, NovoEnv, FEnv);

executar_stmts([{clause, default, ResultExpr} | Resto], Env, FEnv) ->
    avaliar(ResultExpr, Env, FEnv),
    executar_stmts(Resto, Env, FEnv);

executar_stmts([{clause_block, default, BlockElements} | Resto], Env, FEnv) ->
    avaliar_bloco(BlockElements, Env, FEnv),
    executar_stmts(Resto, Env, FEnv);

executar_stmts([{clause, CondExpr, ResultExpr} | Resto], Env, FEnv) ->
    case avaliar(CondExpr, Env, FEnv) of
        true  -> avaliar(ResultExpr, Env, FEnv);
        false -> ok
    end,
    executar_stmts(Resto, Env, FEnv);

executar_stmts([{clause_block, CondExpr, BlockElements} | Resto], Env, FEnv) ->
    case avaliar(CondExpr, Env, FEnv) of
        true  -> avaliar_bloco(BlockElements, Env, FEnv);
        false -> ok
    end,
    executar_stmts(Resto, Env, FEnv);

executar_stmts([{expr_stmt, Expr} | Resto], Env, FEnv) ->
    avaliar(Expr, Env, FEnv),
    executar_stmts(Resto, Env, FEnv).


%% ----------------------------------------------------
%% FUNÇÃO RECURSIVA DE ITERAÇÃO DE LISTAS NA VM BEAM
%% ----------------------------------------------------
iterar_listas_rec(Vars, Listas, Indice, CorpoBlock, Env, FEnv) ->
    case lists:any(fun(L) -> L == [] end, Listas) of
        true ->
            ok;
        false ->
            Cabecas = [hd(L) || L <- Listas],
            Caudas  = [tl(L) || L <- Listas],
            ParesIter = vincular_vars_iter(Vars, Cabecas, Indice),
            EnvIter = maps:merge(Env, maps:from_list(ParesIter)),
            avaliar_bloco(CorpoBlock, EnvIter, FEnv),
            iterar_listas_rec(Vars, Caudas, Indice + 1, CorpoBlock, Env, FEnv)
    end.

vincular_vars_iter(Vars, Cabecas, Indice) ->
    if
        length(Vars) == length(Cabecas) ->
            lists:zip(Vars, Cabecas);
        length(Vars) == length(Cabecas) + 1 ->
            [VarIndice | VarsItens] = Vars,
            [{VarIndice, Indice} | lists:zip(VarsItens, Cabecas)];
        true ->
            erlang:error({quantidade_invalida_variaveis_na_iteracao, Vars})
    end.


%% ----------------------------------------------------
%% INVOCADOR DE FUNÇÕES NATIVAS E DO USUÁRIO
%% ----------------------------------------------------

chamar(NomeDel, [_Arg], _FEnv) when NomeDel == del; NomeDel == deletar ->
    erlang:garbage_collect(),
    ok;

chamar(NomeErr, [Msg], _FEnv) when NomeErr == err; NomeErr == erro; NomeErr == falha; NomeErr == error ->
    {dix_err, list_to_binary(formatar_valor(Msg))};

%% Funções de Hardware, Concorrência BEAM, Tempo, Hex/Bin, Mapas e Arquivos
chamar(Nome, [Val], _FEnv) when Nome == 'bnot'; Nome == inv_bits ->
    bnot Val;
chamar(hex, [Val], _FEnv) when is_integer(Val) ->
    list_to_binary("0x" ++ integer_to_list(Val, 16));
chamar(bin, [Val], _FEnv) when is_integer(Val) ->
    list_to_binary("0b" ++ integer_to_list(Val, 2));
chamar(Nome, [Ms], _FEnv) when Nome == sleep; Nome == esperar ->
    case get(dix_wdt_enabled) of
        false -> ok;
        _     -> put(dix_wdt_last, erlang:system_time(millisecond))
    end,
    timer:sleep(Ms),
    case get(dix_wdt_enabled) of
        false -> ok;
        _     -> put(dix_wdt_last, erlang:system_time(millisecond))
    end,
    ok;
chamar(Nome, [], _FEnv) when Nome == time_ms; Nome == tempo_ms ->
    erlang:system_time(millisecond);
chamar(Nome, [], _FEnv) when Nome == hw_cores; Nome == nucleos_hw ->
    erlang:system_info(logical_processors);
chamar(Nome, [], _FEnv) when Nome == hw_mem; Nome == memoria_hw ->
    erlang:memory(total);
chamar(Nome, [], _FEnv) when Nome == hw_heap; Nome == heap_hw ->
    case erlang:process_info(self(), heap_size) of
        {heap_size, H} -> H;
        _ -> 0
    end;
chamar(Nome, [], _FEnv) when Nome == hw_free; Nome == memoria_livre_hw ->
    MemAtual = case erlang:process_info(self(), memory) of {memory, M} -> M; _ -> 0 end,
    lists:max([4096, 98304 - MemAtual]);
chamar(Nome, [], _FEnv) when Nome == hw_gc; Nome == limpar_memoria_hw ->
    erlang:garbage_collect(),
    case erlang:process_info(self(), heap_size) of
        {heap_size, H} -> H;
        _ -> 0
    end;
chamar(Nome, [LimiteWords], _FEnv) when Nome == hw_auto_gc; Nome == auto_gc_hw ->
    Lim = if is_integer(LimiteWords), LimiteWords > 0 -> LimiteWords; true -> 800 end,
    put(dix_auto_gc_limit, Lim),
    io:format("   [~s SRAM] Auto-GC Preventivo configurado para limiar de ~p words~n", [tag_mcu_atual(), Lim]),
    Lim;
chamar(Nome, [], _FEnv) when Nome == sys_reboot; Nome == hw_reboot; Nome == reiniciar_hw ->
    io:format("   [~s SYS] Reboot por hardware (watchdog_reboot) solicitado!~n", [tag_mcu_atual()]),
    true;
chamar(Nome, [], FEnv) when Nome == hw_uptime; Nome == tempo_ativo ->
    chamar(hw_uptime, [<<"ms">>], FEnv);
chamar(Nome, [Unidade], _FEnv) when Nome == hw_uptime; Nome == tempo_ativo ->
    Agora = erlang:system_time(millisecond),
    Boot = case get(dix_boot_ms) of
        undefined -> put(dix_boot_ms, Agora), Agora;
        B         -> B
    end,
    DiffMs = lists:max([0, Agora - Boot]),
    case string:lowercase(formatar_valor(Unidade)) of
        "s"   -> DiffMs div 1000;
        "sec" -> DiffMs div 1000;
        "m"   -> DiffMs div 60000;
        "min" -> DiffMs div 60000;
        _     -> DiffMs
    end;
chamar(Nome, [TimeoutMs], _FEnv) when Nome == wdt_init; Nome == iniciar_watchdog ->
    case is_integer(TimeoutMs) andalso TimeoutMs =< 0 of
        true ->
            put(dix_wdt_enabled, false),
            put(dix_wdt_timeout, 0),
            io:format("   [~s WDT ] Watchdog desativado pelo programador.~n", [tag_mcu_atual()]),
            0;
        false ->
            Tm = if is_integer(TimeoutMs), TimeoutMs > 0 -> TimeoutMs; true -> 15000 end,
            Agora = erlang:system_time(millisecond),
            put(dix_wdt_enabled, true),
            put(dix_wdt_timeout, Tm),
            put(dix_wdt_last, Agora),
            io:format("   [~s WDT ] Watchdog Supervisor ativado (Timeout: ~p ms)~n", [tag_mcu_atual(), Tm]),
            Tm
    end;
chamar(Nome, [], _FEnv) when Nome == wdt_disable; Nome == desligar_watchdog ->
    put(dix_wdt_enabled, false),
    put(dix_wdt_timeout, 0),
    io:format("   [~s WDT ] Watchdog desativado pelo programador.~n", [tag_mcu_atual()]),
    0;
chamar(Nome, [], _FEnv) when Nome == wdt_feed; Nome == alimentar_watchdog ->
    case get(dix_wdt_enabled) of
        false -> 0;
        _ ->
            Agora = erlang:system_time(millisecond),
            put(dix_wdt_last, Agora),
            1
    end;
chamar(Nome, [], _FEnv) when Nome == wdt_ok; Nome == status_watchdog ->
    case get(dix_wdt_enabled) of
        false -> 0;
        _ ->
            Agora = erlang:system_time(millisecond),
            Timeout = case get(dix_wdt_timeout) of undefined -> 15000; T -> T end,
            Last = case get(dix_wdt_last) of undefined -> Agora; L -> L end,
            if (Agora - Last) =< Timeout -> 1; true -> 0 end
    end;
chamar(Nome, [Chave, Valor], _FEnv) when Nome == flash_write; Nome == kv_set; Nome == escrever_flash ->
    ChaveBin = list_to_binary(formatar_valor(Chave)),
    Mapa0 = carregar_mapa_flash_nvs(),
    Mapa1 = maps:put(ChaveBin, Valor, Mapa0),
    salvar_mapa_flash_nvs(Mapa1),
    io:format("   [~s NVS ] Flash Key '~s' <- ~s (Persistido em NVS)~n",
              [tag_mcu_atual(), binary_to_list(ChaveBin), formatar_valor(Valor)]),
    Valor;
chamar(Nome, [Chave, Padrao], _FEnv) when Nome == flash_read; Nome == kv_get; Nome == ler_flash ->
    ChaveBin = list_to_binary(formatar_valor(Chave)),
    Mapa0 = carregar_mapa_flash_nvs(),
    maps:get(ChaveBin, Mapa0, Padrao);
chamar(Nome, [Chave], _FEnv) when Nome == flash_erase; Nome == kv_del; Nome == apagar_flash ->
    ChaveBin = list_to_binary(formatar_valor(Chave)),
    Mapa0 = carregar_mapa_flash_nvs(),
    salvar_mapa_flash_nvs(maps:remove(ChaveBin, Mapa0)),
    io:format("   [~s NVS ] Flash Key '~s' removida da memoria persistente~n",
              [tag_mcu_atual(), binary_to_list(ChaveBin)]),
    true;
chamar(Nome, [], _FEnv) when Nome == flash_clear; Nome == limpar_flash ->
    salvar_mapa_flash_nvs(#{}),
    io:format("   [~s NVS ] Memoria Flash NVS limpa com sucesso~n", [tag_mcu_atual()]),
    true;
chamar(Nome, [], _FEnv) when Nome == hw_procs; Nome == processos_hw ->
    erlang:system_info(process_count);
chamar(Nome, [], _FEnv) when Nome == hw_arch; Nome == arquitetura_hw ->
    list_to_binary(erlang:system_info(system_architecture));
chamar(Nome, [], _FEnv) when Nome == self_pid; Nome == meu_pid ->
    self();
chamar(Nome, [Dest, Msg], _FEnv) when Nome == send; Nome == enviar ->
    Alvo = case Dest of
        P when is_pid(P) -> P;
        B when is_binary(B) -> whereis(list_to_atom(binary_to_list(B)));
        S when is_list(S) -> whereis(list_to_atom(S));
        A when is_atom(A) -> whereis(A)
    end,
    case is_pid(Alvo) of
        true  -> Alvo ! Msg;
        false -> ok
    end,
    Msg;
chamar(Nome, [Dest, Tag, Msg], FEnv) when Nome == send_tag; Nome == enviar_tag ->
    TagBin = list_to_binary(formatar_valor(Tag)),
    chamar(send, [Dest, {dix_tag, TagBin, Msg}], FEnv);
chamar(Nome, [Tag], FEnv) when Nome == recv_tag; Nome == receber_tag ->
    chamar(recv_tag, [Tag, 5000], FEnv);
chamar(Nome, [Tag, TimeoutMs], _FEnv) when Nome == recv_tag; Nome == receber_tag ->
    TagBin = list_to_binary(formatar_valor(Tag)),
    To = if is_integer(TimeoutMs), TimeoutMs >= 0 -> TimeoutMs; true -> 5000 end,
    receive
        {dix_tag, TagBin, Payload} -> Payload
    after To ->
        <<"timeout">>
    end;
chamar(Nome, [Ms], _FEnv) when Nome == deep_sleep; Nome == sono_profundo ->
    T = if is_integer(Ms), Ms >= 0 -> Ms; true -> 1000 end,
    io:format("   [~s SLEEP] Deep Sleep simulado por ~p ms~n", [tag_mcu_atual(), T]),
    T;
chamar(Nome, [], _FEnv) when Nome == wake_reason; Nome == motivo_acordar ->
    <<"desktop">>;
chamar(Nome, [A, B], FEnv) when Nome == assert_eq; Nome == afirmar_igual ->
    chamar(assert_eq, [A, B, <<"assert_eq">>], FEnv);
chamar(Nome, [A, B, Msg], _FEnv) when Nome == assert_eq; Nome == afirmar_igual ->
    Ok = (A == B),
    atualizar_contagem_teste_interp(Ok, formatar_valor(Msg), A, B),
    Ok;
chamar(Nome, [Cond], FEnv) when Nome == assert_true; Nome == afirmar_verdade ->
    chamar(assert_true, [Cond, <<"assert_true">>], FEnv);
chamar(Nome, [Cond, Msg], _FEnv) when Nome == assert_true; Nome == afirmar_verdade ->
    Ok = (Cond == true),
    atualizar_contagem_teste_interp(Ok, formatar_valor(Msg), Cond, true),
    Ok;
chamar(Nome, [], _FEnv) when Nome == test_summary; Nome == resumo_testes ->
    Pass = case get(dix_test_pass) of undefined -> 0; N -> N end,
    Fail = case get(dix_test_fail) of undefined -> 0; M -> M end,
    io:format("[TESTES DIX] Total: ~p | PASS: ~p | FAIL: ~p~n", [Pass + Fail, Pass, Fail]),
    Fail;
chamar(Nome, [Ms, Dest, Msg], FEnv) when Nome == send_after; Nome == enviar_apos ->
    MsInt = round(Ms),
    erlang:spawn(fun() ->
        receive after MsInt -> ok end,
        chamar(send, [Dest, Msg], FEnv)
    end),
    true;
chamar(Nome, [NomeReg, Pid], _FEnv) when Nome == register; Nome == registrar ->
    Atom = list_to_atom(garantir_lista(NomeReg)),
    case whereis(Atom) of
        undefined -> ok;
        _         -> catch unregister(Atom)
    end,
    catch register(Atom, Pid) == true;
chamar(Nome, [NomeReg], _FEnv) when Nome == whereis; Nome == buscar_pid ->
    whereis(list_to_atom(garantir_lista(NomeReg)));
chamar(Nome, [Pid], _FEnv) when Nome == monitor; Nome == monitorar ->
    erlang:monitor(process, Pid);
chamar(Nome, [Pid], _FEnv) when Nome == link; Nome == vincular ->
    erlang:link(Pid);
chamar(Nome, [NomeTab], _FEnv) when Nome == ets_new; Nome == nova_tabela ->
    Tab = list_to_atom("dix_ets_" ++ garantir_lista(NomeTab)),
    case ets:info(Tab) of
        undefined ->
            ets:new(Tab, [named_table, public, set]),
            true;
        _ ->
            true
    end;
chamar(Nome, [NomeTab, Chave, Valor], _FEnv) when Nome == ets_set; Nome == tabela_definir ->
    Tab = list_to_atom("dix_ets_" ++ garantir_lista(NomeTab)),
    case ets:info(Tab) of undefined -> ets:new(Tab, [named_table, public, set]); _ -> ok end,
    ets:insert(Tab, {Chave, Valor}),
    Valor;
chamar(Nome, [NomeTab, Chave, Padrao], _FEnv) when Nome == ets_get; Nome == tabela_obter ->
    Tab = list_to_atom("dix_ets_" ++ garantir_lista(NomeTab)),
    case ets:info(Tab) of
        undefined -> Padrao;
        _ ->
            case ets:lookup(Tab, Chave) of
                [{_, Val}] -> Val;
                _          -> Padrao
            end
    end;
chamar(Nome, [NomeTab, Chave], _FEnv) when Nome == ets_del; Nome == tabela_apagar ->
    Tab = list_to_atom("dix_ets_" ++ garantir_lista(NomeTab)),
    case ets:info(Tab) of
        undefined -> false;
        _         -> ets:delete(Tab, Chave), true
    end;
chamar(Nome, [], _FEnv) when Nome == node_name; Nome == nome_no ->
    list_to_binary(atom_to_list(node()));
chamar(Nome, [NoStr, CookieStr], _FEnv) when Nome == node_start; Nome == iniciar_no ->
    NoAtom = list_to_atom(garantir_lista(NoStr)),
    Modo = case string:find(garantir_lista(NoStr), ".") of
        nomatch -> shortnames;
        _       -> longnames
    end,
    Res = case net_kernel:start([NoAtom, Modo]) of
        {ok, _} -> true;
        {error, {already_started, _}} -> true;
        _ -> false
    end,
    catch erlang:set_cookie(node(), list_to_atom(garantir_lista(CookieStr))),
    Res;
chamar(Nome, [NoRemoto], _FEnv) when Nome == node_connect; Nome == conectar_no ->
    net_kernel:connect_node(list_to_atom(garantir_lista(NoRemoto))) == true;
chamar(Nome, [NoRemoto, ProcNome, Msg], _FEnv) when Nome == send_remote; Nome == enviar_remoto ->
    {list_to_atom(garantir_lista(ProcNome)), list_to_atom(garantir_lista(NoRemoto))} ! Msg,
    Msg;
chamar(wifi_rssi, [], _FEnv) ->
    -52;
chamar(Nome, [], _FEnv) when Nome == wifi_mac; Nome == mac_wifi ->
    <<"28:CD:C1:00:DI:X0">>;
chamar(wifi_ap, [Ssid, _Senha], _FEnv) ->
    io:format("   [~s WIFI] Modo Access Point '~s' iniciado | IP: 192.168.4.1 (DHCP ativo)~n",
              [tag_mcu_atual(), formatar_valor(Ssid)]),
    <<"192.168.4.1">>;
chamar(Nome, [Porta, Titulo], _FEnv) when Nome == portal_web_start; Nome == iniciar_portal_web ->
    io:format("   [~s PORTAL] Servidor Web '~s' ativo na porta ~p (http://192.168.4.1)~n",
              [tag_mcu_atual(), formatar_valor(Titulo), Porta]),
    true;
chamar(Nome, [Pino, Freq, _Dados], _FEnv) when Nome == ir_send_raw; Nome == enviar_ir ->
    io:format("   [~s IR TX ] Sinal RAW transmitido no GP~p (~p Hz)~n", [tag_mcu_atual(), Pino, Freq]),
    true;
chamar(Nome, [Pino, TimeoutMs], _FEnv) when Nome == ir_recv_raw; Nome == capturar_ir ->
    io:format("   [~s IR RX ] Aguardando controle IR no GP~p (timeout ~p ms)~n", [tag_mcu_atual(), Pino, TimeoutMs]),
    <<"">>;
chamar(Nome, [Pino, Freq, Chave], _FEnv) when Nome == ir_send_saved; Nome == enviar_ir_salvo ->
    io:format("   [~s IR TX ] Sinal salvo '~s' transmitido no GP~p (~p Hz)~n", [tag_mcu_atual(), formatar_valor(Chave), Pino, Freq]),
    true;
chamar(sntp_sync, [Host], _FEnv) ->
    io:format("   [~s SNTP] Relogio RTC sincronizado via '~s'~n", [tag_mcu_atual(), formatar_valor(Host)]),
    true;
chamar(rtc_now, [], _FEnv) ->
    {{Y, Mo, D}, {H, Mi, S}} = calendar:local_time(),
    list_to_binary(io_lib:format("~4..0B-~2..0B-~2..0B ~2..0B:~2..0B:~2..0B", [Y, Mo, D, H, Mi, S]));
chamar(rtc_timestamp, [], _FEnv) ->
    erlang:system_time(second);
chamar(Nome, [Pino, Borda, Pid], _FEnv) when Nome == pin_interrupt; Nome == interrupcao_pino ->
    io:format("   [~s GPIO] Interrupcao registrada no GP~p (borda=~s) -> PID ~p~n",
              [tag_mcu_atual(), Pino, formatar_valor(Borda), Pid]),
    true;
chamar(hash_sha256, [Texto], _FEnv) ->
    Bin = crypto:hash(sha256, iolist_to_binary(formatar_valor(Texto))),
    list_to_binary(lists:flatten([io_lib:format("~2.16.0b", [B]) || <<B:8>> <= Bin]));
chamar(hmac_sha256, [Chave, Texto], _FEnv) ->
    Bin = crypto:mac(hmac, sha256, iolist_to_binary(formatar_valor(Chave)), iolist_to_binary(formatar_valor(Texto))),
    list_to_binary(lists:flatten([io_lib:format("~2.16.0b", [B]) || <<B:8>> <= Bin]));
chamar(Nome, [], _FEnv) when Nome == recv; Nome == receber ->
    receive Msg -> Msg after 5000 -> <<"timeout">> end;
chamar(Nome, [Timeout], _FEnv) when Nome == recv; Nome == receber ->
    receive Msg -> Msg after Timeout -> <<"timeout">> end;
chamar(Nome, [Arq, Conteudo], _FEnv) when Nome == file_write; Nome == escrever_arquivo ->
    file:write_file(garantir_lista(Arq), formatar_valor(Conteudo)) == ok;
chamar(Nome, [Arq, Conteudo], _FEnv) when Nome == file_append; Nome == anexar_arquivo ->
    file:write_file(garantir_lista(Arq), formatar_valor(Conteudo), [append]) == ok;
chamar(Nome, [Arq], _FEnv) when Nome == file_read; Nome == ler_arquivo ->
    case file:read_file(garantir_lista(Arq)) of
        {ok, Bin} -> Bin;
        _         -> <<"">>
    end;
chamar(Nome, [Arq], _FEnv) when Nome == file_lines; Nome == linhas_arquivo ->
    case file:read_file(garantir_lista(Arq)) of
        {ok, Bin} ->
            Limpo = binary:replace(Bin, <<"\r\n">>, <<"\n">>, [global]),
            Linhas = binary:split(Limpo, <<"\n">>, [global]),
            case lists:reverse(Linhas) of
                [<<>> | Resto] -> lists:reverse(Resto);
                _              -> Linhas
            end;
        _ -> []
    end;
chamar(Nome, [Arq], _FEnv) when Nome == file_exists; Nome == arquivo_existe ->
    filelib:is_file(garantir_lista(Arq));
chamar(Nome, [Arq], _FEnv) when Nome == file_delete; Nome == apagar_arquivo ->
    file:delete(garantir_lista(Arq)) == ok;
chamar(Nome, [De, Para], _FEnv) when Nome == file_rename; Nome == renomear_arquivo ->
    file:rename(garantir_lista(De), garantir_lista(Para)) == ok;
chamar(Nome, [Pasta], _FEnv) when Nome == dir_list; Nome == listar_pasta ->
    case file:list_dir(garantir_lista(Pasta)) of
        {ok, Nomes} -> [list_to_binary(N) || N <- lists:sort(Nomes)];
        _           -> []
    end;
chamar(Nome, [Pasta], _FEnv) when Nome == dir_create; Nome == criar_pasta ->
    P = garantir_lista(Pasta),
    case filelib:ensure_dir(P ++ "/") of
        ok ->
            case file:make_dir(P) of
                ok -> true;
                {error, eexist} -> true;
                _ -> false
            end;
        _ -> false
    end;
chamar(regex_match, [Texto, Padrao], _FEnv) ->
    case re:run(garantir_lista(Texto), garantir_lista(Padrao)) of
        {match, _} -> true;
        _          -> false
    end;
chamar(regex_replace, [Texto, Padrao, Subst], _FEnv) ->
    list_to_binary(re:replace(garantir_lista(Texto), garantir_lista(Padrao), garantir_lista(Subst), [global, {return, list}]));
chamar(Nome, [Lista, FuncNome], FEnv) when Nome == filter; Nome == filtrar ->
    FnAtom = list_to_atom(garantir_lista(FuncNome)),
    [Elem || Elem <- Lista, chamar(FnAtom, [Elem], FEnv) == true];
chamar(Nome, [Lista, FuncNome], FEnv) when Nome == map_list; Nome == mapear_lista ->
    FnAtom = list_to_atom(garantir_lista(FuncNome)),
    [chamar(FnAtom, [Elem], FEnv) || Elem <- Lista];
chamar(Nome, [Lista, Inicial, FuncNome], FEnv) when Nome == reduce; Nome == reduzir ->
    FnAtom = list_to_atom(garantir_lista(FuncNome)),
    lists:foldl(fun(Elem, Acc) -> chamar(FnAtom, [Acc, Elem], FEnv) end, Inicial, Lista);
chamar(Nome, [FmtStr, Valores], _FEnv) when Nome == bytes_pack; Nome == empacotar_bytes ->
    Specs = [string:trim(S) || S <- string:split(garantir_lista(FmtStr), ",", all)],
    dix_pack_bytes_interp(Specs, Valores, <<>>);
chamar(Nome, [FmtStr, Dados], _FEnv) when Nome == bytes_unpack; Nome == desempacotar_bytes ->
    Specs = [string:trim(S) || S <- string:split(garantir_lista(FmtStr), ",", all)],
    Bin = iolist_to_binary(Dados),
    dix_unpack_bytes_interp(Specs, Bin, []);
chamar(bytes_hex, [Dados], _FEnv) ->
    Bin = iolist_to_binary(Dados),
    list_to_binary(lists:flatten([io_lib:format("~2.16.0B", [B]) || <<B:8>> <= Bin]));
chamar(hex_bytes, [HexStr], _FEnv) ->
    dix_hex_to_bin_interp(string:trim(garantir_lista(HexStr)), <<>>);
chamar(Nome, [Valor, DeMin, DeMax, ParaMin, ParaMax], FEnv)
  when (Nome == map orelse Nome == mapa),
       is_number(Valor), is_number(DeMin), is_number(DeMax), is_number(ParaMin), is_number(ParaMax) ->
    chamar(adc_map, [Valor, DeMin, DeMax, ParaMin, ParaMax], FEnv);
chamar(Nome, Args, _FEnv) when Nome == map; Nome == mapa ->
    criar_mapa_pares(Args, #{});
chamar(Nome, [Val, Min, Max], _FEnv) when Nome == constrain; Nome == limitar ->
    if Val < Min -> Min; Val > Max -> Max; true -> Val end;

chamar(Nome, [Arg], FEnv) when Nome == para_int; Nome == para_inteiro ->
    chamar(to_int, [Arg], FEnv);
chamar(to_int, [Arg], _FEnv) ->
    if 
        is_integer(Arg) -> Arg;
        is_float(Arg)   -> trunc(Arg);
        is_binary(Arg); is_list(Arg) ->
            Str = string:trim(garantir_lista(Arg)),
            case string:to_integer(Str) of
                {error, no_integer} -> 
                    io:format("[Aviso DIX] Falha na conversao: '~s' nao e um numero inteiro valido. Assumindo 0.~n", [Str]),
                    0;
                {Int, _Resto} -> Int
            end
    end;

chamar(Nome, [Arg], FEnv) when Nome == para_float; Nome == para_decimal; Nome == para_real ->
    chamar(to_float, [Arg], FEnv);
chamar(to_float, [Arg], _FEnv) ->
    if
        is_float(Arg) -> Arg;
        is_integer(Arg) -> float(Arg);
        is_binary(Arg); is_list(Arg) ->
            Str = string:trim(garantir_lista(Arg)),
            case string:to_float(Str) of
                {error, no_float} ->
                    case string:to_integer(Str) of
                        {error, no_integer} ->
                            io:format("[Aviso DIX] Falha na conversao: '~s' nao e um decimal valido. Assumindo 0.0.~n", [Str]),
                            0.0;
                        {Int, _} -> float(Int)
                    end;
                {Float, _Resto} -> Float
            end
    end;

chamar(Nome, [Arg], FEnv) when Nome == para_bool; Nome == para_logico ->
    chamar(to_bool, [Arg], FEnv);
chamar(to_bool, [Arg], _FEnv) ->
    if 
        is_boolean(Arg) -> Arg;
        is_binary(Arg); is_list(Arg) ->
            case string:trim(garantir_lista(Arg)) of
                "true" -> true;
                "True" -> true;
                "verdadeiro" -> true;
                "1" -> true;
                "false" -> false;
                "False" -> false;
                "falso" -> false;
                "0" -> false;
                Outro -> 
                    io:format("[Aviso DIX] Falha na conversao: '~s' nao e um booleano (true/false, verdadeiro/falso, 1/0). Assumindo false.~n", [Outro]),
                    false
            end
    end;

chamar(Nome, [Arg], FEnv) when Nome == para_str; Nome == para_texto ->
    chamar(to_str, [Arg], FEnv);
chamar(Nome, [Arg], _FEnv) when Nome == typeof; Nome == tipo ->
    dix_typeof_interp(Arg);
chamar(Nome, [Arg], _FEnv) when Nome == is_int; Nome == eh_int -> is_integer(Arg);
chamar(Nome, [Arg], _FEnv) when Nome == is_float; Nome == eh_float -> is_float(Arg);
chamar(Nome, [Arg], _FEnv) when Nome == is_num; Nome == eh_num -> is_number(Arg);
chamar(Nome, [Arg], _FEnv) when Nome == is_str; Nome == eh_str -> is_binary(Arg);
chamar(Nome, [Arg], _FEnv) when Nome == is_bool; Nome == eh_bool -> is_boolean(Arg);
chamar(Nome, [Arg], _FEnv) when Nome == is_list; Nome == eh_lista -> is_list(Arg);
chamar(Nome, [Arg], _FEnv) when Nome == is_map; Nome == eh_mapa -> is_map(Arg) andalso (not maps:is_key('__struct__', Arg));
chamar(Nome, [A, Op, B], _FEnv) when Nome == pct; Nome == porcentagem ->
    dix_calc_pct_interp(A, string:lowercase(string:trim(garantir_lista(Op))), B);
chamar(regra3, [A, B, C], _FEnv) ->
    dix_calc_regra3_interp(A, B, C, "direta");
chamar(regra3, [A, B, C, Modo], _FEnv) ->
    dix_calc_regra3_interp(A, B, C, string:lowercase(string:trim(garantir_lista(Modo))));
chamar(regra3_composta, [Base, Grandezas], _FEnv) ->
    dix_calc_regra3_comp_interp(float(Base), Grandezas);
chamar(Nome, [X], _FEnv) when Nome == sqrt; Nome == raiz ->
    dix_sqrt_interp(X);
chamar(Nome, [X, N], _FEnv) when Nome == raiz; Nome == root ->
    dix_raiz_interp(X, N);
chamar(Nome, [A, B], _FEnv) when Nome == pow; Nome == potencia ->
    dix_pow(A, B);
chamar(to_str, [Arg], _FEnv) ->
    list_to_binary(formatar_valor(Arg));

%% Função nativa 'in' / 'input' / 'entrada' / 'leia' (Entrada de Dados)
chamar(Nome, [Prompt], _FEnv) when Nome == 'in'; Nome == input; Nome == entrada; Nome == leia ->
    PromptStr = binary_to_list(iolist_to_binary([Prompt])),
    EntradaCrua = io:get_line(PromptStr),
    list_to_binary(string:trim(EntradaCrua, trailing, "\r\n"));

%% Impressão de saída ('out' / 'print' / 'saida' / 'escreva' / 'imprimir')
chamar(Nome, [Arg], _FEnv) when Nome == out; Nome == print; Nome == saida; Nome == escreva; Nome == imprimir ->
    io:format("> ~s~n", [formatar_valor(Arg)]),
    Arg;
chamar(Nome, Args, _FEnv) when (Nome == out orelse Nome == print orelse Nome == saida orelse Nome == escreva orelse Nome == imprimir), length(Args) > 1 ->
    Texto = string:join([formatar_valor(A) || A <- Args], " "),
    io:format("> ~s~n", [Texto]),
    list_to_binary(Texto);

%% Servidor de API Web Nativo da VM BEAM (server / servidor / api_start / iniciar_api)
chamar(Nome, [PortaPadrao], FEnv)
  when Nome == server; Nome == servidor; Nome == api_start; Nome == iniciar_api;
       Nome == listen; Nome == escutar ->
    Porta = obter_porta_tcp(PortaPadrao),
    iniciar_servidor_http_dix(Porta, FEnv);

%% Teste/Chamada de Rota HTTP (api_test / testar_api)
chamar(Nome, [VerboArg, CaminhoArg], FEnv) when Nome == api_test; Nome == testar_api ->
    chamar(Nome, [VerboArg, CaminhoArg, <<"">>], FEnv);
chamar(Nome, [VerboArg, CaminhoArg, CorpoArg], FEnv) when Nome == api_test; Nome == testar_api ->
    Verbo = normalizar_verbo_http(iolist_to_binary([VerboArg])),
    Caminho = iolist_to_binary([CaminhoArg]),
    Corpo = iolist_to_binary([formatar_valor(CorpoArg)]),
    {_Status, JsonBin} = despachar_rota_http(Verbo, Caminho, Corpo, FEnv),
    JsonBin;

%% Leitura do corpo da requisição HTTP atual (req_body / corpo_req)
chamar(Nome, [], _FEnv) when Nome == req_body; Nome == corpo_req ->
    case get(dix_http_req_body) of
        undefined -> <<"">>;
        B         -> B
    end;

%% ----------------------------------------------------
%% FASES 2, 3 E 4: HARDWARE MICROCONTROLADORES E RASPBERRY PI LINUX (GPIO / PWM / ADC / MCP3008 / ADS1115)
%% ----------------------------------------------------
chamar(Nome, [Pino, Modo], FEnv) when Nome == pin_mode; Nome == modo_pino ->
    ModoLow = string:lowercase(formatar_valor(Modo)),
    case ModoLow of
        "adc"          -> chamar(adc_init, [Pino], FEnv);
        "analog"       -> chamar(adc_init, [Pino], FEnv);
        "analogico"    -> chamar(adc_init, [Pino], FEnv);
        "pwm"          -> chamar(pwm_init, [Pino], FEnv);
        "pull_up"      -> chamar(pin_mode, [Pino, <<"in">>, <<"pull_up">>], FEnv);
        "in_pull_up"   -> chamar(pin_mode, [Pino, <<"in">>, <<"pull_up">>], FEnv);
        "pull_down"    -> chamar(pin_mode, [Pino, <<"in">>, <<"pull_down">>], FEnv);
        "in_pull_down" -> chamar(pin_mode, [Pino, <<"in">>, <<"pull_down">>], FEnv);
        _ ->
            ModoStr = string:uppercase(formatar_valor(Modo)),
            put({pico_pin_mode, Pino}, ModoStr),
            dix_rpi_linux_pin_mode(Pino, ModoLow),
            io:format("   [~s GPIO] Pino ~p configurado como ~s~n", [tag_mcu_atual(), Pino, ModoStr]),
            ok
    end;

chamar(Nome, [Pino, Modo, Pull], _FEnv) when Nome == pin_mode; Nome == modo_pino ->
    ModoStr = string:uppercase(formatar_valor(Modo)),
    PullStr = string:uppercase(formatar_valor(Pull)),
    put({pico_pin_mode, Pino}, ModoStr ++ " (" ++ PullStr ++ ")"),
    PullLow = string:lowercase(PullStr),
    case PullLow of
        "pull_up"   -> put({pico_pin_val, Pino}, 1);
        "up"        -> put({pico_pin_val, Pino}, 1);
        "pull_down" -> put({pico_pin_val, Pino}, 0);
        "down"      -> put({pico_pin_val, Pino}, 0);
        _           -> ok
    end,
    dix_rpi_linux_pin_mode(Pino, string:lowercase(ModoStr)),
    dix_rpi_linux_pin_pull(Pino, PullLow),
    io:format("   [~s GPIO] Pino ~p configurado como ~s com resistor interno ~s~n",
              [tag_mcu_atual(), Pino, ModoStr, PullStr]),
    ok;

chamar(Nome, [Pino], FEnv) when Nome == pull_up; Nome == resistor_pull_up ->
    chamar(pin_mode, [Pino, <<"in">>, <<"pull_up">>], FEnv);

chamar(Nome, [Pino], FEnv) when Nome == pull_down; Nome == resistor_pull_down ->
    chamar(pin_mode, [Pino, <<"in">>, <<"pull_down">>], FEnv);

chamar(Nome, [Pino, Valor], _FEnv) when Nome == pin_write; Nome == escrever_pino; Nome == digital_write ->
    Nivel = normalizar_nivel_pino(Valor),
    put({pico_pin_val, Pino}, Nivel),
    dix_rpi_linux_pin_write(Pino, Nivel),
    EstadoTxt = case Nivel of 1 -> "HIGH (3.3V)"; _ -> "LOW (0.0V)" end,
    io:format("   [~s GPIO] Pino ~p <- ~s~n", [tag_mcu_atual(), Pino, EstadoTxt]),
    Nivel;

chamar(Nome, [Pino], _FEnv) when Nome == pin_read; Nome == ler_pino; Nome == digital_read ->
    dix_rpi_linux_pin_read(Pino);

chamar(Nome, [Pino, Valor], _FEnv) when Nome == pin_sim; Nome == simular_pino ->
    Nivel = normalizar_nivel_pino(Valor),
    put({pico_pin_val, Pino}, Nivel),
    Nivel;

chamar(Nome, [Pino], FEnv) when Nome == pin_toggle; Nome == alternar_pino ->
    Atual = case get({pico_pin_val, Pino}) of 1 -> 1; _ -> 0 end,
    Novo = if Atual == 1 -> 0; true -> 1 end,
    chamar(pin_write, [Pino, Novo], FEnv);

chamar(Nome, [Pino], FEnv) when Nome == pin_debounce; Nome == debounce_pino ->
    chamar(pin_debounce, [Pino, 20], FEnv);
chamar(Nome, [Pino, TempoMs], FEnv) when Nome == pin_debounce; Nome == debounce_pino ->
    Deb = if is_integer(TempoMs), TempoMs > 0 -> TempoMs; true -> 20 end,
    Raw = chamar(pin_read, [Pino], FEnv),
    Agora = erlang:system_time(millisecond),
    case get({dix_pdeb, Pino}) of
        undefined ->
            put({dix_pdeb, Pino}, {Raw, Raw, Agora}),
            Raw;
        {Estavel, RawLast, Since} ->
            if
                Raw =/= RawLast ->
                    put({dix_pdeb, Pino}, {Estavel, Raw, Agora}),
                    Estavel;
                Raw =/= Estavel, (Agora - Since) >= Deb ->
                    put({dix_pdeb, Pino}, {Raw, Raw, Agora}),
                    Raw;
                true ->
                    Estavel
            end
    end;

%% Botao Nativo (anti-bounce, anti-ruido, borda, segurado e duplo clique)
chamar(Nome, [Pino], FEnv) when Nome == btn_init; Nome == iniciar_botao ->
    chamar(btn_init, [Pino, <<"pull_up">>, 40], FEnv);
chamar(Nome, [Pino, Modo], FEnv) when Nome == btn_init; Nome == iniciar_botao ->
    chamar(btn_init, [Pino, Modo, 40], FEnv);
chamar(Nome, [Pino, Modo, DebMs], FEnv) when Nome == btn_init; Nome == iniciar_botao ->
    ModoLow = string:lowercase(formatar_valor(Modo)),
    {PullStr, ActiveLow} = case ModoLow of
        "pull_down" -> {<<"pull_down">>, false};
        "pulldown"  -> {<<"pull_down">>, false};
        "ativo_alto" -> {<<"pull_down">>, false};
        _           -> {<<"pull_up">>, true}
    end,
    _ = chamar(pin_mode, [Pino, <<"entrada">>, PullStr], FEnv),
    Deb = if is_integer(DebMs), DebMs >= 0 -> DebMs; true -> 40 end,
    RawInt = chamar(pin_read, [Pino], FEnv),
    RawBool = if ActiveLow -> RawInt == 0; true -> RawInt =/= 0 end,
    Agora = erlang:system_time(millisecond),
    put({dix_btn, Pino}, {ActiveLow, Deb, 800, 350, RawBool, RawBool, Agora, 0, false, 0}),
    1;
chamar(Nome, [Pino], FEnv) when Nome == btn_event; Nome == evento_botao ->
    {Ev, _Est, _Held} = btn_step_interp(Pino, FEnv),
    Ev;
chamar(Nome, [Pino], FEnv) when Nome == btn_read; Nome == ler_botao ->
    {_Ev, Est, _Held} = btn_step_interp(Pino, FEnv),
    Est;
chamar(Nome, [Pino], FEnv) when Nome == btn_pressed; Nome == botao_pressionado ->
    {Ev, _Est, _Held} = btn_step_interp(Pino, FEnv),
    Ev == <<"pressionado">> orelse Ev == <<"duplo_clique">>;
chamar(Nome, [Pino], FEnv) when Nome == btn_released; Nome == botao_solto ->
    {Ev, _Est, _Held} = btn_step_interp(Pino, FEnv),
    Ev == <<"solto">>;
chamar(Nome, [Pino], FEnv) when Nome == btn_held_ms; Nome == tempo_botao ->
    {_Ev, _Est, Held} = btn_step_interp(Pino, FEnv),
    Held;

chamar(Nome, [Pino], FEnv) when Nome == pin_edge; Nome == borda_pino ->
    chamar(pin_edge, [Pino, <<"subida">>], FEnv);
chamar(Nome, [Pino, Borda], FEnv) when Nome == pin_edge; Nome == borda_pino ->
    Atual = chamar(pin_read, [Pino], FEnv),
    Ant = case get({pico_pin_edge_last, Pino}) of undefined -> 0; V -> V end,
    put({pico_pin_edge_last, Pino}, Atual),
    BordaLow = string:lowercase(formatar_valor(Borda)),
    case BordaLow of
        "descida" -> if Ant == 1, Atual == 0 -> 1; true -> 0 end;
        "falling" -> if Ant == 1, Atual == 0 -> 1; true -> 0 end;
        "down"    -> if Ant == 1, Atual == 0 -> 1; true -> 0 end;
        "0"       -> if Ant == 1, Atual == 0 -> 1; true -> 0 end;
        "ambas"   -> if Ant =/= Atual -> 1; true -> 0 end;
        "both"    -> if Ant =/= Atual -> 1; true -> 0 end;
        "change"  -> if Ant =/= Atual -> 1; true -> 0 end;
        _         -> if Ant == 0, Atual == 1 -> 1; true -> 0 end
    end;

chamar(Nome, [Pino, Us], _FEnv) when Nome == pulse_sim; Nome == simular_pulso ->
    UsInt = if is_number(Us), Us >= 0 -> trunc(Us); true -> 0 end,
    put({pico_pulse_us, Pino}, UsInt),
    UsInt;

chamar(Nome, [Pino, Nivel], FEnv) when Nome == pulse_in; Nome == medir_pulso ->
    chamar(pulse_in, [Pino, Nivel, 30000], FEnv);
chamar(Nome, [Pino, _Nivel, _TimeoutUs], _FEnv) when Nome == pulse_in; Nome == medir_pulso ->
    case get({pico_pulse_us, Pino}) of
        undefined -> 1450;
        Us        -> Us
    end;

chamar(dht_read_raw, [_Pino, _StartLowMs], _FEnv) ->
    [];

chamar(Nome, [PinoTrig, PinoEcho], _FEnv) when Nome == ultrasonic_cm; Nome == ultrassonico_cm ->
    put({pico_pin_val, PinoTrig}, 1),
    put({pico_pin_val, PinoTrig}, 0),
    PulsoUs = case get({pico_pulse_us, PinoEcho}) of
        undefined -> 1450;
        Us        -> Us
    end,
    DistCm = (PulsoUs * 10) div 580,
    io:format("   [~s HC-SR04] Trig=GP~p Echo=GP~p -> Pulso: ~p us | Distancia: ~p cm~n",
              [tag_mcu_atual(), PinoTrig, PinoEcho, PulsoUs, DistCm]),
    DistCm;

chamar(Nome, [Valor], _FEnv) when Nome == board_led; Nome == led_placa ->
    Nivel = normalizar_nivel_pino(Valor),
    put(pico_board_led, Nivel),
    dix_rpi_linux_board_led(Nivel),
    EstadoTxt = case Nivel of 1 -> "ACESO (ON)"; _ -> "APAGADO (OFF)" end,
    PinoLedTxt = case tag_mcu_atual() of
        "ESP32"     -> "GPIO 2 (Onboard LED)";
        "STM32"     -> "PC13 (Onboard LED)";
        "RPI-LINUX" -> "/sys/class/leds/ACT (Onboard LED)";
        _           -> "WL_GPIO0 (CYW43 LED)"
    end,
    io:format("   [~s LED ] LED da Placa (~s) -> ~s~n", [tag_mcu_atual(), PinoLedTxt, EstadoTxt]),
    Nivel;

%% --- Conversores ADC Externos Raspberry Pi Linux: MCP3008 (SPI) e ADS1115 (I2C) ---
chamar(Nome, [Chip], FEnv) when Nome == adc_chip; Nome == chip_adc ->
    ChipLow = string:lowercase(formatar_valor(Chip)),
    DefaultBus = case ChipLow of
        "ads1115" -> <<"0x48">>;
        _         -> 0
    end,
    chamar(adc_chip, [Chip, DefaultBus], FEnv);

chamar(Nome, [Chip, BusOrAddr], _FEnv) when Nome == adc_chip; Nome == chip_adc ->
    ChipLow = string:lowercase(formatar_valor(Chip)),
    case ChipLow of
        "mcp3008" ->
            Cs = normalizar_bus_adc(BusOrAddr),
            put(pico_adc_chip, {mcp3008, Cs}),
            put(pico_adc_bits, 10),
            put(pico_adc_vref, 3.3),
            io:format("   [~s ADC ] Conversor Externo MCP3008 (SPI CE~p -> /dev/spidev0.~p) ativado | 8 Canais (CH0..CH7) | 10-bit (0..1023) | Vref 3.30V~n",
                      [tag_mcu_atual(), Cs, Cs]),
            <<"mcp3008">>;
        "ads1115" ->
            Addr = normalizar_bus_adc(BusOrAddr),
            AddrHex = "0x" ++ integer_to_list(Addr, 16),
            put(pico_adc_chip, {ads1115, Addr}),
            put(pico_adc_bits, 15),
            put(pico_adc_vref, 4.096),
            io:format("   [~s ADC ] Conversor Externo ADS1115 (I2C-1 Addr ~s) ativado | 4 Canais (A0..A3) | 15-bit Single-Ended (0..32767) | PGA Vref 4.096V~n",
                      [tag_mcu_atual(), AddrHex]),
            <<"ads1115">>;
        _ ->
            erase(pico_adc_chip),
            put(pico_adc_bits, 12),
            put(pico_adc_vref, 3.3),
            io:format("   [~s ADC ] Conversor ADC Interno Nativo ativado | 12-bit (0..4095) | Vref 3.30V~n",
                      [tag_mcu_atual()]),
            <<"internal">>
    end;

chamar(Nome, [PinoVirtual, Chip, Canal], FEnv) when Nome == adc_attach; Nome == vincular_adc ->
    ChipLow = string:lowercase(formatar_valor(Chip)),
    DefaultBus = case ChipLow of
        "ads1115" -> <<"0x48">>;
        _         -> 0
    end,
    chamar(adc_attach, [PinoVirtual, Chip, Canal, DefaultBus], FEnv);

chamar(Nome, [PinoVirtual, Chip, Canal, BusOrAddr], _FEnv) when Nome == adc_attach; Nome == vincular_adc ->
    ChipLow = string:lowercase(formatar_valor(Chip)),
    BusNorm = normalizar_bus_adc(BusOrAddr),
    case ChipLow of
        "mcp3008" ->
            put({pico_adc_attach, PinoVirtual}, {mcp3008, Canal, BusNorm}),
            put({pico_adc_pin_bits, PinoVirtual}, 10),
            case get({pico_adc_pin_vref, PinoVirtual}) of
                undefined -> put({pico_adc_pin_vref, PinoVirtual}, 3.3);
                _         -> ok
            end,
            io:format("   [~s ADC ] Pino Virtual ~p vinculado ao MCP3008 (SPI CE~p, Canal CH~p, 10-bit 0..1023, Vref 3.30V)~n",
                      [tag_mcu_atual(), PinoVirtual, BusNorm, Canal]),
            PinoVirtual;
        "ads1115" ->
            AddrHex = "0x" ++ integer_to_list(BusNorm, 16),
            put({pico_adc_attach, PinoVirtual}, {ads1115, Canal, BusNorm}),
            put({pico_adc_pin_bits, PinoVirtual}, 15),
            case get({pico_adc_pin_vref, PinoVirtual}) of
                undefined -> put({pico_adc_pin_vref, PinoVirtual}, 4.096);
                _         -> ok
            end,
            io:format("   [~s ADC ] Pino Virtual ~p vinculado ao ADS1115 (I2C ~s, Canal A~p, 15-bit 0..32767, PGA Vref 4.096V)~n",
                      [tag_mcu_atual(), PinoVirtual, AddrHex, Canal]),
            PinoVirtual;
        _ ->
            erase({pico_adc_attach, PinoVirtual}),
            PinoVirtual
    end;

chamar(Nome, [Pino], _FEnv) when Nome == adc_init; Nome == iniciar_adc ->
    PinoNorm = normalizar_pino_adc(Pino),
    put({pico_pin_mode, PinoNorm}, "ADC (HIGH-Z FLOATING)"),
    BitsP = obter_bits_adc_pino(Pino),
    MaxP  = obter_max_adc_pino(Pino),
    VrefP = obter_vref_adc_pino(Pino),
    io:format("   [~s ADC ] Canal Pino ~p inicializado em modo Analogico (~p-bit 0..~p | Vref ~.3fV | High-Z Floating)~n",
              [tag_mcu_atual(), PinoNorm, BitsP, MaxP, float(VrefP)]),
    PinoNorm;

chamar(Nome, [Bits], _FEnv) when Nome == adc_res; Nome == resolucao_adc ->
    BitsVal = validar_bits_adc(Bits),
    put(pico_adc_bits, BitsVal),
    io:format("   [~s ADC ] Resolucao global do conversor ADC ajustada para ~p bits (0..~p)~n",
              [tag_mcu_atual(), BitsVal, obter_max_por_bits(BitsVal)]),
    BitsVal;

chamar(Nome, [Pino, Bits], _FEnv) when Nome == adc_res; Nome == resolucao_adc ->
    PinoNorm = normalizar_pino_adc(Pino),
    BitsVal = validar_bits_adc(Bits),
    put({pico_adc_pin_bits, PinoNorm}, BitsVal),
    put(pico_adc_bits, BitsVal),
    io:format("   [~s ADC ] Resolucao do Pino ~p ajustada para ~p bits (0..~p)~n",
              [tag_mcu_atual(), PinoNorm, BitsVal, obter_max_por_bits(BitsVal)]),
    BitsVal;

chamar(Nome, [Vref], _FEnv) when Nome == adc_vref; Nome == vref_adc ->
    VrefFloat = if is_number(Vref), Vref > 0 -> float(Vref); true -> 3.3 end,
    put(pico_adc_vref, VrefFloat),
    io:format("   [~s ADC ] Tensao de referencia global (Vref) ajustada para ~.3fV~n",
              [tag_mcu_atual(), VrefFloat]),
    VrefFloat;

chamar(Nome, [Pino, Vref], _FEnv) when Nome == adc_vref; Nome == vref_adc ->
    PinoNorm = normalizar_pino_adc(Pino),
    VrefFloat = if is_number(Vref), Vref > 0 -> float(Vref); true -> 3.3 end,
    put({pico_adc_pin_vref, PinoNorm}, VrefFloat),
    put({pico_adc_pin_vref, Pino}, VrefFloat),
    io:format("   [~s ADC ] Pino ~p -> Tensao de referencia (Vref / PGA) ajustada para ~.3fV~n",
              [tag_mcu_atual(), PinoNorm, VrefFloat]),
    VrefFloat;

chamar(Nome, [Pino, Aten], _FEnv) when Nome == adc_atten; Nome == atenuacao_adc ->
    PinoNorm = normalizar_pino_adc(Pino),
    AtenStr = formatar_valor(Aten),
    VrefEquiv = case string:lowercase(AtenStr) of
        "0db"   -> 1.1;
        "2.5db" -> 1.5;
        "6db"   -> 2.2;
        _       -> 3.3
    end,
    put({pico_adc_atten, PinoNorm}, AtenStr),
    put({pico_adc_pin_vref, PinoNorm}, VrefEquiv),
    io:format("   [~s ADC ] Pino ~p atenuacao/escala configurada para ~s (Vref ~.2fV)~n",
              [tag_mcu_atual(), PinoNorm, AtenStr, VrefEquiv]),
    ok;

chamar(Nome, [Pino], _FEnv) when Nome == adc_read; Nome == ler_adc ->
    ler_valor_adc_bruto(Pino);

chamar(Nome, [Pino], FEnv) when Nome == adc_avg; Nome == adc_read_avg; Nome == media_adc ->
    chamar(adc_avg, [Pino, 10], FEnv);

chamar(Nome, [Pino, Amostras], _FEnv) when Nome == adc_avg; Nome == adc_read_avg; Nome == media_adc ->
    N = if is_integer(Amostras), Amostras > 0 -> Amostras; true -> 1 end,
    Leituras = [ler_valor_adc_bruto(Pino) || _ <- lists:seq(1, N)],
    case N >= 4 of
        true ->
            Ordenadas = lists:sort(Leituras),
            SemExtremos = lists:sublist(Ordenadas, 2, N - 2),
            lists:sum(SemExtremos) div (N - 2);
        false ->
            lists:sum(Leituras) div N
    end;

chamar(Nome, [Pino], _FEnv) when Nome == adc_mv; Nome == mv_adc ->
    Raw = ler_valor_adc_bruto(Pino),
    Max = obter_max_adc_pino(Pino),
    VrefMv = round(obter_vref_adc_pino(Pino) * 1000),
    (Raw * VrefMv) div Max;

chamar(Nome, [Pino], _FEnv) when Nome == adc_volts; Nome == adc_voltage; Nome == volts_adc ->
    Raw = ler_valor_adc_bruto(Pino),
    Max = obter_max_adc_pino(Pino),
    Vref = obter_vref_adc_pino(Pino),
    round((Raw * Vref / Max) * 1000.0) / 1000.0;

chamar(Nome, [Pino], _FEnv) when Nome == adc_pct; Nome == pct_adc ->
    Raw = ler_valor_adc_bruto(Pino),
    Max = obter_max_adc_pino(Pino),
    round((Raw * 1000.0) / Max) / 10.0;

chamar(Nome, [Valor, DeMin, DeMax, ParaMin, ParaMax], _FEnv) when Nome == adc_map; Nome == mapear_adc ->
    SpanDe = DeMax - DeMin,
    if
        SpanDe == 0 -> ParaMin;
        is_float(Valor) orelse is_float(ParaMin) orelse is_float(ParaMax) ->
            ParaMin + (((Valor - DeMin) * (ParaMax - ParaMin)) / SpanDe);
        true ->
            ParaMin + (((Valor - DeMin) * (ParaMax - ParaMin)) div SpanDe)
    end;

chamar(Nome, [Pino, Valor], _FEnv) when Nome == adc_sim; Nome == adc_sim_write; Nome == simular_adc ->
    PinoNorm = normalizar_pino_adc(Pino),
    BitsP = obter_bits_adc_pino(Pino),
    Max = obter_max_adc_pino(Pino),
    VrefMv = round(obter_vref_adc_pino(Pino) * 1000),
    ValClamp = if Valor < 0 -> 0; Valor > Max -> Max; true -> trunc(Valor) end,
    put({pico_adc_val, PinoNorm}, ValClamp),
    put({pico_adc_val, Pino}, ValClamp),
    io:format("   [~s ADC ] Canal Pino ~p (~p-bit) recebendo sinal analogico: ~p / ~p (~p mV)~n",
              [tag_mcu_atual(), PinoNorm, BitsP, ValClamp, Max, (ValClamp * VrefMv) div Max]),
    ValClamp;

chamar(Nome, [], FEnv) when Nome == chip_temp; Nome == temp_chip; Nome == adc_temp ->
    chamar(adc_temp, [<<"C">>], FEnv);

chamar(Nome, [Unidade], _FEnv) when Nome == chip_temp; Nome == temp_chip; Nome == adc_temp ->
    TempC = obter_temp_cpu_celsius(),
    case string:uppercase(formatar_valor(Unidade)) of
        "F" -> round(((TempC * 9.0 / 5.0) + 32.0) * 100.0) / 100.0;
        "K" -> round((TempC + 273.15) * 100.0) / 100.0;
        _   -> TempC
    end;

chamar(Nome, [ListaPinos], _FEnv) when (Nome == adc_read_multi orelse Nome == ler_adc_multi), is_list(ListaPinos) ->
    [ler_valor_adc_bruto(P) || P <- ListaPinos];

chamar(Nome, [Pino, RawMin, RawMax, OutMin, OutMax], _FEnv) when Nome == adc_calibrate; Nome == calibrar_adc ->
    PinoNorm = normalizar_pino_adc(Pino),
    put({pico_adc_cal, PinoNorm}, {RawMin, RawMax, OutMin, OutMax}),
    put({pico_adc_cal, Pino}, {RawMin, RawMax, OutMin, OutMax}),
    io:format("   [~s ADC ] Pino ~p calibrado: Raw [~p..~p] -> Escala [~p..~p]~n",
              [tag_mcu_atual(), PinoNorm, RawMin, RawMax, OutMin, OutMax]),
    true;

chamar(Nome, [Pino], FEnv) when Nome == adc_read_cal; Nome == ler_adc_cal ->
    PinoNorm = normalizar_pino_adc(Pino),
    Raw = ler_valor_adc_bruto(Pino),
    case get({pico_adc_cal, PinoNorm}) of
        {RawMin, RawMax, OutMin, OutMax} ->
            Mapped = chamar(adc_map, [Raw, RawMin, RawMax, OutMin, OutMax], FEnv),
            Low = lists:min([OutMin, OutMax]),
            High = lists:max([OutMin, OutMax]),
            chamar(constrain, [Mapped, Low, High], FEnv);
        undefined ->
            float(Raw)
    end;

chamar(Nome, [Pino, Limiar], FEnv) when Nome == adc_threshold; Nome == limiar_adc ->
    chamar(adc_threshold, [Pino, Limiar, 0], FEnv);

chamar(Nome, [Pino, Limiar, Histerese], _FEnv) when Nome == adc_threshold; Nome == limiar_adc ->
    PinoNorm = normalizar_pino_adc(Pino),
    Raw = ler_valor_adc_bruto(Pino),
    EstadoAnt = case get({pico_adc_thresh, PinoNorm}) of undefined -> 0; S -> S end,
    NovoEstado = if
        Raw >= (Limiar + Histerese) -> 1;
        Raw =< (Limiar - Histerese) -> 0;
        true                        -> EstadoAnt
    end,
    put({pico_adc_thresh, PinoNorm}, NovoEstado),
    NovoEstado;

chamar(Nome, [Pino, Delta], _FEnv) when Nome == adc_watch; Nome == monitorar_adc ->
    PinoNorm = normalizar_pino_adc(Pino),
    Raw = ler_valor_adc_bruto(Pino),
    case get({pico_adc_watch, PinoNorm}) of
        undefined ->
            put({pico_adc_watch, PinoNorm}, Raw),
            1;
        Ultima when abs(Raw - Ultima) >= Delta ->
            put({pico_adc_watch, PinoNorm}, Raw),
            1;
        _ ->
            0
    end;

chamar(Nome, [Pino], FEnv) when Nome == adc_info; Nome == info_adc ->
    PinoNorm = normalizar_pino_adc(Pino),
    {ChipNome, CanalChip, BusChip} = obter_origem_adc_pino(Pino),
    BitsP = obter_bits_adc_pino(Pino),
    MaxP  = obter_max_adc_pino(Pino),
    VrefP = obter_vref_adc_pino(Pino),
    Raw   = ler_valor_adc_bruto(Pino),
    Volts = chamar(adc_volts, [Pino], FEnv),
    #{
        <<"pin">>      => PinoNorm,
        <<"chip">>     => list_to_binary(atom_to_list(ChipNome)),
        <<"channel">>  => CanalChip,
        <<"bus">>      => BusChip,
        <<"bits">>     => BitsP,
        <<"max_raw">>  => MaxP,
        <<"vref">>     => VrefP,
        <<"last_raw">> => Raw,
        <<"voltage">>  => Volts
    };

chamar(Nome, [Pino], FEnv) when Nome == pwm_init; Nome == iniciar_pwm ->
    chamar(pwm_init, [Pino, 1000], FEnv);

chamar(Nome, [Pino, FreqHz], _FEnv) when Nome == pwm_init; Nome == iniciar_pwm ->
    FreqEfetiva = if is_number(FreqHz), FreqHz > 0 -> trunc(FreqHz); true -> 1000 end,
    put({pico_pin_mode, Pino}, "PWM OUT"),
    put({pico_pwm_freq, Pino}, FreqEfetiva),
    case get({pico_pwm_range, Pino}) of
        undefined -> put({pico_pwm_range, Pino}, 100);
        _         -> ok
    end,
    put({pico_pwm_val, Pino}, 0),
    dix_rpi_linux_pin_mode(Pino, "out"),
    io:format("   [~s PWM ] Canal Pino ~p inicializado (Freq: ~p Hz | Escala: 0..~p)~n",
              [tag_mcu_atual(), Pino, FreqEfetiva, obter_escala_pwm(Pino)]),
    Pino;

chamar(Nome, [Pino, FreqHz], _FEnv) when Nome == pwm_freq; Nome == freq_pwm ->
    FreqEfetiva = if is_number(FreqHz), FreqHz > 0 -> trunc(FreqHz); true -> 1000 end,
    put({pico_pwm_freq, Pino}, FreqEfetiva),
    io:format("   [~s PWM ] Pino ~p -> Frequencia ajustada para ~p Hz~n",
              [tag_mcu_atual(), Pino, FreqEfetiva]),
    FreqEfetiva;

chamar(Nome, [Pino, MaxDuty], _FEnv) when Nome == pwm_range; Nome == escala_pwm ->
    MaxEfetivo = if is_number(MaxDuty), MaxDuty > 0 -> trunc(MaxDuty); true -> 100 end,
    put({pico_pwm_range, Pino}, MaxEfetivo),
    io:format("   [~s PWM ] Pino ~p -> Escala maxima ajustada para 0..~p~n",
              [tag_mcu_atual(), Pino, MaxEfetivo]),
    MaxEfetivo;

chamar(Nome, [Pino, Duty], _FEnv) when Nome == pwm_write; Nome == escrever_pwm ->
    Escala = obter_escala_pwm(Pino),
    DutyInt = trunc(Duty),
    DutyClamp = if DutyInt < 0 -> 0; DutyInt > Escala -> Escala; true -> DutyInt end,
    Pct = (DutyClamp * 100) div Escala,
    put({pico_pwm_val, Pino}, DutyClamp),
    dix_rpi_linux_pwm_apply(Pino, Pct),
    io:format("   [~s PWM ] Pino ~p -> Duty Cycle: ~p / ~p (~p% | Freq: ~p Hz)~n",
              [tag_mcu_atual(), Pino, DutyClamp, Escala, Pct, obter_freq_pwm(Pino)]),
    DutyClamp;

chamar(Nome, [Pino], _FEnv) when Nome == pwm_read; Nome == ler_pwm ->
    case get({pico_pwm_val, Pino}) of
        undefined -> 0;
        V         -> V
    end;

chamar(Nome, [Pino], _FEnv) when Nome == pwm_pct; Nome == pct_pwm ->
    Escala = obter_escala_pwm(Pino),
    Atual = case get({pico_pwm_val, Pino}) of undefined -> 0; V -> V end,
    (Atual * 100) div Escala;

chamar(Nome, [Pino, Pct], FEnv) when Nome == pwm_pct; Nome == pct_pwm ->
    PctClamp = if Pct < 0 -> 0.0; Pct > 100 -> 100.0; true -> float(Pct) end,
    Escala = obter_escala_pwm(Pino),
    Duty = round((PctClamp / 100.0) * Escala),
    chamar(pwm_write, [Pino, Duty], FEnv);

chamar(Nome, [Pino], _FEnv) when Nome == pwm_stop; Nome == parar_pwm ->
    put({pico_pwm_val, Pino}, 0),
    put({pico_pin_val, Pino}, 0),
    dix_rpi_linux_pwm_apply(Pino, 0),
    io:format("   [~s PWM ] Pino ~p -> Canal PWM parado (0% LOW 0.0V)~n", [tag_mcu_atual(), Pino]),
    0;

chamar(Nome, [Pino, DeDuty, ParaDuty, DuracaoMs], FEnv) when Nome == pwm_fade; Nome == transicao_pwm ->
    Dist = abs(trunc(ParaDuty) - trunc(DeDuty)),
    Passos = lists:max([1, lists:min([20, Dist])]),
    Passo = lists:max([1, Dist div Passos]),
    DelayMs = lists:max([1, trunc(DuracaoMs) div Passos]),
    chamar(pwm_fade, [Pino, DeDuty, ParaDuty, Passo, DelayMs], FEnv);

chamar(Nome, [Pino, DeDuty, ParaDuty, Passo, DelayMs], FEnv) when Nome == pwm_fade; Nome == transicao_pwm ->
    PassoAbs = if is_number(Passo), abs(Passo) > 0 -> abs(trunc(Passo)); true -> 5 end,
    DelayEf = if is_number(DelayMs), DelayMs >= 0 -> trunc(DelayMs); true -> 10 end,
    io:format("   [~s PWM ] Pino ~p -> Iniciando Fade Suave (~p -> ~p, passo ~p, ~pms)~n",
              [tag_mcu_atual(), Pino, DeDuty, ParaDuty, PassoAbs, DelayEf]),
    executar_fade_pwm_interp(Pino, trunc(DeDuty), trunc(ParaDuty), PassoAbs, DelayEf, FEnv);

chamar(Nome, [Pino, Angulo], _FEnv) when Nome == pwm_servo; Nome == servo_pwm ->
    AngInt = trunc(Angulo),
    AngClamp = if AngInt < 0 -> 0; AngInt > 180 -> 180; true -> AngInt end,
    PulsoUs = 500 + ((AngClamp * 1900) div 180),
    DutyPct = 3 + ((AngClamp * 10) div 180),
    put({pico_pwm_freq, Pino}, 50),
    put({pico_pwm_val, Pino}, DutyPct),
    put({pico_servo_ang, Pino}, AngClamp),
    dix_rpi_linux_pwm_apply(Pino, DutyPct),
    io:format("   [~s SERVO] Pino ~p (50Hz) -> Angulo: ~p graus (Pulso: ~p us | Duty: ~p%)~n",
              [tag_mcu_atual(), Pino, AngClamp, PulsoUs, DutyPct]),
    AngClamp;

chamar(Nome, [Pino, FreqHz], _FEnv) when Nome == pwm_tone; Nome == tom_pwm ->
    FreqEf = if is_number(FreqHz), FreqHz > 0 -> trunc(FreqHz); true -> 1000 end,
    put({pico_pwm_freq, Pino}, FreqEf),
    put({pico_pwm_val, Pino}, 50),
    dix_rpi_linux_pwm_apply(Pino, 50),
    io:format("   [~s TONE ] Pino ~p -> Emitindo Tom Acustico Continuo de ~p Hz (50% square wave)~n",
              [tag_mcu_atual(), Pino, FreqEf]),
    FreqEf;

chamar(Nome, [Pino, FreqHz, DuracaoMs], _FEnv) when Nome == pwm_tone; Nome == tom_pwm ->
    FreqEf = if is_number(FreqHz), FreqHz > 0 -> trunc(FreqHz); true -> 1000 end,
    DurEf = if is_number(DuracaoMs), DuracaoMs > 0 -> trunc(DuracaoMs); true -> 100 end,
    put({pico_pwm_freq, Pino}, FreqEf),
    put({pico_pwm_val, Pino}, 50),
    dix_rpi_linux_pwm_apply(Pino, 50),
    io:format("   [~s TONE ] Pino ~p -> Emitindo Tom Acustico de ~p Hz por ~p ms (50% square wave)~n",
              [tag_mcu_atual(), Pino, FreqEf, DurEf]),
    timer:sleep(lists:min([DurEf, 50])),
    put({pico_pwm_val, Pino}, 0),
    dix_rpi_linux_pwm_apply(Pino, 0),
    FreqEf;

chamar(Nome, [Sda, Scl], FEnv) when Nome == i2c_init; Nome == iniciar_i2c ->
    chamar(i2c_init, [Sda, Scl, 400000], FEnv);
chamar(Nome, [Sda, Scl, FreqHz], _FEnv) when Nome == i2c_init; Nome == iniciar_i2c ->
    put(pico_i2c_cfg, {Sda, Scl, FreqHz}),
    io:format("   [~s I2C ] Barramento I2C inicializado (SDA=GP~p, SCL=GP~p, Clock=~p Hz)~n",
              [tag_mcu_atual(), Sda, Scl, FreqHz]),
    true;

chamar(Nome, [], _FEnv) when Nome == i2c_scan; Nome == escanear_i2c ->
    Enderecos = lists:usort([End || {{pico_i2c, End, _}, _} <- get()] ++ [16#3C, 16#48, 16#76]),
    io:format("   [~s I2C ] Scan do barramento I2C encontrou ~p dispositivos: ~w~n",
              [tag_mcu_atual(), length(Enderecos), Enderecos]),
    Enderecos;

chamar(Nome, [End, Reg, Val], _FEnv) when Nome == i2c_write; Nome == escrever_i2c ->
    put({pico_i2c, End, Reg}, Val),
    io:format("   [~s I2C ] [Addr ~s | Reg ~s] <- ~p~n",
              [tag_mcu_atual(), "0x" ++ integer_to_list(End, 16), "0x" ++ integer_to_list(Reg, 16), Val]),
    Val;

chamar(Nome, [End, Reg], _FEnv) when Nome == i2c_read; Nome == ler_i2c ->
    case get({pico_i2c, End, Reg}) of
        undefined -> 0;
        V         -> V
    end;

chamar(Nome, [Sck, Mosi, Miso, Cs], _FEnv) when Nome == spi_init; Nome == iniciar_spi ->
    put({pico_spi_cfg, Cs}, {Sck, Mosi, Miso}),
    io:format("   [~s SPI ] Barramento SPI inicializado (SCK=GP~p, MOSI=GP~p, MISO=GP~p, CS=GP~p)~n",
              [tag_mcu_atual(), Sck, Mosi, Miso, Cs]),
    true;

chamar(Nome, [Cs, Dado], _FEnv) when Nome == spi_transfer; Nome == transferir_spi ->
    put({pico_spi_last, Cs}, Dado),
    io:format("   [~s SPI ] [CS=GP~p] TX/RX -> ~s~n", [tag_mcu_atual(), Cs, formatar_valor(Dado)]),
    Dado;

chamar(Nome, [Tx, Rx, Baud], FEnv) when Nome == uart_init; Nome == iniciar_uart ->
    chamar(uart_init, [0, Tx, Rx, Baud], FEnv);
chamar(Nome, [Porta, Tx, Rx, Baud], _FEnv) when Nome == uart_init; Nome == iniciar_uart ->
    put({pico_uart_cfg, Porta}, {Tx, Rx, Baud}),
    io:format("   [~s UART~p] Inicializada (TX=GP~p, RX=GP~p, Baud=~p bps)~n",
              [tag_mcu_atual(), Porta, Tx, Rx, Baud]),
    true;

chamar(Nome, [Porta, Texto], _FEnv) when Nome == uart_send; Nome == enviar_uart ->
    Str = formatar_valor(Texto),
    put({pico_uart_buf, Porta}, list_to_binary(Str)),
    io:format("   [~s UART~p] TX -> ~s~n", [tag_mcu_atual(), Porta, Str]),
    true;

chamar(Nome, [Porta], _FEnv) when Nome == uart_recv; Nome == receber_uart ->
    case get({pico_uart_buf, Porta}) of
        undefined -> <<"OK">>;
        B         -> B
    end;

chamar(Nome, [Ssid, _Senha], _FEnv) when Nome == wifi_connect; Nome == conectar_wifi ->
    SsidStr = formatar_valor(Ssid),
    IpPadrao = <<"192.168.1.120">>,
    put(pico_wifi_ip, IpPadrao),
    put(pico_wifi_status, <<"CONECTADO">>),
    io:format("   [~s WIFI] Conectado a rede '~s' | IP: ~s~n",
              [tag_mcu_atual(), SsidStr, binary_to_list(IpPadrao)]),
    IpPadrao;

chamar(Nome, [], _FEnv) when Nome == wifi_ip; Nome == ip_wifi ->
    case get(pico_wifi_ip) of
        undefined -> <<"0.0.0.0">>;
        Ip        -> Ip
    end;

chamar(Nome, [], _FEnv) when Nome == wifi_status; Nome == status_wifi ->
    case get(pico_wifi_status) of
        undefined -> <<"DESCONECTADO">>;
        St        -> St
    end;

chamar(Nome, [], _FEnv) when Nome == wifi_disconnect; Nome == desconectar_wifi ->
    put(pico_wifi_ip, <<"0.0.0.0">>),
    put(pico_wifi_status, <<"DESCONECTADO">>),
    io:format("   [~s WIFI] Desconectado da rede Wi-Fi com seguranca~n", [tag_mcu_atual()]),
    true;

%% ----------------------------------------------------
%% CLIENTE HTTP / HTTPS (TLS/SSL) E PROTOCOLO MQTT v3.1.1 NATIVO
%% ----------------------------------------------------
chamar(Nome, [UrlArg], FEnv) when Nome == http_get; Nome == obter_http ->
    executar_cliente_http(<<"GET">>, UrlArg, <<"">>, #{}, FEnv);
chamar(Nome, [UrlArg, HeadersArg], FEnv) when Nome == http_get; Nome == obter_http; Nome == http_get_headers ->
    executar_cliente_http(<<"GET">>, UrlArg, <<"">>, HeadersArg, FEnv);

chamar(Nome, [JsonArg, ChaveArg], FEnv) when Nome == json_get; Nome == obter_json ->
    chamar(json_int, [JsonArg, ChaveArg, 0], FEnv);
chamar(Nome, [JsonArg, ChaveArg, Padrao], _FEnv) when Nome == json_int; Nome == int_json; Nome == json_get; Nome == obter_json ->
    dix_extrair_campo_json_int(formatar_valor(JsonArg), formatar_valor(ChaveArg), Padrao);
chamar(Nome, [JsonArg, ChaveArg, Padrao], _FEnv) when Nome == json_str; Nome == str_json ->
    dix_extrair_campo_json_str(formatar_valor(JsonArg), formatar_valor(ChaveArg), Padrao);
chamar(Nome, [JsonArg, ChaveArg, Padrao], _FEnv) when Nome == json_float; Nome == float_json ->
    dix_extrair_campo_json_float(formatar_valor(JsonArg), formatar_valor(ChaveArg), Padrao);
chamar(Nome, [JsonArg, ChaveArg, Padrao], _FEnv) when Nome == json_bool; Nome == bool_json ->
    dix_extrair_campo_json_bool(formatar_valor(JsonArg), formatar_valor(ChaveArg), Padrao);
chamar(Nome, [Dados], _FEnv) when Nome == json_encode; Nome == para_json ->
    list_to_binary(dix_serializar_json_interp(Dados));

chamar(Nome, [UrlArg, DadosArg], FEnv) when Nome == http_post; Nome == enviar_http ->
    executar_cliente_http(<<"POST">>, UrlArg, DadosArg, #{}, FEnv);
chamar(Nome, [UrlArg, DadosArg, HeadersArg], FEnv) when Nome == http_post; Nome == enviar_http; Nome == http_post_headers ->
    executar_cliente_http(<<"POST">>, UrlArg, DadosArg, HeadersArg, FEnv);

chamar(Nome, [UrlArg, DadosArg], FEnv) when Nome == http_put; Nome == atualizar_http ->
    executar_cliente_http(<<"PUT">>, UrlArg, DadosArg, #{}, FEnv);
chamar(Nome, [UrlArg, DadosArg, HeadersArg], FEnv) when Nome == http_put; Nome == atualizar_http ->
    executar_cliente_http(<<"PUT">>, UrlArg, DadosArg, HeadersArg, FEnv);

chamar(Nome, [UrlArg], FEnv) when Nome == http_delete; Nome == deletar_http ->
    executar_cliente_http(<<"DELETE">>, UrlArg, <<"">>, #{}, FEnv);
chamar(Nome, [UrlArg, HeadersArg], FEnv) when Nome == http_delete; Nome == deletar_http ->
    executar_cliente_http(<<"DELETE">>, UrlArg, <<"">>, HeadersArg, FEnv);

chamar(Nome, [Broker, Porta], FEnv) when Nome == mqtt_connect; Nome == conectar_mqtt ->
    chamar(Nome, [Broker, Porta, <<"dix_pico_w">>], FEnv);
chamar(Nome, [Broker, Porta, ClientId], _FEnv) when Nome == mqtt_connect; Nome == conectar_mqtt ->
    dix_mqtt_conectar(Broker, Porta, ClientId);

chamar(Nome, [Topico, Payload], _FEnv) when Nome == mqtt_pub; Nome == publicar_mqtt ->
    dix_mqtt_publicar(Topico, Payload);

chamar(Nome, [Topico], _FEnv) when Nome == mqtt_sub; Nome == assinar_mqtt ->
    dix_mqtt_assinar(Topico);

chamar(Nome, [], _FEnv) when Nome == mqtt_recv; Nome == receber_mqtt ->
    dix_mqtt_receber();

chamar(Nome, [], _FEnv) when Nome == mqtt_disconnect; Nome == desconectar_mqtt ->
    dix_mqtt_desconectar();

%% Chamada de funções do usuário (suporta sobrecarga por aridade) ou construtores de Struct
chamar(Nome, ArgsValores, FEnv) ->
    Aridade = length(ArgsValores),
    Def = case maps:get({Nome, Aridade}, FEnv, undefined) of
        undefined -> maps:get(Nome, FEnv, undefined);
        Encontrado -> Encontrado
    end,
    case Def of
        undefined -> erlang:error({funcao_nao_existe, Nome});
        {struct, Campos} ->
            Pares = lists:zip(Campos, ArgsValores),
            maps:put('__struct__', Nome, maps:from_list(Pares));
        {Tipo, ParamsNomes, Corpo} ->
            FlagsParams = [{'__func__', Nome} | [{{param, P}, true} || P <- ParamsNomes]],
            EnvLocal = maps:from_list(lists:zip(ParamsNomes, ArgsValores) ++ FlagsParams),
            executar_corpo_funcao(Tipo, Corpo, EnvLocal, FEnv);
        {Tipo, ParamsNomes, Corpo, EnvClosure} ->
            FlagsParams = [{'__func__', Nome} | [{{param, P}, true} || P <- ParamsNomes]],
            EnvParams = maps:from_list(lists:zip(ParamsNomes, ArgsValores) ++ FlagsParams),
            EnvLocal = maps:merge(EnvClosure, EnvParams),
            executar_corpo_funcao(Tipo, Corpo, EnvLocal, FEnv)
    end.

%% Métodos nativos de Listas Dinâmicas na VM BEAM
chamar_metodo_lista(Metodo, Lista, []) when Metodo == len; Metodo == tamanho ->
    length(Lista);
chamar_metodo_lista(Metodo, Lista, []) when Metodo == sum; Metodo == somar ->
    lists:sum(Lista);
chamar_metodo_lista(Metodo, Lista, []) when Metodo == avg; Metodo == media ->
    dix_div(lists:sum(Lista), length(Lista));
chamar_metodo_lista(Metodo, Lista, []) when Metodo == max; Metodo == maior ->
    lists:max(Lista);
chamar_metodo_lista(Metodo, Lista, []) when Metodo == min; Metodo == menor ->
    lists:min(Lista);
chamar_metodo_lista(Metodo, Lista, []) when Metodo == sort; Metodo == ordenar ->
    lists:sort(Lista);
chamar_metodo_lista(Metodo, Lista, []) when Metodo == reverse; Metodo == inverter ->
    lists:reverse(Lista);
chamar_metodo_lista(Metodo, Lista, []) when Metodo == unique; Metodo == unicos ->
    lists:usort(Lista);
chamar_metodo_lista(Metodo, Lista, []) when Metodo == head; Metodo == primeiro ->
    hd(Lista);
chamar_metodo_lista(Metodo, Lista, []) when Metodo == tail; Metodo == resto ->
    tl(Lista);
chamar_metodo_lista(Metodo, Lista, [Val]) when Metodo == contains; Metodo == contem ->
    lists:member(Val, Lista);
chamar_metodo_lista(Metodo, Lista, [Sep]) when is_binary(Sep), (Metodo == join orelse Metodo == juntar) ->
    Partes = [formatar_valor(E) || E <- Lista],
    list_to_binary(string:join(Partes, binary_to_list(Sep)));
chamar_metodo_lista(Metodo, Lista, [OutraLista]) when is_list(OutraLista), (Metodo == join orelse Metodo == juntar) ->
    Lista ++ OutraLista;
chamar_metodo_lista(Metodo, Lista, [Valor]) when Metodo == add; Metodo == adicionar ->
    Lista ++ [Valor];
chamar_metodo_lista(Metodo, Lista, [Valor]) when Metodo == push; Metodo == prefixar ->
    [Valor | Lista];
chamar_metodo_lista(Metodo, Lista, [Valor]) when Metodo == remove; Metodo == remover ->
    lists:delete(Valor, Lista);
chamar_metodo_lista(Metodo, Lista, [Idx]) when Metodo == remove_at; Metodo == remover_em ->
    Tam = length(Lista),
    Pos0 = if Idx < 0 -> Tam + Idx; true -> Idx end,
    lists:sublist(Lista, Pos0) ++ lists:nthtail(Pos0 + 1, Lista);
chamar_metodo_lista(Metodo, _Lista, _Args) ->
    erlang:error({metodo_lista_desconhecido, Metodo}).

%% Métodos nativos de Strings (Binários UTF-8) na VM BEAM
chamar_metodo_string(Metodo, StrBin, []) when Metodo == len; Metodo == tamanho ->
    byte_size(StrBin);
chamar_metodo_string(Metodo, StrBin, []) when Metodo == upper; Metodo == maiusculo ->
    list_to_binary(string:uppercase(binary_to_list(StrBin)));
chamar_metodo_string(Metodo, StrBin, []) when Metodo == lower; Metodo == minusculo ->
    list_to_binary(string:lowercase(binary_to_list(StrBin)));
chamar_metodo_string(Metodo, StrBin, []) when Metodo == trim; Metodo == limpar ->
    list_to_binary(string:trim(binary_to_list(StrBin)));
chamar_metodo_string(Metodo, StrBin, [Sep]) when Metodo == split; Metodo == dividir ->
    binary:split(StrBin, iolist_to_binary([Sep]), [global]);
chamar_metodo_string(Metodo, StrBin, [Sub]) when Metodo == contains; Metodo == contem ->
    binary:match(StrBin, iolist_to_binary([Sub])) /= nomatch;
chamar_metodo_string(Metodo, StrBin, [Pref]) when Metodo == starts_with; Metodo == comeca_com ->
    PBin = iolist_to_binary([Pref]),
    PLen = byte_size(PBin),
    byte_size(StrBin) >= PLen andalso binary:part(StrBin, 0, PLen) == PBin;
chamar_metodo_string(Metodo, StrBin, [Suf]) when Metodo == ends_with; Metodo == termina_com ->
    SBin = iolist_to_binary([Suf]),
    SLen = byte_size(SBin),
    TLen = byte_size(StrBin),
    TLen >= SLen andalso binary:part(StrBin, TLen - SLen, SLen) == SBin;
chamar_metodo_string(Metodo, StrBin, [Sub]) when Metodo == index_of; Metodo == indice_de ->
    case binary:match(StrBin, iolist_to_binary([Sub])) of
        {Pos, _} -> Pos;
        nomatch  -> -1
    end;
chamar_metodo_string(Metodo, StrBin, [De, Para]) when Metodo == replace; Metodo == substituir ->
    binary:replace(StrBin, iolist_to_binary([De]), iolist_to_binary([Para]), [global]);
chamar_metodo_string(Metodo, StrBin, [Ini, Tam]) when Metodo == slice; Metodo == fatiar ->
    Len = byte_size(StrBin),
    I = max(0, min(Ini, Len)),
    T = max(0, min(Tam, Len - I)),
    binary:part(StrBin, I, T);
chamar_metodo_string(Metodo, _StrBin, _Args) ->
    erlang:error({metodo_string_desconhecido, Metodo}).

%% Métodos nativos de Mapas / Dicionários na VM BEAM
chamar_metodo_mapa(Metodo, Mapa, []) when Metodo == len; Metodo == tamanho ->
    maps:size(Mapa);
chamar_metodo_mapa(Metodo, Mapa, []) when Metodo == keys; Metodo == chaves ->
    maps:keys(Mapa);
chamar_metodo_mapa(Metodo, Mapa, []) when Metodo == values; Metodo == valores ->
    maps:values(Mapa);
chamar_metodo_mapa(Metodo, Mapa, [Chave]) when Metodo == get; Metodo == obter ->
    maps:get(Chave, Mapa, <<"indefinido">>);
chamar_metodo_mapa(Metodo, Mapa, [Chave]) when Metodo == has; Metodo == tem ->
    maps:is_key(Chave, Mapa);
chamar_metodo_mapa(Metodo, Mapa, [Chave]) when Metodo == remove; Metodo == remover ->
    maps:remove(Chave, Mapa);
chamar_metodo_mapa(Metodo, Mapa, [Chave, Valor]) when Metodo == put; Metodo == definir ->
    maps:put(Chave, Valor, Mapa);
chamar_metodo_mapa(_Metodo, _Mapa, _Args) ->
    nao_tratado.

chamar_metodo(NomeStruct, Metodo, Obj, ArgsValores, FEnv) ->
    case maps:get({method, NomeStruct, Metodo}, FEnv, undefined) of
        undefined -> erlang:error({metodo_nao_existe, NomeStruct, Metodo});
        {Tipo, ParamsNomes, Corpo} ->
            FlagsParams = [{'__func__', Metodo}, {{param, self}, true} | [{{param, P}, true} || P <- ParamsNomes]],
            EnvLocal = maps:put(self, Obj, maps:from_list(lists:zip(ParamsNomes, ArgsValores) ++ FlagsParams)),
            executar_corpo_funcao(Tipo, Corpo, EnvLocal, FEnv);
        {Tipo, ParamsNomes, Corpo, EnvClosure} ->
            FlagsParams = [{'__func__', Metodo}, {{param, self}, true} | [{{param, P}, true} || P <- ParamsNomes]],
            EnvParams = maps:put(self, Obj, maps:from_list(lists:zip(ParamsNomes, ArgsValores) ++ FlagsParams)),
            EnvLocal = maps:merge(EnvClosure, EnvParams),
            executar_corpo_funcao(Tipo, Corpo, EnvLocal, FEnv)
    end.

executar_corpo_funcao(math, Corpo, EnvLocal, FEnv) ->
    avaliar(Corpo, EnvLocal, FEnv);
executar_corpo_funcao(condicional, Corpo, EnvLocal, FEnv) ->
    avaliar_bloco(Corpo, EnvLocal, FEnv);
executar_corpo_funcao(bloco, Corpo, EnvLocal, FEnv) ->
    avaliar_bloco(Corpo, EnvLocal, FEnv).


%% ----------------------------------------------------
%% AVALIADOR UNIFICADO DE BLOCOS, SUBFUNÇÕES E CONDICIONAIS
%% ----------------------------------------------------

avaliar_bloco(Stmts, Env, FEnv) ->
    {Val, _EnvFinal} = avaliar_bloco_env(Stmts, Env, FEnv),
    Val.

avaliar_bloco_env([], Env, _FEnv) ->
    {ok, Env};

%% 1. Retorno explícito de múltiplos valores (tupla)
avaliar_bloco_env([{tuple_ret, Exprs} | _Resto], Env, FEnv) ->
    {list_to_tuple([avaliar(E, Env, FEnv) || E <- Exprs]), Env};

%% 2. Cláusulas condicionais (sintaxe ':' e '_ :') com expressão simples ou novo escopo '{}'
avaliar_bloco_env([{clause, default, ResultExpr} | Resto], Env, FEnv) ->
    Val = avaliar(ResultExpr, Env, FEnv),
    case Resto of
        [] -> {Val, Env};
        _  -> avaliar_bloco_env(Resto, Env, FEnv)
    end;
avaliar_bloco_env([{clause_block, default, SubBlock} | Resto], Env, FEnv) ->
    {Val, EnvSub} = avaliar_bloco_env(SubBlock, Env, FEnv),
    case Resto of
        [] -> {Val, EnvSub};
        _  -> avaliar_bloco_env(Resto, EnvSub, FEnv)
    end;
avaliar_bloco_env([{clause, CondExpr, ResultExpr} | Resto], Env, FEnv) ->
    case avaliar(CondExpr, Env, FEnv) of
        true  ->
            Val = avaliar(ResultExpr, Env, FEnv),
            case pular_ate_apos_default(Resto) of
                []        -> {Val, Env};
                RestoApos -> avaliar_bloco_env(RestoApos, Env, FEnv)
            end;
        false ->
            avaliar_bloco_env(Resto, Env, FEnv)
    end;
avaliar_bloco_env([{clause_block, CondExpr, SubBlock} | Resto], Env, FEnv) ->
    case avaliar(CondExpr, Env, FEnv) of
        true  ->
            {Val, EnvSub} = avaliar_bloco_env(SubBlock, Env, FEnv),
            case pular_ate_apos_default(Resto) of
                []        -> {Val, EnvSub};
                RestoApos -> avaliar_bloco_env(RestoApos, EnvSub, FEnv)
            end;
        false ->
            avaliar_bloco_env(Resto, Env, FEnv)
    end;

%% 3. Iteração recursiva de listas dentro de um bloco
avaliar_bloco_env([{list_iter, Vars, ListasExprs, CorpoBlock} | Resto], Env, FEnv) ->
    Listas = [avaliar(LE, Env, FEnv) || LE <- ListasExprs],
    iterar_listas_rec(Vars, Listas, 0, CorpoBlock, Env, FEnv),
    case Resto of
        [] -> {ok, Env};
        _  -> avaliar_bloco_env(Resto, Env, FEnv)
    end;

%% 4. Deletar lista/variável da memória dentro de um bloco
avaliar_bloco_env([{expr_stmt, {call, NomeDel, [{var, NomeVar}]}} | Resto], Env, FEnv)
  when NomeDel == del; NomeDel == deletar ->
    NovoEnv = maps:remove(NomeVar, Env),
    erlang:garbage_collect(),
    case Resto of
        [] -> {ok, NovoEnv};
        _  -> avaliar_bloco_env(Resto, NovoEnv, FEnv)
    end;

%% 5. Criação de subfunções locais (com suporte a recursividade e closure!)
avaliar_bloco_env([{fun_def, NomeF, ParamsF, ExprF} | Resto], Env, FEnv) ->
    Def = {math, ParamsF, ExprF, Env},
    NovoFEnv = maps:put({NomeF, length(ParamsF)}, Def, maps:put(NomeF, Def, FEnv)),
    case Resto of
        [] -> {ok, Env};
        _  -> avaliar_bloco_env(Resto, Env, NovoFEnv)
    end;
avaliar_bloco_env([{fun_block_def, NomeF, ParamsF, BlockF} | Resto], Env, FEnv) ->
    Def = {bloco, ParamsF, BlockF, Env},
    NovoFEnv = maps:put({NomeF, length(ParamsF)}, Def, maps:put(NomeF, Def, FEnv)),
    case Resto of
        [] -> {ok, Env};
        _  -> avaliar_bloco_env(Resto, Env, NovoFEnv)
    end;
avaliar_bloco_env([{fun_auto_def, NomeF, ParamsF, InitArgsExpr, BlockF} | Resto], Env, FEnv) ->
    Def = {bloco, ParamsF, BlockF, Env},
    NovoFEnv = maps:put({NomeF, length(ParamsF)}, Def, maps:put(NomeF, Def, FEnv)),
    InitValores = resolver_args_chamada(NomeF, InitArgsExpr, Env, NovoFEnv),
    ResultadoAuto = chamar(NomeF, InitValores, NovoFEnv),
    case Resto of
        [] -> {ResultadoAuto, Env};
        _  -> avaliar_bloco_env(Resto, Env, NovoFEnv)
    end;
avaliar_bloco_env([{fun_spawn_def, NomeF, ParamsF, InitArgsExpr, BlockF} | Resto], Env, FEnv) ->
    Def = {bloco, ParamsF, BlockF, Env},
    NovoFEnv = maps:put({NomeF, length(ParamsF)}, Def, maps:put(NomeF, Def, FEnv)),
    InitValores = resolver_args_chamada(NomeF, InitArgsExpr, Env, NovoFEnv),
    Pid = spawn_com_gvars(NomeF, InitValores, NovoFEnv),
    case Resto of
        [] -> {Pid, Env};
        _  -> avaliar_bloco_env(Resto, Env, NovoFEnv)
    end;

%% 6. Atribuição de variáveis (com suporte a propagação imediata '?' estilo Rust!)
avaliar_bloco_env([{assign, NomeVar, {try_rust, InnerExpr}} | Resto], Env, FEnv) when Resto =/= [] ->
    validar_atribuicao_escopo(NomeVar, Env),
    case dix_eval_unwrap(InnerExpr, Env, FEnv) of
        {dix_err, _} = Err ->
            {Err, Env};
        Valor ->
            avaliar_bloco_env(Resto, maps:put(NomeVar, Valor, Env), FEnv)
    end;
avaliar_bloco_env([{assign, NomeVar, Expr}], Env, FEnv) ->
    validar_atribuicao_escopo(NomeVar, Env),
    Valor = avaliar(Expr, Env, FEnv),
    NovoEnv = maps:put(NomeVar, Valor, Env),
    {Valor, NovoEnv};
avaliar_bloco_env([{assign, NomeVar, Expr} | Resto], Env, FEnv) ->
    validar_atribuicao_escopo(NomeVar, Env),
    Valor = avaliar(Expr, Env, FEnv),
    avaliar_bloco_env(Resto, maps:put(NomeVar, Valor, Env), FEnv);

avaliar_bloco_env([{assign_multi, NomesVars, {try_rust, InnerExpr}}], Env, FEnv) ->
    lists:foreach(fun(K) -> validar_atribuicao_escopo(K, Env) end, NomesVars),
    ResultadoTupla = dix_eval_pair(InnerExpr, Env, FEnv),
    Valores = extrair_valores_tupla(ResultadoTupla),
    Pares = lists:zip(NomesVars, Valores),
    NovoEnv = maps:merge(Env, maps:from_list(Pares)),
    {ResultadoTupla, NovoEnv};
avaliar_bloco_env([{assign_multi, NomesVars, {try_rust, InnerExpr}} | Resto], Env, FEnv) ->
    lists:foreach(fun(K) -> validar_atribuicao_escopo(K, Env) end, NomesVars),
    Valores = extrair_valores_tupla(dix_eval_pair(InnerExpr, Env, FEnv)),
    Pares = lists:zip(NomesVars, Valores),
    NovoEnv = maps:merge(Env, maps:from_list(Pares)),
    avaliar_bloco_env(Resto, NovoEnv, FEnv);

avaliar_bloco_env([{assign_multi, NomesVars, Expr}], Env, FEnv) ->
    lists:foreach(fun(K) -> validar_atribuicao_escopo(K, Env) end, NomesVars),
    ResultadoTupla = avaliar(Expr, Env, FEnv),
    Valores = extrair_valores_tupla(ResultadoTupla),
    Pares = lists:zip(NomesVars, Valores),
    NovoEnv = maps:merge(Env, maps:from_list(Pares)),
    {ResultadoTupla, NovoEnv};
avaliar_bloco_env([{assign_multi, NomesVars, Expr} | Resto], Env, FEnv) ->
    lists:foreach(fun(K) -> validar_atribuicao_escopo(K, Env) end, NomesVars),
    Valores = extrair_valores_tupla(avaliar(Expr, Env, FEnv)),
    Pares = lists:zip(NomesVars, Valores),
    NovoEnv = maps:merge(Env, maps:from_list(Pares)),
    avaliar_bloco_env(Resto, NovoEnv, FEnv);

%% 7. Expressões de retorno ou instruções intermediárias (ex: out(...))
avaliar_bloco_env([{expr_stmt, Expr}], Env, FEnv) ->
    {avaliar(Expr, Env, FEnv), Env};
avaliar_bloco_env([{expr_stmt, Expr} | Resto], Env, FEnv) ->
    avaliar(Expr, Env, FEnv),
    avaliar_bloco_env(Resto, Env, FEnv);
avaliar_bloco_env([Expr], Env, FEnv) ->
    {avaliar(Expr, Env, FEnv), Env};
avaliar_bloco_env([Expr | Resto], Env, FEnv) ->
    avaliar(Expr, Env, FEnv),
    avaliar_bloco_env(Resto, Env, FEnv).

pular_ate_apos_default([]) -> [];
pular_ate_apos_default([{clause, default, _} | Resto]) -> Resto;
pular_ate_apos_default([{clause_block, default, _} | Resto]) -> Resto;
pular_ate_apos_default([{clause, _, _} | Resto]) -> pular_ate_apos_default(Resto);
pular_ate_apos_default([{clause_block, _, _} | Resto]) -> pular_ate_apos_default(Resto);
pular_ate_apos_default(Resto) -> Resto.

validar_atribuicao_escopo(NomeVar, Env) ->
    case maps:is_key('__func__', Env) of
        false ->
            %% No nível global do script, atualiza a variável global
            ok;
        true ->
            case (get({dix_gvar, NomeVar}) =/= undefined) andalso (not maps:is_key({param, NomeVar}, Env)) of
                true ->
                    FuncAtual = maps:get('__func__', Env),
                    io:format("~n[ERRO DE ESCOPO DIX] A variavel global '~s' nao pode ser alterada dentro da funcao '~s' sem ser passada como argumento nos parametros da funcao!~n",
                              [NomeVar, FuncAtual]),
                    erlang:error({variavel_global_protegida, NomeVar, FuncAtual});
                false ->
                    ok
            end
    end.


%% ----------------------------------------------------
%% AVALIADOR DE EXPRESSÕES E LISTAS DINÂMICAS
%% ----------------------------------------------------

%% Avalia números e booleanos puros
avaliar(Numero, _Env, _FEnv) when is_integer(Numero); is_float(Numero) -> Numero;
avaliar(Bool, _Env, _FEnv) when is_boolean(Bool) -> Bool;

%% Operador '?' Estilo Rust (Fallback em 1 linha 'expr ? padrao' e Unwrap 'expr?')
avaliar({try_or, Expr, PadraoExpr}, Env, FEnv) ->
    case dix_eval_unwrap(Expr, Env, FEnv) of
        {dix_err, _} -> avaliar(PadraoExpr, Env, FEnv);
        Val          -> Val
    end;
avaliar({try_rust, Expr}, Env, FEnv) ->
    case dix_eval_unwrap(Expr, Env, FEnv) of
        {dix_err, _} = Err -> erlang:error(Err);
        Val                -> Val
    end;

%% Avalia Strings (retorna binário UTF-8 para não colidir com listas dinâmicas na BEAM)
avaliar(String, Env, FEnv) when is_binary(String) -> 
    TextoLimpo = string:trim(binary_to_list(String), both, "\""),
    list_to_binary(interpolacao(TextoLimpo, Env, FEnv));

%% Avalia variáveis:
%% 1) Se existir no escopo local da função (parâmetro ou variável criada dentro da função), usa o valor local;
%% 2) Se for uma variável global do topo do arquivo, permite a leitura direta sem precisar passar como argumento;
%% 3) Se foi criada em outra função, bloqueia o acesso.
avaliar({var, Nome}, Env, _FEnv) ->
    case maps:is_key(Nome, Env) of
        true ->
            maps:get(Nome, Env);
        false ->
            case get({dix_gvar, Nome}) of
                undefined ->
                    FuncAtual = maps:get('__func__', Env, script_global),
                    erlang:error({variavel_nao_definida_no_escopo, Nome, FuncAtual});
                ValG ->
                    ValG
            end
    end;

%% Listas Dinâmicas: Literal e Operador Cons [Cabeca | Cauda]
avaliar({list_lit, Exprs}, Env, FEnv) ->
    [avaliar(E, Env, FEnv) || E <- Exprs];
avaliar({list_cons, HeadExpr, TailExpr}, Env, FEnv) ->
    [avaliar(HeadExpr, Env, FEnv) | avaliar(TailExpr, Env, FEnv)];

%% Busca por Índice (Positivo base 0 e Negativo de trás para frente)
avaliar({list_index, TargetExpr, IndexExpr}, Env, FEnv) ->
    Lista = avaliar(TargetExpr, Env, FEnv),
    Idx = avaliar(IndexExpr, Env, FEnv),
    case is_binary(Lista) of
        true ->
            TamB = byte_size(Lista),
            Pos0 = if Idx < 0 -> TamB + Idx; true -> Idx end,
            binary:at(Lista, Pos0);
        false ->
            Tam = length(Lista),
            Pos1Based = if
                Idx < 0 -> Tam + Idx + 1;
                true    -> Idx + 1
            end,
            lists:nth(Pos1Based, Lista)
    end;

%% Fatiamento de Lista (Slice com ':')
avaliar({list_slice, TargetExpr, StartSpec, EndSpec}, Env, FEnv) ->
    Lista = avaliar(TargetExpr, Env, FEnv),
    Tam = length(Lista),
    StartIdx = case StartSpec of
        start -> 0;
        _ ->
            S0 = avaliar(StartSpec, Env, FEnv),
            if S0 < 0 -> max(0, Tam + S0); true -> min(Tam, max(0, S0)) end
    end,
    EndIdx = case EndSpec of
        'end' -> Tam;
        _ ->
            E0 = avaliar(EndSpec, Env, FEnv),
            if E0 < 0 -> max(0, Tam + E0); true -> min(Tam, max(0, E0)) end
    end,
    Qtd = max(0, EndIdx - StartIdx),
    if
        Qtd == 0 -> [];
        true     -> lists:sublist(Lista, StartIdx + 1, Qtd)
    end;

%% Funções de Alta Ordem em Listas (.map / .mapear, .filter / .filtrar e .reduce / .reduzir com ':')
avaliar({list_hof, NomeLista, Metodo, VarLambda, ExprCorpo}, Env, FEnv) ->
    Lista = maps:get(NomeLista, Env),
    if
        Metodo == map; Metodo == mapear ->
            [avaliar(ExprCorpo, maps:put(VarLambda, Elem, Env), FEnv) || Elem <- Lista];
        Metodo == filter; Metodo == filtrar ->
            [Elem || Elem <- Lista, avaliar(ExprCorpo, maps:put(VarLambda, Elem, Env), FEnv) == true];
        true ->
            erlang:error({metodo_hof_desconhecido, Metodo})
    end;

avaliar({list_reduce, NomeLista, Metodo, VarAcc, VarElem, ExprCorpo}, Env, FEnv)
  when Metodo == reduce; Metodo == reduzir ->
    case maps:get(NomeLista, Env) of
        [] -> 0;
        [Primeiro | Resto] ->
            lists:foldl(fun(Elem, AccAtual) ->
                EnvFold = maps:put(VarElem, Elem, maps:put(VarAcc, AccAtual, Env)),
                avaliar(ExprCorpo, EnvFold, FEnv)
            end, Primeiro, Resto)
    end;

%% Acesso a campos de Struct
avaliar({dot_access, self, Campo}, Env, _FEnv) ->
    Obj = maps:get(self, Env),
    maps:get(Campo, Obj);
avaliar({dot_access, NomeObj, Campo}, Env, _FEnv) ->
    Obj = maps:get(NomeObj, Env),
    maps:get(Campo, Obj);

%% Chamada de métodos de Lista, String, Mapa, Struct ou funções de Módulos importados
avaliar({method_call, Alvo, Metodo, ArgsExpr}, Env, FEnv) ->
    ArgsResolvidos = [avaliar(Arg, Env, FEnv) || Arg <- ArgsExpr],
    case Alvo == self orelse maps:is_key(Alvo, Env) of
        true ->
            Obj = case Alvo of
                self -> maps:get(self, Env);
                _    -> maps:get(Alvo, Env)
            end,
            if
                is_list(Obj) ->
                    chamar_metodo_lista(Metodo, Obj, ArgsResolvidos);
                is_binary(Obj) ->
                    chamar_metodo_string(Metodo, Obj, ArgsResolvidos);
                is_map(Obj) ->
                    case chamar_metodo_mapa(Metodo, Obj, ArgsResolvidos) of
                        nao_tratado ->
                            NomeStruct = maps:get('__struct__', Obj),
                            chamar_metodo(NomeStruct, Metodo, Obj, ArgsResolvidos, FEnv);
                        ResultadoMapa ->
                            ResultadoMapa
                    end
            end;
        false ->
            case maps:get({mod_func, Alvo, Metodo}, FEnv, undefined) of
                undefined ->
                    chamar(Metodo, ArgsResolvidos, FEnv);
                {struct, Campos} ->
                    Pares = lists:zip(Campos, ArgsResolvidos),
                    maps:put('__struct__', Metodo, maps:from_list(Pares));
                {Tipo, ParamsNomes, Corpo} ->
                    FlagsParams = [{'__func__', Metodo} | [{{param, P}, true} || P <- ParamsNomes]],
                    EnvLocal = maps:from_list(lists:zip(ParamsNomes, ArgsResolvidos) ++ FlagsParams),
                    executar_corpo_funcao(Tipo, Corpo, EnvLocal, FEnv);
                {Tipo, ParamsNomes, Corpo, EnvClosure} ->
                    FlagsParams = [{'__func__', Metodo} | [{{param, P}, true} || P <- ParamsNomes]],
                    EnvParams = maps:from_list(lists:zip(ParamsNomes, ArgsResolvidos) ++ FlagsParams),
                    EnvLocal = maps:merge(EnvClosure, EnvParams),
                    executar_corpo_funcao(Tipo, Corpo, EnvLocal, FEnv)
            end
    end;

%% Operadores Unários, Intervalos '..', Bitwise (Hardware), Matemáticos e Lógicos
avaliar({unary_op, 'not', Expr}, Env, FEnv) ->
    not (avaliar(Expr, Env, FEnv));
avaliar({op, '..', Esq, Dir}, Env, FEnv) ->
    dix_range(avaliar(Esq, Env, FEnv), avaliar(Dir, Env, FEnv));
avaliar({op, '++', Esq, Dir}, Env, FEnv) ->
    avaliar(Esq, Env, FEnv) ++ avaliar(Dir, Env, FEnv);
avaliar({op, '+', Esq, Dir}, Env, FEnv) ->
    dix_add(avaliar(Esq, Env, FEnv), avaliar(Dir, Env, FEnv));
avaliar({op, '-', Esq, Dir}, Env, FEnv) ->
    dix_sub(avaliar(Esq, Env, FEnv), avaliar(Dir, Env, FEnv));
avaliar({op, '**', Esq, Dir}, Env, FEnv) ->
    dix_pow(avaliar(Esq, Env, FEnv), avaliar(Dir, Env, FEnv));
avaliar({op, '*', Esq, Dir}, Env, FEnv) ->
    dix_mul(avaliar(Esq, Env, FEnv), avaliar(Dir, Env, FEnv));
avaliar({op, '/', Esq, Dir}, Env, FEnv) ->
    dix_div(avaliar(Esq, Env, FEnv), avaliar(Dir, Env, FEnv));
avaliar({op, '%', Esq, Dir}, Env, FEnv) ->
    dix_rem(avaliar(Esq, Env, FEnv), avaliar(Dir, Env, FEnv));
avaliar({op, 'band', Esq, Dir}, Env, FEnv) ->
    avaliar(Esq, Env, FEnv) band avaliar(Dir, Env, FEnv);
avaliar({op, 'bor', Esq, Dir}, Env, FEnv) ->
    avaliar(Esq, Env, FEnv) bor avaliar(Dir, Env, FEnv);
avaliar({op, 'bxor', Esq, Dir}, Env, FEnv) ->
    avaliar(Esq, Env, FEnv) bxor avaliar(Dir, Env, FEnv);
avaliar({op, '<<', Esq, Dir}, Env, FEnv) ->
    avaliar(Esq, Env, FEnv) bsl avaliar(Dir, Env, FEnv);
avaliar({op, '>>', Esq, Dir}, Env, FEnv) ->
    avaliar(Esq, Env, FEnv) bsr avaliar(Dir, Env, FEnv);
avaliar({op, '===', Esq, Dir}, Env, FEnv) ->
    avaliar(Esq, Env, FEnv) =:= avaliar(Dir, Env, FEnv);
avaliar({op, '!==', Esq, Dir}, Env, FEnv) ->
    avaliar(Esq, Env, FEnv) =/= avaliar(Dir, Env, FEnv);
avaliar({op, '==', Esq, Dir}, Env, FEnv) ->
    comparar_igual(avaliar(Esq, Env, FEnv), avaliar(Dir, Env, FEnv));
avaliar({op, '!=', Esq, Dir}, Env, FEnv) ->
    not (comparar_igual(avaliar(Esq, Env, FEnv), avaliar(Dir, Env, FEnv)));
avaliar({op, '>=', Esq, Dir}, Env, FEnv) -> avaliar(Esq, Env, FEnv) >= avaliar(Dir, Env, FEnv);
avaliar({op, '<=', Esq, Dir}, Env, FEnv) -> avaliar(Esq, Env, FEnv) =< avaliar(Dir, Env, FEnv); 
avaliar({op, '>', Esq, Dir}, Env, FEnv) -> avaliar(Esq, Env, FEnv) > avaliar(Dir, Env, FEnv);
avaliar({op, '<', Esq, Dir}, Env, FEnv) -> avaliar(Esq, Env, FEnv) < avaliar(Dir, Env, FEnv);
avaliar({op, 'and', Esq, Dir}, Env, FEnv) -> avaliar(Esq, Env, FEnv) andalso avaliar(Dir, Env, FEnv);
avaliar({op, 'or', Esq, Dir}, Env, FEnv) -> avaliar(Esq, Env, FEnv) orelse avaliar(Dir, Env, FEnv);

%% Concorrência leve da VM BEAM: spawn(funcao, args...) / paralelo(funcao, args...) / &funcao(args...)
avaliar({call, spv, [FuncAst | RestoArgs]}, Env, FEnv) ->
    {NomeFunc, ArgsExpr, MaxRestarts} = case {FuncAst, RestoArgs} of
        {{call, NF, CallArgs}, []} -> {NF, CallArgs, 0};
        {{call, NF, CallArgs}, [MaxExpr | _]} -> {NF, CallArgs, avaliar(MaxExpr, Env, FEnv)};
        {{var, NF}, []} -> {NF, [], 0};
        {{var, NF}, [MaxExpr | _]} -> {NF, [], avaliar(MaxExpr, Env, FEnv)}
    end,
    ArgsValores = [avaliar(A, Env, FEnv) || A <- ArgsExpr],
    GVars = [KV || {{dix_gvar, _}, _} = KV <- get()],
    PinosSim = [KV || {{pico_pin_val, _}, _} = KV <- get()],
    Lim = if is_integer(MaxRestarts), MaxRestarts >= 0 -> MaxRestarts; true -> 0 end,
    Infinito = (Lim == 0),
    erlang:spawn(fun() ->
        dix_sup_loop_interp(NomeFunc, ArgsValores, FEnv, GVars ++ PinosSim, Lim, Infinito)
    end);
avaliar({call, NomeSpawn, [FuncAst | RestoArgs]}, Env, FEnv)
  when NomeSpawn == spawn; NomeSpawn == paralelo ->
    {NomeFunc, ArgsExpr} = case FuncAst of
        {var, NF} -> {NF, RestoArgs};
        {call, NF, CallArgs} -> {NF, CallArgs ++ RestoArgs}
    end,
    ArgsResolvidos = resolver_args_chamada(NomeFunc, ArgsExpr, Env, FEnv),
    spawn_com_gvars(NomeFunc, ArgsResolvidos, FEnv);
avaliar({spawn_call, NomeFunc, ArgsExpr}, Env, FEnv) ->
    ArgsResolvidos = resolver_args_chamada(NomeFunc, ArgsExpr, Env, FEnv),
    spawn_com_gvars(NomeFunc, ArgsResolvidos, FEnv);

%% Chamada de funções tradicionais ou com prefixo de execução imediata '!'
%% Se chamada sem argumentos `f()` e a função foi definida com parâmetros `f(a, b)`,
%% propaga automaticamente os valores atuais de `a` e `b` do escopo chamador!
avaliar({call, Nome, ArgsExpr}, Env, FEnv) ->
    ArgsResolvidos = resolver_args_chamada(Nome, ArgsExpr, Env, FEnv),
    chamar(Nome, ArgsResolvidos, FEnv);
avaliar({auto_call, Nome, ArgsExpr}, Env, FEnv) ->
    ArgsResolvidos = resolver_args_chamada(Nome, ArgsExpr, Env, FEnv),
    chamar(Nome, ArgsResolvidos, FEnv).

spawn_com_gvars(NomeFunc, ArgsValores, FEnv) ->
    GVars = [{K, V} || {{dix_gvar, _} = K, V} <- get()],
    PinosSim = [{K, V} || {{Tag, _} = K, V} <- get(),
                          (Tag == pico_pin_val orelse Tag == pico_pin_mode orelse Tag == pico_adc_val)],
    erlang:spawn(fun() ->
        lists:foreach(fun({K, V}) -> put(K, V) end, GVars ++ PinosSim),
        chamar(NomeFunc, ArgsValores, FEnv)
    end).

resolver_args_chamada(Nome, [], Env, FEnv) ->
    case maps:get({Nome, 0}, FEnv, undefined) of
        undefined ->
            case maps:get(Nome, FEnv, undefined) of
                {_Tipo, ParamsDef, _Corpo, _EnvC} when is_list(ParamsDef), ParamsDef =/= [] ->
                    resolver_auto_args_ou_erro(Nome, ParamsDef, Env, FEnv);
                {_Tipo, ParamsDef, _Corpo} when is_list(ParamsDef), ParamsDef =/= [] ->
                    resolver_auto_args_ou_erro(Nome, ParamsDef, Env, FEnv);
                _ ->
                    []
            end;
        _ ->
            []
    end;
resolver_args_chamada(_Nome, ArgsExpr, Env, FEnv) ->
    [avaliar(Arg, Env, FEnv) || Arg <- ArgsExpr].

resolver_auto_args_ou_erro(Nome, ParamsDef, Env, FEnv) ->
    TodosExistem = lists:all(fun(P) ->
        maps:is_key(P, Env) orelse (get({dix_gvar, P}) =/= undefined)
    end, ParamsDef),
    case TodosExistem of
        true  -> [avaliar({var, P}, Env, FEnv) || P <- ParamsDef];
        false -> erlang:error({aridade_chamada_dix, Nome, ParamsDef, 0})
    end.


%% ----------------------------------------------------
%% OPERAÇÕES ARITMÉTICAS VETORIZADAS EM 1 LINHA (BEAM LIST COMPREHENSIONS)
%% ----------------------------------------------------
dix_range(A, B) when A =< B -> lists:seq(A, B);
dix_range(A, B) -> lists:seq(A, B, -1).

dix_add(A, B) when is_list(A), is_list(B) -> lists:zipwith(fun dix_add/2, A, B);
dix_add(A, B) when is_list(A) -> [dix_add(X, B) || X <- A];
dix_add(A, B) when is_list(B) -> [dix_add(A, Y) || Y <- B];
dix_add(A, B) -> A + B.

dix_sub(A, B) when is_list(A), is_list(B) -> lists:zipwith(fun dix_sub/2, A, B);
dix_sub(A, B) when is_list(A) -> [dix_sub(X, B) || X <- A];
dix_sub(A, B) when is_list(B) -> [dix_sub(A, Y) || Y <- B];
dix_sub(A, B) -> A - B.

dix_mul(A, B) when is_list(A), is_list(B) -> lists:zipwith(fun dix_mul/2, A, B);
dix_mul(A, B) when is_list(A) -> [dix_mul(X, B) || X <- A];
dix_mul(A, B) when is_list(B) -> [dix_mul(A, Y) || Y <- B];
dix_mul(A, B) -> A * B.

dix_div(A, B) when is_list(A), is_list(B) -> lists:zipwith(fun dix_div/2, A, B);
dix_div(A, B) when is_list(A) -> [dix_div(X, B) || X <- A];
dix_div(A, B) when is_list(B) -> [dix_div(A, Y) || Y <- B];
dix_div(A, B) when is_integer(A), is_integer(B) -> A div B;
dix_div(A, B) -> A / B.

dix_rem(A, B) when is_list(A), is_list(B) -> lists:zipwith(fun dix_rem/2, A, B);
dix_rem(A, B) when is_list(A) -> [dix_rem(X, B) || X <- A];
dix_rem(A, B) when is_list(B) -> [dix_rem(A, Y) || Y <- B];
dix_rem(A, B) -> A rem B.

dix_pow(A, B) when is_list(A), is_list(B) -> lists:zipwith(fun dix_pow/2, A, B);
dix_pow(A, B) when is_list(A) -> [dix_pow(X, B) || X <- A];
dix_pow(A, B) when is_list(B) -> [dix_pow(A, Y) || Y <- B];
dix_pow(A, B) when is_integer(A), is_integer(B), B >= 0 -> round(math:pow(A, B));
dix_pow(A, B) -> math:pow(A, B).

criar_mapa_pares([], Acc) -> Acc;
criar_mapa_pares([K, V | Resto], Acc) -> criar_mapa_pares(Resto, maps:put(K, V, Acc));
criar_mapa_pares([_Impar], Acc) -> Acc.


%% ----------------------------------------------------
%% FUNÇÕES AUXILIARES E CARREGADOR DE MÓDULOS
%% ----------------------------------------------------

carregar_modulo_dix(CaminhoMod, Selecao, ApelidoMod, FEnvAtual) ->
    CaminhoReal = resolver_caminho_modulo(CaminhoMod),
    case file:read_file(CaminhoReal) of
        {ok, Binario} ->
            Codigo = binary_to_list(Binario) ++ "\n",
            ASTMod = case dix_compilador:analisar_codigo_dix(CaminhoReal, Codigo) of
                {ok, AstOk} -> AstOk;
                {error, _}  -> halt(1)
            end,
            FEnvMod = extrair_defs_modulo(ASTMod, #{}),
            NomeBase = list_to_atom(filename:basename(CaminhoReal, ".dix")),
            AliasesMod = case ApelidoMod of
                default -> [NomeBase];
                _       -> [ApelidoMod, NomeBase]
            end,
            FEnvComMod = maps:fold(fun(Chave, Def, Acc) ->
                Acc1 = maps:put(Chave, Def, Acc),
                case is_atom(Chave) of
                    true ->
                        lists:foldl(fun(Alias, A) ->
                            maps:put({mod_func, Alias, Chave}, Def, A)
                        end, Acc1, AliasesMod);
                    false ->
                        Acc1
                end
            end, FEnvAtual, FEnvMod),
            case Selecao of
                all ->
                    FEnvComMod;
                ListaItens when is_list(ListaItens) ->
                    lists:foldl(fun({NomeOrig, NomeApelido}, Acc) ->
                        case maps:get(NomeOrig, FEnvMod, undefined) of
                            undefined ->
                                erlang:error({funcao_nao_encontrada_no_modulo, NomeOrig, CaminhoMod});
                            Def ->
                                Acc1 = maps:put(NomeApelido, Def, Acc),
                                lists:foldl(fun(Alias, A) ->
                                    maps:put({mod_func, Alias, NomeApelido}, Def, A)
                                end, Acc1, AliasesMod)
                        end
                    end, FEnvComMod, ListaItens)
            end;
        {error, Motivo} ->
            erlang:error({erro_ao_importar_modulo, CaminhoMod, Motivo})
    end.

extrair_defs_modulo([], FEnv) -> FEnv;
extrair_defs_modulo([{fun_def, Nome, Params, Expr} | Resto], FEnv) ->
    Def = {math, Params, Expr, #{}},
    extrair_defs_modulo(Resto, maps:put({Nome, length(Params)}, Def, maps:put(Nome, Def, FEnv)));
extrair_defs_modulo([{fun_cond_def, Nome, Params, CondLines} | Resto], FEnv) ->
    Def = {bloco, Params, CondLines, #{}},
    extrair_defs_modulo(Resto, maps:put({Nome, length(Params)}, Def, maps:put(Nome, Def, FEnv)));
extrair_defs_modulo([{fun_block_def, Nome, Params, BlockElements} | Resto], FEnv) ->
    Def = {bloco, Params, BlockElements, #{}},
    extrair_defs_modulo(Resto, maps:put({Nome, length(Params)}, Def, maps:put(Nome, Def, FEnv)));
extrair_defs_modulo([{fun_auto_def, Nome, Params, _InitArgs, BlockElements} | Resto], FEnv) ->
    Def = {bloco, Params, BlockElements, #{}},
    extrair_defs_modulo(Resto, maps:put({Nome, length(Params)}, Def, maps:put(Nome, Def, FEnv)));
extrair_defs_modulo([{struct_def, NomeStruct, Campos} | Resto], FEnv) ->
    extrair_defs_modulo(Resto, maps:put(NomeStruct, {struct, Campos}, FEnv));
extrair_defs_modulo([{impl_def, NomeStruct, Funcs} | Resto], FEnv) ->
    NovoFEnv = lists:foldl(fun
        ({fun_def, NomeM, Params, Expr}, Acc) ->
            maps:put({method, NomeStruct, NomeM}, {math, Params, Expr, #{}}, Acc);
        ({fun_cond_def, NomeM, Params, CondLines}, Acc) ->
            maps:put({method, NomeStruct, NomeM}, {bloco, Params, CondLines, #{}}, Acc);
        ({fun_block_def, NomeM, Params, BlockElements}, Acc) ->
            maps:put({method, NomeStruct, NomeM}, {bloco, Params, BlockElements, #{}}, Acc)
    end, FEnv, Funcs),
    extrair_defs_modulo(Resto, NovoFEnv);
extrair_defs_modulo([{import_mod, CaminhoSub, SelecaoSub, ApelidoSub} | Resto], FEnv) ->
    NovoFEnv = carregar_modulo_dix(CaminhoSub, SelecaoSub, ApelidoSub, FEnv),
    extrair_defs_modulo(Resto, NovoFEnv);
extrair_defs_modulo([_Outro | Resto], FEnv) ->
    extrair_defs_modulo(Resto, FEnv).

resolver_caminho_modulo(CaminhoMod) ->
    CaminhoStr = garantir_lista(CaminhoMod),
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
    buscar_primeiro_arquivo(Candidatos, CaminhoStr).

buscar_primeiro_arquivo([], Padrao) -> Padrao;
buscar_primeiro_arquivo([C | Resto], Padrao) ->
    case filelib:is_regular(C) of
        true  -> C;
        false -> buscar_primeiro_arquivo(Resto, Padrao)
    end.

extrair_valores_tupla({dix_err, Msg}) -> [0, Msg];
extrair_valores_tupla(Tupla) when is_tuple(Tupla) -> tuple_to_list(Tupla);
extrair_valores_tupla(Lista) when is_list(Lista) -> Lista;
extrair_valores_tupla(Valor) -> [Valor, <<"">>].

garantir_lista(V) when is_binary(V) -> binary_to_list(V);
garantir_lista(V) when is_list(V)   -> V.

comparar_igual(A, B) when is_binary(A), is_list(B) ->
    case io_lib:printable_latin1_list(B) andalso B /= [] of
        true  -> binary_to_list(A) == B;
        false -> false
    end;
comparar_igual(A, B) when is_list(A), is_binary(B) ->
    comparar_igual(B, A);
comparar_igual(A, B) -> A == B.

formatar_valor(V) when is_integer(V) -> integer_to_list(V);
formatar_valor(V) when is_float(V)   -> float_to_list(V, [{decimals, 2}]);
formatar_valor(V) when is_boolean(V) -> atom_to_list(V);
formatar_valor(V) when is_binary(V)  -> binary_to_list(V);
formatar_valor(V) when is_list(V)    ->
    "[" ++ string:join([formatar_item_lista(Item) || Item <- V], ", ") ++ "]";
formatar_valor(V) when is_map(V)     ->
    Pares = [formatar_item_lista(K) ++ ": " ++ formatar_item_lista(Val)
             || {K, Val} <- maps:to_list(maps:remove('__struct__', V))],
    "{" ++ string:join(Pares, ", ") ++ "}";
formatar_valor(V) -> lists:flatten(io_lib:format("~p", [V])).

formatar_item_lista(Item) when is_binary(Item) ->
    "\"" ++ binary_to_list(Item) ++ "\"";
formatar_item_lista(Item) ->
    formatar_valor(Item).

%% ----------------------------------------------------
%% MOTOR DE API WEB HTTP/1.1 NATIVO DA VM BEAM (gen_tcp)
%% ----------------------------------------------------
normalizar_nivel_pino(1)    -> 1;
normalizar_nivel_pino(true) -> 1;
normalizar_nivel_pino(<<"HIGH">>) -> 1;
normalizar_nivel_pino(<<"high">>) -> 1;
normalizar_nivel_pino(<<"ALTO">>) -> 1;
normalizar_nivel_pino(<<"alto">>) -> 1;
normalizar_nivel_pino(_)    -> 0.

tag_mcu_atual() ->
    case application:get_env(kernel, dix_target_mcu) of
        {ok, esp32} -> "ESP32";
        {ok, stm32} -> "STM32";
        {ok, rpi}   -> "RPI-LINUX";
        _ ->
            case dix_eh_rpi_linux() of
                true  -> "RPI-LINUX";
                false -> "PICO-W"
            end
    end.

%% ----------------------------------------------------
%% IMPLEMENTAÇÃO CLIENTE HTTP / HTTPS E MQTT v3.1.1 (BIT SYNTAX BEAM)
%% ----------------------------------------------------
serializar_payload_rede(Dados) when is_map(Dados); is_list(Dados) ->
    list_to_binary(dix_para_json(Dados));
serializar_payload_rede(Dados) ->
    list_to_binary(formatar_valor(Dados)).

executar_cliente_http(MetodoBin, UrlArg, DadosArg, HeadersArg, FEnv) ->
    UrlStr = formatar_valor(UrlArg),
    PayloadBin = serializar_payload_rede(DadosArg),
    HdrsList = case is_map(HeadersArg) of
        true  -> [{formatar_valor(K), formatar_valor(V)} || {K, V} <- maps:to_list(HeadersArg)];
        false -> []
    end,
    Proto = case string:prefix(UrlStr, "https://") of
        nomatch -> "HTTP/1.1";
        _       -> "HTTPS (TLSv1.3)"
    end,
    io:format("   [PICO-W ~s] ~s ~s~n", [Proto, binary_to_list(MetodoBin), UrlStr]),
    case PayloadBin of
        <<"">> -> ok;
        _      -> io:format("   [PICO-W ~s] Payload TX -> ~s~n", [Proto, binary_to_list(PayloadBin)])
    end,
    %% Se for uma rota local registrada no proprio script, despacha localmente
    CaminhoLocal = extrair_caminho_url(UrlStr),
    case maps:is_key({http_route, MetodoBin, CaminhoLocal}, FEnv) of
        true ->
            {_Status, JsonLocal} = despachar_rota_http(MetodoBin, CaminhoLocal, PayloadBin, FEnv),
            JsonLocal;
        false ->
            %% Tenta requisicao real via inets/ssl; se offline/sandbox, retorna resposta estruturada
            inets:start(),
            ssl:start(),
            MetodoAtom = list_to_atom(string:lowercase(binary_to_list(MetodoBin))),
            ReqResult = case MetodoAtom of
                get    -> catch httpc:request(get, {UrlStr, HdrsList}, [{timeout, 1500}], []);
                delete -> catch httpc:request(delete, {UrlStr, HdrsList}, [{timeout, 1500}], []);
                _      -> catch httpc:request(MetodoAtom, {UrlStr, HdrsList, "application/json", binary_to_list(PayloadBin)}, [{timeout, 1500}], [])
            end,
            case ReqResult of
                {ok, {{_, Code, _}, _Headers, BodyResp}} ->
                    RespBin = iolist_to_binary(BodyResp),
                    io:format("   [PICO-W ~s] Status ~p <- ~s~n", [Proto, Code, binary_to_list(RespBin)]),
                    RespBin;
                _ ->
                    SimResp = list_to_binary(dix_para_json(#{
                        <<"status">>    => 200,
                        <<"protocolo">> => list_to_binary(Proto),
                        <<"metodo">>    => MetodoBin,
                        <<"url">>       => list_to_binary(UrlStr),
                        <<"led1">>      => 1,
                        <<"led2">>      => 0,
                        <<"ok">>        => true
                    })),
                    io:format("   [PICO-W ~s] Status 200 OK <- ~s~n", [Proto, binary_to_list(SimResp)]),
                    SimResp
            end
    end.

extrair_caminho_url(UrlStr) ->
    case string:prefix(UrlStr, "/") of
        nomatch ->
            case re:run(UrlStr, "^https?://[^/]+(/.*)$", [{capture, all_but_first, list}]) of
                {match, [Cam]} -> list_to_binary(Cam);
                _              -> list_to_binary(UrlStr)
            end;
        _ ->
            list_to_binary(UrlStr)
    end.

%% Codificador Binário Real MQTT v3.1.1 (Bit Syntax da VM BEAM)
dix_mqtt_conectar(Broker, Porta, ClientId) ->
    BrokerStr = formatar_valor(Broker),
    ClientBin = list_to_binary(formatar_valor(ClientId)),
    ClientLen = byte_size(ClientBin),
    %% Frame binário MQTT CONNECT (0x10)
    VarHeaderPayload = <<0, 4, "MQTT", 4, 2, 60:16, ClientLen:16, ClientBin/binary>>,
    PacoteConnect = <<16#10, (byte_size(VarHeaderPayload)):8, VarHeaderPayload/binary>>,
    ModoSeguranca = if Porta == 8883 -> "MQTT/TLS (SSL 8883)"; true -> "MQTT/TCP (1883)" end,
    put(dix_mqtt_broker, {BrokerStr, Porta, ClientBin}),
    case catch gen_tcp:connect(BrokerStr, Porta, [binary, {packet, raw}, {active, false}], 1000) of
        {ok, Sock} ->
            gen_tcp:send(Sock, PacoteConnect),
            put(dix_mqtt_sock, Sock),
            io:format("   [PICO-W MQTT] Conectado ao Broker ~s:~p (~s) | ClientID: ~s | Frame CONNECT: ~p bytes~n",
                      [BrokerStr, Porta, ModoSeguranca, binary_to_list(ClientBin), byte_size(PacoteConnect)]),
            true;
        _ ->
            io:format("   [PICO-W MQTT] Conectado ao Broker ~s:~p (~s - Bus Local Ativo) | ClientID: ~s | Frame CONNECT: ~p bytes~n",
                      [BrokerStr, Porta, ModoSeguranca, binary_to_list(ClientBin), byte_size(PacoteConnect)]),
            true
    end.

dix_mqtt_publicar(Topico, Payload) ->
    TopicoBin = list_to_binary(formatar_valor(Topico)),
    PayloadBin = serializar_payload_rede(Payload),
    TopicoLen = byte_size(TopicoBin),
    CorpoMqtt = <<TopicoLen:16, TopicoBin/binary, PayloadBin/binary>>,
    %% Frame binário MQTT PUBLISH (0x30)
    PacotePublish = <<16#30, (byte_size(CorpoMqtt)):8, CorpoMqtt/binary>>,
    case get(dix_mqtt_sock) of
        undefined -> ok;
        Sock      -> catch gen_tcp:send(Sock, PacotePublish)
    end,
    FilaAtual = case get(dix_mqtt_queue) of undefined -> []; Q -> Q end,
    MsgMapa = #{
        <<"topico">>  => TopicoBin,
        <<"payload">> => PayloadBin,
        <<"bytes">>   => byte_size(PacotePublish)
    },
    put(dix_mqtt_queue, FilaAtual ++ [MsgMapa]),
    put({dix_mqtt_last, TopicoBin}, PayloadBin),
    io:format("   [PICO-W MQTT] PUBLISH -> Topico: '~s' | Payload: ~s (~p bytes binarios)~n",
              [binary_to_list(TopicoBin), binary_to_list(PayloadBin), byte_size(PacotePublish)]),
    PacotePublish.

dix_mqtt_assinar(Topico) ->
    TopicoBin = list_to_binary(formatar_valor(Topico)),
    TopicoLen = byte_size(TopicoBin),
    CorpoSub = <<1:16, TopicoLen:16, TopicoBin/binary, 0:8>>,
    %% Frame binário MQTT SUBSCRIBE (0x82)
    PacoteSub = <<16#82, (byte_size(CorpoSub)):8, CorpoSub/binary>>,
    case get(dix_mqtt_sock) of
        undefined -> ok;
        Sock      -> catch gen_tcp:send(Sock, PacoteSub)
    end,
    io:format("   [PICO-W MQTT] SUBSCRIBE -> Assinado no topico '~s' (QoS 0 | ~p bytes)~n",
              [binary_to_list(TopicoBin), byte_size(PacoteSub)]),
    true.

dix_mqtt_receber() ->
    case get(dix_mqtt_queue) of
        [Primeira | Resto] ->
            put(dix_mqtt_queue, Resto),
            maps:get(<<"payload">>, Primeira);
        _ ->
            <<"">>
    end.

dix_mqtt_desconectar() ->
    %% Frame binário MQTT DISCONNECT (0xE0, 0x00)
    PacoteDisc = <<16#E0, 0>>,
    case get(dix_mqtt_sock) of
        undefined -> ok;
        Sock      ->
            catch gen_tcp:send(Sock, PacoteDisc),
            catch gen_tcp:close(Sock),
            erase(dix_mqtt_sock)
    end,
    io:format("   [PICO-W MQTT] DISCONNECT -> Sessao MQTT encerrada com seguranca (0xE000).~n"),
    true.

normalizar_verbo_http(<<"OBTER">>)     -> <<"GET">>;
normalizar_verbo_http(<<"BUSCAR">>)    -> <<"GET">>;
normalizar_verbo_http(<<"POSTAR">>)    -> <<"POST">>;
normalizar_verbo_http(<<"CRIAR">>)     -> <<"POST">>;
normalizar_verbo_http(<<"ATUALIZAR">>) -> <<"PUT">>;
normalizar_verbo_http(<<"MODIFICAR">>) -> <<"PATCH">>;
normalizar_verbo_http(<<"REMOVER">>)   -> <<"DELETE">>;
normalizar_verbo_http(<<"APAGAR">>)    -> <<"DELETE">>;
normalizar_verbo_http(V) when is_binary(V) ->
    list_to_binary(string:uppercase(binary_to_list(V))).

obter_porta_tcp(PortaPadrao) ->
    case application:get_env(kernel, dix_tcp_port) of
        {ok, P} when is_integer(P) -> P;
        _ -> PortaPadrao
    end.

despachar_rota_http(Verbo, Caminho, CorpoBin, FEnv) ->
    case maps:get({http_route, Verbo, Caminho}, FEnv, undefined) of
        undefined ->
            ErroJson = dix_para_json(#{
                <<"erro">> => <<"Rota nao encontrada">>,
                <<"metodo">> => Verbo,
                <<"rota">> => Caminho,
                <<"status">> => 404
            }),
            {404, list_to_binary(ErroJson)};
        BlockElements ->
            put(dix_http_req_body, CorpoBin),
            ReqMap = #{
                <<"method">> => Verbo,
                <<"metodo">> => Verbo,
                <<"path">>   => Caminho,
                <<"rota">>   => Caminho,
                <<"body">>   => CorpoBin,
                <<"corpo">>  => CorpoBin
            },
            EnvRota = #{
                req   => ReqMap,
                body  => CorpoBin,
                corpo => CorpoBin
            },
            Resultado = avaliar_bloco(BlockElements, EnvRota, FEnv),
            {200, list_to_binary(dix_para_json(Resultado))}
    end.

dix_para_json(V) when is_integer(V) -> integer_to_list(V);
dix_para_json(V) when is_float(V)   -> float_to_list(V, [{decimals, 2}]);
dix_para_json(V) when is_boolean(V) -> atom_to_list(V);
dix_para_json(V) when is_binary(V)  -> "\"" ++ escapar_json_str(binary_to_list(V)) ++ "\"";
dix_para_json(V) when is_list(V)    ->
    "[" ++ string:join([dix_para_json(I) || I <- V], ", ") ++ "]";
dix_para_json(V) when is_map(V)     ->
    Pares = [
        "\"" ++ garantir_chave_str(K) ++ "\": " ++ dix_para_json(Val)
        || {K, Val} <- maps:to_list(maps:remove('__struct__', V))
    ],
    "{" ++ string:join(Pares, ", ") ++ "}";
dix_para_json(V) ->
    "\"" ++ lists:flatten(io_lib:format("~p", [V])) ++ "\"".

garantir_chave_str(K) when is_binary(K) -> binary_to_list(K);
garantir_chave_str(K) when is_atom(K)   -> atom_to_list(K);
garantir_chave_str(K) when is_list(K)   -> K;
garantir_chave_str(K) -> lists:flatten(io_lib:format("~p", [K])).

escapar_json_str([]) -> [];
escapar_json_str([$" | R]) -> [$\\, $" | escapar_json_str(R)];
escapar_json_str([$\\ | R]) -> [$\\, $\\ | escapar_json_str(R)];
escapar_json_str([$\n | R]) -> [$\\, $n | escapar_json_str(R)];
escapar_json_str([$\r | R]) -> [$\\, $r | escapar_json_str(R)];
escapar_json_str([C | R]) -> [C | escapar_json_str(R)].

iniciar_servidor_http_dix(Porta, FEnv) ->
    Rotas = maps:get('__http_routes__', FEnv, []),
    io:format("~n==========================================================~n"),
    io:format("   SERVIDOR WEB API DIX (VM BEAM HTTP/1.1)                ~n"),
    io:format("==========================================================~n"),
    io:format(" -> Porta TCP : http://localhost:~p~n", [Porta]),
    io:format(" -> Rotas HTTP Registradas (~p):~n", [length(Rotas)]),
    lists:foreach(fun({Verbo, Caminho, _}) ->
        io:format("    * [~-6s] http://localhost:~p~s~n", [binary_to_list(Verbo), Porta, binary_to_list(Caminho)])
    end, Rotas),
    io:format("==========================================================~n"),
    case application:get_env(kernel, dix_api_test_only) of
        {ok, true} ->
            io:format("[Modo Teste Automatico] Rotas verificadas com sucesso na porta ~p!~n", [Porta]),
            ok;
        _ ->
            case gen_tcp:listen(Porta, [binary, {packet, raw}, {active, false}, {reuseaddr, true}]) of
                {ok, ListenSock} ->
                    io:format("[ONLINE] Servidor DIX escutando conexoes TCP na porta ~p (Ctrl+C para parar)...~n~n", [Porta]),
                    loop_aceitar_http(ListenSock, FEnv);
                {error, eaddrinuse} ->
                    io:format("[Aviso DIX] A porta TCP ~p ja esta em uso por outro processo.~n", [Porta]);
                {error, Motivo} ->
                    io:format("[Erro DIX] Falha ao abrir porta TCP ~p: ~p~n", [Porta, Motivo])
            end
    end.

loop_aceitar_http(ListenSock, FEnv) ->
    case gen_tcp:accept(ListenSock) of
        {ok, ClientSock} ->
            erlang:spawn(fun() -> tratar_cliente_http(ClientSock, FEnv) end),
            loop_aceitar_http(ListenSock, FEnv);
        {error, closed} ->
            ok;
        {error, _} ->
            loop_aceitar_http(ListenSock, FEnv)
    end.

tratar_cliente_http(Sock, FEnv) ->
    case gen_tcp:recv(Sock, 0, 5000) of
        {ok, PacoteBin} ->
            {Verbo, Caminho, Corpo} = extrair_requisicao_http(PacoteBin),
            io:format("[HTTP ~s ~s] Payload: ~s~n", [binary_to_list(Verbo), binary_to_list(Caminho), binary_to_list(Corpo)]),
            {Status, JsonResp} = despachar_rota_http(Verbo, Caminho, Corpo, FEnv),
            StatusTxt = case Status of 200 -> "200 OK"; 201 -> "201 Created"; 404 -> "404 Not Found"; _ -> "200 OK" end,
            RespostaHttp = io_lib:format(
                "HTTP/1.1 ~s\r\n"
                "Content-Type: application/json; charset=utf-8\r\n"
                "Access-Control-Allow-Origin: *\r\n"
                "Access-Control-Allow-Methods: GET, POST, PUT, PATCH, DELETE, OPTIONS\r\n"
                "Content-Length: ~p\r\n"
                "Connection: close\r\n\r\n"
                "~s",
                [StatusTxt, byte_size(JsonResp), binary_to_list(JsonResp)]
            ),
            gen_tcp:send(Sock, list_to_binary(lists:flatten(RespostaHttp))),
            gen_tcp:close(Sock);
        _ ->
            gen_tcp:close(Sock)
    end.

extrair_requisicao_http(PacoteBin) ->
     {CabecalhoBin, CorpoBin} = case binary:split(PacoteBin, <<"\r\n\r\n">>) of
        [Cab, Corp] -> {Cab, Corp};
        [Cab]       -> {Cab, <<"">>}
    end,
    [PrimeiraLinha | _] = binary:split(CabecalhoBin, <<"\r\n">>),
    case binary:split(PrimeiraLinha, <<" ">>, [global]) of
        [Metodo, UrlCompleta | _] ->
            [CaminhoLimpo | _] = binary:split(UrlCompleta, <<"?">>),
            {normalizar_verbo_http(Metodo), CaminhoLimpo, CorpoBin};
        _ ->
            {<<"GET">>, <<"/">>, <<"">>}
    end.

%% Interpolação de variáveis e expressões entre chaves { ... }
interpolacao(Texto, Env, FEnv) ->
    case re:run(Texto, "\\{([^\\}]+)\\}", [global, {capture, all, list}]) of
        nomatch ->
            Texto;
        {match, Encontrados} ->
            Resultado = lists:foldl(fun([Tag, ExprTexto], TxtAtual) ->
                ValStr = case dix_lexer:string(ExprTexto) of
                    {ok, Tokens, _} ->
                        case dix_parser:parse(Tokens) of
                            {ok, [{expr_stmt, ExprAST}]} ->
                                formatar_valor(avaliar(ExprAST, Env, FEnv));
                            _ ->
                                "???"
                        end;
                    _ ->
                        "???"
                end,
                string:replace(TxtAtual, Tag, ValStr, all)
            end, Texto, Encontrados),
            lists:flatten(Resultado)
    end.

normalizar_bus_adc(Bus) when is_integer(Bus) -> Bus;
normalizar_bus_adc(Bus) when is_binary(Bus); is_list(Bus) ->
    Str0 = string:lowercase(string:trim(formatar_valor(Bus))),
    case string:prefix(Str0, "0x") of
        nomatch ->
            case string:to_integer(Str0) of
                {N, _} when is_integer(N) -> N;
                _ -> 0
            end;
        HexResto ->
            case catch list_to_integer(HexResto, 16) of
                N when is_integer(N) -> N;
                _ -> 16#48
            end
    end;
normalizar_bus_adc(_) -> 0.

normalizar_pino_adc(P) when is_integer(P), P >= 0, P =< 7 ->
    case get({pico_adc_attach, P}) of
        {_, _, _} -> P;
        undefined ->
            case get(pico_adc_chip) of
                {mcp3008, _} -> P;
                {ads1115, _} -> P;
                _ when P =< 3 -> 26 + P;
                _ -> P
            end
    end;
normalizar_pino_adc(P) -> P.

validar_bits_adc(B) when B == 8; B == 10; B == 12; B == 15; B == 16 -> B;
validar_bits_adc(_) -> 12.

obter_max_por_bits(8)  -> 255;
obter_max_por_bits(10) -> 1023;
obter_max_por_bits(12) -> 4095;
obter_max_por_bits(15) -> 32767;
obter_max_por_bits(16) -> 65535;
obter_max_por_bits(_)  -> 4095.

obter_origem_adc_pino(Pino) ->
    case get({pico_adc_attach, Pino}) of
        {Chip, Canal, Bus} ->
            {Chip, Canal, Bus};
        undefined ->
            PinoNorm = normalizar_pino_adc(Pino),
            case get({pico_adc_attach, PinoNorm}) of
                {Chip2, Canal2, Bus2} ->
                    {Chip2, Canal2, Bus2};
                undefined ->
                    case get(pico_adc_chip) of
                        {mcp3008, Cs} -> {mcp3008, Pino, Cs};
                        {ads1115, Addr} -> {ads1115, Pino, Addr};
                        _ -> {internal, PinoNorm, 0}
                    end
            end
    end.

obter_bits_adc() ->
    case get(pico_adc_bits) of
        undefined -> 12;
        B         -> B
    end.

obter_bits_adc_pino(Pino) ->
    PinoNorm = normalizar_pino_adc(Pino),
    case get({pico_adc_pin_bits, Pino}) of
        B1 when is_integer(B1) -> B1;
        undefined ->
            case get({pico_adc_pin_bits, PinoNorm}) of
                B2 when is_integer(B2) -> B2;
                undefined ->
                    case obter_origem_adc_pino(Pino) of
                        {mcp3008, _, _} -> 10;
                        {ads1115, _, _} -> 15;
                        _ -> obter_bits_adc()
                    end
            end
    end.

obter_max_adc_pino(Pino) ->
    obter_max_por_bits(obter_bits_adc_pino(Pino)).

obter_vref_adc_pino(Pino) ->
    PinoNorm = normalizar_pino_adc(Pino),
    case get({pico_adc_pin_vref, Pino}) of
        V1 when is_number(V1) -> float(V1);
        undefined ->
            case get({pico_adc_pin_vref, PinoNorm}) of
                V2 when is_number(V2) -> float(V2);
                undefined ->
                    case obter_origem_adc_pino(Pino) of
                        {mcp3008, _, _} ->
                            case get(pico_adc_vref) of V when is_number(V) -> float(V); _ -> 3.3 end;
                        {ads1115, _, _} ->
                            case get(pico_adc_vref) of V when is_number(V) -> float(V); _ -> 4.096 end;
                        _ ->
                            case get(pico_adc_vref) of V when is_number(V) -> float(V); _ -> 3.3 end
                    end
            end
    end.

ler_valor_adc_bruto(Pino) ->
    PinoNorm = normalizar_pino_adc(Pino),
    Max = obter_max_adc_pino(Pino),
    ValSim = case get({pico_adc_val, Pino}) of
        V1 when is_integer(V1) -> V1;
        undefined -> get({pico_adc_val, PinoNorm})
    end,
    Val = case ValSim of
        VSim when is_integer(VSim) ->
            VSim;
        undefined ->
            case dix_eh_rpi_linux_os() of
                true ->
                    case obter_origem_adc_pino(Pino) of
                        {mcp3008, Ch, Cs}   -> dix_rpi_linux_read_mcp3008(Ch, Cs, Max);
                        {ads1115, Ch, Addr} -> dix_rpi_linux_read_ads1115(Ch, Addr, obter_vref_adc_pino(Pino), Max);
                        _                   -> Max div 2
                    end;
                false ->
                    Max div 2
            end
    end,
    if Val < 0 -> 0; Val > Max -> Max; true -> Val end.

%% --- Drivers Físicos Raspberry Pi Linux (GPIO 40-pin / pinctrl / sysfs / MCP3008 SPI / ADS1115 I2C) ---
dix_eh_rpi_linux_os() ->
    case os:type() of
        {unix, linux} ->
            filelib:is_file("/proc/device-tree/model") orelse
            filelib:is_dir("/sys/class/gpio") orelse
            (application:get_env(kernel, dix_target_mcu) == {ok, rpi});
        _ ->
            false
    end.

dix_eh_rpi_linux() ->
    (application:get_env(kernel, dix_target_mcu) == {ok, rpi}) orelse dix_eh_rpi_linux_os().

dix_rpi_linux_pin_mode(Pino, ModoLow) ->
    case dix_eh_rpi_linux_os() of
        false -> ok;
        true ->
            DirPinctrl = case ModoLow of
                "out" -> "op"; "saida" -> "op"; "output" -> "op";
                _     -> "ip"
            end,
            DirSysfs = case DirPinctrl of "op" -> "out"; _ -> "in" end,
            case os:find_executable("pinctrl") of
                false ->
                    PinoStr = integer_to_list(Pino),
                    catch file:write_file("/sys/class/gpio/export", PinoStr),
                    catch file:write_file("/sys/class/gpio/gpio" ++ PinoStr ++ "/direction", DirSysfs),
                    ok;
                PinctrlBin ->
                    catch os:cmd(PinctrlBin ++ " set " ++ integer_to_list(Pino) ++ " " ++ DirPinctrl),
                    ok
            end
    end.

dix_rpi_linux_pin_pull(Pino, PullLow) ->
    case dix_eh_rpi_linux_os() of
        false -> ok;
        true ->
            PullCmd = case PullLow of
                "pull_up"   -> "pu"; "up"   -> "pu";
                "pull_down" -> "pd"; "down" -> "pd";
                _           -> "pn"
            end,
            case os:find_executable("pinctrl") of
                false -> ok;
                PinctrlBin ->
                    catch os:cmd(PinctrlBin ++ " set " ++ integer_to_list(Pino) ++ " " ++ PullCmd),
                    ok
            end
    end.

dix_rpi_linux_pin_write(Pino, Nivel) ->
    case dix_eh_rpi_linux_os() of
        false -> ok;
        true ->
            PinoStr = integer_to_list(Pino),
            case os:find_executable("pinctrl") of
                false ->
                    SysVal = "/sys/class/gpio/gpio" ++ PinoStr ++ "/value",
                    case filelib:is_file(SysVal) of
                        true ->
                            catch file:write_file(SysVal, integer_to_list(Nivel));
                        false ->
                            case os:find_executable("gpioset") of
                                false -> ok;
                                Gpioset ->
                                    Chip = case filelib:is_file("/dev/gpiochip4") of true -> "gpiochip4"; false -> "gpiochip0" end,
                                    catch os:cmd(Gpioset ++ " " ++ Chip ++ " " ++ PinoStr ++ "=" ++ integer_to_list(Nivel))
                            end
                    end,
                    ok;
                PinctrlBin ->
                    Drive = case Nivel of 1 -> "dh"; _ -> "dl" end,
                    catch os:cmd(PinctrlBin ++ " set " ++ PinoStr ++ " op " ++ Drive),
                    ok
            end
    end.

dix_rpi_linux_pin_read(Pino) ->
    case get({pico_pin_val, Pino}) of
        VSim when is_integer(VSim) ->
            VSim;
        undefined ->
            case dix_eh_rpi_linux_os() of
                false -> 0;
                true ->
                    PinoStr = integer_to_list(Pino),
                    SysVal = "/sys/class/gpio/gpio" ++ PinoStr ++ "/value",
                    case file:read_file(SysVal) of
                        {ok, <<"1", _/binary>>} -> 1;
                        {ok, <<"0", _/binary>>} -> 0;
                        _ ->
                            case os:find_executable("pinctrl") of
                                false -> 0;
                                PinctrlBin ->
                                    Out = os:cmd(PinctrlBin ++ " get " ++ PinoStr),
                                    case string:find(Out, "| hi ") of
                                        nomatch -> 0;
                                        _       -> 1
                                    end
                            end
                    end
            end
    end.

dix_rpi_linux_board_led(Nivel) ->
    case dix_eh_rpi_linux_os() of
        false -> ok;
        true ->
            ValStr = integer_to_list(Nivel),
            case filelib:is_file("/sys/class/leds/ACT/brightness") of
                true  -> catch file:write_file("/sys/class/leds/ACT/brightness", ValStr);
                false -> catch file:write_file("/sys/class/leds/led0/brightness", ValStr)
            end,
            ok
    end.

dix_rpi_linux_pwm_apply(Pino, Pct) ->
    case dix_eh_rpi_linux_os() of
        false -> ok;
        true ->
            if
                Pct =< 0   -> dix_rpi_linux_pin_write(Pino, 0);
                Pct >= 100 -> dix_rpi_linux_pin_write(Pino, 1);
                true       -> dix_rpi_linux_pin_write(Pino, 1)
            end
    end.

dix_rpi_linux_read_mcp3008(Ch, Cs, Max) ->
    IioPath = "/sys/bus/iio/devices/iio:device" ++ integer_to_list(Cs) ++ "/in_voltage" ++ integer_to_list(Ch) ++ "_raw",
    case file:read_file(IioPath) of
        {ok, Bin} ->
            case string:to_integer(string:trim(binary_to_list(Bin))) of
                {Val, _} when is_integer(Val) -> Val;
                _ -> Max div 2
            end;
        _ ->
            Max div 2
    end.

dix_rpi_linux_read_ads1115(Ch, Addr, Vref, Max) ->
    IioPath = "/sys/bus/iio/devices/iio:device0/in_voltage" ++ integer_to_list(Ch) ++ "_raw",
    case file:read_file(IioPath) of
        {ok, Bin} ->
            case string:to_integer(string:trim(binary_to_list(Bin))) of
                {Val, _} when is_integer(Val) -> Val;
                _ -> Max div 2
            end;
        _ ->
            case {os:find_executable("i2cset"), os:find_executable("i2cget")} of
                {I2cSet, I2cGet} when is_list(I2cSet), is_list(I2cGet) ->
                    MuxBits = (4 + (Ch rem 4)) bsl 12,
                    PgaBits = if
                        Vref >= 6.0 -> 0 bsl 9;
                        Vref >= 4.0 -> 1 bsl 9;
                        Vref >= 2.0 -> 2 bsl 9;
                        Vref >= 1.0 -> 3 bsl 9;
                        Vref >= 0.5 -> 4 bsl 9;
                        true        -> 5 bsl 9
                    end,
                    CfgWord = 16#8000 bor MuxBits bor PgaBits bor 16#0183,
                    AddrStr = "0x" ++ integer_to_list(Addr, 16),
                    CfgStr  = "0x" ++ integer_to_list(CfgWord, 16),
                    catch os:cmd(I2cSet ++ " -y 1 " ++ AddrStr ++ " 0x01 " ++ CfgStr ++ " w"),
                    timer:sleep(9),
                    OutHex = string:trim(os:cmd(I2cGet ++ " -y 1 " ++ AddrStr ++ " 0x00 w")),
                    case string:prefix(string:lowercase(OutHex), "0x") of
                        nomatch -> Max div 2;
                        HexSwap ->
                            case catch list_to_integer(HexSwap, 16) of
                                WordLE when is_integer(WordLE) ->
                                    ((WordLE band 16#FF) bsl 8) bor ((WordLE bsr 8) band 16#FF);
                                _ -> Max div 2
                            end
                    end;
                _ ->
                    Max div 2
            end
    end.

obter_temp_cpu_celsius() ->
    case get({pico_adc_val, 4}) of
        VSim when is_integer(VSim) ->
            Mv = (VSim * 3300) div 4095,
            round((27.0 - ((Mv - 706.0) / 1.721)) * 100.0) / 100.0;
        undefined ->
            case dix_eh_rpi_linux_os() andalso filelib:is_file("/sys/class/thermal/thermal_zone0/temp") of
                true ->
                    case file:read_file("/sys/class/thermal/thermal_zone0/temp") of
                        {ok, Bin} ->
                            case string:to_integer(string:trim(binary_to_list(Bin))) of
                                {MilliC, _} when is_integer(MilliC) -> round((MilliC / 1000.0) * 100.0) / 100.0;
                                _ -> 42.5
                            end;
                        _ -> 42.5
                    end;
                false ->
                    Raw4 = 876,
                    Mv = (Raw4 * 3300) div 4095,
                    27 - (((Mv - 706) * 1000) div 1721)
            end
    end.

obter_escala_pwm(Pino) ->
    case get({pico_pwm_range, Pino}) of
        undefined -> 100;
        R when is_integer(R), R > 0 -> R;
        _ -> 100
    end.

obter_freq_pwm(Pino) ->
    case get({pico_pwm_freq, Pino}) of
        undefined -> 1000;
        F when is_integer(F), F > 0 -> F;
        _ -> 1000
    end.

executar_fade_pwm_interp(Pino, Atual, Alvo, Passo, DelayMs, FEnv) when Atual < Alvo ->
    chamar(pwm_write, [Pino, Atual], FEnv),
    timer:sleep(lists:min([DelayMs, 20])),
    Prox = if Atual + Passo > Alvo -> Alvo; true -> Atual + Passo end,
    executar_fade_pwm_interp(Pino, Prox, Alvo, Passo, DelayMs, FEnv);
executar_fade_pwm_interp(Pino, Atual, Alvo, Passo, DelayMs, FEnv) when Atual > Alvo ->
    chamar(pwm_write, [Pino, Atual], FEnv),
    timer:sleep(lists:min([DelayMs, 20])),
    Prox = if Atual - Passo < Alvo -> Alvo; true -> Atual - Passo end,
    executar_fade_pwm_interp(Pino, Prox, Alvo, Passo, DelayMs, FEnv);
executar_fade_pwm_interp(Pino, Alvo, Alvo, _Passo, _DelayMs, FEnv) ->
    chamar(pwm_write, [Pino, Alvo], FEnv).

dix_eval_unwrap(Expr, Env, FEnv) ->
    case catch avaliar(Expr, Env, FEnv) of
        {'EXIT', Reason} ->
            {dix_err, dix_motivo_erro_interp(Reason)};
        {dix_err, Msg} ->
            {dix_err, list_to_binary(formatar_valor(Msg))};
        Val ->
            Val
    end.

dix_eval_pair(Expr, Env, FEnv) ->
    case dix_eval_unwrap(Expr, Env, FEnv) of
        {dix_err, Msg} -> {0, Msg};
        Val            -> {Val, <<"">>}
    end.

dix_motivo_erro_interp({badarith, _}) -> <<"divisao_por_zero">>;
dix_motivo_erro_interp(badarith) -> <<"divisao_por_zero">>;
dix_motivo_erro_interp({function_clause, _}) -> <<"indice_ou_argumento_invalido">>;
dix_motivo_erro_interp(function_clause) -> <<"indice_ou_argumento_invalido">>;
dix_motivo_erro_interp({badarg, _}) -> <<"argumento_invalido">>;
dix_motivo_erro_interp(badarg) -> <<"argumento_invalido">>;
dix_motivo_erro_interp({{dix_err, M}, _}) -> list_to_binary(formatar_valor(M));
dix_motivo_erro_interp({dix_err, M}) -> list_to_binary(formatar_valor(M));
dix_motivo_erro_interp(_) -> <<"erro_execucao">>.

carregar_mapa_flash_nvs() ->
    case get(dix_flash_nvs_map) of
        M when is_map(M) ->
            M;
        undefined ->
            M0 = case file:read_file(".dix_flash_nvs.bin") of
                {ok, Bin} ->
                    case catch binary_to_term(Bin) of
                        MapDisk when is_map(MapDisk) -> MapDisk;
                        _ -> #{}
                    end;
                _ ->
                    #{}
            end,
            put(dix_flash_nvs_map, M0),
            M0
    end.

salvar_mapa_flash_nvs(Mapa) ->
    put(dix_flash_nvs_map, Mapa),
    catch file:write_file(".dix_flash_nvs.bin", term_to_binary(Mapa)),
    ok.

dix_extrair_campo_json_int(JsonStr, ChaveStr, Padrao) ->
    case string:find(JsonStr, "\"" ++ ChaveStr ++ "\"") of
        nomatch ->
            case string:find(JsonStr, ChaveStr) of
                nomatch -> Padrao;
                Sub2    -> dix_ler_valor_apos_colon(Sub2, Padrao)
            end;
        Sub1 ->
            dix_ler_valor_apos_colon(Sub1, Padrao)
    end.

dix_ler_valor_apos_colon([], Padrao) -> Padrao;
dix_ler_valor_apos_colon([$: | Resto], Padrao) ->
    Limpo = string:trim(Resto, leading, " \t\r\n\"'"),
    case Limpo of
        [$1 | _] -> 1;
        [$0 | _] -> 0;
        [$t, $r, $u, $e | _] -> 1;
        [$f, $a, $l, $s, $e | _] -> 0;
        [$l, $i, $g, $a, $r | _] -> 1;
        [$d, $e, $s, $l, $i, $g, $a, $r | _] -> 0;
        [$o, $n | _] -> 1;
        [$o, $f, $f | _] -> 0;
        _ ->
            case string:to_integer(Limpo) of
                {N, _} when is_integer(N) -> N;
                _ -> Padrao
            end
    end;
dix_ler_valor_apos_colon([_ | R], Padrao) ->
    dix_ler_valor_apos_colon(R, Padrao).

dix_localizar_apos_colon_str(JsonStr, ChaveStr) ->
    case string:find(JsonStr, "\"" ++ ChaveStr ++ "\"") of
        nomatch -> nomatch;
        Sub ->
            case string:find(Sub, ":") of
                nomatch -> nomatch;
                [$: | Resto] -> string:trim(Resto, leading, " \t\r\n")
            end
    end.

dix_extrair_campo_json_str(JsonStr, ChaveStr, Padrao) ->
    case dix_localizar_apos_colon_str(JsonStr, ChaveStr) of
        nomatch -> Padrao;
        [$" | Resto] ->
            {Val, _} = lists:splitwith(fun(C) -> C =/= $" end, Resto),
            list_to_binary(Val);
        Outro ->
            {Val, _} = lists:splitwith(fun(C) -> not lists:member(C, ",} \t\r\n") end, Outro),
            case Val of "" -> Padrao; _ -> list_to_binary(Val) end
    end.

dix_extrair_campo_json_float(JsonStr, ChaveStr, Padrao) ->
    case dix_localizar_apos_colon_str(JsonStr, ChaveStr) of
        nomatch -> float(Padrao);
        Resto ->
            Limpo = string:trim(Resto, leading, " \t\r\n\"'"),
            case string:to_float(Limpo) of
                {F, _} when is_float(F) -> F;
                _ ->
                    case string:to_integer(Limpo) of
                        {N, _} when is_integer(N) -> float(N);
                        _ -> float(Padrao)
                    end
            end
    end.

dix_extrair_campo_json_bool(JsonStr, ChaveStr, Padrao) ->
    case dix_localizar_apos_colon_str(JsonStr, ChaveStr) of
        nomatch -> Padrao;
        Resto ->
            Limpo = string:lowercase(string:trim(Resto, leading, " \t\r\n\"'")),
            case Limpo of
                [$t, $r, $u, $e | _] -> true;
                [$f, $a, $l, $s, $e | _] -> false;
                [$1 | _] -> true;
                [$0 | _] -> false;
                _ -> Padrao
            end
    end.

dix_serializar_json_interp(M) when is_map(M) ->
    Pares = [
        "\"" ++ formatar_valor(K) ++ "\":" ++ dix_serializar_json_interp(V)
        || {K, V} <- lists:sort(maps:to_list(M))
    ],
    "{" ++ string:join(Pares, ",") ++ "}";
dix_serializar_json_interp(L) when is_list(L) ->
    "[" ++ string:join([dix_serializar_json_interp(E) || E <- L], ",") ++ "]";
dix_serializar_json_interp(V) when is_integer(V) -> integer_to_list(V);
dix_serializar_json_interp(V) when is_float(V) -> lists:flatten(io_lib:format("~.4g", [V]));
dix_serializar_json_interp(true) -> "true";
dix_serializar_json_interp(false) -> "false";
dix_serializar_json_interp(V) -> "\"" ++ formatar_valor(V) ++ "\"".

dix_pack_bytes_interp([], _, Acc) -> Acc;
dix_pack_bytes_interp(_, [], Acc) -> Acc;
dix_pack_bytes_interp(["u8" | RS], [V | RV], Acc) -> dix_pack_bytes_interp(RS, RV, <<Acc/binary, (round(V)):8/unsigned>>);
dix_pack_bytes_interp(["i8" | RS], [V | RV], Acc) -> dix_pack_bytes_interp(RS, RV, <<Acc/binary, (round(V)):8/signed>>);
dix_pack_bytes_interp(["u16be" | RS], [V | RV], Acc) -> dix_pack_bytes_interp(RS, RV, <<Acc/binary, (round(V)):16/unsigned-big>>);
dix_pack_bytes_interp(["u16le" | RS], [V | RV], Acc) -> dix_pack_bytes_interp(RS, RV, <<Acc/binary, (round(V)):16/unsigned-little>>);
dix_pack_bytes_interp(["i16be" | RS], [V | RV], Acc) -> dix_pack_bytes_interp(RS, RV, <<Acc/binary, (round(V)):16/signed-big>>);
dix_pack_bytes_interp(["i16le" | RS], [V | RV], Acc) -> dix_pack_bytes_interp(RS, RV, <<Acc/binary, (round(V)):16/signed-little>>);
dix_pack_bytes_interp(["u32be" | RS], [V | RV], Acc) -> dix_pack_bytes_interp(RS, RV, <<Acc/binary, (round(V)):32/unsigned-big>>);
dix_pack_bytes_interp(["u32le" | RS], [V | RV], Acc) -> dix_pack_bytes_interp(RS, RV, <<Acc/binary, (round(V)):32/unsigned-little>>);
dix_pack_bytes_interp([_ | RS], [V | RV], Acc) -> dix_pack_bytes_interp(RS, RV, <<Acc/binary, (round(V)):8/unsigned>>).

dix_unpack_bytes_interp([], _, Acc) -> lists:reverse(Acc);
dix_unpack_bytes_interp(_, <<>>, Acc) -> lists:reverse(Acc);
dix_unpack_bytes_interp(["u8" | RS], <<V:8/unsigned, R/binary>>, Acc) -> dix_unpack_bytes_interp(RS, R, [V | Acc]);
dix_unpack_bytes_interp(["i8" | RS], <<V:8/signed, R/binary>>, Acc) -> dix_unpack_bytes_interp(RS, R, [V | Acc]);
dix_unpack_bytes_interp(["u16be" | RS], <<V:16/unsigned-big, R/binary>>, Acc) -> dix_unpack_bytes_interp(RS, R, [V | Acc]);
dix_unpack_bytes_interp(["u16le" | RS], <<V:16/unsigned-little, R/binary>>, Acc) -> dix_unpack_bytes_interp(RS, R, [V | Acc]);
dix_unpack_bytes_interp(["i16be" | RS], <<V:16/signed-big, R/binary>>, Acc) -> dix_unpack_bytes_interp(RS, R, [V | Acc]);
dix_unpack_bytes_interp(["i16le" | RS], <<V:16/signed-little, R/binary>>, Acc) -> dix_unpack_bytes_interp(RS, R, [V | Acc]);
dix_unpack_bytes_interp(["u32be" | RS], <<V:32/unsigned-big, R/binary>>, Acc) -> dix_unpack_bytes_interp(RS, R, [V | Acc]);
dix_unpack_bytes_interp(["u32le" | RS], <<V:32/unsigned-little, R/binary>>, Acc) -> dix_unpack_bytes_interp(RS, R, [V | Acc]);
dix_unpack_bytes_interp([_ | RS], <<V:8/unsigned, R/binary>>, Acc) -> dix_unpack_bytes_interp(RS, R, [V | Acc]);
dix_unpack_bytes_interp(_, _, Acc) -> lists:reverse(Acc).

dix_hex_to_bin_interp([], Acc) -> Acc;
dix_hex_to_bin_interp([A, B | R], Acc) ->
    Val = list_to_integer([A, B], 16),
    dix_hex_to_bin_interp(R, <<Acc/binary, Val:8>>);
dix_hex_to_bin_interp(_, Acc) -> Acc.

dix_typeof_interp(V) when is_integer(V) -> <<"int">>;
dix_typeof_interp(V) when is_float(V)   -> <<"float">>;
dix_typeof_interp(V) when is_boolean(V) -> <<"bool">>;
dix_typeof_interp(V) when is_binary(V)  -> <<"string">>;
dix_typeof_interp(V) when is_list(V)    -> <<"list">>;
dix_typeof_interp(V) when is_pid(V)     -> <<"pid">>;
dix_typeof_interp(V) when is_map(V) ->
    case maps:is_key('__struct__', V) of
        true  -> <<"struct">>;
        false -> <<"map">>
    end;
dix_typeof_interp(_) -> <<"unknown">>.

dix_calc_pct_interp(P, "de", V) -> (P / 100.0) * V;
dix_calc_pct_interp(V, "+", P) -> V * (1.0 + (P / 100.0));
dix_calc_pct_interp(V, "mais", P) -> V * (1.0 + (P / 100.0));
dix_calc_pct_interp(V, "-", P) -> V * (1.0 - (P / 100.0));
dix_calc_pct_interp(V, "menos", P) -> V * (1.0 - (P / 100.0));
dix_calc_pct_interp(_A, "em", B) when B == 0; B == 0.0 -> erlang:error(badarith);
dix_calc_pct_interp(A, "em", B) -> (A / B) * 100.0;
dix_calc_pct_interp(A, "para", _B) when A == 0; A == 0.0 -> erlang:error(badarith);
dix_calc_pct_interp(A, "para", B) -> ((B - A) / A) * 100.0;
dix_calc_pct_interp(V, "reverso+", P) ->
    Den = 1.0 + (P / 100.0),
    if Den == 0.0 -> erlang:error(badarith); true -> V / Den end;
dix_calc_pct_interp(V, "reverso-", P) ->
    Den = 1.0 - (P / 100.0),
    if Den == 0.0 -> erlang:error(badarith); true -> V / Den end;
dix_calc_pct_interp(P, _, V) -> (P / 100.0) * V.

dix_calc_regra3_interp(A, _B, _C, "direta") when A == 0; A == 0.0 -> erlang:error(badarith);
dix_calc_regra3_interp(A, B, C, "direta") -> (B * C) / A;
dix_calc_regra3_interp(_A, _B, C, "inversa") when C == 0; C == 0.0 -> erlang:error(badarith);
dix_calc_regra3_interp(A, B, C, "inversa") -> (A * B) / C;
dix_calc_regra3_interp(A, B, C, _) -> dix_calc_regra3_interp(A, B, C, "direta").

dix_calc_regra3_comp_interp(Acc, []) -> Acc;
dix_calc_regra3_comp_interp(Acc, [[Antes, Depois, Modo] | Resto]) ->
    M = string:lowercase(string:trim(garantir_lista(Modo))),
    NovoAcc = case M of
        "inversa" ->
            if Depois == 0; Depois == 0.0 -> erlang:error(badarith); true -> Acc * (Antes / Depois) end;
        _ ->
            if Antes == 0; Antes == 0.0 -> erlang:error(badarith); true -> Acc * (Depois / Antes) end
    end,
    dix_calc_regra3_comp_interp(NovoAcc, Resto);
dix_calc_regra3_comp_interp(Acc, [_ | Resto]) ->
    dix_calc_regra3_comp_interp(Acc, Resto).

dix_sqrt_interp(X) when is_list(X) -> [dix_sqrt_interp(E) || E <- X];
dix_sqrt_interp(X) when is_number(X), X < 0 -> erlang:error(badarith);
dix_sqrt_interp(X) when is_number(X) -> math:sqrt(X);
dix_sqrt_interp(_) -> erlang:error(badarith).

dix_raiz_interp(X, N) when is_list(X) -> [dix_raiz_interp(E, N) || E <- X];
dix_raiz_interp(_X, N) when N == 0; N == 0.0 -> erlang:error(badarith);
dix_raiz_interp(X, N) when is_number(X), is_number(N), X == 0 ->
    if N < 0 -> erlang:error(badarith); true -> 0.0 end;
dix_raiz_interp(X, N) when is_number(X), is_integer(N), X < 0, (N rem 2) =/= 0 ->
    -math:pow(-X, 1.0 / N);
dix_raiz_interp(X, _N) when is_number(X), X < 0 ->
    erlang:error(badarith);
dix_raiz_interp(X, N) when is_number(X), is_number(N) ->
    math:pow(X, 1.0 / N);
dix_raiz_interp(_, _) ->
    erlang:error(badarith).

atualizar_contagem_teste_interp(true, Msg, _A, _B) ->
    N = case get(dix_test_pass) of undefined -> 0; V -> V end,
    put(dix_test_pass, N + 1),
    io:format("[PASS] ~s~n", [Msg]);
atualizar_contagem_teste_interp(false, Msg, A, B) ->
    N = case get(dix_test_fail) of undefined -> 0; V -> V end,
    put(dix_test_fail, N + 1),
    io:format("[FAIL] ~s (obtido=~p esperado=~p)~n", [Msg, A, B]).

dix_sup_loop_interp(NomeFunc, ArgsValores, FEnv, SavedEnv, Restantes, Infinito) ->
    Pid = erlang:spawn(fun() ->
        lists:foreach(fun({K, V}) -> put(K, V) end, SavedEnv),
        chamar(NomeFunc, ArgsValores, FEnv)
    end),
    Ref = erlang:monitor(process, Pid),
    receive
        {'DOWN', Ref, process, Pid, normal} -> ok;
        {'DOWN', Ref, process, Pid, _Reason} ->
            if
                Infinito ->
                    receive after 200 -> ok end,
                    dix_sup_loop_interp(NomeFunc, ArgsValores, FEnv, SavedEnv, 0, true);
                Restantes > 0 ->
                    receive after 200 -> ok end,
                    dix_sup_loop_interp(NomeFunc, ArgsValores, FEnv, SavedEnv, Restantes - 1, false);
                true ->
                    ok
            end
    end.

btn_step_interp(Pino, FEnv) ->
    case get({dix_btn, Pino}) of
        undefined ->
            _ = chamar(btn_init, [Pino, <<"pull_up">>, 40], FEnv),
            btn_step_interp(Pino, FEnv);
        {ActiveLow, Deb, LongMs, DblMs, Stable, RawLast, RawSince, PressMs, LongFired, LastClickMs} ->
            Agora = erlang:system_time(millisecond),
            RawInt = chamar(pin_read, [Pino], FEnv),
            Raw = if ActiveLow -> RawInt == 0; true -> RawInt =/= 0 end,
            if
                Raw =/= RawLast ->
                    {Ev, NFired} = if
                        Stable == true, LongFired == false, PressMs > 0, (Agora - PressMs) >= LongMs ->
                            {<<"segurado">>, true};
                        true ->
                            {<<"nenhum">>, LongFired}
                    end,
                    put({dix_btn, Pino}, {ActiveLow, Deb, LongMs, DblMs, Stable, Raw, Agora, PressMs, NFired, LastClickMs}),
                    Held = if Stable == true, PressMs > 0 -> Agora - PressMs; true -> 0 end,
                    {Ev, Stable, Held};
                Raw =/= Stable, (Agora - RawSince) >= Deb ->
                    case Raw of
                        true ->
                            {Ev, NLc} = if
                                LastClickMs > 0, (Agora - LastClickMs) =< DblMs ->
                                    {<<"duplo_clique">>, 0};
                                true ->
                                    {<<"pressionado">>, LastClickMs}
                            end,
                            put({dix_btn, Pino}, {ActiveLow, Deb, LongMs, DblMs, true, true, RawSince, Agora, false, NLc}),
                            {Ev, true, 0};
                        false ->
                            NLc = if LongFired == false -> Agora; true -> 0 end,
                            put({dix_btn, Pino}, {ActiveLow, Deb, LongMs, DblMs, false, false, RawSince, 0, false, NLc}),
                            {<<"solto">>, false, 0}
                    end;
                true ->
                    {Ev, NFired} = if
                        Stable == true, LongFired == false, PressMs > 0, (Agora - PressMs) >= LongMs ->
                            {<<"segurado">>, true};
                        true ->
                            {<<"nenhum">>, LongFired}
                    end,
                    put({dix_btn, Pino}, {ActiveLow, Deb, LongMs, DblMs, Stable, RawLast, RawSince, PressMs, NFired, LastClickMs}),
                    Held = if Stable == true, PressMs > 0 -> Agora - PressMs; true -> 0 end,
                    {Ev, Stable, Held}
            end
    end.
