-module(dix_sec_lint).
-export([verificar/1, verificar/2, verificar_ast/2, garantir_pasta_security/1]).
-compile({nowarn_unused_function, [contem_chamada/2]}).

%% ============================================================================
%% DIX SECURITY STATIC LINTER (AST) — GOVERNANCA POR PASTA SECURITY/ DO PROJETO
%% ============================================================================
%% Ao compilar um projeto, a DIX garante automaticamente a existencia da pasta
%% SECURITY/ no projeto (sem sobrescrever arquivos existentes):
%%   - SECURITY/policy.conf  (politica de auditoria do projeto: modo=dev|prod)
%%   - SECURITY/regras.dix   (template para regras de dominio do projeto)
%%
%% Precedencia de modo:
%%   1. Flag explicita na CLI (--prod / --strict-sec / --no-sec-lint)
%%   2. Arquivo SECURITY/policy.conf (chave modo=prod | modo=dev | modo=off)
%%   3. Padrao: dev (exibe avisos sem bloquear a compilacao)
%% ============================================================================

verificar(AST) ->
    ModoCli = case application:get_env(kernel, dix_sec_mode) of
        {ok, M} -> M;
        _       -> auto
    end,
    verificar(AST, ModoCli).

verificar(_AST, off) ->
    ok;
verificar(AST, ModoCli) ->
    garantir_pasta_security(ModoCli),
    Policy = ler_policy_conf(),
    Modo = resolver_modo(ModoCli, Policy),
    case Modo of
        off ->
            ok;
        _ ->
            AlvoMcu = case application:get_env(kernel, dix_target_pico) of
                {ok, true} -> true;
                _          -> false
            end,
            ExigirWdt = maps:get(exigir_wdt, Policy, true),
            Opts = #{modo => Modo, mcu => AlvoMcu, exigir_wdt => ExigirWdt},
            Achados = verificar_ast(AST, Opts),
            case Achados of
                [] ->
                    ok;
                _ ->
                    imprimir_relatorio(Achados, Modo),
                    ErrosCriticos = [A || A = {error, _, _, _, _} <- Achados],
                    case {Modo, ErrosCriticos} of
                        {prod, [_ | _]} -> {error, ErrosCriticos};
                        _               -> ok
                    end
            end
    end.

resolver_modo(prod, _Policy) -> prod;
resolver_modo(dev, _Policy)  -> dev;
resolver_modo(auto, Policy)  -> maps:get(modo, Policy, dev).

%% ============================================================================
%% CRIACAO AUTOMATICA E LEITURA DA PASTA SECURITY/ DO PROJETO
%% ============================================================================
garantir_pasta_security(ModoCli) ->
    DirSec = "SECURITY",
    ArqPolicy = filename:join(DirSec, "policy.conf"),
    ArqRegras = filename:join(DirSec, "regras.dix"),
    case filelib:is_dir(DirSec) of
        true  -> ok;
        false -> _ = file:make_dir(DirSec)
    end,
    case filelib:is_regular(ArqPolicy) of
        true -> ok;
        false ->
            ModoIni = case ModoCli of prod -> "prod"; _ -> "dev" end,
            ConteudoPolicy =
                "# Politica de Seguranca do Projeto DIX (SECURITY/policy.conf)\n"
                "# modo = dev  -> exibe avisos educativos sem bloquear o build\n"
                "# modo = prod -> bloqueia o build em falhas criticas (SEC001-SEC003)\n"
                "# modo = off  -> desativa o lint de seguranca neste projeto\n"
                "modo=" ++ ModoIni ++ "\n"
                "exigir_wdt=true\n",
            _ = file:write_file(ArqPolicy, list_to_binary(ConteudoPolicy)),
            io:format("[SECURITY] Pasta SECURITY/ criada automaticamente para este projeto.~n")
    end,
    case filelib:is_regular(ArqRegras) of
        true -> ok;
        false ->
            ConteudoRegras =
                "// ============================================================================\n"
                "// REGRAS DE DOMINIO E SEGURANCA DO PROJETO (SECURITY/regras.dix)\n"
                "// Edite este arquivo com os limites fisicos e politicas do SEU projeto.\n"
                "// Importe no seu codigo com: import \"SECURITY/regras\"\n"
                "// ============================================================================\n\n"
                "dentro_da_faixa(valor, minimo, maximo) = {\n"
                "    valor < minimo : false\n"
                "    valor > maximo : false\n"
                "    _ : true\n"
                "}\n\n"
                "validar_faixa(valor, minimo, maximo, padrao) = {\n"
                "    dentro_da_faixa(valor, minimo, maximo) == true : valor\n"
                "    _ : padrao\n"
                "}\n",
            _ = file:write_file(ArqRegras, list_to_binary(ConteudoRegras))
    end,
    ok.

ler_policy_conf() ->
    ArqPolicy = filename:join("SECURITY", "policy.conf"),
    case file:read_file(ArqPolicy) of
        {ok, Bin} ->
            Linhas = string:split(binary_to_list(Bin), "\n", all),
            lists:foldl(fun(Linha, Acc) ->
                L = string:trim(Linha),
                case L of
                    ""       -> Acc;
                    [$# | _] -> Acc;
                    _ ->
                        case string:split(L, "=") of
                            [K0, V0] ->
                                K = string:lowercase(string:trim(K0)),
                                V = string:lowercase(string:trim(V0)),
                                aplicar_chave_policy(K, V, Acc);
                            _ -> Acc
                        end
                end
            end, #{modo => dev, exigir_wdt => true}, Linhas);
        _ ->
            #{modo => dev, exigir_wdt => true}
    end.

aplicar_chave_policy("modo", "prod", Acc) -> maps:put(modo, prod, Acc);
aplicar_chave_policy("modo", "strict", Acc) -> maps:put(modo, prod, Acc);
aplicar_chave_policy("modo", "off", Acc) -> maps:put(modo, off, Acc);
aplicar_chave_policy("modo", "dev", Acc) -> maps:put(modo, dev, Acc);
aplicar_chave_policy("exigir_wdt", "false", Acc) -> maps:put(exigir_wdt, false, Acc);
aplicar_chave_policy("exigir_wdt", "true", Acc) -> maps:put(exigir_wdt, true, Acc);
aplicar_chave_policy(_, _, Acc) -> Acc.

%% ============================================================================
%% VARREDURA RECURSIVA DA AST REAL DO DIX
%% ============================================================================
verificar_ast(AST, Opts) ->
    Achados0 = inspecionar_lista_stmts(AST, script_global, false, Opts),
    AchadosMcu = case maps:get(mcu, Opts, false) of
        true -> checar_float_mcu(AST);
        false -> []
    end,
    dedup_ordem(lists:flatten([Achados0, AchadosMcu])).

inspecionar_lista_stmts(Stmts, Ctx, Protegido, Opts) when is_list(Stmts) ->
    AchadosClausulas = checar_fallback_bloco(Stmts, Ctx),
    AchadosItens = [inspecionar_no(S, Ctx, Protegido, Opts) || S <- Stmts],
    [AchadosClausulas | AchadosItens];
inspecionar_lista_stmts(Outro, Ctx, Protegido, Opts) ->
    inspecionar_no(Outro, Ctx, Protegido, Opts).

inspecionar_no({fun_def, Nome, _Params, Expr}, _Ctx, _Prot, Opts) ->
    inspecionar_no(Expr, Nome, false, Opts);
inspecionar_no({Tag, Nome, _Params, Corpo}, _Ctx, _Prot, Opts)
  when Tag == fun_cond_def; Tag == fun_block_def ->
    inspecionar_lista_stmts(Corpo, Nome, false, Opts);
inspecionar_no({Tag, Nome, _Params, InitArgs, Corpo}, _Ctx, _Prot, Opts)
  when Tag == fun_auto_def; Tag == fun_spawn_def ->
    [[inspecionar_no(A, Nome, false, Opts) || A <- InitArgs],
     inspecionar_lista_stmts(Corpo, Nome, false, Opts)];
inspecionar_no({impl_def, NomeStruct, Funcs}, _Ctx, _Prot, Opts) ->
    [inspecionar_no(F, NomeStruct, false, Opts) || F <- Funcs];
inspecionar_no({http_route, Verbo, Caminho, Block}, _Ctx, _Prot, Opts) ->
    CtxRota = list_to_atom(binary_to_list(Verbo) ++ " " ++ binary_to_list(Caminho)),
    inspecionar_lista_stmts(Block, CtxRota, false, Opts);

inspecionar_no({assign, NomeVar, ValorExpr}, Ctx, _Prot, Opts) ->
    A1 = checar_segredo_literal(NomeVar, ValorExpr, Ctx),
    A2 = checar_url_literal(NomeVar, ValorExpr, Ctx),
    [A1, A2, inspecionar_no(ValorExpr, Ctx, false, Opts)];

inspecionar_no({try_or, Expr, PadraoExpr}, Ctx, _Prot, Opts) ->
    [inspecionar_no(Expr, Ctx, true, Opts),
     inspecionar_no(PadraoExpr, Ctx, false, Opts)];

inspecionar_no({call, Nome, Args}, Ctx, Prot, Opts) when is_list(Args) ->
    A1 = checar_chamada_http(Nome, Args, Ctx),
    A2 = checar_chamada_wifi_ap(Nome, Args, Ctx),
    A3 = checar_chamada_sem_fallback(Nome, Prot, Ctx),
    Filhos = [inspecionar_no(Arg, Ctx, false, Opts) || Arg <- Args],
    [A1, A2, A3, Filhos];

inspecionar_no({clause_block, Cond, SubBlock}, Ctx, _Prot, Opts) ->
    [inspecionar_no(Cond, Ctx, false, Opts),
     inspecionar_lista_stmts(SubBlock, Ctx, false, Opts)];
inspecionar_no({clause, Cond, Res}, Ctx, _Prot, Opts) ->
    [inspecionar_no(Cond, Ctx, false, Opts),
     inspecionar_no(Res, Ctx, false, Opts)];
inspecionar_no({expr_stmt, Expr}, Ctx, Prot, Opts) ->
    inspecionar_no(Expr, Ctx, Prot, Opts);
inspecionar_no({list_iter, _Vars, Listas, Corpo}, Ctx, _Prot, Opts) ->
    [[inspecionar_no(L, Ctx, false, Opts) || L <- Listas],
     inspecionar_lista_stmts(Corpo, Ctx, false, Opts)];

inspecionar_no(Tupla, Ctx, Prot, Opts) when is_tuple(Tupla) ->
    [inspecionar_no(E, Ctx, Prot, Opts) || E <- tuple_to_list(Tupla)];
inspecionar_no(Lista, Ctx, Prot, Opts) when is_list(Lista) ->
    [inspecionar_no(E, Ctx, Prot, Opts) || E <- Lista];
inspecionar_no(_, _Ctx, _Prot, _Opts) ->
    [].

%% ============================================================================
%% REGRAS DE SEGURANCA
%% ============================================================================
desaspas(Bin) when is_binary(Bin) ->
    S = string:trim(binary_to_list(Bin)),
    case S of
        [$" | Resto] ->
            case lists:reverse(Resto) of
                [$" | MioloRev] -> lists:reverse(MioloRev);
                _               -> S
            end;
        _ ->
            S
    end.

%% SEC001: Credenciais literais hardcoded em variaveis sensiveis
checar_segredo_literal(NomeVar, ValorBin, Ctx) when is_atom(NomeVar), is_binary(ValorBin) ->
    NomeUp = string:uppercase(atom_to_list(NomeVar)),
    ValStr = string:trim(desaspas(ValorBin)),
    case eh_nome_sensivel(NomeUp) andalso ValStr =/= "" andalso not eh_placeholder(ValStr) of
        true ->
            [{error, "SEC001", Ctx,
              io_lib:format("Credencial literal hardcoded na variavel '~s'.", [NomeVar]),
              "Use \"\" como padrao e carregue o segredo via flash_read(...) (NVS) ou variavel de ambiente."}];
        false ->
            []
    end;
checar_segredo_literal(_, _, _) ->
    [].

eh_nome_sensivel(NomeUp) ->
    Palavras = ["SENHA", "PASSWORD", "PASS", "API_KEY", "APIKEY", "TOKEN", "SECRET", "PRIVATE_KEY"],
    lists:any(fun(P) -> string:find(NomeUp, P) =/= nomatch end, Palavras).

eh_placeholder(Str) ->
    Up = string:uppercase(Str),
    lists:any(fun(P) -> string:find(Up, P) =/= nomatch end,
              ["SUA_SENHA", "SEU_TOKEN", "CHANGE_ME", "EXEMPLO", "PLACEHOLDER", "YOUR_"]).

%% SEC002: URL http:// em atribuicoes ou chamadas HTTP
checar_url_literal(_NomeVar, ValorBin, Ctx) when is_binary(ValorBin) ->
    avaliar_url_http(desaspas(ValorBin), Ctx);
checar_url_literal(_, _, _) ->
    [].

checar_chamada_http(Nome, [UrlBin | _], Ctx)
  when (Nome == http_get orelse Nome == http_post orelse Nome == http_put
        orelse Nome == http_patch orelse Nome == http_delete),
       is_binary(UrlBin) ->
    avaliar_url_http(desaspas(UrlBin), Ctx);
checar_chamada_http(_, _, _) ->
    [].

avaliar_url_http(Str, Ctx) ->
    Lower = string:lowercase(string:trim(Str)),
    case lists:prefix("http://", Lower) of
        false ->
            [];
        true ->
            Resto = lists:nthtail(7, Lower),
            Host = extrair_host_url(Resto),
            case eh_host_local_ou_privado(Host) of
                true ->
                    [{warning, "SEC002", Ctx,
                      io_lib:format("URL HTTP sem TLS em rede local (~s).", [Str]),
                      "Aceito para LAN privada, mas prefira HTTPS se trafegar fora de rede isolada."}];
                false ->
                    [{error, "SEC002", Ctx,
                      io_lib:format("URL externa sem TLS (http://) detectada: ~s.", [Str]),
                      "Substitua por https:// para proteger credenciais e payloads em transito."}]
            end
    end.

extrair_host_url(Str) ->
    S1 = case string:split(Str, "/") of [H | _] -> H; _ -> Str end,
    case string:split(S1, ":") of [H2 | _] -> H2; _ -> S1 end.

eh_host_local_ou_privado("") -> true;
eh_host_local_ou_privado("localhost") -> true;
eh_host_local_ou_privado("127.0.0.1") -> true;
eh_host_local_ou_privado(Host) ->
    lists:prefix("10.", Host) orelse
    lists:prefix("192.168.", Host) orelse
    lists:prefix("172.16.", Host) orelse
    lists:prefix("172.17.", Host) orelse
    lists:prefix("172.18.", Host) orelse
    lists:prefix("172.19.", Host) orelse
    lists:prefix("172.2", Host) orelse
    lists:prefix("172.30.", Host) orelse
    lists:prefix("172.31.", Host) orelse
    lists:prefix("{", Host).

%% SEC003: wifi_ap com senha vazia ou menor que 8 caracteres (WPA2)
checar_chamada_wifi_ap(wifi_ap, [_Ssid, SenhaBin], Ctx) when is_binary(SenhaBin) ->
    case length(desaspas(SenhaBin)) < 8 of
        true ->
            [{error, "SEC003", Ctx,
              "wifi_ap() configurado com senha vazia ou menor que 8 caracteres.",
              "Defina uma senha WPA2 forte com pelo menos 8 caracteres no ponto de acesso."}];
        false ->
            []
    end;
checar_chamada_wifi_ap(_, _, _) ->
    [].

%% SEC101: Bloco com guardas condicionais sem clausula fallback '_ :'
checar_fallback_bloco(Stmts, Ctx) ->
    TemCond = lists:any(fun
        ({clause, Cond, _}) when Cond =/= default -> true;
        ({clause_block, Cond, _}) when Cond =/= default -> true;
        (_) -> false
    end, Stmts),
    TemDefault = lists:any(fun
        ({clause, default, _}) -> true;
        ({clause_block, default, _}) -> true;
        (_) -> false
    end, Stmts),
    case TemCond andalso (not TemDefault) of
        true ->
            [{warning, "SEC101", Ctx,
              "Bloco condicional com guardas ':' sem clausula fallback '_ :'.",
              "Adicione '_ : <valor_seguro>' para evitar excecoes em runtime caso nenhuma condicao case."}];
        false ->
            []
    end.

%% SEC102: Chamadas criticas de rede/hardware sem operador de protecao '??'
checar_chamada_sem_fallback(Nome, false, Ctx) ->
    Criticas = [http_get, http_post, http_put, http_patch, http_delete,
                wifi_connect, wifi_ap, dht_read_raw, ir_send_saved],
    case lists:member(Nome, Criticas) of
        true ->
            [{warning, "SEC102", Ctx,
              io_lib:format("Chamada critica '~s(...)' sem fallback '??'.", [Nome]),
              "Adicione '?? <padrao>' para impedir que falhas de rede/hardware derrubem o processo."}];
        false ->
            []
    end;
checar_chamada_sem_fallback(_, true, _) ->
    [].

%% MCU001: Alerta educativo quando ha literais float em alvo MCU (AtomVM v0.6.6)
checar_float_mcu(AST) ->
    case contem_float(AST) of
        true ->
            [{warning, "MCU001", script_global,
              "Uso de ponto flutuante (float) detectado em alvo MCU (ESP32/Pico W).",
              "Prefira aritmetica inteira (ex: mili-g, x10 ou x100) para maxima estabilidade na AtomVM v0.6.6."}];
        false ->
            []
    end.

contem_float({float, _}) -> true;
contem_float(L) when is_list(L) -> lists:any(fun contem_float/1, L);
contem_float(T) when is_tuple(T) -> contem_float(tuple_to_list(T));
contem_float(_) -> false.

contem_chamada({call, Nome, _}, Alvo) when Nome == Alvo -> true;
contem_chamada(T, Alvo) when is_tuple(T) ->
    lists:any(fun(E) -> contem_chamada(E, Alvo) end, tuple_to_list(T));
contem_chamada(L, Alvo) when is_list(L) ->
    lists:any(fun(E) -> contem_chamada(E, Alvo) end, L);
contem_chamada(_, _) ->
    false.

%% ============================================================================
%% FORMATACAO DO RELATORIO
%% ============================================================================
dedup_ordem(Lista) ->
    lists:reverse(lists:foldl(fun(Item, Acc) ->
        case lists:member(Item, Acc) of
            true  -> Acc;
            false -> [Item | Acc]
        end
    end, [], Lista)).

imprimir_relatorio(Achados, Modo) ->
    ModoTxt = case Modo of prod -> "PRODUCAO (--prod / SECURITY)"; _ -> "DEV (informativo)" end,
    io:format("~n--- [SEGURANCA DIX | modo: ~s] ---~n", [ModoTxt]),
    lists:foreach(fun({Sev, Cod, Ctx, Msg, Dica}) ->
        Tag = case {Sev, Modo} of
            {error, prod} -> "erro";
            {error, _}    -> "alerta-prod";
            _             -> "aviso"
        end,
        io:format("~s[~s]: ~s~n", [Tag, Cod, lists:flatten(Msg)]),
        io:format("  --> escopo: ~s~n", [Ctx]),
        io:format("   = dica: ~s~n~n", [Dica])
    end, Achados),
    io:format("------------------------------------------~n").
