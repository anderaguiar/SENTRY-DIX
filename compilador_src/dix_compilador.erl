-module(dix_compilador).
-export([setup/0, rodar/1, compilar/1, compilar/2, versao/0, cli/0, cli/1, analisar_codigo_dix/2]).
-compile({nowarn_unused_function, [gerar_helpers_bg_step_mcu/0, gerar_funcoes_step_mcu/1, montar_clausulas_fases_mcu/5, extrair_fases_loop_mcu/3, dividir_em_sleeps_mcu/3, contem_chamada_sleep/1]}).

-define(DIX_VERSION, "0.1.0").

%% ----------------------------------------------------
%% 0. INTERFACE DE LINHA DE COMANDO (CLI: dix <arquivo> [flags])
%% ----------------------------------------------------
cli() ->
    cli(init:get_plain_arguments()).

cli([]) ->
    mostrar_ajuda();
cli(["setup"]) ->
    setup();
cli(["--setup"]) ->
    setup();
cli(["--repl"]) ->
    iniciar_repl_dix();
cli(["repl"]) ->
    iniciar_repl_dix();
cli(Args) ->
    TemVersao = lists:member("-v", Args) orelse lists:member("--version", Args),
    TemAjuda  = lists:member("-h", Args) orelse lists:member("--help", Args),
    if
        TemVersao ->
            versao();
        TemAjuda ->
            mostrar_ajuda();
        true ->
            executar_cli_args(Args)
    end.

executar_cli_args(Args) ->
    ArgsLimpos = extrair_opcoes_globais_cli(Args),
    {Flags, Arquivos} = lists:partition(fun
        ([$- | _]) -> true;
        (_)        -> false
    end, ArgsLimpos),
    case Arquivos of
        [] ->
            mostrar_ajuda();
        [Arquivo | _] ->
            case filename:extension(Arquivo) of
                ".beam" ->
                    ModBeam = list_to_atom(filename:basename(Arquivo, ".beam")),
                    ModBeam:main();
                _ ->
                    ManterErl = lists:member("-erl", Flags) orelse lists:member("--erl", Flags),
                    Acoes = extrair_acoes_cli(Flags, []),
                    AcoesEfetivas = case Acoes of
                        [] -> [interpretar];
                        _  -> Acoes
                    end,
                    executar_acoes_cli(ordenar_acoes_cli(AcoesEfetivas), Arquivo, ManterErl)
            end
    end.

executar_acoes_cli([], _Arquivo, _ManterErl) ->
    ok;
executar_acoes_cli([Acao | Resto], Arquivo, ManterErl) ->
    Res = case Acao of
        compilar    -> compilar(Arquivo, ManterErl);
        interpretar -> rodar(Arquivo);
        executar    ->
            code:add_patha("build"),
            ModAtom = list_to_atom(filename:basename(Arquivo, ".dix")),
            ModAtom:main()
    end,
    case Res of
        {error, _} -> halt(1);
        _          -> executar_acoes_cli(Resto, Arquivo, ManterErl)
    end.

ordenar_acoes_cli(Acoes) ->
    Comp = [compilar || lists:member(compilar, Acoes)],
    Outras = [A || A <- Acoes, A =/= compilar],
    Comp ++ Outras.

extrair_opcoes_globais_cli([]) -> [];
extrair_opcoes_globais_cli([Flag, PortaStr | Resto])
  when Flag == "-p"; Flag == "--port"; Flag == "--porta" ->
    case string:to_integer(PortaStr) of
        {P, _} when is_integer(P) -> application:set_env(kernel, dix_tcp_port, P);
        _ -> ok
    end,
    extrair_opcoes_globais_cli(Resto);
extrair_opcoes_globais_cli(["--test" | Resto]) ->
    application:set_env(kernel, dix_api_test_only, true),
    extrair_opcoes_globais_cli(Resto);
extrair_opcoes_globais_cli([Flag, AlvoStr | Resto]) when Flag == "-target"; Flag == "--target" ->
    case string:lowercase(AlvoStr) of
        "pico" ->
            application:set_env(kernel, dix_target_pico, true),
            application:set_env(kernel, dix_target_mcu, pico_w);
        "pico_w" ->
            application:set_env(kernel, dix_target_pico, true),
            application:set_env(kernel, dix_target_mcu, pico_w);
        "esp32" ->
            application:set_env(kernel, dix_target_pico, true),
            application:set_env(kernel, dix_target_mcu, esp32);
        "stm32" ->
            application:set_env(kernel, dix_target_pico, true),
            application:set_env(kernel, dix_target_mcu, stm32);
        "rpi" ->
            application:set_env(kernel, dix_target_mcu, rpi);
        "raspberrypi" ->
            application:set_env(kernel, dix_target_mcu, rpi);
        _ ->
            ok
    end,
    extrair_opcoes_globais_cli(Resto);
extrair_opcoes_globais_cli([Flag | Resto]) when Flag == "--rpi"; Flag == "-rpi"; Flag == "--raspberrypi" ->
    application:set_env(kernel, dix_target_mcu, rpi),
    extrair_opcoes_globais_cli(Resto);
extrair_opcoes_globais_cli([Flag | Resto]) when Flag == "--pico"; Flag == "-pico"; Flag == "--mcu" ->
    application:set_env(kernel, dix_target_pico, true),
    application:set_env(kernel, dix_target_mcu, pico_w),
    extrair_opcoes_globais_cli(Resto);
extrair_opcoes_globais_cli([Flag | Resto]) when Flag == "--esp32"; Flag == "-esp32" ->
    application:set_env(kernel, dix_target_pico, true),
    application:set_env(kernel, dix_target_mcu, esp32),
    extrair_opcoes_globais_cli(Resto);
extrair_opcoes_globais_cli([Flag | Resto]) when Flag == "--stm32"; Flag == "-stm32" ->
    application:set_env(kernel, dix_target_pico, true),
    application:set_env(kernel, dix_target_mcu, stm32),
    extrair_opcoes_globais_cli(Resto);
extrair_opcoes_globais_cli([Flag | Resto]) when Flag == "--uf2"; Flag == "-uf2"; Flag == "--avm"; Flag == "-avm" ->
    application:set_env(kernel, dix_target_uf2, true),
    extrair_opcoes_globais_cli(Resto);
extrair_opcoes_globais_cli([Flag | Resto]) when Flag == "--no-typecheck"; Flag == "-no-typecheck"; Flag == "--no-types" ->
    application:set_env(kernel, dix_typecheck_mode, off),
    extrair_opcoes_globais_cli(Resto);
extrair_opcoes_globais_cli([Flag | Resto]) when Flag == "--warn-types"; Flag == "-warn-types" ->
    application:set_env(kernel, dix_typecheck_mode, warn),
    extrair_opcoes_globais_cli(Resto);
extrair_opcoes_globais_cli([Flag | Resto]) when Flag == "--show-types"; Flag == "-show-types" ->
    application:set_env(kernel, dix_show_types, true),
    extrair_opcoes_globais_cli(Resto);
extrair_opcoes_globais_cli([Flag | Resto]) when Flag == "--prod"; Flag == "-prod"; Flag == "--strict-sec"; Flag == "-strict-sec" ->
    application:set_env(kernel, dix_sec_mode, prod),
    extrair_opcoes_globais_cli(Resto);
extrair_opcoes_globais_cli([Flag | Resto]) when Flag == "--no-sec-lint"; Flag == "-no-sec-lint" ->
    application:set_env(kernel, dix_sec_mode, off),
    extrair_opcoes_globais_cli(Resto);
extrair_opcoes_globais_cli([Flag | Resto]) when Flag == "--no-wdt"; Flag == "-no-wdt" ->
    application:set_env(kernel, dix_wdt_auto, false),
    extrair_opcoes_globais_cli(Resto);
extrair_opcoes_globais_cli([H | Resto]) ->
    [H | extrair_opcoes_globais_cli(Resto)].

extrair_acoes_cli([], Acc) ->
    lists:reverse(Acc);
extrair_acoes_cli([Flag | Resto], Acc)
  when Flag == "-i"; Flag == "--interpretar"; Flag == "--interpret" ->
    NovoAcc = case lists:member(interpretar, Acc) of
        true  -> Acc;
        false -> [interpretar | Acc]
    end,
    extrair_acoes_cli(Resto, NovoAcc);
extrair_acoes_cli([Flag | Resto], Acc)
  when Flag == "-c"; Flag == "--compilar"; Flag == "--compiler"; Flag == "-erl"; Flag == "--erl" ->
    NovoAcc = case lists:member(compilar, Acc) of
        true  -> Acc;
        false -> [compilar | Acc]
    end,
    extrair_acoes_cli(Resto, NovoAcc);
extrair_acoes_cli([Flag | Resto], Acc)
  when Flag == "-r"; Flag == "--run"; Flag == "--executar" ->
    NovoAcc = case lists:member(executar, Acc) of
        true  -> Acc;
        false -> [executar | Acc]
    end,
    extrair_acoes_cli(Resto, NovoAcc);
extrair_acoes_cli([Outra | Resto], Acc) ->
    io:format("[Aviso DIX] Flag desconhecida ignorada: ~s~n", [Outra]),
    extrair_acoes_cli(Resto, Acc).

versao() ->
    io:format("~nDIX Language v~s (Erlang/OTP BEAM VM)~n", [?DIX_VERSION]),
    io:format("Criador: Anderson Roberto de Aguiar~n"),
    io:format("Slogan : \"Uma linguagem que 'fala' de forma clara e direta o que o hardware deve fazer.\"~n~n").

iniciar_repl_dix() ->
    io:format("~nDIX ~s — Terminal Interativo (digite 'sair' para encerrar)~n", [?DIX_VERSION]),
    loop_repl_dix([]).

loop_repl_dix(Historico) ->
    case io:get_line("dix> ") of
        eof ->
            io:format("~nAte logo!~n"),
            ok;
        LinhaCrua ->
            Linha = string:trim(LinhaCrua),
            case Linha of
                "" ->
                    loop_repl_dix(Historico);
                "sair" ->
                    io:format("Ate logo!~n"),
                    ok;
                "exit" ->
                    io:format("Ate logo!~n"),
                    ok;
                _ ->
                    NovoHist = Historico ++ [Linha],
                    Codigo = string:join(NovoHist, "\n") ++ "\n",
                    case analisar_codigo_dix("<repl>", Codigo) of
                        {ok, AST} ->
                            try dix_interpretador:executar(AST) of
                                _ -> loop_repl_dix(NovoHist)
                            catch
                                Class:Reason ->
                                    reportar_erro_execucao_dix("<repl>", Codigo, Class, Reason),
                                    loop_repl_dix(Historico)
                            end;
                        {error, _} ->
                            loop_repl_dix(Historico)
                    end
            end
    end.

mostrar_ajuda() ->
    io:format("~nUso: dix <arquivo.dix> [-i] [--interpretar] [-c] [--compilar] [--compiler] [-erl] [-v] [--version]~n"),
    io:format("  -i             : Interpreta o arquivo .dix~n"),
    io:format("  --interpretar  : Interpreta o arquivo .dix~n"),
    io:format("  -c             : Compila o arquivo .dix (.beam)~n"),
    io:format("  --compilar     : Compila o arquivo .dix (.beam)~n"),
    io:format("  --compiler     : Compila o arquivo .dix (.beam)~n"),
    io:format("  -erl           : Compila o arquivo .dix (.erl e .beam)~n"),
    io:format("  --show-types   : Mostra a tabela de tipos inferidos estaticamente~n"),
    io:format("  --warn-types   : Mostra avisos de tipo sem bloquear execucao/compilacao~n"),
    io:format("  --no-typecheck : Desativa a verificacao estatica de tipos~n"),
    io:format("  setup          : Prepara/recompila o Lexer, Parser e Compilador~n"),
    io:format("  --version / -v : Mostra a versao atual da linguagem DIX~n~n"),
    io:format("Exemplos:~n"),
    io:format("  dix app.dix -i~n"),
    io:format("  dix app.dix -c~n"),
    io:format("  dix app.dix -i -c~n"),
    io:format("  dix app.dix -i -c -erl~n"),
    io:format("  dix app.dix --interpretar --compilar~n"),
    io:format("  dix app.dix --compilar~n"),
    io:format("  dix app.dix --compiler --interpretar~n"),
    io:format("  dix -v~n~n").

%% ----------------------------------------------------
%% 1. SETUP E INTERPRETADOR
%% ----------------------------------------------------
setup() ->
    leex:file("dix_lexer.xrl"),
    c:c(dix_lexer),
    yecc:file("dix_parser.yrl"),
    c:c(dix_parser),
    c:c(dix_verificador),
    c:c(dix_interpretador),
    c:c(dix_compilador),
    io:format("~n[OK] Compilador DIX pronto para uso!~n").

rodar(NomeArquivo) ->
    Caminho = resolver_caminho(NomeArquivo),
    case file:read_file(Caminho) of
        {ok, Binario} ->
            Codigo = binary_to_list(Binario) ++ "\n",
            case analisar_codigo_dix(Caminho, Codigo) of
                {ok, AST} ->
                    dix_sec_lint:garantir_pasta_security(case application:get_env(kernel, dix_sec_mode) of {ok, M0} -> M0; _ -> auto end),
                    case dix_verificador:verificar(AST) of
                        ok ->
                            case dix_sec_lint:verificar(AST) of
                                {error, ErrosSec} ->
                                    {error, ErrosSec};
                                ok ->
                                    try dix_interpretador:executar(AST) of
                                        ResExec -> ResExec
                                    catch
                                        Class:Reason ->
                                            reportar_erro_execucao_dix(Caminho, Codigo, Class, Reason),
                                            {error, {execucao, Reason}}
                                    end
                            end;
                        {error, Erros} ->
                            {error, Erros}
                    end;
                {error, Erro} ->
                    {error, Erro}
            end;
        {error, Motivo} ->
            reportar_erro_arquivo_dix(Caminho, Motivo),
            {error, Motivo}
    end.

%% ----------------------------------------------------
%% 2. O COMPILADOR
%% ----------------------------------------------------
compilar(NomeArquivo) ->
    compilar(NomeArquivo, false).

compilar(NomeArquivo, ManterErl) ->
    Caminho = resolver_caminho(NomeArquivo),
    case file:read_file(Caminho) of
        {ok, Binario} ->
            Codigo = binary_to_list(Binario) ++ "\n",
            case analisar_codigo_dix(Caminho, Codigo) of
                {ok, AST} ->
                    dix_sec_lint:garantir_pasta_security(case application:get_env(kernel, dix_sec_mode) of {ok, M0} -> M0; _ -> auto end),
                    case dix_verificador:verificar(AST) of
                        {error, Erros} ->
                            {error, Erros};
                        ok ->
                            case dix_sec_lint:verificar(AST) of
                                {error, ErrosSec} ->
                                    {error, ErrosSec};
                                ok ->
                                    compilar_ast(Caminho, AST, ManterErl)
                            end
                    end;
                {error, Erro} ->
                    {error, Erro}
            end;
        {error, Motivo} ->
            reportar_erro_arquivo_dix(Caminho, Motivo),
            {error, Motivo}
    end.

%% ----------------------------------------------------
%% 2B. DIAGNOSTICO AMIGAVEL DE ERROS (ESTILO RUST / PYTHON)
%% ----------------------------------------------------
analisar_codigo_dix(Caminho, Codigo) ->
    case dix_lexer:string(Codigo) of
        {ok, Tokens, _} ->
            try dix_parser:parse(Tokens) of
                {ok, AST} ->
                    {ok, AST};
                {error, {Linha, dix_parser, MsgParts}} ->
                    reportar_erro_sintaxe_dix(Caminho, Codigo, Linha, MsgParts),
                    {error, {sintaxe, Linha, MsgParts}};
                {error, OutroErro} ->
                    reportar_erro_generico_dix(Caminho, Codigo, 1, OutroErro),
                    {error, OutroErro}
            catch
                error:function_clause:Stack ->
                    LinhaEst = estimar_linha_erro_parametro(Tokens),
                    reportar_erro_parametro_dix(Caminho, Codigo, LinhaEst, {function_clause, Stack}),
                    {error, {sintaxe_parametro, LinhaEst}};
                Class:Reason ->
                    reportar_erro_generico_dix(Caminho, Codigo, 1, {Class, Reason}),
                    {error, {Class, Reason}}
            end;
        {error, {Linha, dix_lexer, Detalhe}, _} ->
            reportar_erro_lexico_dix(Caminho, Codigo, Linha, Detalhe),
            {error, {lexico, Linha, Detalhe}};
        {error, OutroLex} ->
            reportar_erro_generico_dix(Caminho, Codigo, 1, OutroLex),
            {error, OutroLex}
    end.

reportar_erro_arquivo_dix(Caminho, Motivo) ->
    io:format("~nerro[E000]: Nao foi possivel abrir o arquivo '~s'~n", [Caminho]),
    Ajuda = case Motivo of
        enoent -> "Verifique se o caminho e o nome do arquivo .dix estao corretos.";
        eacces -> "Sem permissao de leitura no arquivo. Verifique as permissoes da pasta.";
        eisdir -> "O caminho informado e uma pasta, nao um arquivo .dix.";
        _      -> "Verifique se o arquivo existe e pode ser lido."
    end,
    io:format("   = ajuda: ~s~n", [Ajuda]),
    io:format("   = erro original: ~p~n~n", [Motivo]).

reportar_erro_lexico_dix(Caminho, Codigo, Linha, Detalhe) ->
    Linhas = dividir_linhas_dix(Codigo),
    TextoLinha = obter_linha_dix(Linhas, Linha),
    {TokenAlvo, DescCurta, Ajuda} = diagnosticar_lexico_dix(Detalhe, TextoLinha),
    Col = localizar_coluna_dix(TextoLinha, TokenAlvo),
    Largura = max(1, length(TokenAlvo)),
    ErrOrig = lists:flatten(io_lib:format("~p", [{Linha, dix_lexer, Detalhe}])),
    imprimir_diagnostico_rust(
        "E001", DescCurta, Caminho, Linha, Col, Linhas,
        Largura, "caractere/token invalido aqui", Ajuda, ErrOrig
    ).

reportar_erro_sintaxe_dix(Caminho, Codigo, Linha, MsgParts) ->
    Linhas = dividir_linhas_dix(Codigo),
    {TokenBruto, MsgOriginal} = extrair_token_parser_dix(MsgParts),
    case inspecionar_causa_linha_anterior_dix(Linhas, Linha, TokenBruto) of
        {ok, LinhaReal, ColReal, LargReal, DescCurta, RotuloSeta, Ajuda} ->
            ErrOrigExt = lists:flatten(io_lib:format("~s (detectado pelo parser na linha ~p)", [MsgOriginal, Linha])),
            imprimir_diagnostico_rust(
                "E002", DescCurta, Caminho, LinhaReal, ColReal, Linhas,
                LargReal, RotuloSeta, Ajuda, ErrOrigExt
            );
        none ->
            LinhaRef = case TokenBruto == "" andalso Linha > 1 of
                true  -> achar_ultima_linha_codigo_dix(Linhas, Linha);
                false -> Linha
            end,
            TextoLinha = obter_linha_dix(Linhas, LinhaRef),
            {DescCurta, RotuloSeta, Ajuda} = case TokenBruto of
                "" -> diagnosticar_eof_dix(Linhas, LinhaRef);
                _  -> diagnosticar_sintaxe_dix(TokenBruto, TextoLinha, LinhaRef)
            end,
            {Col, Largura} = case TokenBruto of
                "" ->
                    ColFim = max(1, length(string:trim(TextoLinha, trailing)) + 1),
                    {ColFim, 1};
                _ ->
                    {localizar_coluna_dix(TextoLinha, TokenBruto), max(1, length(TokenBruto))}
            end,
            imprimir_diagnostico_rust(
                "E002", DescCurta, Caminho, LinhaRef, Col, Linhas,
                Largura, RotuloSeta, Ajuda, MsgOriginal
            )
    end.

%% Remove comentarios //... e conteudo dentro de "..." para contar delimitadores com precisao
limpar_linha_para_analise_dix(Linha) ->
    limpar_linha_loop(Linha, false, []).

limpar_linha_loop([], _EmStr, Acc) ->
    lists:reverse(Acc);
limpar_linha_loop([$/, $/ | _], false, Acc) ->
    lists:reverse(Acc);
limpar_linha_loop([$" | R], false, Acc) ->
    limpar_linha_loop(R, true, [$  | Acc]);
limpar_linha_loop([$" | R], true, Acc) ->
    limpar_linha_loop(R, false, [$  | Acc]);
limpar_linha_loop([_ | R], true, Acc) ->
    limpar_linha_loop(R, true, [$  | Acc]);
limpar_linha_loop([C | R], false, Acc) ->
    limpar_linha_loop(R, false, [C | Acc]).

contar_char_dix(Str, Ch) ->
    length([C || C <- Str, C == Ch]).

achar_ultima_linha_codigo_dix(_Linhas, N) when N =< 1 ->
    1;
achar_ultima_linha_codigo_dix(Linhas, N) ->
    L = string:trim(obter_linha_dix(Linhas, N)),
    case L == "" orelse string:prefix(L, "//") =/= nomatch of
        true  -> achar_ultima_linha_codigo_dix(Linhas, N - 1);
        false -> N
    end.

inspecionar_causa_linha_anterior_dix(_Linhas, Linha, _Tok) when Linha =< 1 ->
    none;
inspecionar_causa_linha_anterior_dix(Linhas, Linha, TokenBruto) ->
    %% Se o erro foi no proprio inicio de um token da linha atual (ex.: 'out', nome, '}', EOF),
    %% verifica se a linha de codigo anterior deixou parentese/colchete aberto ou operador pendente.
    LinhaAnt = achar_ultima_linha_codigo_dix(Linhas, Linha - 1),
    TextoAnt = obter_linha_dix(Linhas, LinhaAnt),
    TextoAntTrim = string:trim(TextoAnt, trailing),
    LimpaAnt = limpar_linha_para_analise_dix(TextoAntTrim),
    AbreP = contar_char_dix(LimpaAnt, $(),
    FechaP = contar_char_dix(LimpaAnt, $)),
    AbreC = contar_char_dix(LimpaAnt, $[),
    FechaC = contar_char_dix(LimpaAnt, $]),
    ColFim = max(1, length(TextoAntTrim) + 1),
    if
        AbreP > FechaP ->
            Faltam = AbreP - FechaP,
            Fech = lists:duplicate(Faltam, $)),
            Sug = TextoAntTrim ++ Fech,
            Ajuda = lists:flatten(io_lib:format(
                "Feche o parentese '~s' aberto nesta linha. Sugestao:~n         ~s",
                [Fech, Sug]
            )),
            {ok, LinhaAnt, ColFim, 1,
             "Faltou fechar parentese ')' nesta linha",
             lists:flatten(io_lib:format("faltou '~s' aqui", [Fech])),
             Ajuda};
        AbreC > FechaC ->
            Faltam = AbreC - FechaC,
            Fech = lists:duplicate(Faltam, $]),
            Sug = TextoAntTrim ++ Fech,
            Ajuda = lists:flatten(io_lib:format(
                "Feche o colchete '~s' aberto nesta linha. Sugestao:~n         ~s",
                [Fech, Sug]
            )),
            {ok, LinhaAnt, ColFim, 1,
             "Faltou fechar colchete ']' nesta linha",
             lists:flatten(io_lib:format("faltou '~s' aqui", [Fech])),
             Ajuda};
        TokenBruto =/= "" ->
            LimpaTrim = string:trim(LimpaAnt, trailing),
            case termina_com_operador_pendente_dix(LimpaTrim) of
                {true, OpStr} ->
                    ColOp = max(1, length(TextoAntTrim) - length(OpStr) + 1),
                    Ajuda = lists:flatten(io_lib:format(
                        "Complete a expressao apos '~s' na linha ~p (ex.: ~s valor) ou remova o operador sobrando.",
                        [OpStr, LinhaAnt, TextoAntTrim]
                    )),
                    {ok, LinhaAnt, ColOp, max(1, length(OpStr)),
                     lists:flatten(io_lib:format("Expressao incompleta terminando em '~s'", [OpStr])),
                     lists:flatten(io_lib:format("faltou um valor apos '~s'", [OpStr])),
                     Ajuda};
                false ->
                    none
            end;
        true ->
            none
    end.

termina_com_operador_pendente_dix("") -> false;
termina_com_operador_pendente_dix(Str) ->
    Ops = ["==", "!=", "<=", ">=", "+", "-", "*", "/", "%", "="],
    checar_sufixos_ops_dix(Str, Ops).

checar_sufixos_ops_dix(_Str, []) -> false;
checar_sufixos_ops_dix(Str, [Op | Resto]) ->
    LenS = length(Str),
    LenO = length(Op),
    case LenS >= LenO andalso lists:nthtail(LenS - LenO, Str) == Op of
        true  -> {true, Op};
        false -> checar_sufixos_ops_dix(Str, Resto)
    end.

diagnosticar_eof_dix(Linhas, LinhaRef) ->
    {AbertasChave, UltChave} = rastrear_delimitador_aberto_dix(Linhas, 1, LinhaRef, ${, $}, 0, 0),
    {AbertasParen, UltParen} = rastrear_delimitador_aberto_dix(Linhas, 1, LinhaRef, $(, $), 0, 0),
    {AbertasColch, UltColch} = rastrear_delimitador_aberto_dix(Linhas, 1, LinhaRef, $[, $], 0, 0),
    if
        AbertasChave > 0 ->
            {lists:flatten(io_lib:format("Faltou fechar ~p chave(s) '}' no bloco aberto na linha ~p", [AbertasChave, UltChave])),
             "esperava '}' para fechar o bloco",
             lists:flatten(io_lib:format("Adicione '~s' ao final do bloco aberto na linha ~p.", [lists:duplicate(AbertasChave, $}), UltChave]))};
        AbertasParen > 0 ->
            {lists:flatten(io_lib:format("Faltou fechar ~p parentese(s) ')' aberto(s) na linha ~p", [AbertasParen, UltParen])),
             "esperava ')' aqui",
             lists:flatten(io_lib:format("Adicione '~s' para fechar os parenteses abertos na linha ~p.", [lists:duplicate(AbertasParen, $)), UltParen]))};
        AbertasColch > 0 ->
            {lists:flatten(io_lib:format("Faltou fechar ~p colchete(s) ']' aberto(s) na linha ~p", [AbertasColch, UltColch])),
             "esperava ']' aqui",
             lists:flatten(io_lib:format("Adicione '~s' para fechar a lista aberta na linha ~p.", [lists:duplicate(AbertasColch, $]), UltColch]))};
        true ->
            {"Fim inesperado do arquivo",
             "expressao ou bloco incompleto aqui",
             "Verifique se faltou fechar alguma chave '}', parentese ')' ou completar a ultima expressao."}
    end.

rastrear_delimitador_aberto_dix(_Linhas, Idx, Max, _Abre, _Fecha, Saldo, Ult) when Idx > Max ->
    {Saldo, Ult};
rastrear_delimitador_aberto_dix(Linhas, Idx, Max, Abre, Fecha, Saldo, Ult) ->
    Limpa = limpar_linha_para_analise_dix(obter_linha_dix(Linhas, Idx)),
    A = contar_char_dix(Limpa, Abre),
    F = contar_char_dix(Limpa, Fecha),
    NovoSaldo = Saldo + A - F,
    NovoUlt = case A > 0 of true -> Idx; false -> Ult end,
    rastrear_delimitador_aberto_dix(Linhas, Idx + 1, Max, Abre, Fecha, NovoSaldo, NovoUlt).

reportar_erro_parametro_dix(Caminho, Codigo, Linha, Detalhe) ->
    Linhas = dividir_linhas_dix(Codigo),
    TextoLinha = obter_linha_dix(Linhas, Linha),
    Col = localizar_coluna_dix(TextoLinha, "("),
    Ajuda = "Em DIX, parametros de funcao devem ser nomes de variaveis (ex.: f(n) = { n == 0 : 1 ... }), nao valores literais como 0 ou \"texto\".",
    ErrOrig = lists:flatten(io_lib:format("~p", [element(1, Detalhe)])),
    imprimir_diagnostico_rust(
        "E003", "Parametro invalido na definicao de funcao", Caminho, Linha, Col, Linhas,
        1, "esperava nome de variavel nos parametros", Ajuda, ErrOrig
    ).

reportar_erro_generico_dix(Caminho, Codigo, Linha, Detalhe) ->
    Linhas = dividir_linhas_dix(Codigo),
    ErrOrig = lists:flatten(io_lib:format("~p", [Detalhe])),
    imprimir_diagnostico_rust(
        "E099", "Erro inesperado ao analisar o codigo DIX", Caminho, Linha, 1, Linhas,
        1, "erro detectado aqui", "Revise a sintaxe proximo a esta linha.", ErrOrig
    ).

reportar_erro_execucao_dix(Caminho, Codigo, _Class, {aridade_chamada_dix, Nome, ParamsDef, Recebidos}) ->
    Linhas = dividir_linhas_dix(Codigo),
    NomeStr = atom_to_list(Nome),
    Alvo = NomeStr ++ "()",
    {Linha, Col} = localizar_padrao_no_codigo_dix(Linhas, Alvo),
    Esperados = length(ParamsDef),
    ParamsStr = string:join([atom_to_list(P) || P <- ParamsDef], ", "),
    Titulo = lists:flatten(io_lib:format(
        "A funcao '~s' espera ~p argumento(s), mas recebeu ~p",
        [NomeStr, Esperados, Recebidos]
    )),
    Rotulo = lists:flatten(io_lib:format("esperava ~p argumento(s) aqui: (~s)", [Esperados, ParamsStr])),
    Ajuda = lists:flatten(io_lib:format(
        "Passe os ~p argumento(s) na chamada. Sintaxe esperada: ~s(~s)",
        [Esperados, NomeStr, ParamsStr]
    )),
    ErrOrig = lists:flatten(io_lib:format("aridade_invalida: ~s/~p recebeu ~p", [NomeStr, Esperados, Recebidos])),
    imprimir_diagnostico_rust(
        "E004", Titulo, Caminho, Linha, Col, Linhas,
        max(1, length(Alvo)), Rotulo, Ajuda, ErrOrig
    );
reportar_erro_execucao_dix(Caminho, Codigo, _Class, {variavel_nao_definida_no_escopo, Var, Escopo}) ->
    Linhas = dividir_linhas_dix(Codigo),
    VarStr = atom_to_list(Var),
    {Linha, Col} = localizar_padrao_no_codigo_dix(Linhas, VarStr),
    Titulo = lists:flatten(io_lib:format("Variavel '~s' nao definida no escopo '~s'", [VarStr, Escopo])),
    Ajuda = lists:flatten(io_lib:format(
        "Declare '~s' antes de usa-la (ex.: ~s = valor) ou verifique se o nome foi digitado corretamente.",
        [VarStr, VarStr]
    )),
    ErrOrig = lists:flatten(io_lib:format("~p", [{variavel_nao_definida_no_escopo, Var, Escopo}])),
    imprimir_diagnostico_rust(
        "E005", Titulo, Caminho, Linha, Col, Linhas,
        max(1, length(VarStr)), "variavel nao declarada neste escopo", Ajuda, ErrOrig
    );
reportar_erro_execucao_dix(Caminho, Codigo, _Class, badarith) ->
    Linhas = dividir_linhas_dix(Codigo),
    imprimir_diagnostico_rust(
        "E007", "Erro matematico em tempo de execucao", Caminho, 1, 1, Linhas,
        1, "operacao aritmetica invalida",
        "Verifique se houve divisao por zero ou operacao matematica com valor nao numerico.",
        "badarith"
    );
reportar_erro_execucao_dix(Caminho, Codigo, Class, Reason) ->
    Linhas = dividir_linhas_dix(Codigo),
    ErrOrig = lists:flatten(io_lib:format("~p:~p", [Class, Reason])),
    imprimir_diagnostico_rust(
        "E099", "Erro em tempo de execucao", Caminho, 1, 1, Linhas,
        1, "falha durante a execucao",
        "Verifique os valores, tipos e chamadas de funcao no seu programa.",
        ErrOrig
    ).

localizar_padrao_no_codigo_dix(Linhas, Padrao) ->
    localizar_padrao_loop(Linhas, Padrao, 1).

localizar_padrao_loop([], _Padrao, _N) ->
    {1, 1};
localizar_padrao_loop([L | Resto], Padrao, N) ->
    Limpa = limpar_linha_para_analise_dix(L),
    case string:find(Limpa, Padrao) of
        nomatch ->
            localizar_padrao_loop(Resto, Padrao, N + 1);
        Sub ->
            Col = max(1, (length(Limpa) - length(Sub)) + 1),
            {N, Col}
    end.

imprimir_diagnostico_rust(CodigoErro, Titulo, Caminho, Linha, Col, Linhas, Largura, RotuloSeta, Ajuda, ErrOrig) ->
    NumW = max(2, length(integer_to_list(Linha + 1))),
    Pad = lists:duplicate(NumW, $ ),
    io:format("~nerro[~s]: ~s~n", [CodigoErro, Titulo]),
    io:format("~s--> ~s:~p:~p~n", [Pad, Caminho, Linha, Col]),
    io:format("~s |~n", [Pad]),
    case Linha > 1 of
        true ->
            Ant = obter_linha_dix(Linhas, Linha - 1),
            io:format("~*B | ~s~n", [NumW, Linha - 1, Ant]);
        false ->
            ok
    end,
    Atual = obter_linha_dix(Linhas, Linha),
    io:format("~*B | ~s~n", [NumW, Linha, Atual]),
    EspacosSeta = lists:duplicate(max(0, Col - 1), $ ),
    Sublinhado = [$^ | lists:duplicate(max(0, Largura - 1), $~)],
    io:format("~s | ~s~s ~s~n", [Pad, EspacosSeta, Sublinhado, RotuloSeta]),
    case Linha < length(Linhas) of
        true ->
            Prox = obter_linha_dix(Linhas, Linha + 1),
            case string:trim(Prox) of
                "" -> ok;
                _  -> io:format("~*B | ~s~n", [NumW, Linha + 1, Prox])
            end;
        false ->
            ok
    end,
    io:format("~s |~n", [Pad]),
    io:format("~s = ajuda: ~s~n", [Pad, Ajuda]),
    io:format("~s = erro original: ~s~n~n", [Pad, ErrOrig]).

dividir_linhas_dix(Codigo) ->
    Limpo = re:replace(Codigo, "\r\n", "\n", [global, {return, list}]),
    string:split(Limpo, "\n", all).

obter_linha_dix(Linhas, N) when N >= 1, N =< length(Linhas) ->
    lists:nth(N, Linhas);
obter_linha_dix(_, _) ->
    "".

extrair_token_parser_dix(MsgParts) when is_list(MsgParts) ->
    MsgOriginal = lists:flatten(MsgParts),
    case MsgParts of
        ["syntax error before: ", TokPart] ->
            TokLimpo = limpar_token_yecc(lists:flatten(TokPart)),
            {TokLimpo, MsgOriginal};
        _ ->
            {"", MsgOriginal}
    end;
extrair_token_parser_dix(Outro) ->
    {"", lists:flatten(io_lib:format("~p", [Outro]))}.

limpar_token_yecc([]) -> "";
limpar_token_yecc("[]") -> "";
limpar_token_yecc(Str) ->
    S = string:trim(Str),
    case S of
        [$' | Resto] ->
            case lists:reverse(Resto) of
                [$' | Rev] -> lists:reverse(Rev);
                _ -> S
            end;
        _ -> S
    end.

localizar_coluna_dix(_Linha, "") ->
    1;
localizar_coluna_dix(Linha, Alvo) ->
    case string:find(Linha, Alvo) of
        nomatch ->
            Trimmed = string:trim(Linha, leading),
            max(1, (length(Linha) - length(Trimmed)) + 1);
        Resto ->
            max(1, (length(Linha) - length(Resto)) + 1)
    end.

estimar_linha_erro_parametro([]) -> 1;
estimar_linha_erro_parametro([{_, L, _} | Resto]) ->
    case Resto of
        [{_, L, _}, {int, L, _} | _] -> L;
        [{_, L, _}, {string, L, _} | _] -> L;
        _ -> estimar_linha_erro_parametro(Resto)
    end;
estimar_linha_erro_parametro([{_, L} | Resto]) ->
    case Resto of
        [{'(', L}, {int, L, _} | _] -> L;
        [{'(', L}, {string, L, _} | _] -> L;
        _ -> estimar_linha_erro_parametro(Resto)
    end;
estimar_linha_erro_parametro([_ | Resto]) ->
    estimar_linha_erro_parametro(Resto).

diagnosticar_lexico_dix({illegal, Ch}, TextoLinha) ->
    ChStr = lists:flatten(Ch),
    case ChStr of
        "\\" ->
            {"\\", "Caractere de escape '\\' nao suportado",
             "Em DIX, strings nao usam '\\\"'. Para criar JSON, use mapa(\"chave\", valor) ou verifique as aspas."};
        "\"" ->
            {"\"", "String com aspas nao fechadas ou invalidas",
             "Feche a string com aspas duplas '\"' na mesma linha. Exemplo: texto = \"Ola mundo\""};
        ";" ->
            {";", "Ponto-e-virgula ';' nao e usado em DIX",
             "Remova o ';' do final da instrucao (em DIX basta quebrar a linha)."};
        "&" ->
            {"&", "Operador '&' invalido na sintaxe DIX",
             "Para operacao logica 'E' use a palavra 'and' (ex.: a == 1 and b == 2); para bit-a-bit use 'band'."};
        "|" ->
            {"|", "Operador '|' invalido na sintaxe DIX",
             "Para operacao logica 'OU' use a palavra 'or' (ex.: a == 1 or b == 2); para bit-a-bit use 'bor'."};
        "!" ->
            {"!", "Operador '!' isolado invalido em DIX",
             "Para negacao logica use 'not' (ex.: not ativo). Para diferenca use '!='."};
        "'" ->
            {"'", "Aspas simples nao delimitam strings em DIX",
             "Use aspas duplas para textos: \"meu texto\"."};
        _ ->
            Aj = case string:find(TextoLinha, "\"") of
                nomatch -> lists:flatten(io_lib:format("Remova ou substitua o caractere invalido '~s'.", [ChStr]));
                _       -> lists:flatten(io_lib:format("Caractere '~s' invalido. Verifique tambem se todas as aspas duplas estao fechadas.", [ChStr]))
            end,
            {ChStr, lists:flatten(io_lib:format("Caractere ilegal '~s'", [ChStr])), Aj}
    end;
diagnosticar_lexico_dix(Outro, _TextoLinha) ->
    S = lists:flatten(io_lib:format("~p", [Outro])),
    {"", "Erro lexico no codigo-fonte", lists:flatten(io_lib:format("Revise os caracteres da linha (~s).", [S]))}.

diagnosticar_sintaxe_dix("", _TextoLinha, _Linha) ->
    {"Fim inesperado do arquivo",
     "esperava fechamento de bloco ou expressao aqui",
     "Verifique se faltou fechar alguma chave '}', parentese ')' ou colchete ']' acima desta linha."};
diagnosticar_sintaxe_dix(Tok, TextoLinha, Linha) ->
    LinhaTrim = string:trim(TextoLinha),
    EhDeclFuncErrada =
        string:prefix(LinhaTrim, "funcao ") =/= nomatch orelse
        string:prefix(LinhaTrim, "def ") =/= nomatch orelse
        string:prefix(LinhaTrim, "function ") =/= nomatch orelse
        string:prefix(LinhaTrim, "fn ") =/= nomatch,
    EhIfErrado =
        string:prefix(LinhaTrim, "se ") =/= nomatch orelse
        string:prefix(LinhaTrim, "se(") =/= nomatch orelse
        string:prefix(LinhaTrim, "if ") =/= nomatch orelse
        string:prefix(LinhaTrim, "if(") =/= nomatch orelse
        string:find(LinhaTrim, "senao") =/= nomatch orelse
        string:find(LinhaTrim, "else") =/= nomatch,
    if
        EhDeclFuncErrada ->
            {"Declaracao de funcao fora do padrao DIX",
             "sintaxe de funcao inesperada aqui",
             "Em DIX, funcoes sao declaradas sem 'funcao'/'def'/'function' e com '=' antes do bloco. Exemplo: soma(a, b) = { a + b }"};
        EhIfErrado ->
            {"Condicional estilo C/Python nao suportada em DIX",
             "palavra/bloco condicional inesperado",
             "Em DIX, condicionais usam guardas dentro de blocos: condicao : { ... } e _ : { ... } (senao)."};
        Tok == "{" ->
            case string:find(LinhaTrim, "=") of
                nomatch ->
                    {"Faltou '=' ou ':' antes do bloco '{'",
                     "esperava '=' (funcao) ou ':' (condicao) antes de '{'",
                     "Para definir uma funcao escreva: nome(args) = { ... }. Para uma condicao escreva: condicao : { ... }."};
                _ ->
                    {"Bloco '{' inesperado nesta posicao",
                     "token inesperado: '{'",
                     "Verifique se a expressao antes de '{' esta completa ou se voce tentou criar um mapa (use mapa(\"chave\", valor))."}
            end;
        Tok == "," ->
            case string:find(LinhaTrim, ":") of
                nomatch ->
                    {"Virgula ',' inesperada",
                     "token inesperado: ','",
                     "Verifique se falta um argumento antes ou depois da virgula, ou se ha uma virgula extra."};
                _ ->
                    {"Sintaxe de mapa/dicionario invalida em DIX",
                     "token inesperado: ','",
                     "Em DIX, mapas/JSON sao criados com a funcao mapa(\"chave1\", val1, \"chave2\", val2), nao com {\"chave\": valor}."}
            end;
        Tok == ":" ->
            {"Dois-pontos ':' inesperado",
             "token inesperado: ':'",
             "Use ':' apenas em guardas (condicao : expressao). Para criar mapas/JSON, use mapa(\"chave\", valor)."};
        Tok == ")" orelse Tok == "]" orelse Tok == "}" ->
            {lists:flatten(io_lib:format("Fechamento inesperado de '~s'", [Tok])),
             lists:flatten(io_lib:format("delimitador '~s' sem abertura correspondente ou expressao incompleta", [Tok])),
             lists:flatten(io_lib:format("Verifique se ha um '~s' sobrando ou se faltou um valor/expressao antes dele.", [Tok]))};
        Tok == "=" ->
            {"Sinal '=' inesperado",
             "atribuicao '=' invalida nesta posicao",
             "Para comparar igualdade use '=='. Para atribuicao simples use: variavel = expressao."};
        Tok == "&" ->
            {"Operador '&' inesperado",
             "token inesperado: '&'",
             "Para operacao logica 'E' em DIX use 'and' (ex.: a == 1 and b == 2). Para bit-a-bit use 'band'."};
        Tok == "|" ->
            {"Operador '|' inesperado",
             "token inesperado: '|'",
             "Para operacao logica 'OU' em DIX use 'or' (ex.: a == 1 or b == 2). Para bit-a-bit use 'bor'."};
        true ->
            {lists:flatten(io_lib:format("Erro de sintaxe perto de '~s'", [Tok])),
             lists:flatten(io_lib:format("token inesperado: '~s'", [Tok])),
             lists:flatten(io_lib:format("Revise a linha ~p antes de '~s' (verifique operadores, parenteses, chaves ou virgulas).", [Linha, Tok]))}
    end.

compilar_ast(Caminho, AST, ManterErl) ->
            NomeModulo = filename:basename(Caminho, ".dix"),
            CodigoErlang = gerar_erlang(NomeModulo, AST),
            DirBuild = "build",
            ok = filelib:ensure_dir(DirBuild ++ "/"),
            ArquivoErl = filename:join(DirBuild, NomeModulo ++ ".erl"),
            ArquivoBeam = filename:join(DirBuild, NomeModulo ++ ".beam"),
            file:write_file(ArquivoErl, CodigoErlang),
            compilar_arquivo_erl(ArquivoErl, NomeModulo, DirBuild),
            case ManterErl of
                true ->
                    io:format(" -> ~s (Codigo fonte nativo gerado)~n", [ArquivoErl]);
                false ->
                    file:delete(ArquivoErl)
            end,

            case application:get_env(kernel, dix_target_mcu) of
                {ok, esp32} ->
                    ArquivoAvm = gerar_pacote_avm(NomeModulo, DirBuild),
                    io:format("~n[SUCESSO] Firmware DIX Compilado para ESP32 (Xtensa/RISC-V / AtomVM)!~n"),
                    io:format(" -> Entrypoint start/0 e Drivers GPIO/ADC/PWM/I2C/UART/WiFi/MQTT configurados!~n"),
                    io:format(" -> ~s (Bytecode executavel na VM!)~n", [ArquivoBeam]),
                    io:format(" -> ~s (Pacote AVM pronto para esptool.py write_flash 0x210000!)~n~n", [ArquivoAvm]);
                {ok, stm32} ->
                    ArquivoAvm = gerar_pacote_avm(NomeModulo, DirBuild),
                    io:format("~n[SUCESSO] Firmware DIX Compilado para STM32 (ARM Cortex-M / AtomVM)!~n"),
                    io:format(" -> Entrypoint start/0 e Drivers GPIO/ADC/PWM/I2C/UART configurados!~n"),
                    io:format(" -> ~s (Bytecode executavel na VM!)~n", [ArquivoBeam]),
                    io:format(" -> ~s (Pacote AVM pronto para gravar via st-flash!)~n~n", [ArquivoAvm]);
                {ok, pico_w} ->
                    ArquivoAvm = gerar_pacote_avm(NomeModulo, DirBuild),
                    ArquivoUf2 = gerar_pacote_uf2(NomeModulo, ArquivoAvm, DirBuild),
                    io:format("~n[SUCESSO] Firmware DIX Compilado para Raspberry Pi Pico W (RP2040 / AtomVM)!~n"),
                    io:format(" -> Entrypoint start/0 e Drivers GPIO/ADC/PWM/I2C/UART/CYW43-WiFi configurados!~n"),
                    io:format(" -> ~s (Bytecode executavel na VM!)~n", [ArquivoBeam]),
                    io:format(" -> ~s (Pacote PackBEAM AtomVM descompactado e otimizado!)~n", [ArquivoAvm]),
                    io:format(" -> ~s (Imagem UF2 continua em 0x10180000 alinhada a 4096 bytes pronta para o RPI-RP2!)~n~n", [ArquivoUf2]);
                {ok, rpi} ->
                    io:format("~n[SUCESSO] Aplicacao DIX Compilada para Raspberry Pi Linux (Pi Zero 2W / Pi 3 / Pi 4 / Pi 5)!~n"),
                    io:format(" -> Drivers Linux GPIO 40-pin (pinctrl/gpiod/sysfs), PWM, LED ACT, MCP3008 (SPI) e ADS1115 (I2C) ativos!~n"),
                    io:format(" -> ~s (Bytecode BEAM nativo pronto para execucao no Raspberry Pi OS!)~n~n", [ArquivoBeam]);
                _ ->
                    case application:get_env(kernel, dix_target_uf2) of
                        {ok, true} ->
                            ArquivoAvm = gerar_pacote_avm(NomeModulo, DirBuild),
                            ArquivoUf2 = gerar_pacote_uf2(NomeModulo, ArquivoAvm, DirBuild),
                            io:format("~n[SUCESSO] Linguagem Compilada + Pacotes Embarcados Gerados!~n"),
                            io:format(" -> ~s (Bytecode executavel na VM!)~n", [ArquivoBeam]),
                            io:format(" -> ~s (Pacote PackBEAM AtomVM!)~n", [ArquivoAvm]),
                            io:format(" -> ~s (Imagem UF2 RP2040 pronta para o Pico W!)~n~n", [ArquivoUf2]);
                        _ ->
                            io:format("~n[SUCESSO] Linguagem Compilada!~n"),
                            io:format(" -> ~s (Bytecode executavel na VM!)~n~n", [ArquivoBeam])
                    end
            end.

%% ----------------------------------------------------------------------------
%% GERADOR EMBUTIDO DE PACOTES ATOMVM (.AVM PackBEAM) E RASPBERRY PI PICO (.UF2)
%% ----------------------------------------------------------------------------
compilar_arquivo_erl(ArquivoErl, NomeModulo, DirBuild) ->
    ModAtom = list_to_atom(NomeModulo),
    code:add_patha(DirBuild),
    OpcoesBase = [{outdir, DirBuild}, report_errors, report_warnings],
    Opcoes = case eh_alvo_mcu() of
        true ->
            %% Compila usando o alvo retrocompativel OTP 26 sem anotacoes de tipo OTP 25+
            %% para que o bytecode e a tabela AtU8 rodem nativamente na AtomVM v0.6.6+
            [r26, no_ssa_opt, no_type_opt | OpcoesBase];
        false ->
            OpcoesBase
    end,
    case compile:file(ArquivoErl, Opcoes) of
        {ok, _} ->
            code:purge(ModAtom),
            code:load_file(ModAtom),
            {ok, ModAtom};
        Erro ->
            Erro
    end.

eh_alvo_mcu() ->
    case application:get_env(kernel, dix_target_mcu) of
        {ok, Mcu} when Mcu == pico_w; Mcu == esp32; Mcu == stm32 -> true;
        _ ->
            case application:get_env(kernel, dix_target_uf2) of
                {ok, true} -> true;
                _          -> false
            end
    end.

gerar_pacote_avm(NomeModulo, DirBuild) ->
    NomeBeamSimples = NomeModulo ++ ".beam",
    ArquivoBeam = filename:join(DirBuild, NomeBeamSimples),
    ArquivoAvm  = filename:join(DirBuild, NomeModulo ++ ".avm"),
    BeamOtimizado = preparar_beam_atomvm(ArquivoBeam),
    %% Salva tambem o .beam ja otimizado e normalizado em disco
    ok = file:write_file(ArquivoBeam, BeamOtimizado),
    %% Cabecalho oficial PackBEAM (24 bytes): "#!/usr/bin/env AtomVM\n\0\0"
    Header = <<"#!/usr/bin/env AtomVM\n", 0, 0>>,
    NomeBeamBin = list_to_binary(NomeBeamSimples),
    %% Flags do modulo principal com start/0: BEAM_START_FLAG (1) bor BEAM_CODE_FLAG (2) = 3
    SecaoBeam = empacotar_secao_avm(NomeBeamBin, 3, BeamOtimizado),
    %% Secao finalizadora "end" (Size=0, Flags=0, Reserved=0, Name="end\0")
    SecaoEnd  = <<0:32/big, 0:32/big, 0:32/big, "end", 0>>,
    AvmBin = <<Header/binary, SecaoBeam/binary, SecaoEnd/binary>>,
    ok = file:write_file(ArquivoAvm, AvmBin),
    HashBin = crypto:hash(sha256, AvmBin),
    HashHex = lists:flatten([io_lib:format("~2.16.0b", [B]) || <<B>> <= HashBin]),
    ArquivoSha = ArquivoAvm ++ ".sha256",
    ok = file:write_file(ArquivoSha, list_to_binary(HashHex ++ "  " ++ NomeModulo ++ ".avm\n")),
    io:format(" -> SHA-256 (~s.avm): ~s~n", [NomeModulo, HashHex]),
    ArquivoAvm.

%% Remove chunks de debug/OTP28 desnecessarios, converte AtU8 para contagem positiva
%% (formato padrao AtomVM v0.6.6) e garante literais descompactados.
preparar_beam_atomvm(ArquivoBeam) ->
    case beam_lib:all_chunks(ArquivoBeam) of
        {ok, _Mod, Chunks} ->
            Permitidos = ["AtU8", "Atom", "Code", "StrT", "ImpT", "ExpT", "FunT", "LitT", "LitU", "LocT"],
            ChunksFiltrados = lists:filtermap(fun({Id, Dados}) ->
                case lists:member(Id, Permitidos) of
                    false -> false;
                    true  -> {true, normalizar_chunk_atomvm(ArquivoBeam, Id, Dados)}
                end
            end, Chunks),
            {ok, BeamLimpo} = beam_lib:build_module(ChunksFiltrados),
            BeamLimpo;
        _ ->
            {ok, Bin} = file:read_file(ArquivoBeam),
            Bin
    end.

normalizar_chunk_atomvm(ArquivoBeam, "AtU8", <<Count:32/signed-big, _/binary>>) when Count < 0 ->
    %% Converte AtU8 do OTP 28 (contagem negativa + varint) para formato universal AtomVM v0.6.6
    {ok, {_, [{atoms, Atoms}]}} = beam_lib:chunks(ArquivoBeam, [atoms]),
    NAtoms = length(Atoms),
    CorpoAtoms = iolist_to_binary([
        begin
            ABin = atom_to_binary(Atom, utf8),
            <<(byte_size(ABin)):8, ABin/binary>>
        end
        || {_Idx, Atom} <- Atoms
    ]),
    {"AtU8", <<NAtoms:32/big, CorpoAtoms/binary>>};
normalizar_chunk_atomvm(_ArquivoBeam, "LitT", <<0:32, Resto/binary>>) ->
    %% Converte LitT do OTP 28+ para LitU descompactado da AtomVM v0.6.6 (sem prefixo de tamanho!)
    {"LitU", Resto};
normalizar_chunk_atomvm(_ArquivoBeam, "LitT", <<_TamOriginal:32, Comprimido/binary>>) ->
    %% Converte LitT comprimido (OTP 26/27) para LitU descompactado da AtomVM v0.6.6
    {"LitU", zlib:uncompress(Comprimido)};
normalizar_chunk_atomvm(_ArquivoBeam, Id, Dados) ->
    {Id, Dados}.

empacotar_secao_avm(NomeBin, Flags, DadosBin) ->
    %% Formato oficial da secao PackBEAM (alinhado a 4 bytes):
    %% [TamanhoTotalAlinhado:32/big, Flags:32/big, Reserved:32/big, NomeNullTerm..., Padding..., DadosBin..., Padding...]
    NomeComNull = <<NomeBin/binary, 0>>,
    CabecalhoSemPad = <<Flags:32/big, 0:32/big, NomeComNull/binary>>,
    PadCab = calcular_padding_4(byte_size(CabecalhoSemPad) + 4),
    CabecalhoAlinhado = <<CabecalhoSemPad/binary, 0:(PadCab * 8)>>,
    TamanhoNaoAlinhado = 4 + byte_size(CabecalhoAlinhado) + byte_size(DadosBin),
    PadDados = calcular_padding_4(TamanhoNaoAlinhado),
    TamanhoTotalAlinhado = TamanhoNaoAlinhado + PadDados,
    <<TamanhoTotalAlinhado:32/big, CabecalhoAlinhado/binary, DadosBin/binary, 0:(PadDados * 8)>>.

calcular_padding_4(Tam) ->
    case Tam rem 4 of
        0 -> 0;
        R -> 4 - R
    end.

gerar_pacote_uf2(NomeModulo, ArquivoAvm, DirBuild) ->
    ArquivoUf2 = filename:join(DirBuild, NomeModulo ++ ".uf2"),
    %% Remove arquivo auxiliar antigo se existir para nao confundir
    file:delete(filename:join(DirBuild, NomeModulo ++ "_app_0x10180000.uf2")),
    {ok, AvmBin} = file:read_file(ArquivoAvm),
    %% O Bootloader ROM do RP2040 apaga a Flash em setores de 4096 bytes (16 blocos de 256 bytes)
    %% e exige um unico bloco continuo de enderecos (sem saltos/gaps!) iniciando em 0x10180000.
    AvmAlinhado4K = alinhar_setor_4096(AvmBin),
    Blocos256 = fatiar_blocos_256(AvmAlinhado4K),
    NBlocos = length(Blocos256),
    Uf2Bin = iolist_to_binary(gerar_blocos_uf2(Blocos256, 0, NBlocos, 16#10180000)),
    ok = file:write_file(ArquivoUf2, Uf2Bin),
    ArquivoUf2.

alinhar_setor_4096(Bin) ->
    case byte_size(Bin) rem 4096 of
        0 -> Bin;
        Resto ->
            PadBytes = 4096 - Resto,
            <<Bin/binary, 0:(PadBytes * 8)>>
    end.

fatiar_blocos_256(<<>>) ->
    [];
fatiar_blocos_256(Bin) when byte_size(Bin) >= 256 ->
    <<Chunk:256/binary, Resto/binary>> = Bin,
    [Chunk | fatiar_blocos_256(Resto)];
fatiar_blocos_256(Bin) ->
    PadBits = (256 - byte_size(Bin)) * 8,
    [<<Bin/binary, 0:PadBits>>].

gerar_blocos_uf2([], _Idx, _Total, _Addr) ->
    [];
gerar_blocos_uf2([Chunk256 | Resto], Idx, Total, Addr) ->
    %% Estrutura de um bloco UF2 de 512 bytes (Little-Endian):
    %% MagicStart0 = 0x0A324655 ("UF2\n")
    %% MagicStart1 = 0x9E5D5157
    %% Flags       = 0x00002000 (FamilyID present)
    %% TargetAddr  = Addr (incrementa 256 a cada bloco)
    %% PayloadSize = 256
    %% BlockNo     = Idx
    %% NumBlocks   = Total
    %% FamilyID    = 0xE48BFF56 (RP2040)
    %% Data[476]   = 256 bytes de dados + 220 bytes de zeros
    %% MagicEnd    = 0x0AB16F30
    Bloco = <<
        16#0A324655:32/little,
        16#9E5D5157:32/little,
        16#00002000:32/little,
        Addr:32/little,
        256:32/little,
        Idx:32/little,
        Total:32/little,
        16#E48BFF56:32/little,
        Chunk256/binary,
        0:(220 * 8),
        16#0AB16F30:32/little
    >>,
    [Bloco | gerar_blocos_uf2(Resto, Idx + 1, Total, Addr + 256)].

resolver_caminho(NomeArquivo) ->
    CaminhoStr = garantir_lista(NomeArquivo),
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

%% ----------------------------------------------------
%% 3. O TRANSPILADOR (E Injeção do Runtime DIX + Listas BEAM)
%% ----------------------------------------------------
eh_definicao(Node) ->
    Tag = element(1, Node),
    (Tag == fun_def) orelse (Tag == fun_cond_def) orelse
    (Tag == fun_block_def) orelse
    (Tag == struct_def) orelse (Tag == impl_def).

eh_instrucao(Node) ->
    Tag = element(1, Node),
    (Tag == assign) orelse (Tag == assign_multi) orelse
    (Tag == expr_stmt) orelse (Tag == fun_auto_def) orelse
    (Tag == fun_spawn_def) orelse
    (Tag == clause) orelse (Tag == clause_block) orelse
    (Tag == list_iter).

gerar_erlang(NomeModulo, ASTOriginal) ->
    limpar_estado_compilador(),
    AST = expandir_imports(ASTOriginal),
    Cabecalho = io_lib:format("-module(~p).~n-compile([export_all, nowarn_export_all, nowarn_unused_vars, nowarn_shadow_vars, nowarn_deprecated_catch]).~n~n", [list_to_atom(NomeModulo)]),
    
    %% Eleva fun_auto_def (!config() = {...}) e fun_spawn_def (&ler_entrada() = {...}) do topo para definição de função + chamada em main()
    FuncoesAutoTopo = [{fun_block_def, NF, PF, BF} || {Tag, NF, PF, _IA, BF} <- AST, (Tag == fun_auto_def orelse Tag == fun_spawn_def)],
    FuncoesBrutas = [Node || Node <- AST, eh_definicao(Node)] ++ FuncoesAutoTopo,
    FuncoesBase = lists:reverse(deduplicar_funcoes(lists:reverse(FuncoesBrutas), #{})),
    Funcoes = FuncoesBase,
    RotasHttp = [Node || Node <- AST, element(1, Node) == http_route],
    ScriptBruto = [Node || Node <- AST, eh_instrucao(Node)],
    Script = [converter_auto_topo_em_chamada(S) || S <- ScriptBruto],
    registrar_gvars_topo(Script),
    registrar_funcoes_topo(FuncoesBase),
    analisar_mutacao_gvars(Script, FuncoesBase),
    
    put(dix_in_top_fun, true),
    TextoFuncoes = [begin limpar_vars_ssa(), transpilar_node(F) end || F <- Funcoes],
    put(dix_in_top_fun, false),
    TextoRotas   = transpilar_rotas_http(RotasHttp),
    
    limpar_vars_ssa(),
    TextoSpawnGvars = gerar_helpers_spawn_gvars(),
    StartLine = case application:get_env(kernel, dix_wdt_auto) of
        {ok, false} -> "start() -> main().\n\n";
        _           -> "start() -> dix_wdt_auto_init(), main().\n\n"
    end,
    TextoMain = [
        "%% Entrypoint AtomVM (Microcontroladores Raspberry Pi Pico W / ESP32 / STM32)\n",
        StartLine,
        "main() ->\n",
        [transpilar_node(S) || S <- Script],
        "    ok.\n\n",
        TextoSpawnGvars
    ],
    
    Runtime = case application:get_env(kernel, dix_target_mcu) of
        {ok, McuTarget} when McuTarget == pico_w; McuTarget == esp32; McuTarget == stm32 ->
            gerar_runtime_mcu();
        _ ->
            case application:get_env(kernel, dix_target_uf2) of
                {ok, true} -> gerar_runtime_mcu();
                _          -> gerar_runtime_desktop()
            end
    end,
    lists:flatten([Cabecalho, TextoFuncoes, TextoRotas, TextoMain, Runtime]).

gerar_runtime_mcu() ->
"
%% --- DIX Embedded MCU Runtime (100% AtomVM v0.6.6+ Compativel, Zero LitT/FunT/Bitstring Opcodes) ---
dix_id(X) -> X.

dix_a2l('') -> [];
dix_a2l(A) when is_atom(A) -> atom_to_list(A);
dix_a2l(V) -> dix_to_string(V).

dix_str('') -> [];
dix_str(A) when is_atom(A) -> atom_to_list(A);
dix_str(V) -> V.

dix_to_atom(A) when is_atom(A) -> A;
dix_to_atom(B) when is_binary(B) -> list_to_atom(binary_to_list(B));
dix_to_atom(L) when is_list(L) -> list_to_atom(L);
dix_to_atom(_) -> input.

dix_out(Valor) ->
    erlang:display(Valor),
    erlang:display('\n'),
    ok.

dix_hw_cores() ->
    case catch erlang:system_info(logical_processors) of
        N when is_integer(N) -> N;
        _ -> 2
    end.

dix_hw_mem() ->
    case catch erlang:process_info(self(), memory) of
        {memory, M} -> M;
        _ -> 0
    end.

dix_hw_heap() ->
    case catch erlang:process_info(self(), heap_size) of
        {heap_size, H} -> H;
        _ -> 0
    end.

dix_hw_free() ->
    Mem = dix_hw_mem(),
    Livre = 98304 - Mem,
    if Livre < 4096 -> 4096; true -> Livre end.

dix_hw_gc() ->
    catch erlang:garbage_collect(),
    dix_hw_heap().

dix_hw_auto_gc(LimiteWords) ->
    Lim = if is_integer(LimiteWords), LimiteWords > 0 -> LimiteWords; true -> 800 end,
    put(dix_auto_gc_limit, Lim),
    Lim.

dix_auto_gc_check() ->
    Lim = case get(dix_auto_gc_limit) of
        L when is_integer(L), L > 0 -> L;
        _ -> 800
    end,
    Heap = dix_hw_heap(),
    if
        Heap > Lim ->
            catch erlang:garbage_collect(),
            ok;
        true ->
            ok
    end.

dix_now_ms() ->
    case catch erlang:system_time(millisecond) of
        T when is_integer(T) -> T;
        _ ->
            Tick = case get(dix_sim_tick_ms) of undefined -> 0; V -> V end,
            put(dix_sim_tick_ms, Tick + 10),
            Tick
    end.

dix_hw_uptime() ->
    dix_hw_uptime('ms').

dix_sys_reboot() ->
    case dix_is_atomvm() of
        true ->
            catch pico:reboot(),
            catch esp:restart(),
            false;
        false ->
            true
    end.

dix_send(Dest, Msg) ->
    Alvo = case is_pid(Dest) of
        true  -> Dest;
        false -> whereis(dix_to_atom(Dest))
    end,
    case is_pid(Alvo) of
        true  -> Alvo ! Msg;
        false -> ok
    end,
    Msg.

dix_send_tag(Dest, Tag, Msg) ->
    dix_send(Dest, {dix_id(dix_tag), dix_to_string(Tag), Msg}).

dix_recv_tag(Tag, Timeout) ->
    TagStr = dix_to_string(Tag),
    To = if is_integer(Timeout), Timeout >= 0 -> Timeout; true -> 5000 end,
    receive
        {dix_tag, TagStr, Payload} -> Payload
    after To ->
        dix_str('timeout')
    end.

dix_spv(Fun, Args, MaxRestarts) ->
    Lim = if is_integer(MaxRestarts), MaxRestarts >= 0 -> MaxRestarts; true -> 0 end,
    Infinito = (Lim == 0),
    dix_spawn(dix_id(dix_sup_loop), [Fun, Args, Lim, Infinito]).

dix_sup_loop(Fun, Args, Restantes, Infinito) ->
    Pid = dix_spawn(Fun, Args),
    Ref = erlang:monitor(process, Pid),
    receive
        {'DOWN', Ref, process, Pid, normal} -> ok;
        {'DOWN', Ref, process, Pid, _Reason} ->
            if
                Infinito ->
                    receive after 200 -> ok end,
                    dix_sup_loop(Fun, Args, 0, true);
                Restantes > 0 ->
                    receive after 200 -> ok end,
                    dix_sup_loop(Fun, Args, Restantes - 1, false);
                true ->
                    ok
            end
    end.

dix_deep_sleep(Ms) ->
    T = if is_integer(Ms), Ms >= 0 -> Ms; true -> 1000 end,
    case dix_is_atomvm() of
        true ->
            catch esp:deep_sleep(T),
            T;
        false ->
            io:format(\"[MCU SLEEP] Deep Sleep simulado (~p ms)~n\", [T]),
            T
    end.

dix_wake_reason() ->
    case dix_is_atomvm() of
        true ->
            case catch esp:reset_reason() of
                R when is_atom(R) -> list_to_binary(atom_to_list(R));
                _ -> dix_str('unknown')
            end;
        false ->
            dix_str('desktop')
    end.

dix_assert_eq(A, B, Msg) ->
    Ok = (A == B),
    dix_reg_teste(Ok, Msg, A, B),
    Ok.

dix_assert_true(Cond, Msg) ->
    Ok = (Cond == true),
    dix_reg_teste(Ok, Msg, Cond, true),
    Ok.

dix_reg_teste(true, Msg, _A, _B) ->
    N = case get(dix_test_pass) of undefined -> 0; V -> V end,
    put(dix_test_pass, N + 1),
    io:format(\"[PASS] ~s~n\", [dix_to_string(Msg)]);
dix_reg_teste(false, Msg, A, B) ->
    N = case get(dix_test_fail) of undefined -> 0; V -> V end,
    put(dix_test_fail, N + 1),
    io:format(\"[FAIL] ~s (obtido=~p esperado=~p)~n\", [dix_to_string(Msg), A, B]).

dix_test_summary() ->
    Pass = case get(dix_test_pass) of undefined -> 0; V1 -> V1 end,
    Fail = case get(dix_test_fail) of undefined -> 0; V2 -> V2 end,
    io:format(\"[TESTES DIX] Total: ~p | PASS: ~p | FAIL: ~p~n\", [Pass + Fail, Pass, Fail]),
    Fail.

dix_send_after(Ms, Dest, Msg) ->
    MsInt = round(Ms),
    erlang:spawn(fun() ->
        receive after MsInt -> ok end,
        dix_send(Dest, Msg)
    end),
    true.

dix_register(Nome, Pid) ->
    Atom = dix_to_atom(Nome),
    case whereis(Atom) of
        undefined -> ok;
        _         -> catch unregister(Atom)
    end,
    (catch register(Atom, Pid)) == true.

dix_whereis(Nome) ->
    whereis(dix_to_atom(Nome)).

dix_wifi_rssi() ->
    case dix_is_atomvm() of
        true ->
            case whereis(network_port) of
                undefined -> 0;
                Port ->
                    Ref = make_ref(),
                    Port ! {self(), Ref, rssi},
                    receive
                        {Ref, {rssi, Rssi}} -> Rssi;
                        {Ref, _} -> 0
                    after 500 ->
                        0
                    end
            end;
        false ->
            -52
    end.

dix_format_mac_bin(<<A, B, C, D, E, F>>) ->
    dix_hex2(A) ++ \":\" ++ dix_hex2(B) ++ \":\" ++ dix_hex2(C) ++ \":\" ++
    dix_hex2(D) ++ \":\" ++ dix_hex2(E) ++ \":\" ++ dix_hex2(F);
dix_format_mac_bin(_) ->
    \"00:00:00:00:00:00\".

dix_hex2(N) ->
    H = \"0123456789ABCDEF\",
    [lists:nth(((N bsr 4) band 15) + 1, H), lists:nth((N band 15) + 1, H)].

dix_wifi_mac() ->
    case dix_is_atomvm() of
        true ->
            case catch pico:get_mac() of
                Bin when is_binary(Bin), byte_size(Bin) == 6 -> dix_format_mac_bin(Bin);
                _ ->
                    case catch esp:get_mac(wifi_sta) of
                        Bin2 when is_binary(Bin2), byte_size(Bin2) == 6 -> dix_format_mac_bin(Bin2);
                        _ -> dix_str('00:00:00:00:00:00')
                    end
            end;
        false ->
            dix_str('28:CD:C1:00:12:34')
    end.

dix_portal_stop_mcu() ->
    case get(dix_portal_pid) of
        Pid when is_pid(Pid) ->
            case catch is_process_alive(Pid) of
                true ->
                    catch (Pid ! dix_id(stop_portal)),
                    dix_hw_wdt_feed_mcu(),
                    receive after 700 -> ok end;
                _ ->
                    ok
            end,
            erase(dix_portal_pid),
            ok;
        _ ->
            ok
    end.

dix_wifi_ap(Ssid, Senha) ->
    case dix_is_atomvm() of
        true ->
            dix_portal_stop_mcu(),
            dix_wifi_stop_safe(),
            put(pico_wifi_status, dix_str('DESCONECTADO')),
            put(pico_wifi_ip, dix_str('192.168.4.1')),
            receive after 300 -> ok end,
            catch erlang:garbage_collect(),
            ApCfg = [{dix_id(ssid), dix_to_string(Ssid)}, {dix_id(psk), dix_to_string(Senha)}],
            case catch network:start([{dix_id(ap), ApCfg}]) of
                {ok, _} ->
                    put(pico_net_started, true),
                    ok;
                ok ->
                    put(pico_net_started, true),
                    ok;
                Err ->
                    erlang:display({dix_id(ap_err), Err})
            end,
            dix_hw_wdt_feed_mcu(),
            receive after 800 -> ok end,
            dix_hw_wdt_feed_mcu(),
            dix_str('192.168.4.1');
        false ->
            dix_str('192.168.4.1')
    end.

dix_portal_web_start(Porta, Titulo) ->
    case dix_is_atomvm() of
        true ->
            case get(dix_portal_pid) of
                Pid when is_pid(Pid) ->
                    case catch is_process_alive(Pid) of
                        true -> true;
                        _ ->
                            NP = erlang:spawn(?MODULE, dix_portal_server_mcu, [Porta, dix_to_string(Titulo)]),
                            put(dix_portal_pid, NP),
                            true
                    end;
                _ ->
                    NP = erlang:spawn(?MODULE, dix_portal_server_mcu, [Porta, dix_to_string(Titulo)]),
                    put(dix_portal_pid, NP),
                    true
            end;
        false ->
            true
    end.

dix_portal_server_mcu(Porta, Titulo) ->
    case catch socket:open(dix_id(inet), dix_id(stream), dix_id(tcp)) of
        {ok, LSock} ->
            catch socket:setopt(LSock, {dix_id(socket), dix_id(reuseaddr)}, true),
            Addr = #{dix_id(family) => dix_id(inet), dix_id(addr) => dix_id(any), dix_id(port) => Porta},
            case catch socket:bind(LSock, Addr) of
                ok ->
                    case catch socket:listen(LSock, 4) of
                        ok ->
                            dix_portal_accept_loop_mcu(LSock, Titulo);
                        _ ->
                            catch socket:close(LSock),
                            ok
                    end;
                _ ->
                    catch socket:close(LSock),
                    ok
            end;
        _ ->
            ok
    end.

dix_portal_accept_loop_mcu(LSock, Titulo) ->
    receive
        stop_portal ->
            catch socket:close(LSock),
            ok
    after 0 ->
        case catch socket:accept(LSock, 500) of
            {ok, Conn} ->
                dix_portal_handle_conn_mcu(Conn, Titulo),
                catch socket:close(Conn),
                catch erlang:garbage_collect(),
                dix_portal_accept_loop_mcu(LSock, Titulo);
            {error, timeout} ->
                dix_portal_accept_loop_mcu(LSock, Titulo);
            _ ->
                receive after 300 -> ok end,
                dix_portal_accept_loop_mcu(LSock, Titulo)
        end
    end.

dix_portal_handle_conn_mcu(Conn, Titulo) ->
    case catch socket:recv(Conn, 0, 1500) of
        {ok, Data} when is_binary(Data) ->
            ReqLine = dix_portal_first_line(binary_to_list(Data), []),
            PathQ = dix_portal_extract_path(ReqLine),
            case catch dix_portal_dispatch_mcu(PathQ, Titulo) of
                {RespBin, Reboot} ->
                    catch socket:send(Conn, RespBin),
                    case Reboot of
                        true ->
                            receive after 1200 -> ok end,
                            dix_sys_reboot();
                        false ->
                            ok
                    end;
                _ ->
                    ok
            end;
        _ ->
            ok
    end.

dix_portal_first_line([], Acc) -> lists:reverse(Acc);
dix_portal_first_line([13 | _], Acc) -> lists:reverse(Acc);
dix_portal_first_line([10 | _], Acc) -> lists:reverse(Acc);
dix_portal_first_line([C | R], Acc) -> dix_portal_first_line(R, [C | Acc]).

dix_split_char(Str, Sep) ->
    dix_split_char_acc(Str, Sep, [], []).

dix_split_char_acc([], _Sep, [], Acc) ->
    lists:reverse(Acc);
dix_split_char_acc([], _Sep, Cur, Acc) ->
    lists:reverse([lists:reverse(Cur) | Acc]);
dix_split_char_acc([C | R], Sep, Cur, Acc) when C == Sep ->
    case Cur of
        [] -> dix_split_char_acc(R, Sep, [], Acc);
        _  -> dix_split_char_acc(R, Sep, [], [lists:reverse(Cur) | Acc])
    end;
dix_split_char_acc([C | R], Sep, Cur, Acc) ->
    dix_split_char_acc(R, Sep, [C | Cur], Acc).

dix_portal_extract_path(Line) ->
    case dix_split_char(Line, 32) of
        [_Metodo, Path | _] -> Path;
        _ -> dix_str('/')
    end.

dix_portal_split_q([], Acc) -> {lists:reverse(Acc), []};
dix_portal_split_q([63 | R], Acc) -> {lists:reverse(Acc), R};
dix_portal_split_q([C | R], Acc) -> dix_portal_split_q(R, [C | Acc]).

dix_hex_val(C) when C >= 48, C =< 57 -> C - 48;
dix_hex_val(C) when C >= 65, C =< 70 -> C - 55;
dix_hex_val(C) when C >= 97, C =< 102 -> C - 87;
dix_hex_val(_) -> 0.

dix_url_decode([]) -> [];
dix_url_decode([43 | R]) -> [32 | dix_url_decode(R)];
dix_url_decode([37, H, L | R]) ->
    [(dix_hex_val(H) * 16) + dix_hex_val(L) | dix_url_decode(R)];
dix_url_decode([C | R]) -> [C | dix_url_decode(R)].

dix_utf8_decode_mcu([]) -> [];
dix_utf8_decode_mcu([B1, B2 | R]) when B1 >= 194, B1 =< 223, B2 >= 128, B2 =< 191 ->
    [((B1 band 31) bsl 6) bor (B2 band 63) | dix_utf8_decode_mcu(R)];
dix_utf8_decode_mcu([B1, B2, B3 | R]) when B1 >= 224, B1 =< 239, B2 >= 128, B2 =< 191, B3 >= 128, B3 =< 191 ->
    [((B1 band 15) bsl 12) bor ((B2 band 63) bsl 6) bor (B3 band 63) | dix_utf8_decode_mcu(R)];
dix_utf8_decode_mcu([C | R]) ->
    [C | dix_utf8_decode_mcu(R)].

dix_parse_qs(Qs) ->
    Pares = dix_split_char(Qs, 38),
    dix_parse_qs_list(Pares, []).

dix_parse_qs_list([], Acc) -> Acc;
dix_parse_qs_list([P | R], Acc) ->
    {K, V} = dix_split_eq(P, []),
    dix_parse_qs_list(R, [{dix_utf8_decode_mcu(dix_url_decode(K)), dix_utf8_decode_mcu(dix_url_decode(V))} | Acc]).

dix_split_eq([], Acc) -> {lists:reverse(Acc), []};
dix_split_eq([61 | R], Acc) -> {lists:reverse(Acc), R};
dix_split_eq([C | R], Acc) -> dix_split_eq(R, [C | Acc]).

dix_qs_get(Chave, Pares, Padrao) ->
    case lists:keyfind(Chave, 1, Pares) of
        {_, V} -> V;
        false  -> Padrao
    end.

dix_portal_http_resp(Ctype, BodyBin) ->
    dix_portal_http_resp_status(<<\"200 OK\">>, Ctype, BodyBin).

dix_portal_http_resp_status(StatusBin, Ctype, BodyBin) ->
    Len = list_to_binary(integer_to_list(byte_size(BodyBin))),
    iolist_to_binary([
        <<\"HTTP/1.0 \">>, StatusBin,
        <<\"\r\nContent-Type: \">>, Ctype,
        <<\"\r\nX-Content-Type-Options: nosniff\r\nCache-Control: no-store\r\nConnection: close\r\nContent-Length: \">>, Len,
        <<\"\r\n\r\n\">>, BodyBin
    ]).

dix_portal_check_pin(Qs) ->
    PinSalvo = dix_to_string(dix_flash_read(dix_str('portal_pin'), dix_str(''))),
    case PinSalvo of
        [] -> true;
        _ ->
            Pares = dix_parse_qs(Qs),
            PinIn = dix_qs_get(dix_str('pin'), Pares, []),
            PinIn == PinSalvo
    end.

dix_portal_403_resp() ->
    Html = <<\"<!doctype html><html><meta charset=utf-8><body style='font-family:sans-serif;background:#0f172a;color:#fff;padding:24px'><h2>403 - PIN invalido</h2><p>Informe o PIN do portal para alterar configuracoes.</p><a href=/ style='color:#38bdf8'>Voltar</a></body></html>\">>,
    {dix_portal_http_resp_status(<<\"403 Forbidden\">>, <<\"text/html; charset=utf-8\">>, Html), false}.

dix_ir_list_to_bin_mcu([]) -> <<>>;
dix_ir_list_to_bin_mcu(Lista) ->
    iolist_to_binary([<<(V band 255):8, ((V bsr 8) band 255):8>> || V <- Lista]).

dix_ir_send_raw(Pino, Freq, Dados) ->
    case dix_is_atomvm() of
        true ->
            Bin = if
                is_binary(Dados) -> Dados;
                is_list(Dados)   -> dix_ir_list_to_bin_mcu(Dados);
                true             -> <<>>
            end,
            case byte_size(Bin) >= 4 of
                true ->
                    case catch esp:ir_send_raw(Pino, Freq, Bin) of
                        ok -> true;
                        _  -> false
                    end;
                false ->
                    false
            end;
        false ->
            true
    end.

dix_ir_recv_raw(Pino, TimeoutMs) ->
    case dix_is_atomvm() of
        true ->
            case catch esp:ir_recv_raw(Pino, TimeoutMs) of
                Bin when is_binary(Bin), byte_size(Bin) >= 8 -> Bin;
                _ -> <<>>
            end;
        false ->
            <<>>
    end.

dix_ir_send_saved(Pino, Freq, Chave) ->
    case dix_is_atomvm() of
        true ->
            KAtom = list_to_atom(dix_to_string(Chave)),
            case catch esp:nvs_get_binary(dix_id(dix_ir), KAtom) of
                Bin when is_binary(Bin), byte_size(Bin) >= 8 ->
                    case catch esp:ir_send_raw(Pino, Freq, Bin) of
                        ok -> true;
                        _  -> false
                    end;
                _ ->
                    false
            end;
        false ->
            true
    end.

dix_ir_saved_pulses(KAtom) ->
    case dix_is_atomvm() of
        true ->
            case catch esp:nvs_get_binary(dix_id(dix_ir), KAtom) of
                Bin when is_binary(Bin), byte_size(Bin) >= 8 -> byte_size(Bin) div 2;
                _ -> 0
            end;
        false ->
            0
    end.

dix_portal_ir_learn_html(Label, KAtom) ->
    case dix_ir_recv_raw(19, 8000) of
        Bin when is_binary(Bin), byte_size(Bin) >= 8 ->
            catch esp:nvs_put_binary(dix_id(dix_ir), KAtom, Bin),
            Pulsos = list_to_binary(integer_to_list(byte_size(Bin) div 2)),
            iolist_to_binary([
                <<\"<!doctype html><html><meta charset=utf-8><body style='font-family:sans-serif;background:#0f172a;color:#fff;padding:24px;text-align:center'><h2>Clonado com sucesso!</h2><p>\">>,
                Label, <<\": \">>, Pulsos,
                <<\" pulsos salvos na NVS.</p><p><a href=/ style='color:#38bdf8'>Voltar ao Portal</a></p></body></html>\">>
            ]);
        _ ->
            iolist_to_binary([
                <<\"<!doctype html><html><meta charset=utf-8><body style='font-family:sans-serif;background:#0f172a;color:#fff;padding:24px;text-align:center'><h2>Tempo esgotado (8s)</h2><p>Nenhum sinal IR detectado no VS1838B (GPIO 19) para \">>,
                Label, <<\".</p><p><a href=/ style='color:#38bdf8'>Tentar novamente</a></p></body></html>\">>
            ])
    end.

dix_portal_ir_test_html(Label, ChaveStr) ->
    Ok = dix_ir_send_saved(18, 38000, ChaveStr),
    Msg = case Ok of
        true  -> <<\"Sinal IR transmitido no GPIO 18 (38 kHz)!\">>;
        false -> <<\"Nenhum sinal clonado ainda na NVS.\">>
    end,
    iolist_to_binary([
        <<\"<!doctype html><html><meta charset=utf-8><body style='font-family:sans-serif;background:#0f172a;color:#fff;padding:24px;text-align:center'><h2>Teste IR: \">>,
        Label, <<\"</h2><p>\">>, Msg,
        <<\"</p><p><a href=/ style='color:#38bdf8'>Voltar ao Portal</a></p></body></html>\">>
    ]).

dix_portal_utf8(V) ->
    list_to_binary(dix_utf8_encode_mcu(dix_to_string(V))).

dix_portal_dispatch_mcu(PathQ, Titulo) ->
    {Path, Qs} = dix_portal_split_q(PathQ, []),
    PStatus = dix_str('/api/status'),
    PSalvar = dix_str('/salvar'),
    PEsquecer = dix_str('/esquecer'),
    PIrLOn = dix_str('/ir/aprender_on'),
    PIrLOff = dix_str('/ir/aprender_off'),
    PIrTOn = dix_str('/ir/testar_on'),
    PIrTOff = dix_str('/ir/testar_off'),
    case Path of
        PIrLOn ->
            case dix_portal_check_pin(Qs) of
                true  -> {dix_portal_http_resp(<<\"text/html; charset=utf-8\">>, dix_portal_ir_learn_html(<<\"LIGAR AC\">>, dix_id(ac_on))), false};
                false -> dix_portal_403_resp()
            end;
        PIrLOff ->
            case dix_portal_check_pin(Qs) of
                true  -> {dix_portal_http_resp(<<\"text/html; charset=utf-8\">>, dix_portal_ir_learn_html(<<\"DESLIGAR AC\">>, dix_id(ac_off))), false};
                false -> dix_portal_403_resp()
            end;
        PIrTOn ->
            {dix_portal_http_resp(<<\"text/html; charset=utf-8\">>, dix_portal_ir_test_html(<<\"LIGAR AC\">>, dix_str('ac_on'))), false};
        PIrTOff ->
            {dix_portal_http_resp(<<\"text/html; charset=utf-8\">>, dix_portal_ir_test_html(<<\"DESLIGAR AC\">>, dix_str('ac_off'))), false};
        PStatus ->
            Ssid = dix_portal_utf8(dix_flash_read(dix_str('ssid'), dix_str(''))),
            Srv  = dix_portal_utf8(dix_flash_read(dix_str('server_url'), dix_str(''))),
            DevId = dix_portal_utf8(dix_flash_read(dix_str('device_id'), dix_str(''))),
            DevLoc = dix_portal_utf8(dix_flash_read(dix_str('device_local'), dix_str(''))),
            Corte = list_to_binary(integer_to_list(dix_flash_read(dix_str('tempo_corte'), 5))),
            Ip = dix_portal_utf8(dix_wifi_ip()),
            Rssi = list_to_binary(integer_to_list(dix_wifi_rssi())),
            Json = iolist_to_binary([
                <<\"{\\\"ok\\\":true,\\\"device_id\\\":\\\"\">>, DevId,
                <<\"\\\",\\\"device_local\\\":\\\"\">>, DevLoc,
                <<\"\\\",\\\"ssid\\\":\\\"\">>, Ssid,
                <<\"\\\",\\\"server_url\\\":\\\"\">>, Srv,
                <<\"\\\",\\\"tempo_corte_s\\\":\">>, Corte,
                <<\",\\\"ip\\\":\\\"\">>, Ip,
                <<\"\\\",\\\"rssi\\\":\">>, Rssi, <<\"}\">>
            ]),
            {dix_portal_http_resp(<<\"application/json; charset=utf-8\">>, Json), false};
        PSalvar ->
            case dix_portal_check_pin(Qs) of
                false -> dix_portal_403_resp();
                true ->
                    Pares = dix_parse_qs(Qs),
                    SsidOld = dix_to_string(dix_flash_read(dix_str('ssid'), dix_str(''))),
                    PassOld = dix_to_string(dix_flash_read(dix_str('pass'), dix_str(''))),
                    SrvOld  = dix_to_string(dix_flash_read(dix_str('server_url'), dix_str(''))),
                    DevIdOld = dix_to_string(dix_flash_read(dix_str('device_id'), dix_str(''))),
                    DevLocOld = dix_to_string(dix_flash_read(dix_str('device_local'), dix_str(''))),
                    KeyOld = dix_to_string(dix_flash_read(dix_str('api_key'), dix_str(''))),
                    PinOld = dix_to_string(dix_flash_read(dix_str('portal_pin'), dix_str(''))),
                    SsidNew = dix_qs_get(dix_str('ssid'), Pares, SsidOld),
                    PassIn  = dix_qs_get(dix_str('pass'), Pares, []),
                    PassNew = case PassIn == [] andalso SsidNew == SsidOld of true -> PassOld; false -> PassIn end,
                    SrvNew  = dix_qs_get(dix_str('server_url'), Pares, SrvOld),
                    DevIdNew = dix_qs_get(dix_str('device_id'), Pares, DevIdOld),
                    DevLocNew = dix_qs_get(dix_str('device_local'), Pares, DevLocOld),
                    KeyIn = dix_qs_get(dix_str('api_key'), Pares, []),
                    KeyNew = case KeyIn == [] of true -> KeyOld; false -> KeyIn end,
                    PinNovoIn = dix_qs_get(dix_str('novo_pin'), Pares, []),
                    PinFinal = case PinNovoIn == [] of true -> PinOld; false -> PinNovoIn end,
                    CorteStr = dix_qs_get(dix_str('tempo_corte'), Pares, dix_str('5')),
                    CorteVal0 = case catch list_to_integer(CorteStr) of N when is_integer(N) -> N; _ -> 5 end,
                    CorteVal = if CorteVal0 < 0 -> 0; CorteVal0 > 3600 -> 3600; true -> CorteVal0 end,
                    dix_flash_write(dix_str('ssid'), SsidNew),
                    dix_flash_write(dix_str('pass'), PassNew),
                    dix_flash_write(dix_str('server_url'), SrvNew),
                    dix_flash_write(dix_str('device_id'), DevIdNew),
                    dix_flash_write(dix_str('device_local'), DevLocNew),
                    dix_flash_write(dix_str('api_key'), KeyNew),
                    dix_flash_write(dix_str('portal_pin'), PinFinal),
                    dix_flash_write(dix_str('tempo_corte'), CorteVal),
                    Html = iolist_to_binary([
                        <<\"<!doctype html><html><meta charset=utf-8><body style='font-family:sans-serif;background:#0f172a;color:#fff;padding:24px'><h2>Salvo!</h2><p>ID: \">>,
                        dix_portal_utf8(DevIdNew), <<\"<br>Local: \">>, dix_portal_utf8(DevLocNew),
                        <<\"<br>SSID: \">>, dix_portal_utf8(SsidNew), <<\"<br>Servidor: \">>, dix_portal_utf8(SrvNew),
                        <<\"<br>Corte: \">>, list_to_binary(integer_to_list(CorteVal)),
                        <<\"s</p><p>Reiniciando...</p></body></html>\">>
                    ]),
                    {dix_portal_http_resp(<<\"text/html; charset=utf-8\">>, Html), true}
            end;
        PEsquecer ->
            case dix_portal_check_pin(Qs) of
                false -> dix_portal_403_resp();
                true ->
                    dix_flash_write(dix_str('ssid'), dix_str('')),
                    dix_flash_write(dix_str('pass'), dix_str('')),
                    Html = <<\"<!doctype html><html><meta charset=utf-8><body style='font-family:sans-serif;background:#0f172a;color:#fff;padding:24px'><h2>Wi-Fi apagado!</h2><p>Reiniciando...</p></body></html>\">>,
                    {dix_portal_http_resp(<<\"text/html; charset=utf-8\">>, Html), true}
            end;
        _ ->
            Ssid = dix_portal_utf8(dix_flash_read(dix_str('ssid'), dix_str(''))),
            Srv  = dix_portal_utf8(dix_flash_read(dix_str('server_url'), dix_str(''))),
            DevId = dix_portal_utf8(dix_flash_read(dix_str('device_id'), dix_str(''))),
            DevLoc = dix_portal_utf8(dix_flash_read(dix_str('device_local'), dix_str(''))),
            KeyCur = dix_portal_utf8(dix_flash_read(dix_str('api_key'), dix_str(''))),
            Corte = list_to_binary(integer_to_list(dix_flash_read(dix_str('tempo_corte'), 5))),
            Ip = dix_portal_utf8(dix_wifi_ip()),
            POn = list_to_binary(integer_to_list(dix_ir_saved_pulses(dix_id(ac_on)))),
            POff = list_to_binary(integer_to_list(dix_ir_saved_pulses(dix_id(ac_off)))),
            Html = iolist_to_binary([
                <<\"<!doctype html><html><head><meta charset=utf-8><meta name=viewport content='width=device-width,initial-scale=1'><style>body{font-family:sans-serif;background:#0f172a;color:#e2e8f0;padding:16px}.c{max-width:440px;margin:auto;background:#1e293b;padding:18px;border-radius:10px}input,button{width:100%;box-sizing:border-box;padding:10px;margin:6px 0;border-radius:6px;border:0}button{background:#0284c7;color:#fff;font-weight:bold}.d{background:#dc2626}.g{background:#059669}.ir{margin-top:14px;padding-top:12px;border-top:1px solid #334155}</style></head><body><div class=c><h3>\">>,
                dix_portal_utf8(Titulo),
                <<\"</h3><small>IP: \">>, Ip, <<\" | ID: \">>, DevId,
                <<\"</small><form action=/salvar>DEVICE_ID<input name=device_id value='\">>, DevId,
                <<\"' required>DEVICE_LOCAL<input name=device_local value='\">>, DevLoc,
                <<\"'>DEVICE_API_KEY<input name=api_key value='\">>, KeyCur,
                <<\"'>Rede Wi-Fi (SSID)<input name=ssid value='\">>, Ssid,
                <<\"' required>Senha Wi-Fi (vazio mantem)<input name=pass type=password>URL Servidor<input name=server_url value='\">>, Srv,
                <<\"' required>Corte(s)<input name=tempo_corte type=number min=0 max=3600 value=\">>, Corte,
                <<\">PIN Atual (se ativo)<input name=pin type=password>Novo PIN Portal (opcional)<input name=novo_pin type=password><button>Salvar e Reiniciar</button></form><div class=ir><b>Ar-Condicionado IR (TX:GP18 / RX:GP19)</b><br><small>ON: \">>, POn,
                <<\" pulsos | OFF: \">>, POff,
                <<\" pulsos (clique e aponte o controle em ate 8s)</small><form action=/ir/aprender_on><button class=g>Aprender LIGAR AC</button></form><form action=/ir/aprender_off><button class=g>Aprender DESLIGAR AC</button></form><form action=/ir/testar_on><button>Testar LIGAR AC</button></form><form action=/ir/testar_off><button>Testar DESLIGAR AC</button></form></div><form action=/esquecer><button class=d>Esquecer Wi-Fi</button></form></div></body></html>\">>
            ]),
            {dix_portal_http_resp(<<\"text/html; charset=utf-8\">>, Html), false}
    end.

dix_sntp_sync(Host) ->
    case dix_is_atomvm() of
        true ->
            catch network:start([{dix_id(sntp), [{dix_id(host), dix_to_string(Host)}]}]),
            true;
        false ->
            true
    end.

dix_rtc_now() ->
    dix_str('2026-12-04 00:00:00').

dix_rtc_timestamp() ->
    dix_now_ms() div 1000.

dix_pin_interrupt(Pino, Borda, _Pid) ->
    case dix_is_atomvm() of
        true ->
            BAtom = case dix_to_atom(Borda) of
                subida -> dix_id(rising);
                descida -> dix_id(falling);
                _ -> dix_id(both)
            end,
            catch gpio:set_int(Pino, BAtom),
            true;
        false ->
            true
    end.

dix_hash_sha256(Texto) ->
    case catch crypto:hash(dix_id(sha256), list_to_binary(dix_to_string(Texto))) of
        Bin when is_binary(Bin) -> dix_bytes_to_hex_mcu(binary_to_list(Bin));
        _ -> dix_str('')
    end.

dix_hmac_sha256(Chave, Texto) ->
    dix_hash_sha256(dix_to_string(Chave) ++ dix_to_string(Texto)).

dix_bytes_to_hex_mcu([]) -> [];
dix_bytes_to_hex_mcu([B | R]) ->
    H1 = dix_hex_nibble_mcu(B bsr 4),
    H2 = dix_hex_nibble_mcu(B band 15),
    [H1, H2 | dix_bytes_to_hex_mcu(R)].

dix_hex_nibble_mcu(N) when N < 10 -> 48 + N;
dix_hex_nibble_mcu(N) -> 87 + N.

dix_is_str(V) when is_binary(V) -> true;
dix_is_str(V) when is_list(V) -> true;
dix_is_str(_) -> false.

dix_is_map(V) when is_map(V) ->
    case maps:find('__struct__', V) of {ok, _} -> false; error -> true end;
dix_is_map(_) -> false.

dix_typeof(V) when is_integer(V) -> dix_str('int');
dix_typeof(V) when is_float(V) -> dix_str('float');
dix_typeof(V) when is_boolean(V) -> dix_str('bool');
dix_typeof(V) when is_binary(V) -> dix_str('string');
dix_typeof(V) when is_list(V) -> dix_str('list');
dix_typeof(V) when is_pid(V) -> dix_str('pid');
dix_typeof(V) when is_map(V) ->
    case maps:find('__struct__', V) of {ok, _} -> dix_str('struct'); error -> dix_str('map') end;
dix_typeof(_) -> dix_str('unknown').

dix_pct(A, Op, B) ->
    OpStr = dix_to_string(Op),
    case OpStr of
        \"de\" -> (A / 100.0) * B;
        \"+\" -> A * (1.0 + (B / 100.0));
        \"mais\" -> A * (1.0 + (B / 100.0));
        \"-\" -> A * (1.0 - (B / 100.0));
        \"menos\" -> A * (1.0 - (B / 100.0));
        \"em\" -> (A / B) * 100.0;
        \"para\" -> ((B - A) / A) * 100.0;
        \"reverso+\" -> A / (1.0 + (B / 100.0));
        \"reverso-\" -> A / (1.0 - (B / 100.0));
        _ -> (A / 100.0) * B
    end.

dix_regra3(A, B, C, Modo) ->
    case dix_to_string(Modo) of
        \"inversa\" -> (A * B) / C;
        _ -> (B * C) / A
    end.

dix_regra3_composta(Base, Grandezas) ->
    dix_regra3_comp_mcu(Base * 1.0, Grandezas).

dix_regra3_comp_mcu(Acc, []) -> Acc;
dix_regra3_comp_mcu(Acc, [[Antes, Depois, Modo] | Resto]) ->
    Novo = case dix_to_string(Modo) of
        \"inversa\" -> Acc * (Antes / Depois);
        _ -> Acc * (Depois / Antes)
    end,
    dix_regra3_comp_mcu(Novo, Resto);
dix_regra3_comp_mcu(Acc, [_ | Resto]) ->
    dix_regra3_comp_mcu(Acc, Resto).

dix_hw_uptime(Unidade) ->
    Agora = dix_now_ms(),
    Boot = case get(dix_boot_ms) of
        undefined -> put(dix_boot_ms, Agora), Agora;
        B         -> B
    end,
    Diff = if Agora >= Boot -> Agora - Boot; true -> 0 end,
    case dix_to_atom(Unidade) of
        s   -> Diff div 1000;
        sec -> Diff div 1000;
        m   -> Diff div 60000;
        min -> Diff div 60000;
        _   -> Diff
    end.

dix_hw_wdt_feed_mcu() ->
    case get(dix_wdt_enabled) of
        false -> ok;
        _ ->
            case get(dix_wdt_hw_on) of
                pico -> catch pico:wdt_feed();
                esp  -> catch esp:wdt_feed();
                true -> catch pico:wdt_feed();
                _    -> ok
            end
    end.

dix_wdt_auto_init() ->
    dix_wdt_init(15000).

dix_wdt_disable() ->
    case get(dix_wdt_hw_on) of
        pico -> catch pico:wdt_disable();
        esp  -> catch esp:wdt_disable();
        true -> catch pico:wdt_disable();
        _    -> ok
    end,
    put(dix_wdt_hw_on, undefined),
    put(dix_wdt_enabled, false),
    put(dix_wdt_timeout, 0),
    io:format(\"[WDT] Watchdog desativado pelo programador.~n\"),
    0.

dix_wdt_init(TimeoutMs) when is_integer(TimeoutMs), TimeoutMs =< 0 ->
    dix_wdt_disable();
dix_wdt_init(TimeoutMs) ->
    Tm = if is_integer(TimeoutMs), TimeoutMs > 0 -> TimeoutMs; true -> 15000 end,
    put(dix_wdt_enabled, true),
    put(dix_wdt_timeout, Tm),
    put(dix_wdt_last, dix_now_ms()),
    case dix_is_atomvm() of
        true ->
            TmPico = if Tm > 8000 -> 8000; true -> Tm end,
            case catch pico:wdt_enable(TmPico) of
                ok ->
                    put(dix_wdt_hw_on, pico),
                    io:format(\"[WDT] Hardware Watchdog RP2040 ATIVO (~p ms)~n\", [TmPico]);
                _  ->
                    case catch esp:wdt_enable(Tm) of
                        ok ->
                            put(dix_wdt_hw_on, esp),
                            io:format(\"[WDT] Hardware Watchdog ESP32 ATIVO (~p ms)~n\", [Tm]);
                        _  ->
                            io:format(\"[WDT] Aviso: modo software (~p ms)~n\", [Tm])
                    end
            end;
        false ->
            ok
    end,
    Tm.

dix_wdt_feed() ->
    case get(dix_wdt_enabled) of
        false -> 0;
        _ ->
            put(dix_wdt_last, dix_now_ms()),
            dix_hw_wdt_feed_mcu(),
            1
    end.

dix_wdt_ok() ->
    case get(dix_wdt_enabled) of
        false -> 0;
        _ ->
            Agora = dix_now_ms(),
            Tm = case get(dix_wdt_timeout) of undefined -> 15000; T -> T end,
            Last = case get(dix_wdt_last) of undefined -> Agora; L -> L end,
            if (Agora - Last) =< Tm -> 1; true -> 0 end
    end.

dix_nvs_encode_mcu(V) when is_integer(V) ->
    list_to_binary([73, 58 | integer_to_list(V)]);
dix_nvs_encode_mcu(true) ->
    <<66, 58, 49>>;
dix_nvs_encode_mcu(false) ->
    <<66, 58, 48>>;
dix_nvs_encode_mcu(V) ->
    list_to_binary([83, 58 | dix_to_string(V)]).

dix_nvs_decode_mcu(<<73, 58, Rest/binary>>, Padrao) ->
    case catch list_to_integer(binary_to_list(Rest)) of
        N when is_integer(N) -> N;
        _ -> Padrao
    end;
dix_nvs_decode_mcu(<<66, 58, 49>>, _Padrao) ->
    true;
dix_nvs_decode_mcu(<<66, 58, 48>>, _Padrao) ->
    false;
dix_nvs_decode_mcu(<<83, 58, Rest/binary>>, _Padrao) ->
    binary_to_list(Rest);
dix_nvs_decode_mcu(Bin, _Padrao) when is_binary(Bin) ->
    binary_to_list(Bin);
dix_nvs_decode_mcu(_, Padrao) ->
    Padrao.

dix_flash_write(Chave, Valor) ->
    K = dix_to_string(Chave),
    put({dix_id(dix_flash_kv), K}, Valor),
    Keys0 = case get(dix_flash_keys) of undefined -> []; L -> L end,
    case lists:member(K, Keys0) of
        true  -> ok;
        false -> put(dix_flash_keys, [K | Keys0])
    end,
    case dix_is_atomvm() of
        true ->
            catch esp:nvs_put_binary(dix_id(dix_nvs), list_to_atom(K), dix_nvs_encode_mcu(Valor));
        false ->
            ok
    end,
    Valor.

dix_flash_read(Chave, Padrao) ->
    K = dix_to_string(Chave),
    case dix_is_atomvm() of
        true ->
            case catch esp:nvs_get_binary(dix_id(dix_nvs), list_to_atom(K)) of
                Bin when is_binary(Bin) ->
                    V = dix_nvs_decode_mcu(Bin, Padrao),
                    put({dix_id(dix_flash_kv), K}, V),
                    V;
                _ ->
                    case get({dix_id(dix_flash_kv), K}) of
                        undefined -> Padrao;
                        V0        -> V0
                    end
            end;
        false ->
            case get({dix_id(dix_flash_kv), K}) of
                undefined -> Padrao;
                V0        -> V0
            end
    end.

dix_flash_erase(Chave) ->
    K = dix_to_string(Chave),
    erase({dix_id(dix_flash_kv), K}),
    case dix_is_atomvm() of
        true  -> catch esp:nvs_erase_key(dix_id(dix_nvs), list_to_atom(K));
        false -> ok
    end,
    true.

dix_flash_clear() ->
    Keys0 = case get(dix_flash_keys) of undefined -> []; L -> L end,
    dix_flash_clear_loop(Keys0),
    put(dix_flash_keys, []),
    case dix_is_atomvm() of
        true  -> catch esp:nvs_erase_all(dix_id(dix_nvs));
        false -> ok
    end,
    true.

dix_flash_clear_loop([]) -> ok;
dix_flash_clear_loop([K | R]) ->
    erase({dix_id(dix_flash_kv), K}),
    dix_flash_clear_loop(R).

dix_raw_str(V) when is_binary(V) -> binary_to_list(V);
dix_raw_str(V) when is_list(V)   -> V;
dix_raw_str(V) -> dix_to_string(V).

dix_to_string(V) when is_integer(V) -> integer_to_list(V);
dix_to_string(V) when is_float(V)   -> dix_float_to_str_mcu(V);
dix_to_string(V) when is_boolean(V) -> atom_to_list(V);
dix_to_string(V) when is_atom(V)    -> atom_to_list(V);
dix_to_string(V) when is_binary(V)  -> binary_to_list(V);
dix_to_string(V) when is_list(V)    -> V;
dix_to_string(V) when is_map(V)     -> dix_map_to_json(V);
dix_to_string(_)                    -> [].

dix_map_to_json(M) when is_map(M) ->
    [123 | dix_pairs_to_json(maps:to_list(M))] ++ [dix_id(125)];
dix_map_to_json(V) ->
    dix_to_string(V).

dix_pairs_to_json([]) -> [];
dix_pairs_to_json([{K, V}]) ->
    dix_json_key(K) ++ [dix_id(58) | dix_json_val(V)];
dix_pairs_to_json([{K, V} | R]) ->
    dix_json_key(K) ++ [dix_id(58) | dix_json_val(V)] ++ [dix_id(44) | dix_pairs_to_json(R)].

dix_json_key(K) ->
    [34 | dix_to_string(K)] ++ [dix_id(34)].

dix_json_val(V) when is_integer(V); is_float(V); is_boolean(V) ->
    dix_to_string(V);
dix_json_val(V) when is_map(V) ->
    dix_map_to_json(V);
dix_json_val(V) ->
    [34 | dix_to_string(V)] ++ [dix_id(34)].

dix_str_prefix([], _Str) -> true;
dix_str_prefix([C | R1], [C | R2]) -> dix_str_prefix(R1, R2);
dix_str_prefix(_, _) -> false.

dix_str_contains(_Str, []) -> true;
dix_str_contains([], _Sub) -> false;
dix_str_contains([_ | R] = Str, Sub) ->
    case dix_str_prefix(Sub, Str) of
        true  -> true;
        false -> dix_str_contains(R, Sub)
    end.

dix_str_replace(Str, [], _Para) -> Str;
dix_str_replace([], _De, _Para) -> [];
dix_str_replace([C | R] = Str, De, Para) ->
    case dix_str_prefix(De, Str) of
        true  -> Para ++ dix_str_replace(lists:nthtail(length(De), Str), De, Para);
        false -> [C | dix_str_replace(R, De, Para)]
    end.

dix_json_get(Json, Chave) ->
    dix_json_int(Json, Chave, 0).

dix_json_int(Json, Chave, Padrao) ->
    K = [34 | dix_to_string(Chave)] ++ [dix_id(34)],
    dix_find_json_key_mcu(dix_to_string(Json), K, Padrao).

dix_json_str(Json, Chave, Padrao) ->
    K = [34 | dix_to_string(Chave)] ++ [dix_id(34)],
    dix_find_json_str_mcu(dix_to_string(Json), K, dix_to_string(Padrao)).

dix_json_float(Json, Chave, Padrao) ->
    N = dix_json_int(Json, Chave, round(Padrao)),
    N * 1.0.

dix_json_bool(Json, Chave, Padrao) ->
    case dix_json_int(Json, Chave, -1) of
        1 -> true;
        0 -> false;
        _ -> Padrao
    end.

dix_json_encode(M) when is_map(M) ->
    dix_map_to_json(M);
dix_json_encode(Outro) ->
    dix_to_string(Outro).

dix_find_json_str_mcu([], _Key, Padrao) -> Padrao;
dix_find_json_str_mcu([_ | R] = Str, Key, Padrao) ->
    case dix_str_prefix(Key, Str) of
        true  -> dix_parse_json_str_colon_mcu(lists:nthtail(length(Key), Str), Padrao);
        false -> dix_find_json_str_mcu(R, Key, Padrao)
    end.

dix_parse_json_str_colon_mcu([], Padrao) -> Padrao;
dix_parse_json_str_colon_mcu([58 | Resto], Padrao) -> dix_parse_json_str_val_mcu(Resto, Padrao);
dix_parse_json_str_colon_mcu([_ | R], Padrao) -> dix_parse_json_str_colon_mcu(R, Padrao).

dix_parse_json_str_val_mcu([], Padrao) -> Padrao;
dix_parse_json_str_val_mcu([C | R], Padrao) when C == 32; C == 9; C == 10; C == 13 -> dix_parse_json_str_val_mcu(R, Padrao);
dix_parse_json_str_val_mcu([34 | R], _Padrao) -> dix_ler_ate_aspa_mcu(R, []);
dix_parse_json_str_val_mcu([45, D | R], _Padrao) when D >= 48, D =< 57 -> [45 | dix_ler_num_str_mcu([D | R], [])];
dix_parse_json_str_val_mcu([D | R], _Padrao) when D >= 48, D =< 57 -> dix_ler_num_str_mcu([D | R], []);
dix_parse_json_str_val_mcu(_, Padrao) -> Padrao.

dix_ler_num_str_mcu([D | R], Acc) when D >= 48, D =< 57 -> dix_ler_num_str_mcu(R, [D | Acc]);
dix_ler_num_str_mcu(_, Acc) -> lists:reverse(Acc).

dix_ler_ate_aspa_mcu([], Acc) -> lists:reverse(Acc);
dix_ler_ate_aspa_mcu([92, 34 | R], Acc) -> dix_ler_ate_aspa_mcu(R, [34 | Acc]);
dix_ler_ate_aspa_mcu([34 | _], Acc) -> lists:reverse(Acc);
dix_ler_ate_aspa_mcu([C | R], Acc) -> dix_ler_ate_aspa_mcu(R, [C | Acc]).

dix_find_json_key_mcu([], _Key, Padrao) ->
    Padrao;
dix_find_json_key_mcu([_ | R] = Str, Key, Padrao) ->
    case dix_str_prefix(Key, Str) of
        true  -> dix_read_after_colon_mcu(lists:nthtail(length(Key), Str), Padrao);
        false -> dix_find_json_key_mcu(R, Key, Padrao)
    end.

dix_read_after_colon_mcu([], Padrao) ->
    Padrao;
dix_read_after_colon_mcu([58 | Resto], Padrao) ->
    dix_parse_json_val_mcu(dix_skip_ws_quotes_mcu(Resto), Padrao);
dix_read_after_colon_mcu([_ | R], Padrao) ->
    dix_read_after_colon_mcu(R, Padrao).

dix_skip_ws_quotes_mcu([C | R]) when C == 32; C == 9; C == 10; C == 13; C == 34; C == 39 ->
    dix_skip_ws_quotes_mcu(R);
dix_skip_ws_quotes_mcu(Str) ->
    Str.

dix_parse_json_val_mcu([45, D | R], _Padrao) when D >= 48, D =< 57 ->
    -dix_read_digits_mcu([D | R], 0);
dix_parse_json_val_mcu([D | R], _Padrao) when D >= 48, D =< 57 ->
    dix_read_digits_mcu([D | R], 0);
dix_parse_json_val_mcu([116, 114, 117, 101 | _], _Padrao) -> 1;
dix_parse_json_val_mcu([102, 97, 108, 115, 101 | _], _Padrao) -> 0;
dix_parse_json_val_mcu([108, 105, 103, 97, 114 | _], _Padrao) -> 1;
dix_parse_json_val_mcu([100, 101, 115, 108, 105, 103, 97, 114 | _], _Padrao) -> 0;
dix_parse_json_val_mcu([111, 110 | _], _Padrao) -> 1;
dix_parse_json_val_mcu([111, 102, 102 | _], _Padrao) -> 0;
dix_parse_json_val_mcu(_, Padrao) -> Padrao.

dix_read_digits_mcu([D | R], Acc) when D >= 48, D =< 57 ->
    dix_read_digits_mcu(R, Acc * 10 + (D - 48));
dix_read_digits_mcu(_, Acc) ->
    Acc.

dix_to_int(V) when is_integer(V) -> V;
dix_to_int(V) when is_float(V)   -> trunc(V);
dix_to_int(V) when is_binary(V)  -> list_to_integer(binary_to_list(V));
dix_to_int(V) when is_list(V)    -> list_to_integer(V);
dix_to_int(_)                    -> 0.

dix_float_to_str_mcu(V) when V < 0.0 ->
    [45 | dix_float_to_str_mcu(-V)];
dix_float_to_str_mcu(V) ->
    Dec10 = trunc(V * 10.0 + 0.5),
    IntPart = Dec10 div 10,
    FracPart = Dec10 rem 10,
    integer_to_list(IntPart) ++ [46 | integer_to_list(FracPart)].

dix_to_float(V) when is_float(V)   -> V;
dix_to_float(V) when is_integer(V) -> V * 1.0;
dix_to_float(_)                    -> 0.0.

dix_to_bool(true) -> true;
dix_to_bool(1)    -> true;
dix_to_bool(_)    -> false.

dix_make_err(Msg) ->
    {dix_id(dix_err), dix_to_string(Msg)}.

dix_err_reason({badarith, _}) -> dix_str('divisao_por_zero');
dix_err_reason(badarith) -> dix_str('divisao_por_zero');
dix_err_reason({function_clause, _}) -> dix_str('indice_ou_argumento_invalido');
dix_err_reason(function_clause) -> dix_str('indice_ou_argumento_invalido');
dix_err_reason({badarg, _}) -> dix_str('argumento_invalido');
dix_err_reason(badarg) -> dix_str('argumento_invalido');
dix_err_reason({{dix_err, M}, _}) -> dix_to_string(M);
dix_err_reason({dix_err, M}) -> dix_to_string(M);
dix_err_reason(_) -> dix_str('erro_execucao').

dix_unwrap({'EXIT', Reason}) ->
    {dix_id(dix_err), dix_err_reason(Reason)};
dix_unwrap({dix_err, Msg}) ->
    {dix_id(dix_err), dix_to_string(Msg)};
dix_unwrap(Val) ->
    Val.

dix_try_or(Res, Padrao) ->
    case dix_unwrap(Res) of
        {dix_err, _} -> Padrao;
        Val          -> Val
    end.

dix_try_pair(Res) ->
    case dix_unwrap(Res) of
        {dix_err, Msg} -> {0, Msg};
        Val            -> {Val, dix_str('')}
    end.

dix_AutoPair({dix_err, Msg}) -> {0, dix_to_string(Msg)};
dix_AutoPair({A, B}) -> {A, B};
dix_AutoPair(Val) -> {Val, dix_str('')}.

dix_range(A, B) when A =< B -> lists:seq(A, B);
dix_range(A, B) -> lists:seq(A, B, -1).

dix_add(A, B) when is_number(A), is_number(B) -> A + B;
dix_add([H1 | T1], [H2 | T2]) -> [dix_add(H1, H2) | dix_add(T1, T2)];
dix_add([], []) -> [];
dix_add([H | T], B) when not is_list(B) -> [dix_add(H, B) | dix_add(T, B)];
dix_add(A, [H | T]) when not is_list(A) -> [dix_add(A, H) | dix_add(A, T)];
dix_add([], _B) -> [];
dix_add(_A, []) -> [];
dix_add(A, B) -> A + B.

dix_sub(A, B) when is_number(A), is_number(B) -> A - B;
dix_sub([H1 | T1], [H2 | T2]) -> [dix_sub(H1, H2) | dix_sub(T1, T2)];
dix_sub([], []) -> [];
dix_sub([H | T], B) when not is_list(B) -> [dix_sub(H, B) | dix_sub(T, B)];
dix_sub(A, [H | T]) when not is_list(A) -> [dix_sub(A, H) | dix_sub(A, T)];
dix_sub([], _B) -> [];
dix_sub(_A, []) -> [];
dix_sub(A, B) -> A - B.

dix_mul(A, B) when is_number(A), is_number(B) -> A * B;
dix_mul([H1 | T1], [H2 | T2]) -> [dix_mul(H1, H2) | dix_mul(T1, T2)];
dix_mul([], []) -> [];
dix_mul([H | T], B) when not is_list(B) -> [dix_mul(H, B) | dix_mul(T, B)];
dix_mul(A, [H | T]) when not is_list(A) -> [dix_mul(A, H) | dix_mul(A, T)];
dix_mul([], _B) -> [];
dix_mul(_A, []) -> [];
dix_mul(A, B) -> A * B.

dix_div([H1 | T1], [H2 | T2]) -> [dix_div(H1, H2) | dix_div(T1, T2)];
dix_div([], []) -> [];
dix_div([H | T], B) when not is_list(B) -> [dix_div(H, B) | dix_div(T, B)];
dix_div(A, [H | T]) when not is_list(A) -> [dix_div(A, H) | dix_div(A, T)];
dix_div([], _B) -> [];
dix_div(_A, []) -> [];
dix_div(A, B) when is_integer(A), is_integer(B) -> A div B;
dix_div(A, B) -> A / B.

dix_rem([H1 | T1], [H2 | T2]) -> [dix_rem(H1, H2) | dix_rem(T1, T2)];
dix_rem([], []) -> [];
dix_rem([H | T], B) when not is_list(B) -> [dix_rem(H, B) | dix_rem(T, B)];
dix_rem(A, [H | T]) when not is_list(A) -> [dix_rem(A, H) | dix_rem(A, T)];
dix_rem([], _B) -> [];
dix_rem(_A, []) -> [];
dix_rem(A, B) -> A rem B.

dix_pow([H1 | T1], [H2 | T2]) -> [dix_pow(H1, H2) | dix_pow(T1, T2)];
dix_pow([], []) -> [];
dix_pow([H | T], B) when not is_list(B) -> [dix_pow(H, B) | dix_pow(T, B)];
dix_pow(A, [H | T]) when not is_list(A) -> [dix_pow(A, H) | dix_pow(A, T)];
dix_pow([], _B) -> [];
dix_pow(_A, []) -> [];
dix_pow(A, B) when is_integer(A), is_integer(B), B >= 0 -> dix_pow_int(A, B, 1);
dix_pow(A, B) -> math:pow(A, B).

dix_pow_int(_A, 0, Acc) -> Acc;
dix_pow_int(A, B, Acc) -> dix_pow_int(A, B - 1, Acc * A).

dix_sqrt(X) when is_list(X) -> [dix_sqrt(E) || E <- X];
dix_sqrt(X) when is_number(X), X < 0 -> erlang:error(badarith);
dix_sqrt(X) when is_number(X) -> math:sqrt(X);
dix_sqrt(_) -> erlang:error(badarith).

dix_raiz(X, N) when is_list(X) -> [dix_raiz(E, N) || E <- X];
dix_raiz(_X, N) when N == 0; N == 0.0 -> erlang:error(badarith);
dix_raiz(X, N) when is_number(X), is_number(N), X == 0 ->
    if N < 0 -> erlang:error(badarith); true -> 0.0 end;
dix_raiz(X, N) when is_number(X), is_integer(N), X < 0, (N rem 2) =/= 0 ->
    -math:pow(-X, 1.0 / N);
dix_raiz(X, _N) when is_number(X), X < 0 ->
    erlang:error(badarith);
dix_raiz(X, N) when is_number(X), is_number(N) ->
    math:pow(X, 1.0 / N);
dix_raiz(_, _) ->
    erlang:error(badarith).

dix_reduce([], _Fun) -> 0;
dix_reduce([H | T], Fun) -> lists:foldl(Fun, H, T).

dix_make_map(Lista) -> dix_make_map(Lista, maps:from_list(dix_id([]))).
dix_make_map([], Acc) -> Acc;
dix_make_map([K, V | R], Acc) -> dix_make_map(R, maps:put(K, V, Acc));
dix_make_map([_], Acc) -> Acc.

dix_recv(Timeout) ->
    receive
        Msg when Msg =/= dix_wifi_connected,
                 Msg =/= dix_wifi_disconnected,
                 not (is_tuple(Msg) andalso tuple_size(Msg) == 2 andalso
                      (element(1, Msg) == dix_wifi_got_ip orelse is_reference(element(1, Msg)))) ->
            Msg
    after Timeout ->
        dix_str('timeout')
    end.

dix_list_nth(Bin, Idx) when is_binary(Bin) ->
    Tam = byte_size(Bin),
    Pos = if Idx < 0 -> Tam + Idx; true -> Idx end,
    binary:at(Bin, Pos);
dix_list_nth(Lista, Idx) ->
    Tam = length(Lista),
    Pos = if Idx < 0 -> Tam + Idx + 1; true -> Idx + 1 end,
    lists:nth(Pos, Lista).

dix_list_slice(Lista, _StartSpec, _EndSpec) -> Lista.

dix_has_empty([]) -> false;
dix_has_empty([[] | _]) -> true;
dix_has_empty([_ | R]) -> dix_has_empty(R).

dix_heads([]) -> [];
dix_heads([[H | _] | R]) -> [H | dix_heads(R)].

dix_tails([]) -> [];
dix_tails([[_ | T] | R]) -> [T | dix_tails(R)].

dix_iter_lists(Listas, Fun) -> dix_iter_lists(Listas, 0, Fun).
dix_iter_lists(Listas, Idx, Fun) ->
    case dix_has_empty(Listas) of
        true -> ok;
        false ->
            Cabecas = dix_heads(Listas),
            Caudas  = dix_tails(Listas),
            Fun(Idx, Cabecas),
            dix_iter_lists(Caudas, Idx + 1, Fun)
    end.

dix_call_method(Lista, Metodo, []) when is_list(Lista), (Metodo == len orelse Metodo == tamanho) -> length(Lista);
dix_call_method(Lista, Metodo, []) when is_list(Lista), (Metodo == sum orelse Metodo == somar) -> lists:sum(Lista);
dix_call_method(Lista, Metodo, []) when is_list(Lista), (Metodo == avg orelse Metodo == media) -> dix_div(lists:sum(Lista), length(Lista));
dix_call_method(Lista, Metodo, []) when is_list(Lista), (Metodo == max orelse Metodo == maior) -> lists:max(Lista);
dix_call_method(Lista, Metodo, []) when is_list(Lista), (Metodo == min orelse Metodo == menor) -> lists:min(Lista);
dix_call_method(Lista, Metodo, []) when is_list(Lista), (Metodo == sort orelse Metodo == ordenar) -> lists:sort(Lista);
dix_call_method(Lista, Metodo, []) when is_list(Lista), (Metodo == reverse orelse Metodo == inverter) -> lists:reverse(Lista);
dix_call_method(Lista, Metodo, []) when is_list(Lista), (Metodo == head orelse Metodo == primeiro) -> hd(Lista);
dix_call_method(Lista, Metodo, []) when is_list(Lista), (Metodo == tail orelse Metodo == resto) -> tl(Lista);
dix_call_method(Lista, Metodo, [Sub]) when is_list(Lista), (Metodo == contains orelse Metodo == contem) ->
    case lists:member(Sub, Lista) of
        true  -> true;
        false -> dix_str_contains(Lista, dix_to_string(Sub))
    end;
dix_call_method(Lista, Metodo, [De, Para]) when is_list(Lista), (Metodo == replace orelse Metodo == substituir) ->
    dix_str_replace(Lista, dix_to_string(De), dix_to_string(Para));
dix_call_method(Mapa, Metodo, []) when is_map(Mapa), (Metodo == len orelse Metodo == tamanho) -> maps:size(Mapa);
dix_call_method(Mapa, Metodo, []) when is_map(Mapa), (Metodo == keys orelse Metodo == chaves) -> maps:keys(Mapa);
dix_call_method(Mapa, Metodo, []) when is_map(Mapa), (Metodo == values orelse Metodo == valores) -> maps:values(Mapa);
dix_call_method(Mapa, Metodo, [Chave]) when is_map(Mapa), (Metodo == get orelse Metodo == obter) -> maps:get(Chave, Mapa, dix_str('indefinido'));
dix_call_method(Mapa, Metodo, [Chave]) when is_map(Mapa), (Metodo == has orelse Metodo == tem) -> maps:is_key(Chave, Mapa);
dix_call_method(Mapa, Metodo, [Chave]) when is_map(Mapa), (Metodo == remove orelse Metodo == remover) -> maps:remove(Chave, Mapa);
dix_call_method(Mapa, Metodo, [Chave, Valor]) when is_map(Mapa), (Metodo == put orelse Metodo == definir) -> maps:put(Chave, Valor, Mapa);
dix_call_method(Obj, Metodo, Args) when is_map(Obj) ->
    Struct = maps:get('__struct__', Obj),
    NomeFunc = list_to_atom(atom_to_list(Struct) ++ dix_a2l('__') ++ atom_to_list(Metodo)),
    apply(?MODULE, NomeFunc, [Obj | Args]).

dix_is_atomvm() ->
    case get(dix_avm_flag) of
        undefined ->
            Res = case catch erlang:system_info(machine) of
                [65 | _] -> true;
                'ATOM'   -> true;
                _        -> false
            end,
            put(dix_avm_flag, Res),
            Res;
        Flag ->
            Flag
    end.

dix_sleep(Ms) when is_integer(Ms), Ms >= 0 ->
    dix_wait_ms(Ms);
dix_sleep(Ms) when is_float(Ms), Ms >= 0 ->
    dix_sleep(trunc(Ms));
dix_sleep(_) ->
    ok.

dix_wait_ms(Ms) when Ms =< 0 ->
    ok;
dix_wait_ms(Ms) when Ms > 2000 ->
    case get(dix_wdt_hw_on) of
        undefined ->
            dix_wait_ms_chunk(Ms);
        false ->
            dix_wait_ms_chunk(Ms);
        _ ->
            dix_hw_wdt_feed_mcu(),
            dix_wait_ms_chunk(2000),
            dix_hw_wdt_feed_mcu(),
            dix_wait_ms(Ms - 2000)
    end;
dix_wait_ms(Ms) ->
    dix_hw_wdt_feed_mcu(),
    dix_wait_ms_chunk(Ms).

dix_wait_ms_chunk(Ms) ->
    dix_auto_gc_check(),
    case get(dix_pwm_active) of
        undefined ->
            receive after Ms -> ok end;
        [] ->
            receive after Ms -> ok end;
        CanaisPwm ->
            dix_pwm_modulate_ms(Ms, CanaisPwm)
    end.

dix_pwm_modulate_ms(MsRem, _Canais) when MsRem =< 0 ->
    ok;
dix_pwm_modulate_ms(MsRem, Canais) ->
    Ciclo = if MsRem < 10 -> MsRem; true -> 10 end,
    [{_PinoPrincipal, PctPrincipal} | _] = Canais,
    Ton = (PctPrincipal * Ciclo) div 100,
    Toff = Ciclo - Ton,
    dix_pwm_set_all(Canais, high),
    if Ton > 0 -> receive after Ton -> ok end; true -> ok end,
    if
        Toff > 0 ->
            dix_pwm_set_all(Canais, low),
            receive after Toff -> ok end;
        true ->
            ok
    end,
    dix_pwm_modulate_ms(MsRem - Ciclo, Canais).

dix_pwm_set_all([], _Nivel) -> ok;
dix_pwm_set_all([{Pino, _Pct} | R], Nivel) ->
    catch gpio:digital_write(Pino, Nivel),
    dix_pwm_set_all(R, Nivel).

dix_norm_level(1) -> 1;
dix_norm_level(true) -> 1;
dix_norm_level(_) -> 0.

dix_norm_pull(P) ->
    case dix_to_atom(P) of
        pull_up -> up; 'PULL_UP' -> up; up -> up; 'UP' -> up; in_pull_up -> up;
        pull_down -> down; 'PULL_DOWN' -> down; down -> down; 'DOWN' -> down; in_pull_down -> down;
        floating -> floating; 'FLOATING' -> floating; none -> floating; 'NONE' -> floating;
        _ -> none
    end.

dix_pin_mode(Pino, Modo) ->
    ModoAtom = dix_to_atom(Modo),
    case ModoAtom of
        adc -> dix_adc_init(Pino);
        'ADC' -> dix_adc_init(Pino);
        analog -> dix_adc_init(Pino);
        analogico -> dix_adc_init(Pino);
        pwm -> dix_pwm_init(Pino);
        'PWM' -> dix_pwm_init(Pino);
        _ ->
            case dix_norm_pull(ModoAtom) of
                up   -> dix_pin_mode(Pino, 'in', 'pull_up');
                down -> dix_pin_mode(Pino, 'in', 'pull_down');
                _ ->
                    Dir = case ModoAtom of
                        out -> output; 'OUT' -> output; saida -> output; 'SAIDA' -> output; output -> output;
                        _ -> input
                    end,
                    catch gpio:init(Pino),
                    catch gpio:set_pin_mode(Pino, Dir),
                    ok
            end
    end.

dix_pin_mode(Pino, Modo, Pull) ->
    ModoAtom = dix_to_atom(Modo),
    PullMode = dix_norm_pull(Pull),
    Dir = case ModoAtom of
        out -> output; 'OUT' -> output; saida -> output; 'SAIDA' -> output; output -> output;
        _ -> input
    end,
    catch gpio:init(Pino),
    catch gpio:set_pin_mode(Pino, Dir),
    case PullMode of
        none -> ok;
        up   -> put({dix_id(pico_pin_val), Pino}, 1), catch gpio:set_pin_pull(Pino, up);
        down -> put({dix_id(pico_pin_val), Pino}, 0), catch gpio:set_pin_pull(Pino, down);
        _    -> catch gpio:set_pin_pull(Pino, PullMode)
    end,
    ok.

dix_pin_write(Pino, 1) ->
    put({dix_id(pico_pin_out), Pino}, 1),
    catch gpio:digital_write(Pino, high),
    1;
dix_pin_write(Pino, true) ->
    put({dix_id(pico_pin_out), Pino}, 1),
    catch gpio:digital_write(Pino, high),
    1;
dix_pin_write(Pino, _) ->
    put({dix_id(pico_pin_out), Pino}, 0),
    catch gpio:digital_write(Pino, low),
    0.

dix_pin_read(Pino) ->
    case dix_is_atomvm() of
        true ->
            case catch gpio:digital_read(Pino) of
                high -> 1;
                1    -> 1;
                _    -> 0
            end;
        false ->
            case get({dix_id(pico_pin_val), Pino}) of
                V when is_integer(V) -> V;
                _ -> 0
            end
    end.

dix_pin_sim(Pino, Valor) ->
    Nivel = dix_norm_level(Valor),
    put({dix_id(pico_pin_val), Pino}, Nivel),
    Nivel.

dix_pin_toggle(Pino) ->
    Atual = case get({dix_id(pico_pin_out), Pino}) of 1 -> 1; _ -> 0 end,
    Novo = if Atual == 1 -> 0; true -> 1 end,
    dix_pin_write(Pino, Novo).

dix_pin_debounce(Pino) ->
    dix_pin_debounce(Pino, 20).

dix_pin_debounce(Pino, TempoMs) ->
    Deb = if is_integer(TempoMs), TempoMs > 0 -> TempoMs; true -> 20 end,
    Raw = dix_pin_read(Pino),
    Agora = dix_now_ms(),
    Chave = {dix_id(dix_pdeb), Pino},
    case get(Chave) of
        undefined ->
            put(Chave, {Raw, Raw, Agora}),
            Raw;
        {Estavel, RawLast, Since} ->
            if
                Raw =/= RawLast ->
                    put(Chave, {Estavel, Raw, Agora}),
                    Estavel;
                Raw =/= Estavel, (Agora - Since) >= Deb ->
                    put(Chave, {Raw, Raw, Agora}),
                    Raw;
                true ->
                    Estavel
            end
    end.

dix_btn_init(Pino) ->
    dix_btn_init(Pino, dix_str('pull_up'), 40).

dix_btn_init(Pino, Modo) ->
    dix_btn_init(Pino, Modo, 40).

dix_btn_init(Pino, Modo, DebMs) ->
    M = dix_to_atom(Modo),
    {PullStr, ActiveLow} = case M of
        pull_down  -> {dix_str('pull_down'), false};
        pulldown   -> {dix_str('pull_down'), false};
        ativo_alto -> {dix_str('pull_down'), false};
        _          -> {dix_str('pull_up'), true}
    end,
    dix_pin_mode(Pino, dix_str('entrada'), PullStr),
    Deb = if is_integer(DebMs), DebMs >= 0 -> DebMs; true -> 40 end,
    RawInt = dix_pin_read(Pino),
    RawBool = if ActiveLow -> RawInt == 0; true -> RawInt =/= 0 end,
    Agora = dix_now_ms(),
    put({dix_id(dix_btn), Pino}, {ActiveLow, Deb, 800, 350, RawBool, RawBool, Agora, 0, false, 0}),
    1.

dix_btn_step(Pino) ->
    Chave = {dix_id(dix_btn), Pino},
    case get(Chave) of
        undefined ->
            dix_btn_init(Pino),
            dix_btn_step(Pino);
        {ActiveLow, Deb, LongMs, DblMs, Stable, RawLast, RawSince, PressMs, LongFired, LastClickMs} ->
            Agora = dix_now_ms(),
            RawInt = dix_pin_read(Pino),
            Raw = if ActiveLow -> RawInt == 0; true -> RawInt =/= 0 end,
            if
                Raw =/= RawLast ->
                    {Ev, NFired} = if
                        Stable == true, LongFired == false, PressMs > 0, (Agora - PressMs) >= LongMs ->
                            {dix_str('segurado'), true};
                        true ->
                            {dix_str('nenhum'), LongFired}
                    end,
                    put(Chave, {ActiveLow, Deb, LongMs, DblMs, Stable, Raw, Agora, PressMs, NFired, LastClickMs}),
                    Held = if Stable == true, PressMs > 0 -> Agora - PressMs; true -> 0 end,
                    {Ev, Stable, Held};
                Raw =/= Stable, (Agora - RawSince) >= Deb ->
                    case Raw of
                        true ->
                            {Ev, NLc} = if
                                LastClickMs > 0, (Agora - LastClickMs) =< DblMs ->
                                    {dix_str('duplo_clique'), 0};
                                true ->
                                    {dix_str('pressionado'), LastClickMs}
                            end,
                            put(Chave, {ActiveLow, Deb, LongMs, DblMs, true, true, RawSince, Agora, false, NLc}),
                            {Ev, true, 0};
                        false ->
                            NLc = if LongFired == false -> Agora; true -> 0 end,
                            put(Chave, {ActiveLow, Deb, LongMs, DblMs, false, false, RawSince, 0, false, NLc}),
                            {dix_str('solto'), false, 0}
                    end;
                true ->
                    {Ev, NFired} = if
                        Stable == true, LongFired == false, PressMs > 0, (Agora - PressMs) >= LongMs ->
                            {dix_str('segurado'), true};
                        true ->
                            {dix_str('nenhum'), LongFired}
                    end,
                    put(Chave, {ActiveLow, Deb, LongMs, DblMs, Stable, RawLast, RawSince, PressMs, NFired, LastClickMs}),
                    Held = if Stable == true, PressMs > 0 -> Agora - PressMs; true -> 0 end,
                    {Ev, Stable, Held}
            end
    end.

dix_btn_event(Pino) ->
    {Ev, _Est, _Held} = dix_btn_step(Pino),
    Ev.

dix_btn_read(Pino) ->
    {_Ev, Est, _Held} = dix_btn_step(Pino),
    Est.

dix_btn_pressed(Pino) ->
    {Ev, _Est, _Held} = dix_btn_step(Pino),
    Ev == dix_str('pressionado') orelse Ev == dix_str('duplo_clique').

dix_btn_released(Pino) ->
    {Ev, _Est, _Held} = dix_btn_step(Pino),
    Ev == dix_str('solto').

dix_btn_held_ms(Pino) ->
    {_Ev, _Est, Held} = dix_btn_step(Pino),
    Held.

dix_pin_edge(Pino) ->
    dix_pin_edge(Pino, 'subida').

dix_pin_edge(Pino, Borda) ->
    Atual = dix_pin_read(Pino),
    Ant = case get({dix_id(pico_pin_edge_last), Pino}) of undefined -> 0; V -> V end,
    put({dix_id(pico_pin_edge_last), Pino}, Atual),
    case dix_to_atom(Borda) of
        descida -> if Ant == 1, Atual == 0 -> 1; true -> 0 end;
        falling -> if Ant == 1, Atual == 0 -> 1; true -> 0 end;
        down    -> if Ant == 1, Atual == 0 -> 1; true -> 0 end;
        ambas   -> if Ant =/= Atual -> 1; true -> 0 end;
        both    -> if Ant =/= Atual -> 1; true -> 0 end;
        change  -> if Ant =/= Atual -> 1; true -> 0 end;
        _       -> if Ant == 0, Atual == 1 -> 1; true -> 0 end
    end.

dix_pulse_sim(Pino, Us) ->
    UsInt = if is_integer(Us), Us >= 0 -> Us; true -> 0 end,
    put({dix_id(pico_pulse_us), Pino}, UsInt),
    UsInt.

dix_pulse_in(Pino, Nivel) ->
    dix_pulse_in(Pino, Nivel, 30000).

dix_pulse_in(Pino, _Nivel, _TimeoutUs) ->
    case get({dix_id(pico_pulse_us), Pino}) of
        undefined -> 1450;
        Us        -> Us
    end.

dix_dht_read_raw(Pino, StartLowMs) ->
    case dix_is_atomvm() of
        true ->
            io:format(\"[DHT] A.nif_enter pin=~p~n\", [Pino]),
            Res = case catch atomvm:platform() of
                esp32 ->
                    case catch esp:dht_read(Pino, StartLowMs) of
                        <<E0, E1, E2, E3, E4>> -> [E0, E1, E2, E3, E4];
                        error -> [0, 0, 0, 0, 0];
                        OutroEsp ->
                            io:format(\"[DHT] B.esp_outro=~p~n\", [OutroEsp]),
                            [0, 0, 0, 0, 0]
                    end;
                _ ->
                    case catch pico:dht_read(Pino, StartLowMs) of
                        <<B0, B1, B2, B3, B4>> -> [B0, B1, B2, B3, B4];
                        error -> [0, 0, 0, 0, 0];
                        _ -> []
                    end
            end,
            io:format(\"[DHT] B.nif_exit len=~p~n\", [length(Res)]),
            Res;
        false ->
            []
    end.

dix_ultrasonic_cm(PinoTrig, PinoEcho) ->
    dix_pin_write(PinoTrig, 1),
    dix_pin_write(PinoTrig, 0),
    PulsoUs = dix_pulse_in(PinoEcho, 1, 30000),
    (PulsoUs * 10) div 580.

dix_board_led(1) ->
    catch pico:cyw43_arch_gpio_put(0, 1),
    1;
dix_board_led(true) ->
    catch pico:cyw43_arch_gpio_put(0, 1),
    1;
dix_board_led(_) ->
    catch pico:cyw43_arch_gpio_put(0, 0),
    0.

dix_pull_up(Pino) ->
    dix_pin_mode(Pino, 'in', 'pull_up').

dix_pull_down(Pino) ->
    dix_pin_mode(Pino, 'in', 'pull_down').

dix_constrain(Val, Min, Max) ->
    if Val < Min -> Min; Val > Max -> Max; true -> Val end.

dix_adc_chip(Chip) ->
    dix_adc_chip(Chip, 0).

dix_adc_chip(Chip, _Bus) ->
    ChipAtom = dix_to_atom(Chip),
    case ChipAtom of
        mcp3008 -> put(pico_adc_bits, 10), dix_str('mcp3008');
        ads1115 -> put(pico_adc_bits, 15), dix_str('ads1115');
        _       -> put(pico_adc_bits, 12), dix_str('internal')
    end.

dix_adc_attach(PinoVirtual, Chip, Canal) ->
    dix_adc_attach(PinoVirtual, Chip, Canal, 0).

dix_adc_attach(PinoVirtual, _Chip, _Canal, _Bus) ->
    PinoVirtual.

dix_adc_vref(_Vref) ->
    ok.

dix_adc_vref(_Pino, _Vref) ->
    ok.

dix_norm_adc_pin(0) -> 26;
dix_norm_adc_pin(1) -> 27;
dix_norm_adc_pin(2) -> 28;
dix_norm_adc_pin(3) -> 29;
dix_norm_adc_pin(P) -> P.

dix_adc_max() ->
    case get(pico_adc_bits) of
        8  -> 255;
        10 -> 1023;
        15 -> 32767;
        16 -> 65535;
        _  -> 4095
    end.

dix_adc_init(Pino) ->
    PinoNorm = dix_norm_adc_pin(Pino),
    catch gpio:init(PinoNorm),
    catch gpio:set_pin_mode(PinoNorm, input),
    catch gpio:set_pin_pull(PinoNorm, floating),
    PinoNorm.

dix_adc_res(Bits) ->
    BitsVal = if Bits == 8; Bits == 10; Bits == 12; Bits == 15; Bits == 16 -> Bits; true -> 12 end,
    put(pico_adc_bits, BitsVal),
    BitsVal.

dix_adc_res(_Pino, Bits) ->
    dix_adc_res(Bits).

dix_adc_atten(_Pino, _Aten) ->
    ok.

dix_adc_read(Pino) ->
    PinoNorm = dix_norm_adc_pin(Pino),
    Max = dix_adc_max(),
    Val = case get({dix_id(pico_adc_val), PinoNorm}) of
        undefined -> Max div 2;
        V         -> V
    end,
    if Val < 0 -> 0; Val > Max -> Max; true -> Val end.

dix_adc_avg(Pino) ->
    dix_adc_avg(Pino, 10).

dix_adc_avg(Pino, Amostras) ->
    N = if is_integer(Amostras), Amostras > 0 -> Amostras; true -> 1 end,
    dix_adc_avg_loop(Pino, N, 0) div N.

dix_adc_avg_loop(_Pino, 0, Acc) ->
    Acc;
dix_adc_avg_loop(Pino, N, Acc) ->
    dix_adc_avg_loop(Pino, N - 1, Acc + dix_adc_read(Pino)).

dix_adc_mv(Pino) ->
    Raw = dix_adc_read(Pino),
    (Raw * 3300) div dix_adc_max().

dix_adc_volts(Pino) ->
    Raw = dix_adc_read(Pino),
    ((Raw * 330) div dix_adc_max()) / float(dix_id(100)).

dix_adc_pct(Pino) ->
    Raw = dix_adc_read(Pino),
    (Raw * 100) div dix_adc_max().

dix_adc_map(Valor, DeMin, DeMax, ParaMin, ParaMax) ->
    SpanDe = DeMax - DeMin,
    if
        SpanDe == 0 -> ParaMin;
        true -> ParaMin + (((Valor - DeMin) * (ParaMax - ParaMin)) div SpanDe)
    end.

dix_adc_sim(Pino, Valor) ->
    PinoNorm = dix_norm_adc_pin(Pino),
    Max = dix_adc_max(),
    ValClamp = if Valor < 0 -> 0; Valor > Max -> Max; true -> dix_to_int(Valor) end,
    put({dix_id(pico_adc_val), PinoNorm}, ValClamp),
    ValClamp.

dix_adc_read_multi([]) -> [];
dix_adc_read_multi([P | R]) -> [dix_adc_read(P) | dix_adc_read_multi(R)].

dix_adc_calibrate(Pino, RawMin, RawMax, OutMin, OutMax) ->
    PinoNorm = dix_norm_adc_pin(Pino),
    put({dix_id(pico_adc_cal), PinoNorm}, {RawMin, RawMax, OutMin, OutMax}),
    true.

dix_adc_read_cal(Pino) ->
    PinoNorm = dix_norm_adc_pin(Pino),
    Raw = dix_adc_read(Pino),
    case get({dix_id(pico_adc_cal), PinoNorm}) of
        {RawMin, RawMax, OutMin, OutMax} ->
            dix_adc_map(Raw, RawMin, RawMax, OutMin, OutMax);
        _ ->
            Raw
    end.

dix_adc_threshold(Pino, Limiar) ->
    dix_adc_threshold(Pino, Limiar, 0).

dix_adc_threshold(Pino, Limiar, Histerese) ->
    PinoNorm = dix_norm_adc_pin(Pino),
    Raw = dix_adc_read(Pino),
    EstAnt = case get({dix_id(pico_adc_thresh), PinoNorm}) of undefined -> 0; S -> S end,
    Novo = if
        Raw >= (Limiar + Histerese) -> 1;
        Raw =< (Limiar - Histerese) -> 0;
        true -> EstAnt
    end,
    put({dix_id(pico_adc_thresh), PinoNorm}, Novo),
    Novo.

dix_adc_watch(Pino, Delta) ->
    PinoNorm = dix_norm_adc_pin(Pino),
    Raw = dix_adc_read(Pino),
    case get({dix_id(pico_adc_watch), PinoNorm}) of
        undefined ->
            put({dix_id(pico_adc_watch), PinoNorm}, Raw),
            1;
        Ultima when abs(Raw - Ultima) >= Delta ->
            put({dix_id(pico_adc_watch), PinoNorm}, Raw),
            1;
        _ ->
            0
    end.

dix_adc_info(Pino) ->
    dix_adc_read(Pino).

dix_chip_temp() ->
    Raw4 = case get({dix_id(pico_adc_val), 4}) of
        undefined -> 876;
        V         -> V
    end,
    Mv = (Raw4 * 3300) div 4095,
    27 - (((Mv - 706) * 1000) div 1721).

dix_chip_temp(_Unidade) ->
    dix_chip_temp().

dix_pwm_get_range(Pino) ->
    case get({dix_id(pico_pwm_range), Pino}) of
        undefined -> 100;
        R when is_integer(R), R > 0 -> R;
        _ -> 100
    end.

dix_pwm_init(Pino) ->
    dix_pwm_init(Pino, 1000).

dix_pwm_init(Pino, FreqHz) ->
    FreqEf = if is_integer(FreqHz), FreqHz > 0 -> FreqHz; true -> 1000 end,
    catch gpio:init(Pino),
    catch gpio:set_pin_mode(Pino, output),
    catch gpio:digital_write(Pino, low),
    put({dix_id(pico_pwm_init), Pino}, true),
    put({dix_id(pico_pwm_freq), Pino}, FreqEf),
    case get({dix_id(pico_pwm_range), Pino}) of
        undefined -> put({dix_id(pico_pwm_range), Pino}, 100);
        _         -> ok
    end,
    put({dix_id(pico_pwm_val), Pino}, 0),
    Pino.

dix_pwm_freq(Pino, FreqHz) ->
    FreqEf = if is_integer(FreqHz), FreqHz > 0 -> FreqHz; true -> 1000 end,
    put({dix_id(pico_pwm_freq), Pino}, FreqEf),
    FreqEf.

dix_pwm_range(Pino, MaxDuty) ->
    MaxEf = if is_integer(MaxDuty), MaxDuty > 0 -> MaxDuty; true -> 100 end,
    put({dix_id(pico_pwm_range), Pino}, MaxEf),
    MaxEf.

dix_pwm_write(Pino, Duty) ->
    case get({dix_id(pico_pwm_init), Pino}) of
        true -> ok;
        _    -> dix_pwm_init(Pino)
    end,
    Escala = dix_pwm_get_range(Pino),
    DutyInt = dix_to_int(Duty),
    DutyClamp = if DutyInt < 0 -> 0; DutyInt > Escala -> Escala; true -> DutyInt end,
    Pct = (DutyClamp * 100) div Escala,
    put({dix_id(pico_pwm_val), Pino}, DutyClamp),
    Ativos0 = case get(dix_pwm_active) of undefined -> []; L -> L end,
    AtivosSemPino = dix_pwm_remove_pin(Ativos0, Pino),
    if
        Pct =< 0 ->
            put(dix_pwm_active, AtivosSemPino),
            catch gpio:digital_write(Pino, low);
        Pct >= 100 ->
            put(dix_pwm_active, AtivosSemPino),
            catch gpio:digital_write(Pino, high);
        true ->
            put(dix_pwm_active, [{Pino, Pct} | AtivosSemPino])
    end,
    DutyClamp.

dix_pwm_remove_pin([], _Pino) -> [];
dix_pwm_remove_pin([{P, _} | R], Pino) when P == Pino -> dix_pwm_remove_pin(R, Pino);
dix_pwm_remove_pin([H | R], Pino) -> [H | dix_pwm_remove_pin(R, Pino)].

dix_pwm_read(Pino) ->
    case get({dix_id(pico_pwm_val), Pino}) of
        undefined -> 0;
        V         -> V
    end.

dix_pwm_pct(Pino) ->
    Escala = dix_pwm_get_range(Pino),
    (dix_pwm_read(Pino) * 100) div Escala.

dix_pwm_pct(Pino, Pct) ->
    Escala = dix_pwm_get_range(Pino),
    Duty = (dix_to_int(Pct) * Escala) div 100,
    dix_pwm_write(Pino, Duty).

dix_pwm_stop(Pino) ->
    dix_pwm_write(Pino, 0),
    0.

dix_pwm_fade(Pino, DeDuty, ParaDuty, DuracaoMs) ->
    Dist = abs(dix_to_int(ParaDuty) - dix_to_int(DeDuty)),
    Passo = if Dist >= 10 -> Dist div 10; true -> 1 end,
    DelayMs = if is_integer(DuracaoMs), DuracaoMs >= 10 -> DuracaoMs div 10; true -> 10 end,
    dix_pwm_fade(Pino, DeDuty, ParaDuty, Passo, DelayMs).

dix_pwm_fade(Pino, DeDuty, ParaDuty, Passo, DelayMs) ->
    PassoAbs = if is_integer(Passo), Passo > 0 -> Passo; is_integer(Passo), Passo < 0 -> -Passo; true -> 5 end,
    DelayEf = if is_integer(DelayMs), DelayMs > 0 -> DelayMs; true -> 10 end,
    dix_pwm_fade_loop(Pino, dix_to_int(DeDuty), dix_to_int(ParaDuty), PassoAbs, DelayEf).

dix_pwm_fade_loop(Pino, Atual, Alvo, Passo, DelayMs) when Atual < Alvo ->
    dix_pwm_write(Pino, Atual),
    dix_sleep(DelayMs),
    Prox = if Atual + Passo > Alvo -> Alvo; true -> Atual + Passo end,
    dix_pwm_fade_loop(Pino, Prox, Alvo, Passo, DelayMs);
dix_pwm_fade_loop(Pino, Atual, Alvo, Passo, DelayMs) when Atual > Alvo ->
    dix_pwm_write(Pino, Atual),
    dix_sleep(DelayMs),
    Prox = if Atual - Passo < Alvo -> Alvo; true -> Atual - Passo end,
    dix_pwm_fade_loop(Pino, Prox, Alvo, Passo, DelayMs);
dix_pwm_fade_loop(Pino, Alvo, Alvo, _Passo, _DelayMs) ->
    dix_pwm_write(Pino, Alvo).

dix_pwm_servo(Pino, Angulo) ->
    AngInt = dix_to_int(Angulo),
    AngClamp = if AngInt < 0 -> 0; AngInt > 180 -> 180; true -> AngInt end,
    case get({dix_id(pico_pwm_init), Pino}) of
        true -> ok;
        _    -> dix_pwm_init(Pino, 50)
    end,
    put({dix_id(pico_pwm_freq), Pino}, 50),
    DutyPct = 3 + ((AngClamp * 10) div 180),
    put({dix_id(pico_pwm_val), Pino}, DutyPct),
    catch gpio:digital_write(Pino, high),
    receive after 2 -> ok end,
    catch gpio:digital_write(Pino, low),
    AngClamp.

dix_pwm_tone(Pino, FreqHz) ->
    FreqEf = if is_integer(FreqHz), FreqHz > 0 -> FreqHz; true -> 1000 end,
    case get({dix_id(pico_pwm_init), Pino}) of
        true -> ok;
        _    -> dix_pwm_init(Pino, FreqEf)
    end,
    dix_pwm_write(Pino, dix_pwm_get_range(Pino) div 2),
    FreqEf.

dix_pwm_tone(Pino, FreqHz, DuracaoMs) ->
    FreqEf = if is_integer(FreqHz), FreqHz > 0 -> FreqHz; true -> 1000 end,
    DurEf = if is_integer(DuracaoMs), DuracaoMs > 0 -> DuracaoMs; true -> 100 end,
    case get({dix_id(pico_pwm_init), Pino}) of
        true -> ok;
        _    -> dix_pwm_init(Pino, FreqEf)
    end,
    dix_pwm_write(Pino, dix_pwm_get_range(Pino) div 2),
    dix_sleep(DurEf),
    dix_pwm_stop(Pino),
    FreqEf.

dix_i2c_init(Sda, Scl) ->
    dix_i2c_init(Sda, Scl, 400000).

dix_i2c_init(Sda, Scl, FreqHz) ->
    put(pico_i2c_cfg, {Sda, Scl, FreqHz}),
    case dix_is_atomvm() of
        true ->
            Cfg = [{dix_id(sda), Sda}, {dix_id(scl), Scl}, {dix_id(clock_speed_hz), FreqHz}],
            case catch i2c:open(Cfg) of
                {ok, H} -> put(pico_i2c_handle, H);
                H when is_port(H); is_pid(H) -> put(pico_i2c_handle, H);
                _ -> ok
            end;
        false ->
            ok
    end,
    true.

dix_i2c_scan() ->
    [dix_id(60), dix_id(72), dix_id(118)].

dix_i2c_write(End, Reg, Val) ->
    put({dix_id(pico_i2c), End, Reg}, Val),
    case get(pico_i2c_handle) of
        undefined -> ok;
        H -> catch i2c:write_bytes(H, End, [dix_id(Reg), dix_id(Val)])
    end,
    Val.

dix_i2c_read(End, Reg) ->
    case get(pico_i2c_handle) of
        undefined ->
            case get({dix_id(pico_i2c), End, Reg}) of undefined -> 0; V -> V end;
        H ->
            case catch i2c:read_bytes(H, End, Reg, 1) of
                {ok, <<Byte>>} -> Byte;
                <<Byte>> -> Byte;
                {ok, [Byte | _]} -> Byte;
                _ ->
                    case get({dix_id(pico_i2c), End, Reg}) of undefined -> 0; V -> V end
            end
    end.

dix_spi_init(Sck, Mosi, Miso, Cs) ->
    put({dix_id(pico_spi_cfg), Cs}, {Sck, Mosi, Miso}),
    case dix_is_atomvm() of
        true ->
            case get({dix_id(pico_spi_handle), Cs}) of
                OldH when is_pid(OldH); is_port(OldH) -> catch spi:close(OldH);
                _ -> ok
            end,
            Params = [
                {dix_id(bus_config), [
                    {dix_id(peripheral), dix_str('spi2')},
                    {dix_id(sclk), Sck},
                    {dix_id(mosi), Mosi},
                    {dix_id(miso), Miso}
                ]},
                {dix_id(device_config), [
                    {dix_id(dix_dev), [
                        {dix_id(cs), Cs},
                        {dix_id(clock_speed_hz), 1000000},
                        {dix_id(mode), 0},
                        {dix_id(address_len_bits), 0},
                        {dix_id(command_len_bits), 0}
                    ]}
                ]}
            ],
            case catch spi:open(Params) of
                H when is_pid(H); is_port(H) ->
                    put({dix_id(pico_spi_handle), Cs}, H),
                    true;
                ErrSpi ->
                    erlang:display({dix_id(spi_open_err), ErrSpi}),
                    false
            end;
        false ->
            true
    end.

dix_spi_bytes_to_bin_mcu(L) ->
    list_to_binary([B band 255 || B <- L]).

dix_spi_transfer(Cs, Dado) ->
    put({dix_id(pico_spi_last), Cs}, Dado),
    case dix_is_atomvm() of
        true ->
            case get({dix_id(pico_spi_handle), Cs}) of
                H when is_pid(H); is_port(H) ->
                    if
                        is_integer(Dado) ->
                            Tx = <<(Dado band 255):8>>,
                            case catch spi:write_read(H, dix_id(dix_dev), #{dix_id(write_data) => Tx}) of
                                {ok, <<Rx:8, _/binary>>} -> Rx;
                                _ -> 0
                            end;
                        is_list(Dado) ->
                            Tx = dix_spi_bytes_to_bin_mcu(Dado),
                            case catch spi:write_read(H, dix_id(dix_dev), #{dix_id(write_data) => Tx}) of
                                {ok, RxBin} when is_binary(RxBin) -> binary_to_list(RxBin);
                                _ -> Dado
                            end;
                        is_binary(Dado) ->
                            case catch spi:write_read(H, dix_id(dix_dev), #{dix_id(write_data) => Dado}) of
                                {ok, RxBin} when is_binary(RxBin) -> RxBin;
                                _ -> Dado
                            end;
                        true ->
                            Dado
                    end;
                _ ->
                    Dado
            end;
        false ->
            Dado
    end.

dix_uart_init(Tx, Rx, Baud) ->
    dix_uart_init(0, Tx, Rx, Baud).

dix_uart_init(Porta, Tx, Rx, Baud) ->
    put({dix_id(pico_uart_cfg), Porta}, {Tx, Rx, Baud}),
    case dix_is_atomvm() of
        true ->
            UartNome = case Porta of
                1 -> dix_str('UART1');
                2 -> dix_str('UART2');
                _ -> dix_str('UART0')
            end,
            Cfg = [{dix_id(tx), Tx}, {dix_id(rx), Rx}, {dix_id(speed), Baud}],
            case catch uart:open(UartNome, Cfg) of
                {ok, H} -> put({dix_id(pico_uart_handle), Porta}, H);
                H when is_port(H); is_pid(H) -> put({dix_id(pico_uart_handle), Porta}, H);
                _ -> ok
            end;
        false ->
            ok
    end,
    true.

dix_uart_send(Porta, Texto) ->
    Str = dix_to_string(Texto),
    put({dix_id(pico_uart_buf), Porta}, Str),
    case get({dix_id(pico_uart_handle), Porta}) of
        undefined -> ok;
        H -> catch uart:write(H, Str)
    end,
    true.

dix_uart_recv(Porta) ->
    case get({dix_id(pico_uart_buf), Porta}) of undefined -> dix_str('OK'); B -> B end.

dix_format_ipv4({A, B, C, D}) ->
    integer_to_list(A) ++ [dix_id(46) | integer_to_list(B)] ++
    [dix_id(46) | integer_to_list(C)] ++ [dix_id(46) | integer_to_list(D)];
dix_format_ipv4(_) ->
    dix_str('192.168.1.120').

dix_close_http_cache_mcu() ->
    case get(pico_last_http_sock) of
        {CacheKey, Sock} ->
            catch socket:close(Sock),
            erase(CacheKey),
            erase(pico_last_http_sock);
        _ ->
            ok
    end,
    catch erlang:garbage_collect(),
    ok.

dix_clear_http_cache_noclose_mcu() ->
    case get(pico_last_http_sock) of
        {CacheKey, _Sock} ->
            erase(CacheKey),
            erase(pico_last_http_sock);
        _ ->
            ok
    end,
    case get(pico_last_dns_host) of
        undefined -> ok;
        OldHost ->
            erase({pico_dns, OldHost}),
            erase(pico_last_dns_host)
    end,
    ok.

dix_wifi_stop_safe() ->
    dix_clear_http_cache_noclose_mcu(),
    case get(pico_net_started) of
        true ->
            dix_hw_wdt_feed_mcu(),
            receive after 300 -> ok end,
            catch network:stop(),
            put(pico_net_started, false),
            catch erlang:garbage_collect(),
            dix_hw_wdt_feed_mcu(),
            receive after 1500 -> ok end,
            dix_hw_wdt_feed_mcu();
        _ ->
            ok
    end.

dix_wifi_poll_events() ->
    receive
        {dix_wifi_got_ip, {IpTuple, _Mask, _Gw}} ->
            dix_clear_http_cache_noclose_mcu(),
            IpReal = dix_format_ipv4(IpTuple),
            put(pico_wifi_ip, IpReal),
            put(pico_wifi_last_ip, IpReal),
            put(pico_wifi_status, dix_str('CONECTADO')),
            put(pico_http_fails, 0),
            put(pico_wifi_just_up, true),
            put(pico_wifi_ever_ok, true),
            put(pico_boot_retry_cnt, 0),
            dix_wifi_poll_events();
        {dix_wifi_got_ip, _} ->
            dix_clear_http_cache_noclose_mcu(),
            put(pico_wifi_ip, dix_str('192.168.1.120')),
            put(pico_wifi_status, dix_str('CONECTADO')),
            put(pico_http_fails, 0),
            put(pico_wifi_just_up, true),
            put(pico_wifi_ever_ok, true),
            put(pico_boot_retry_cnt, 0),
            dix_wifi_poll_events();
        dix_wifi_disconnected ->
            dix_clear_http_cache_noclose_mcu(),
            put(pico_wifi_ip, dix_str('0.0.0.0')),
            put(pico_wifi_status, dix_str('DESCONECTADO')),
            put(pico_http_fails, 0),
            put(pico_boot_retry_cnt, 0),
            dix_wifi_poll_events();
        dix_wifi_connected ->
            put(pico_boot_retry_cnt, 0),
            dix_wifi_poll_events()
    after 0 ->
        ok
    end.

dix_wifi_start_sta_mcu(SsidStr, SenhaStr) ->
    Pai = self(),
    StaCfg = [
        {dix_id(ssid), SsidStr},
        {dix_id(psk), SenhaStr},
        {dix_id(connected), fun() -> Pai ! dix_wifi_connected end},
        {dix_id(disconnected), fun() -> Pai ! dix_wifi_disconnected end},
        {dix_id(got_ip), fun(IpInfo) -> Pai ! {dix_wifi_got_ip, IpInfo} end}
    ],
    Cfg = [{dix_id(sta), StaCfg}],
    put(pico_wifi_assoc, false),
    put(pico_wifi_ip, dix_str('0.0.0.0')),
    put(pico_wifi_status, dix_str('DESCONECTADO')),
    case catch network:start(Cfg) of
        {ok, _Pid} ->
            put(pico_net_started, true),
            ok;
        ok ->
            put(pico_net_started, true),
            ok;
        ErrStart ->
            erlang:display({dix_id(wifi_start_err), ErrStart}),
            error
    end.

dix_wifi_wait_ip_loop(Tentativas) when Tentativas =< 0 ->
    dix_wifi_poll_events(),
    dix_wifi_ip();
dix_wifi_wait_ip_loop(Tentativas) ->
    dix_hw_wdt_feed_mcu(),
    dix_wifi_poll_events(),
    case get(pico_wifi_status) == dix_str('CONECTADO') of
        true ->
            dix_wifi_ip();
        false ->
            receive after 200 -> ok end,
            dix_wifi_wait_ip_loop(Tentativas - 1)
    end.

dix_wifi_connect(Ssid, Senha) ->
    SsidStr = dix_to_string(Ssid),
    SenhaStr = dix_to_string(Senha),
    put(pico_wifi_creds, {SsidStr, SenhaStr}),
    case dix_is_atomvm() of
        true ->
            case get(pico_net_started) of
                true ->
                    dix_wifi_poll_events(),
                    case get(pico_wifi_status) == dix_str('CONECTADO') of
                        true ->
                            dix_wifi_ip();
                        false ->
                            %% Aguarda Worker HTTP ficar livre antes de mexer no LwIP/CYW43
                            case dix_wait_worker_idle_mcu() of
                                busy ->
                                    dix_str('0.0.0.0');
                                ok ->
                                    %% Reconexao imediata sem reiniciar a placa:
                                    %% Usa pico:wifi_reconnect/2 mantendo o gen_statem vivo.
                                    put(pico_boot_retry_cnt, 0),
                                    case catch pico:wifi_reconnect(SsidStr, SenhaStr) of
                                        ok -> dix_wifi_wait_ip_loop(12);
                                        _ ->
                                            dix_wifi_stop_safe(),
                                            case dix_wifi_start_sta_mcu(SsidStr, SenhaStr) of
                                                ok -> dix_wifi_wait_ip_loop(12);
                                                _  -> dix_str('0.0.0.0')
                                            end
                                    end
                            end
                    end;
                _ ->
                    put(pico_boot_retry_cnt, 0),
                    case dix_wifi_start_sta_mcu(SsidStr, SenhaStr) of
                        ok -> dix_wifi_wait_ip_loop(50);
                        _  -> dix_str('0.0.0.0')
                    end
            end;
        false ->
            IpPadrao = dix_str('192.168.1.120'),
            put(pico_wifi_ip, IpPadrao),
            put(pico_wifi_status, dix_str('CONECTADO')),
            put(pico_http_fails, 0),
            IpPadrao
    end.

dix_wifi_ip() ->
    case dix_is_atomvm() of true -> dix_wifi_poll_events(); false -> ok end,
    case get(pico_wifi_ip) of undefined -> dix_str('0.0.0.0'); Ip -> Ip end.

dix_wifi_status() ->
    case dix_is_atomvm() of true -> dix_wifi_poll_events(); false -> ok end,
    case get(pico_wifi_status) of undefined -> dix_str('DESCONECTADO'); St -> St end.

dix_wifi_disconnect() ->
    case dix_is_atomvm() of
        true  -> dix_wifi_stop_safe();
        false -> ok
    end,
    put(pico_wifi_ip, dix_str('0.0.0.0')),
    put(pico_wifi_status, dix_str('DESCONECTADO')),
    true.

dix_http_fail_mark() ->
    Fails = case get(pico_http_fails) of N when is_integer(N) -> N + 1; _ -> 1 end,
    put(pico_http_fails, Fails),
    catch erlang:garbage_collect(),
    %% So derruba o Wi-Fi para reconectar se:
    %% 1) falhou >= 6 vezes seguidas (evita derrubar Wi-Fi bom por engasgo do servidor)
    %% 2) o Worker HTTP NAO esta busy com socket aberto no LwIP (evita travar a CPU no wifi_reconnect)
    WorkerIdle = case get(pico_http_worker_busy) of
        {busy, _} -> false;
        _         -> true
    end,
    if
        Fails >= 6, WorkerIdle == true ->
            dix_clear_http_cache_noclose_mcu(),
            put(pico_http_fails, 0),
            put(pico_boot_retry_cnt, 0),
            case catch atomvm:platform() of
                esp32 ->
                    dix_wifi_poll_events();
                _ ->
                    put(pico_wifi_status, dix_str('DESCONECTADO')),
                    put(pico_wifi_ip, dix_str('0.0.0.0'))
            end;
        true ->
            dix_hw_wdt_feed_mcu(),
            receive after 500 -> ok end
    end,
    dix_str('{\"status\":0,\"erro\":\"sem_conexao\"}').

dix_format_headers_mcu(H) when is_map(H) ->
    dix_format_headers_list_mcu(maps:to_list(H), []);
dix_format_headers_mcu(_) ->
    [].

dix_format_headers_list_mcu([], Acc) ->
    Acc;
dix_format_headers_list_mcu([{K, V} | R], Acc) ->
    Linha = dix_to_string(K) ++ dix_str(': ') ++ dix_to_string(V) ++ dix_str('\r\n'),
    dix_format_headers_list_mcu(R, Acc ++ Linha).

dix_utf8_encode_mcu([]) -> [];
dix_utf8_encode_mcu([C | R]) when C < 128 ->
    [C | dix_utf8_encode_mcu(R)];
dix_utf8_encode_mcu([C | R]) when C < 2048 ->
    [192 bor (C bsr 6), 128 bor (C band 63) | dix_utf8_encode_mcu(R)];
dix_utf8_encode_mcu([C | R]) ->
    [224 bor (C bsr 12), 128 bor ((C bsr 6) band 63), 128 bor (C band 63) | dix_utf8_encode_mcu(R)].

dix_hex_digit_mcu(N) when N < 10 -> 48 + N;
dix_hex_digit_mcu(N) -> 55 + N.

dix_url_encode_path_mcu([]) -> [];
dix_url_encode_path_mcu([C | R]) when C == 32 ->
    [37, 50, 48 | dix_url_encode_path_mcu(R)];
dix_url_encode_path_mcu([C | R]) when C >= 128 ->
    [37, dix_hex_digit_mcu((C bsr 4) band 15), dix_hex_digit_mcu(C band 15) | dix_url_encode_path_mcu(R)];
dix_url_encode_path_mcu([C | R]) ->
    [C | dix_url_encode_path_mcu(R)].

dix_http_client(Metodo, UrlArg, DadosArg) ->
    dix_http_client(Metodo, UrlArg, DadosArg, #{}).

dix_http_client(Metodo, UrlArg, DadosArg, HeadersArg) ->
    MetodoStr = dix_to_string(Metodo),
    UrlStr = dix_to_string(UrlArg),
    ExtraHdrs = dix_utf8_encode_mcu(dix_format_headers_mcu(HeadersArg)),
    BodyStr = case is_map(DadosArg) of
        true  -> dix_map_to_json(DadosArg);
        false -> dix_to_string(DadosArg)
    end,
    BodyUtf8 = dix_utf8_encode_mcu(BodyStr),
    case dix_is_atomvm() of
        true ->
            case dix_wifi_status() == dix_str('CONECTADO') of
                false ->
                    dix_str('{\"status\":0,\"erro\":\"sem_conexao\"}');
                true ->
                    case get(pico_wifi_just_up) of
                        true ->
                            put(pico_wifi_just_up, false),
                            dix_wait_ms(2000);
                        _ ->
                            ok
                    end,
                    {Host, Port, PathRaw} = dix_parse_url_mcu(UrlStr),
                    Path = dix_url_encode_path_mcu(dix_utf8_encode_mcu(PathRaw)),
                    BodyLen = integer_to_list(length(BodyUtf8)),
                    %% Estilo urequests (MicroPython): HTTP/1.0 + Connection: close
                    %% Desativa chunked encoding e faz o servidor encerrar o TCP (EOF) ao terminar.
                    Req = case MetodoStr == dix_str('POST') orelse MetodoStr == dix_str('PUT') of
                        true ->
                            MetodoStr ++ dix_str(' ') ++ Path ++ dix_str(' HTTP/1.0\r\nHost: ') ++ Host ++
                            dix_str('\r\nUser-Agent: DIX-MCU/1.0\r\nAccept: */*\r\nContent-Type: application/json; charset=utf-8\r\n') ++
                            ExtraHdrs ++
                            dix_str('Connection: close\r\nContent-Length: ') ++
                            BodyLen ++ dix_str('\r\n\r\n') ++ BodyUtf8;
                        false ->
                            MetodoStr ++ dix_str(' ') ++ Path ++ dix_str(' HTTP/1.0\r\nHost: ') ++ Host ++
                            dix_str('\r\nUser-Agent: DIX-MCU/1.0\r\nAccept: */*\r\n') ++
                            ExtraHdrs ++
                            dix_str('Connection: close\r\n\r\n')
                    end,
                    dix_http_open_and_send_mcu(Host, Port, list_to_binary(Req), dix_id(no_cache))
            end;
        false ->
            dix_str('{\"status\":200,\"led1\":1,\"led2\":0}')
    end.

dix_http_keepalive_mcu(Host, Port, ReqBin, Tentativa) ->
    CacheKey = {dix_id(pico_http_sock), Host, Port},
    case get(CacheKey) of
        undefined ->
            dix_http_open_and_send_mcu(Host, Port, ReqBin, CacheKey);
        Sock ->
            case dix_http_exchange_mcu(Sock, ReqBin) of
                {ok, RawResp} ->
                    put(pico_http_fails, 0),
                    put(pico_wifi_status, dix_str('CONECTADO')),
                    dix_extract_http_body_mcu(RawResp);
                error ->
                    catch socket:close(Sock),
                    erase(CacheKey),
                    erase(pico_last_http_sock),
                    catch erlang:garbage_collect(),
                    %% Verifica se o Wi-Fi caiu durante a troca antes de tentar abrir novo socket!
                    dix_wifi_poll_events(),
                    case get(pico_wifi_status) == dix_str('CONECTADO') of
                        false ->
                            dix_str('{\"status\":0,\"erro\":\"sem_conexao\"}');
                        true ->
                            case Tentativa of
                                1 -> dix_http_keepalive_mcu(Host, Port, ReqBin, 2);
                                _ -> dix_http_fail_mark()
                            end
                    end
            end
    end.

dix_get_http_worker_mcu() ->
    case get(pico_http_worker) of
        Pid when is_pid(Pid) ->
            case catch is_process_alive(Pid) of
                true -> Pid;
                _ ->
                    NewPid = erlang:spawn(?MODULE, dix_http_worker_loop_mcu, []),
                    put(pico_http_worker, NewPid),
                    NewPid
            end;
        _ ->
            NewPid = erlang:spawn(?MODULE, dix_http_worker_loop_mcu, []),
            put(pico_http_worker, NewPid),
            NewPid
    end.

dix_http_worker_loop_mcu() ->
    receive
        {http_req, Pai, Ref, IpTuple, Port, ReqBin} ->
            R = dix_http_worker_single_mcu(IpTuple, Port, ReqBin),
            Pai ! {Ref, R},
            receive after 100 -> ok end,
            catch erlang:garbage_collect(),
            dix_http_worker_loop_mcu()
    end.

dix_drain_ref_now_mcu(Ref) ->
    receive
        {Ref, _} -> true
    after 0 ->
        false
    end.

dix_drain_stale_dns_mcu() ->
    case get(pico_dns_stale_ref) of
        undefined -> ok;
        OldDnsRef ->
            case dix_drain_ref_now_mcu(OldDnsRef) of
                true  -> erase(pico_dns_stale_ref);
                false -> ok
            end
    end.

dix_wait_worker_idle_mcu() ->
    case get(pico_http_worker_busy) of
        {busy, OldRef} ->
            case dix_drain_ref_now_mcu(OldRef) of
                true ->
                    put(pico_http_worker_busy, idle),
                    put(pico_http_busy_count, 0),
                    ok;
                false ->
                    WPid = get(pico_http_worker),
                    WorkerVivo = case WPid of
                        P when is_pid(P) -> (catch is_process_alive(P)) == true;
                        _ -> false
                    end,
                    case WorkerVivo of
                        false ->
                            put(pico_http_worker_busy, idle),
                            put(pico_http_busy_count, 0),
                            ok;
                        true ->
                            %% Worker ainda finalizando requisicao anterior: espera ate 2s com WDT
                            case dix_recv_ref_wdt_mcu(OldRef, 2000) of
                                {ok_msg, _} ->
                                    put(pico_http_worker_busy, idle),
                                    put(pico_http_busy_count, 0),
                                    ok;
                                timeout ->
                                    BC = case get(pico_http_busy_count) of
                                        N when is_integer(N) -> N + 1;
                                        _ -> 1
                                    end,
                                    if
                                        BC >= 3 ->
                                            io:format(\"[HTTP] 2b.worker_reset (travado ~px)~n\", [BC]),
                                            catch exit(WPid, kill),
                                            erase(pico_http_worker),
                                            put(pico_http_worker_busy, idle),
                                            put(pico_http_busy_count, 0),
                                            receive after 200 -> ok end,
                                            ok;
                                        true ->
                                            put(pico_http_busy_count, BC),
                                            busy
                                    end
                            end
                    end
            end;
        _ ->
            put(pico_http_busy_count, 0),
            ok
    end.

dix_recv_ref_wdt_mcu(_Ref, MsRem) when MsRem =< 0 ->
    timeout;
dix_recv_ref_wdt_mcu(Ref, MsRem) ->
    dix_hw_wdt_feed_mcu(),
    Passo = if MsRem > 2000 -> 2000; true -> MsRem end,
    receive
        {Ref, Val} -> {ok_msg, Val}
    after Passo ->
        dix_recv_ref_wdt_mcu(Ref, MsRem - Passo)
    end.

dix_http_open_and_send_mcu(Host, Port, ReqBin, _CacheKey) ->
    io:format(\"[HTTP] 1.enter~n\"),
    dix_drain_stale_dns_mcu(),
    dix_wifi_poll_events(),
    case get(pico_wifi_status) == dix_str('CONECTADO') of
        false ->
            io:format(\"[HTTP] 1b.offline~n\"),
            dix_str('{\"status\":0,\"erro\":\"sem_conexao\"}');
        true ->
            %% Nao dispara 2o Worker/socket enquanto o anterior ainda estiver em uso no LwIP
            case dix_wait_worker_idle_mcu() of
                busy ->
                    io:format(\"[HTTP] 2.worker_busy~n\"),
                    dix_http_fail_mark();
                ok ->
                    io:format(\"[HTTP] 3.dns~n\"),
                    case dix_resolve_host_mcu(Host) of
                        {ok, IpTuple} ->
                            dix_hw_wdt_feed_mcu(),
                            Pai = self(),
                            Ref = make_ref(),
                            Worker = dix_get_http_worker_mcu(),
                            put(pico_http_worker_busy, {busy, Ref}),
                            io:format(\"[HTTP] 4.send_w pid=~p~n\", [Worker]),
                            Worker ! {dix_id(http_req), Pai, Ref, IpTuple, Port, ReqBin},
                            Res = case dix_recv_ref_wdt_mcu(Ref, 3000) of
                                {ok_msg, Val} ->
                                    io:format(\"[HTTP] 5.resp_ok~n\"),
                                    put(pico_http_worker_busy, idle),
                                    Val;
                                timeout ->
                                    io:format(\"[HTTP] 5.timeout~n\"),
                                    %% Mantem o Worker registrado como busy (nao cria 2o Worker)
                                    timeout
                            end,
                            catch erlang:garbage_collect(),
                            io:format(\"[HTTP] 6.gc_ok bin=~p~n\", [catch erlang:memory(binary)]),
                            case Res of
                                {ok, RawResp} ->
                                    put(pico_http_fails, 0),
                                    put(pico_wifi_status, dix_str('CONECTADO')),
                                    dix_extract_http_body_mcu(RawResp);
                                _ ->
                                    erase({pico_dns, Host}),
                                    dix_http_fail_mark()
                            end;
                        _ErrDns ->
                            io:format(\"[HTTP] 3b.dns_err~n\"),
                            dix_http_fail_mark()
                    end
            end
    end.

dix_http_worker_single_mcu(IpTuple, Port, ReqBin) ->
    io:format(\"[WRK] A.open~n\"),
    case catch socket:open(dix_id(inet), dix_id(stream), dix_id(tcp)) of
        {ok, Sock} ->
            SockAddr = maps:put(dix_id(port), Port,
                       maps:put(dix_id(addr), IpTuple,
                       maps:put(dix_id(family), dix_id(inet), maps:new()))),
            io:format(\"[WRK] B.conn~n\"),
            Res = case catch socket:connect(Sock, SockAddr) of
                ok ->
                    io:format(\"[WRK] C.send_recv~n\"),
                    dix_http_exchange_mcu(Sock, ReqBin);
                _ErrConn ->
                    io:format(\"[WRK] B.conn_err~n\"),
                    error
            end,
            io:format(\"[WRK] D.close~n\"),
            catch socket:close(Sock),
            io:format(\"[WRK] E.done~n\"),
            Res;
        _ErrOpen ->
            io:format(\"[WRK] A.open_err~n\"),
            error
    end.

dix_http_exchange_mcu(Sock, ReqBin) ->
    case catch socket:send(Sock, ReqBin) of
        ok ->
            RawResp = dix_socket_recv_loop_mcu(Sock, [], 6, 0),
            case RawResp of
                [] -> error;
                _  -> {ok, RawResp}
            end;
        {ok, <<>>} ->
            RawResp = dix_socket_recv_loop_mcu(Sock, [], 6, 0),
            case RawResp of
                [] -> error;
                _  -> {ok, RawResp}
            end;
        _ErrSend ->
            error
    end.

dix_concat_bins_mcu([]) -> [];
dix_concat_bins_mcu(Bins) -> binary_to_list(iolist_to_binary(Bins)).

dix_socket_recv_loop_mcu(_Sock, Acc, 0, _TotalBytes) ->
    dix_concat_bins_mcu(lists:reverse(Acc));
dix_socket_recv_loop_mcu(_Sock, Acc, _MaxReads, TotalBytes) when TotalBytes >= 2048 ->
    dix_concat_bins_mcu(lists:reverse(Acc));
dix_socket_recv_loop_mcu(Sock, Acc, MaxReads, TotalBytes) ->
    case catch socket:recv(Sock, 0, 2000) of
        {ok, Data} when is_binary(Data), byte_size(Data) > 0 ->
            Sz = byte_size(Data),
            if
                TotalBytes + Sz =< 2048 ->
                    dix_socket_recv_loop_mcu(Sock, [Data | Acc], MaxReads - 1, TotalBytes + Sz);
                true ->
                    dix_concat_bins_mcu(lists:reverse(Acc))
            end;
        {ok, Data} when is_list(Data), length(Data) > 0 ->
            Bin = list_to_binary(Data),
            Sz = byte_size(Bin),
            if
                TotalBytes + Sz =< 2048 ->
                    dix_socket_recv_loop_mcu(Sock, [Bin | Acc], MaxReads - 1, TotalBytes + Sz);
                true ->
                    dix_concat_bins_mcu(lists:reverse(Acc))
            end;
        {error, closed} ->
            dix_concat_bins_mcu(lists:reverse(Acc));
        {ok, <<>>} ->
            dix_concat_bins_mcu(lists:reverse(Acc));
        _ErrRecv ->
            dix_concat_bins_mcu(lists:reverse(Acc))
    end.

dix_http_json_completo_mcu([]) ->
    false;
dix_http_json_completo_mcu([13, 10, 13, 10 | Body]) ->
    dix_tem_fecha_chave_mcu(Body);
dix_http_json_completo_mcu([_ | R]) ->
    dix_http_json_completo_mcu(R).

dix_tem_fecha_chave_mcu([]) -> false;
dix_tem_fecha_chave_mcu([125 | _]) -> true;
dix_tem_fecha_chave_mcu([_ | R]) -> dix_tem_fecha_chave_mcu(R).

dix_resolve_host_mcu(Host) ->
    case dix_parse_ipv4_mcu(Host) of
        {ok, Ip} -> {ok, Ip};
        error ->
            case get({pico_dns, Host}) of
                IpCached when is_tuple(IpCached) ->
                    {ok, IpCached};
                _ ->
                    Pai = self(),
                    Ref = make_ref(),
                    Worker = spawn(fun() ->
                        R = (catch net:getaddrinfo(Host)),
                        Pai ! {Ref, R}
                    end),
                    Res = case dix_recv_ref_wdt_mcu(Ref, 4000) of
                        {ok_msg, Val} -> Val;
                        timeout ->
                            put(pico_dns_stale_ref, Ref),
                            {error, dns_timeout}
                    end,
                    case Res of
                        {ok, [Info | _]} ->
                            case dix_extract_ip_from_addrinfo(Info) of
                                {ok, IpTuple} ->
                                    put({pico_dns, Host}, IpTuple),
                                    put(pico_last_dns_host, Host),
                                    {ok, IpTuple};
                                Err2 ->
                                    Err2
                            end;
                        Err ->
                            {error, Err}
                    end
            end
    end.

dix_extract_ip_from_addrinfo(Info) when is_map(Info) ->
    Sub = case maps:find(addr, Info) of
        {ok, V1} -> V1;
        error ->
            case maps:find(address, Info) of
                {ok, V2} -> V2;
                error -> undefined
            end
    end,
    case Sub of
        {A, B, C, D} -> {ok, {A, B, C, D}};
        M when is_map(M) ->
            case maps:find(addr, M) of
                {ok, {A, B, C, D}} -> {ok, {A, B, C, D}};
                _ ->
                    case maps:find(address, M) of
                        {ok, {A, B, C, D}} -> {ok, {A, B, C, D}};
                        _ -> {error, {bad_addrinfo, Info}}
                    end
            end;
        _ -> {error, {bad_addrinfo, Info}}
    end;
dix_extract_ip_from_addrinfo(Outro) ->
    {error, {bad_addrinfo, Outro}}.

dix_parse_ipv4_mcu(Host) ->
    {P1, R1} = dix_split_char_mcu(Host, 46, []),
    {P2, R2} = dix_split_char_mcu(R1, 46, []),
    {P3, P4} = dix_split_char_mcu(R2, 46, []),
    case {P1, P2, P3, P4} of
        {[_ | _], [_ | _], [_ | _], [_ | _]} ->
            case {catch list_to_integer(P1), catch list_to_integer(P2),
                  catch list_to_integer(P3), catch list_to_integer(P4)} of
                {A, B, C, D} when is_integer(A), is_integer(B), is_integer(C), is_integer(D),
                                  A >= 0, A =< 255, B >= 0, B =< 255,
                                  C >= 0, C =< 255, D >= 0, D =< 255 ->
                    {ok, {A, B, C, D}};
                _ -> error
            end;
        _ -> error
    end.

dix_http_recv_loop_mcu(Sock, Acc) ->
    receive
        {tcp, Sock, Data} ->
            dix_http_recv_loop_mcu(Sock, Acc ++ dix_to_string(Data));
        {tcp_closed, Sock} ->
            Acc
    after 4000 ->
        Acc
    end.

dix_parse_url_mcu(Url) ->
    SemHttp = case dix_str_prefix(dix_str('http://'), Url) of
        true  -> lists:nthtail(7, Url);
        false ->
            case dix_str_prefix(dix_str('https://'), Url) of
                true  -> lists:nthtail(8, Url);
                false -> Url
            end
    end,
    {HostPort, Path} = dix_split_char_mcu(SemHttp, 47, []),
    PathEf = case Path of [] -> [dix_id(47)]; _ -> [47 | Path] end,
    {Host, PortStr} = dix_split_char_mcu(HostPort, 58, []),
    Port = case PortStr of
        [] -> 80;
        _  ->
            case catch list_to_integer(PortStr) of
                P when is_integer(P), P > 0 -> P;
                _ -> 80
            end
    end,
    {Host, Port, PathEf}.

dix_split_char_mcu([], _Sep, Acc) ->
    {lists:reverse(Acc), []};
dix_split_char_mcu([Sep | Resto], Sep, Acc) ->
    {lists:reverse(Acc), Resto};
dix_split_char_mcu([C | Resto], Sep, Acc) ->
    dix_split_char_mcu(Resto, Sep, [C | Acc]).

dix_parse_http_status_mcu([32, D1, D2, D3 | _])
  when D1 >= 48, D1 =< 57, D2 >= 48, D2 =< 57, D3 >= 48, D3 =< 57 ->
    (D1 - 48) * 100 + (D2 - 48) * 10 + (D3 - 48);
dix_parse_http_status_mcu([13 | _]) -> 0;
dix_parse_http_status_mcu([10 | _]) -> 0;
dix_parse_http_status_mcu([]) -> 0;
dix_parse_http_status_mcu([_ | R]) ->
    dix_parse_http_status_mcu(R).

dix_extract_http_body_mcu([]) ->
    dix_str('{\"status\":0,\"erro\":\"resposta_vazia\"}');
dix_extract_http_body_mcu(Raw) ->
    Code = dix_parse_http_status_mcu(Raw),
    if
        Code >= 500 ->
            %% Erro de servidor (500, 502, 503...): descarta HTML e sinaliza erro HTTP.
            dix_str('{\"status\":') ++ integer_to_list(Code) ++ dix_str(',\"erro\":\"http_erro\"}');
        Code >= 400 ->
            %% Erro 4xx: preserva corpo JSON da API (ex: 403 com decision/reason_code) se houver.
            case dix_find_http_body_mcu(Raw, Code) of
                [123, 125 | _] ->
                    dix_str('{\"status\":') ++ integer_to_list(Code) ++ dix_str(',\"erro\":\"http_erro\"}');
                [123 | RestoJson] ->
                    dix_str('{\"status\":') ++ integer_to_list(Code) ++ dix_str(',') ++ RestoJson;
                _ ->
                    dix_str('{\"status\":') ++ integer_to_list(Code) ++ dix_str(',\"erro\":\"http_erro\"}')
            end;
        Code >= 300 ->
            dix_str('{\"status\":') ++ integer_to_list(Code) ++ dix_str(',\"erro\":\"http_redirect\"}');
        true ->
            dix_find_http_body_mcu(Raw, Code)
    end.

dix_find_http_body_mcu([], Code) ->
    St = if Code > 0 -> Code; true -> 200 end,
    dix_str('{\"status\":') ++ integer_to_list(St) ++ dix_str('}');
dix_find_http_body_mcu([13, 10, 13, 10 | Body], Code) ->
    Limpo = dix_trim_ctrl_mcu(Body),
    case Limpo of
        [] ->
            St = if Code > 0 -> Code; true -> 200 end,
            dix_str('{\"status\":') ++ integer_to_list(St) ++ dix_str('}');
        _ ->
            Limpo
    end;
dix_find_http_body_mcu([123 | _] = JsonStart, _Code) ->
    dix_trim_ctrl_mcu(JsonStart);
dix_find_http_body_mcu([_ | R], Code) ->
    dix_find_http_body_mcu(R, Code).

dix_trim_ctrl_mcu(Str) ->
    lists:reverse(dix_strip_lead_ctrl_mcu(lists:reverse(dix_strip_lead_ctrl_mcu(Str)))).

dix_strip_lead_ctrl_mcu([C | R]) when C == 10; C == 13; C == 32; C == 9 ->
    dix_strip_lead_ctrl_mcu(R);
dix_strip_lead_ctrl_mcu(Str) ->
    Str.
dix_mqtt_connect(_Broker, _Porta, _ClientId) -> true.
dix_mqtt_pub(_Topico, _Payload) -> ok.
dix_mqtt_sub(_Topico) -> true.
dix_mqtt_recv() -> dix_str('').
dix_mqtt_disconnect() -> true.

dix_ip_prefixo(UrlOuIp) ->
    {Host, _Port, _Path} = dix_parse_url_mcu(dix_to_string(UrlOuIp)),
    case dix_parse_ipv4_mcu(Host) of
        {ok, {A, B, C, _D}} ->
            integer_to_list(A) ++ [46] ++ integer_to_list(B) ++ [46] ++ integer_to_list(C);
        _ ->
            dix_str('')
    end.

dix_ip_octeto(UrlOuIp, Padrao) ->
    {Host, _Port, _Path} = dix_parse_url_mcu(dix_to_string(UrlOuIp)),
    case dix_parse_ipv4_mcu(Host) of
        {ok, {_A, _B, _C, D}} -> D;
        _ -> Padrao
    end.

dix_probe_spawn_one_mcu(A, B, C, Oct, Port) ->
    Pai = self(),
    Ref = make_ref(),
    WPid = erlang:spawn(fun() ->
        Ok = case catch socket:open(dix_id(inet), dix_id(stream), dix_id(tcp)) of
            {ok, Sock} ->
                SockAddr = maps:put(dix_id(port), Port,
                           maps:put(dix_id(addr), {A, B, C, Oct},
                           maps:put(dix_id(family), dix_id(inet), maps:new()))),
                R = case catch socket:connect(Sock, SockAddr) of
                    ok -> true;
                    _  -> false
                end,
                catch socket:close(Sock),
                R;
            _ ->
                false
        end,
        Pai ! {Ref, Ok}
    end),
    {Ref, Oct, WPid}.

dix_probe_spawn_list_mcu(_A, _B, _C, [], _Port, Acc) ->
    lists:reverse(Acc);
dix_probe_spawn_list_mcu(A, B, C, [Oct | Resto], Port, Acc) when is_integer(Oct), Oct >= 1, Oct =< 254 ->
    Item = dix_probe_spawn_one_mcu(A, B, C, Oct, Port),
    dix_probe_spawn_list_mcu(A, B, C, Resto, Port, [Item | Acc]);
dix_probe_spawn_list_mcu(A, B, C, [_ | Resto], Port, Acc) ->
    dix_probe_spawn_list_mcu(A, B, C, Resto, Port, Acc).

dix_probe_drain_lote_mcu([], Acc) ->
    {none, lists:reverse(Acc)};
dix_probe_drain_lote_mcu([{Ref, Oct, Pid} | Resto], Acc) ->
    receive
        {Ref, true} ->
            {found, Oct, lists:reverse(Acc) ++ Resto};
        {Ref, _} ->
            dix_probe_drain_lote_mcu(Resto, Acc)
    after 0 ->
        case (catch is_process_alive(Pid)) == true of
            true  -> dix_probe_drain_lote_mcu(Resto, [{Ref, Oct, Pid} | Acc]);
            false -> dix_probe_drain_lote_mcu(Resto, Acc)
        end
    end.

dix_probe_step_lote_mcu(Pend, Tm) ->
    case dix_probe_drain_lote_mcu(Pend, []) of
        {found, Oct, Resto} ->
            case Resto of
                [] -> put(pico_probe_lote, idle);
                _  -> put(pico_probe_lote, {running, Resto})
            end,
            Oct;
        {none, []} ->
            put(pico_probe_lote, idle),
            0;
        {none, Vivos} ->
            dix_hw_wdt_feed_mcu(),
            receive after Tm -> ok end,
            case dix_probe_drain_lote_mcu(Vivos, []) of
                {found, Oct2, Resto2} ->
                    case Resto2 of
                        [] -> put(pico_probe_lote, idle);
                        _  -> put(pico_probe_lote, {running, Resto2})
                    end,
                    Oct2;
                {none, []} ->
                    put(pico_probe_lote, idle),
                    0;
                {none, Vivos2} ->
                    put(pico_probe_lote, {running, Vivos2}),
                    -1
            end
    end.

dix_tcp_probe_lote(PrefArg, OctList, Port, TimeoutMs) ->
    case dix_is_atomvm() of
        false -> 0;
        true ->
            case dix_wifi_status() == dix_str('CONECTADO') of
                false -> 0;
                true ->
                    case get(pico_http_worker_busy) of
                        {busy, _} -> -1;
                        _ ->
                            Tm = if is_integer(TimeoutMs), TimeoutMs >= 50 -> TimeoutMs; true -> 200 end,
                            case get(pico_probe_lote) of
                                {running, Pend} ->
                                    dix_probe_step_lote_mcu(Pend, Tm);
                                _ ->
                                    PrefStr = dix_to_string(PrefArg) ++ [46, 49],
                                    case dix_parse_ipv4_mcu(PrefStr) of
                                        {ok, {A, B, C, _}} when is_list(OctList) ->
                                            Novos = dix_probe_spawn_list_mcu(A, B, C, OctList, Port, []),
                                            case Novos of
                                                [] -> 0;
                                                _  -> dix_probe_step_lote_mcu(Novos, Tm)
                                            end;
                                        _ ->
                                            0
                                    end
                            end
                    end
            end
    end.

dix_url_porta(Url, Padrao) ->
    {_Host, Port, _Path} = dix_parse_url_mcu(dix_to_string(Url)),
    case is_integer(Port) andalso Port > 0 of
        true  -> Port;
        false -> Padrao
    end.

dix_drain_probe_mcu(Ref) ->
    receive
        {Ref, Val} -> {done, Val}
    after 0 ->
        pending
    end.

dix_tcp_probe(IpArg, Port, TimeoutMs) ->
    case dix_is_atomvm() of
        false -> 0;
        true ->
            case dix_wifi_status() == dix_str('CONECTADO') of
                false -> 0;
                true ->
                    case get(pico_http_worker_busy) of
                        {busy, _} -> -1;
                        _ ->
                            Tm = if is_integer(TimeoutMs), TimeoutMs >= 50 -> TimeoutMs; true -> 250 end,
                            case get(pico_probe_busy) of
                                {busy, OldRef, OldPid} ->
                                    case dix_drain_probe_mcu(OldRef) of
                                        {done, true}  -> put(pico_probe_busy, idle), 1;
                                        {done, false} -> put(pico_probe_busy, idle), 0;
                                        pending ->
                                            case (catch is_process_alive(OldPid)) == true of
                                                false -> put(pico_probe_busy, idle), 0;
                                                true ->
                                                    case dix_recv_ref_wdt_mcu(OldRef, Tm) of
                                                        {ok_msg, true}  -> put(pico_probe_busy, idle), 1;
                                                        {ok_msg, false} -> put(pico_probe_busy, idle), 0;
                                                        timeout         -> -1
                                                    end
                                            end
                                    end;
                                _ ->
                                    case dix_parse_ipv4_mcu(dix_to_string(IpArg)) of
                                        {ok, IpTuple} ->
                                            Pai = self(),
                                            Ref = make_ref(),
                                            WPid = erlang:spawn(fun() ->
                                                Ok = case catch socket:open(dix_id(inet), dix_id(stream), dix_id(tcp)) of
                                                    {ok, Sock} ->
                                                        SockAddr = maps:put(dix_id(port), Port,
                                                                   maps:put(dix_id(addr), IpTuple,
                                                                   maps:put(dix_id(family), dix_id(inet), maps:new()))),
                                                        R = case catch socket:connect(Sock, SockAddr) of
                                                            ok -> true;
                                                            _  -> false
                                                        end,
                                                        catch socket:close(Sock),
                                                        R;
                                                    _ ->
                                                        false
                                                end,
                                                Pai ! {Ref, Ok}
                                            end),
                                            put(pico_probe_busy, {busy, Ref, WPid}),
                                            case dix_recv_ref_wdt_mcu(Ref, Tm) of
                                                {ok_msg, true}  -> put(pico_probe_busy, idle), 1;
                                                {ok_msg, false} -> put(pico_probe_busy, idle), 0;
                                                timeout         -> -1
                                            end;
                                        _ ->
                                            0
                                    end
                            end
                    end
            end
    end.
".

gerar_runtime_desktop() ->
    "
%% --- DIX Runtime Engine (Escalar + Listas Dinamicas BEAM + Microcontroladores AtomVM) ---
dix_id(X) -> X.

dix_bg_step(_, Args) -> {10, Args}.

dix_make_err(Msg) ->
    {dix_err, list_to_binary(dix_to_string(Msg))}.

dix_err_reason({badarith, _}) -> <<\"divisao_por_zero\">>;
dix_err_reason(badarith) -> <<\"divisao_por_zero\">>;
dix_err_reason({function_clause, _}) -> <<\"indice_ou_argumento_invalido\">>;
dix_err_reason(function_clause) -> <<\"indice_ou_argumento_invalido\">>;
dix_err_reason({badarg, _}) -> <<\"argumento_invalido\">>;
dix_err_reason(badarg) -> <<\"argumento_invalido\">>;
dix_err_reason({{dix_err, M}, _}) -> list_to_binary(dix_to_string(M));
dix_err_reason({dix_err, M}) -> list_to_binary(dix_to_string(M));
dix_err_reason(_) -> <<\"erro_execucao\">>.

dix_unwrap({'EXIT', Reason}) ->
    {dix_err, dix_err_reason(Reason)};
dix_unwrap({dix_err, Msg}) ->
    {dix_err, list_to_binary(dix_to_string(Msg))};
dix_unwrap(Val) ->
    Val.

dix_try_or(Res, Padrao) ->
    case dix_unwrap(Res) of
        {dix_err, _} -> Padrao;
        Val          -> Val
    end.

dix_try_pair(Res) ->
    case dix_unwrap(Res) of
        {dix_err, Msg} -> {0, Msg};
        Val            -> {Val, <<\"\">>}
    end.

dix_AutoPair({dix_err, Msg}) -> {0, list_to_binary(dix_to_string(Msg))};
dix_AutoPair({A, B}) -> {A, B};
dix_AutoPair(Val) -> {Val, <<\"\">>}.

dix_out(Valor) ->
    case dix_is_atomvm() of
        true ->
            catch erlang:display(Valor),
            ok;
        false ->
            io:format(\"~s~n\", [dix_to_string(Valor)])
    end.

dix_to_int(V) when is_integer(V) -> V;
dix_to_int(V) when is_float(V) -> trunc(V);
dix_to_int(V) when is_binary(V); is_list(V) -> 
    Str = string:trim(dix_raw_str(V)),
    case string:to_integer(Str) of
        {error, no_integer} -> io:format(\"[Aviso DIX] Falha na conversao: '~s' nao e inteiro. Assumindo 0.~n\", [Str]), 0;
        {Int, _} -> Int
    end.

dix_to_float(V) when is_float(V) -> V;
dix_to_float(V) when is_integer(V) -> float(V);
dix_to_float(V) when is_binary(V); is_list(V) ->
    Str = string:trim(dix_raw_str(V)),
    case string:to_float(Str) of
        {error, no_float} ->
            case string:to_integer(Str) of
                {error, no_integer} -> io:format(\"[Aviso DIX] Falha na conversao: '~s' nao e decimal. Assumindo 0.0.~n\", [Str]), 0.0;
                {Int, _} -> float(Int)
            end;
        {Float, _} -> Float
    end.

dix_to_bool(V) when is_boolean(V) -> V;
dix_to_bool(V) when is_binary(V); is_list(V) ->
    case string:trim(dix_raw_str(V)) of
        \"true\" -> true; \"True\" -> true; \"verdadeiro\" -> true; \"1\" -> true;
        \"false\" -> false; \"False\" -> false; \"falso\" -> false; \"0\" -> false;
        Outro -> io:format(\"[Aviso DIX] Falha na conversao: '~s' nao e booleano. Assumindo false.~n\", [Outro]), false
    end.

dix_raw_str(V) when is_binary(V) -> binary_to_list(V);
dix_raw_str(V) when is_list(V)   -> V;
dix_raw_str(V) -> dix_to_string(V).

dix_to_string(V) when is_integer(V) -> integer_to_list(V);
dix_to_string(V) when is_float(V) -> float_to_list(V, [{decimals, 2}]);
dix_to_string(V) when is_boolean(V) -> atom_to_list(V);
dix_to_string(V) when is_binary(V)  -> binary_to_list(V);
dix_to_string(V) when is_list(V)    ->
    \"[\" ++ string:join([dix_format_item(I) || I <- V], \", \") ++ \"]\";
dix_to_string(V) when is_map(V)     ->
    Pares = [dix_format_item(K) ++ \": \" ++ dix_format_item(Val)
             || {K, Val} <- maps:to_list(maps:remove('__struct__', V))],
    \"{\" ++ string:join(Pares, \", \") ++ \"}\";
dix_to_string(V) -> lists:flatten(io_lib:format(\"~p\", [V])).

dix_format_item(I) when is_binary(I) -> \"\\\"\" ++ binary_to_list(I) ++ \"\\\"\";
dix_format_item(I) -> dix_to_string(I).

%% Intervalos (Range '..') e Operacoes Aritmeticas Escalares e Vetorizadas em 1 Linha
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

dix_sqrt(X) when is_list(X) -> [dix_sqrt(E) || E <- X];
dix_sqrt(X) when is_number(X), X < 0 -> erlang:error(badarith);
dix_sqrt(X) when is_number(X) -> math:sqrt(X);
dix_sqrt(_) -> erlang:error(badarith).

dix_raiz(X, N) when is_list(X) -> [dix_raiz(E, N) || E <- X];
dix_raiz(_X, N) when N == 0; N == 0.0 -> erlang:error(badarith);
dix_raiz(X, N) when is_number(X), is_number(N), X == 0 ->
    if N < 0 -> erlang:error(badarith); true -> 0.0 end;
dix_raiz(X, N) when is_number(X), is_integer(N), X < 0, (N rem 2) =/= 0 ->
    -math:pow(-X, 1.0 / N);
dix_raiz(X, _N) when is_number(X), X < 0 ->
    erlang:error(badarith);
dix_raiz(X, N) when is_number(X), is_number(N) ->
    math:pow(X, 1.0 / N);
dix_raiz(_, _) ->
    erlang:error(badarith).

dix_reduce([], _Fun) -> 0;
dix_reduce([H | T], Fun) -> lists:foldl(Fun, H, T).

dix_make_map(Lista) -> dix_make_map(Lista, #{}).
dix_make_map([], Acc) -> Acc;
dix_make_map([K, V | R], Acc) -> dix_make_map(R, maps:put(K, V, Acc));
dix_make_map([_], Acc) -> Acc.

dix_recv(Timeout) -> receive Msg -> Msg after Timeout -> <<\"timeout\">> end.

%% Busca por Indice (Positivo e Negativo) e Fatiamento (Slice) na VM BEAM
dix_list_nth(Bin, Idx) when is_binary(Bin) ->
    Tam = byte_size(Bin),
    Pos = if Idx < 0 -> Tam + Idx; true -> Idx end,
    binary:at(Bin, Pos);
dix_list_nth(Lista, Idx) ->
    Tam = length(Lista),
    Pos = if Idx < 0 -> Tam + Idx + 1; true -> Idx + 1 end,
    lists:nth(Pos, Lista).

dix_list_slice(Lista, StartSpec, EndSpec) ->
    Tam = length(Lista),
    StartIdx = case StartSpec of
        start -> 0;
        S0 when S0 < 0 -> max(0, Tam + S0);
        S0 -> min(Tam, max(0, S0))
    end,
    EndIdx = case EndSpec of
        'end' -> Tam;
        E0 when E0 < 0 -> max(0, Tam + E0);
        E0 -> min(Tam, max(0, E0))
    end,
    Qtd = max(0, EndIdx - StartIdx),
    if Qtd == 0 -> []; true -> lists:sublist(Lista, StartIdx + 1, Qtd) end.

%% Iteracao Recursiva de Uma ou Varias Listas na VM BEAM
dix_iter_lists(Listas, Fun) -> dix_iter_lists(Listas, 0, Fun).
dix_iter_lists(Listas, Idx, Fun) ->
    case lists:any(fun(L) -> L == [] end, Listas) of
        true -> ok;
        false ->
            Cabecas = [hd(L) || L <- Listas],
            Caudas  = [tl(L) || L <- Listas],
            Fun(Idx, Cabecas),
            dix_iter_lists(Caudas, Idx + 1, Fun)
    end.

%% Despachante de Metodos de Listas Dinamicas, Strings, Mapas e Structs
dix_call_method(Lista, Metodo, []) when is_list(Lista), (Metodo == len orelse Metodo == tamanho) ->
    length(Lista);
dix_call_method(Lista, Metodo, []) when is_list(Lista), (Metodo == sum orelse Metodo == somar) ->
    lists:sum(Lista);
dix_call_method(Lista, Metodo, []) when is_list(Lista), (Metodo == avg orelse Metodo == media) ->
    dix_div(lists:sum(Lista), length(Lista));
dix_call_method(Lista, Metodo, []) when is_list(Lista), (Metodo == max orelse Metodo == maior) ->
    lists:max(Lista);
dix_call_method(Lista, Metodo, []) when is_list(Lista), (Metodo == min orelse Metodo == menor) ->
    lists:min(Lista);
dix_call_method(Lista, Metodo, []) when is_list(Lista), (Metodo == sort orelse Metodo == ordenar) ->
    lists:sort(Lista);
dix_call_method(Lista, Metodo, []) when is_list(Lista), (Metodo == reverse orelse Metodo == inverter) ->
    lists:reverse(Lista);
dix_call_method(Lista, Metodo, []) when is_list(Lista), (Metodo == unique orelse Metodo == unicos) ->
    lists:usort(Lista);
dix_call_method(Lista, Metodo, []) when is_list(Lista), (Metodo == head orelse Metodo == primeiro) ->
    hd(Lista);
dix_call_method(Lista, Metodo, []) when is_list(Lista), (Metodo == tail orelse Metodo == resto) ->
    tl(Lista);
dix_call_method(Lista, Metodo, [Val]) when is_list(Lista), (Metodo == contains orelse Metodo == contem) ->
    lists:member(Val, Lista);
dix_call_method(Lista, Metodo, [Sep]) when is_list(Lista), is_binary(Sep), (Metodo == join orelse Metodo == juntar) ->
    Partes = [dix_to_string(E) || E <- Lista],
    list_to_binary(string:join(Partes, binary_to_list(Sep)));
dix_call_method(Lista, Metodo, [Outra]) when is_list(Lista), is_list(Outra), (Metodo == join orelse Metodo == juntar) ->
    Lista ++ Outra;
dix_call_method(Lista, Metodo, [Val]) when is_list(Lista), (Metodo == add orelse Metodo == adicionar) ->
    Lista ++ [Val];
dix_call_method(Lista, Metodo, [Val]) when is_list(Lista), (Metodo == push orelse Metodo == prefixar) ->
    [Val | Lista];
dix_call_method(Lista, Metodo, [Val]) when is_list(Lista), (Metodo == remove orelse Metodo == remover) ->
    lists:delete(Val, Lista);
dix_call_method(Lista, Metodo, [Idx]) when is_list(Lista), (Metodo == remove_at orelse Metodo == remover_em) ->
    Tam = length(Lista),
    Pos0 = if Idx < 0 -> Tam + Idx; true -> Idx end,
    lists:sublist(Lista, Pos0) ++ lists:nthtail(Pos0 + 1, Lista);
dix_call_method(Str, Metodo, []) when is_binary(Str), (Metodo == len orelse Metodo == tamanho) ->
    byte_size(Str);
dix_call_method(Str, Metodo, []) when is_binary(Str), (Metodo == upper orelse Metodo == maiusculo) ->
    list_to_binary(string:uppercase(binary_to_list(Str)));
dix_call_method(Str, Metodo, []) when is_binary(Str), (Metodo == lower orelse Metodo == minusculo) ->
    list_to_binary(string:lowercase(binary_to_list(Str)));
dix_call_method(Str, Metodo, []) when is_binary(Str), (Metodo == trim orelse Metodo == limpar) ->
    list_to_binary(string:trim(binary_to_list(Str)));
dix_call_method(Str, Metodo, [Sep]) when is_binary(Str), (Metodo == split orelse Metodo == dividir) ->
    binary:split(Str, iolist_to_binary([Sep]), [global]);
dix_call_method(Str, Metodo, [Sub]) when is_binary(Str), (Metodo == contains orelse Metodo == contem) ->
    binary:match(Str, iolist_to_binary([Sub])) /= nomatch;
dix_call_method(Str, Metodo, [Pref]) when is_binary(Str), (Metodo == starts_with orelse Metodo == comeca_com) ->
    PBin = iolist_to_binary([Pref]),
    PLen = byte_size(PBin),
    byte_size(Str) >= PLen andalso binary:part(Str, 0, PLen) == PBin;
dix_call_method(Str, Metodo, [Suf]) when is_binary(Str), (Metodo == ends_with orelse Metodo == termina_com) ->
    SBin = iolist_to_binary([Suf]),
    SLen = byte_size(SBin),
    TLen = byte_size(Str),
    TLen >= SLen andalso binary:part(Str, TLen - SLen, SLen) == SBin;
dix_call_method(Str, Metodo, [Sub]) when is_binary(Str), (Metodo == index_of orelse Metodo == indice_de) ->
    case binary:match(Str, iolist_to_binary([Sub])) of
        {Pos, _} -> Pos;
        nomatch  -> -1
    end;
dix_call_method(Str, Metodo, [De, Para]) when is_binary(Str), (Metodo == replace orelse Metodo == substituir) ->
    binary:replace(Str, iolist_to_binary([De]), iolist_to_binary([Para]), [global]);
dix_call_method(Str, Metodo, [Ini, Tam]) when is_binary(Str), (Metodo == slice orelse Metodo == fatiar) ->
    Len = byte_size(Str),
    I = max(0, min(Ini, Len)),
    T = max(0, min(Tam, Len - I)),
    binary:part(Str, I, T);
dix_call_method(Mapa, Metodo, []) when is_map(Mapa), (Metodo == len orelse Metodo == tamanho) ->
    maps:size(Mapa);
dix_call_method(Mapa, Metodo, []) when is_map(Mapa), (Metodo == keys orelse Metodo == chaves) ->
    maps:keys(Mapa);
dix_call_method(Mapa, Metodo, []) when is_map(Mapa), (Metodo == values orelse Metodo == valores) ->
    maps:values(Mapa);
dix_call_method(Mapa, Metodo, [Chave]) when is_map(Mapa), (Metodo == get orelse Metodo == obter) ->
    maps:get(Chave, Mapa, <<\"indefinido\">>);
dix_call_method(Mapa, Metodo, [Chave]) when is_map(Mapa), (Metodo == has orelse Metodo == tem) ->
    maps:is_key(Chave, Mapa);
dix_call_method(Mapa, Metodo, [Chave]) when is_map(Mapa), (Metodo == remove orelse Metodo == remover) ->
    maps:remove(Chave, Mapa);
dix_call_method(Mapa, Metodo, [Chave, Valor]) when is_map(Mapa), (Metodo == put orelse Metodo == definir) ->
    maps:put(Chave, Valor, Mapa);
dix_call_method(Obj, Metodo, Args) when is_map(Obj) ->
    Struct = maps:get('__struct__', Obj),
    NomeFunc = list_to_atom(atom_to_list(Struct) ++ \"__\" ++ atom_to_list(Metodo)),
    apply(?MODULE, NomeFunc, [Obj | Args]).

%% --- Motor de API Web HTTP/1.1 Nativo da VM BEAM (gen_tcp) ---
dix_norm_verb(<<\"OBTER\">>)     -> <<\"GET\">>;
dix_norm_verb(<<\"BUSCAR\">>)    -> <<\"GET\">>;
dix_norm_verb(<<\"POSTAR\">>)    -> <<\"POST\">>;
dix_norm_verb(<<\"CRIAR\">>)     -> <<\"POST\">>;
dix_norm_verb(<<\"ATUALIZAR\">>) -> <<\"PUT\">>;
dix_norm_verb(<<\"MODIFICAR\">>) -> <<\"PATCH\">>;
dix_norm_verb(<<\"REMOVER\">>)   -> <<\"DELETE\">>;
dix_norm_verb(<<\"APAGAR\">>)    -> <<\"DELETE\">>;
dix_norm_verb(V) when is_binary(V) -> list_to_binary(string:uppercase(binary_to_list(V))).

dix_req_body() ->
    case get(dix_http_req_body) of undefined -> <<\"\">>; B -> B end.

dix_api_test(VerboArg, CaminhoArg, CorpoArg) ->
    Verbo = dix_norm_verb(iolist_to_binary([VerboArg])),
    Caminho = iolist_to_binary([CaminhoArg]),
    Corpo = iolist_to_binary([dix_to_string(CorpoArg)]),
    {_Status, JsonBin} = dix_handle_http(Verbo, Caminho, Corpo),
    JsonBin.

dix_handle_http(Verbo, Caminho, CorpoBin) ->
    put(dix_http_req_body, CorpoBin),
    ReqMap = #{<<\"method\">> => Verbo, <<\"metodo\">> => Verbo, <<\"path\">> => Caminho, <<\"rota\">> => Caminho, <<\"body\">> => CorpoBin, <<\"corpo\">> => CorpoBin},
    case dix_dispatch_route(Verbo, Caminho, ReqMap, CorpoBin, CorpoBin) of
        '$not_found' ->
            Erro = #{<<\"erro\">> => <<\"Rota nao encontrada\">>, <<\"metodo\">> => Verbo, <<\"rota\">> => Caminho, <<\"status\">> => 404},
            {404, list_to_binary(dix_to_json(Erro))};
        Resultado ->
            {200, list_to_binary(dix_to_json(Resultado))}
    end.

dix_to_json(V) when is_integer(V) -> integer_to_list(V);
dix_to_json(V) when is_float(V)   -> float_to_list(V, [{decimals, 2}]);
dix_to_json(V) when is_boolean(V) -> atom_to_list(V);
dix_to_json(V) when is_binary(V)  -> \"\\\"\" ++ dix_esc_json(binary_to_list(V)) ++ \"\\\"\";
dix_to_json(V) when is_list(V)    -> \"[\" ++ string:join([dix_to_json(I) || I <- V], \", \") ++ \"]\";
dix_to_json(V) when is_map(V)     ->
    Pares = [\"\\\"\" ++ dix_raw_str(K) ++ \"\\\": \" ++ dix_to_json(Val) || {K, Val} <- maps:to_list(maps:remove('__struct__', V))],
    \"{\" ++ string:join(Pares, \", \") ++ \"}\";
dix_to_json(V) -> \"\\\"\" ++ dix_to_string(V) ++ \"\\\"\".

dix_esc_json([]) -> [];
dix_esc_json([$\" | R]) -> [$\\\\, $\" | dix_esc_json(R)];
dix_esc_json([$\\\\ | R]) -> [$\\\\, $\\\\ | dix_esc_json(R)];
dix_esc_json([$\\n | R]) -> [$\\\\, $n | dix_esc_json(R)];
dix_esc_json([$\\r | R]) -> [$\\\\, $r | dix_esc_json(R)];
dix_esc_json([C | R]) -> [C | dix_esc_json(R)].

dix_start_server(PortaPadrao) ->
    Porta = case application:get_env(kernel, dix_tcp_port) of {ok, P} when is_integer(P) -> P; _ -> PortaPadrao end,
    Rotas = dix_http_routes(),
    io:format(\"~n==========================================================~n\"),
    io:format(\"   SERVIDOR WEB API DIX (VM BEAM HTTP/1.1)                ~n\"),
    io:format(\"==========================================================~n\"),
    io:format(\" -> Porta TCP : http://localhost:~p~n\", [Porta]),
    io:format(\" -> Rotas HTTP Registradas (~p):~n\", [length(Rotas)]),
    lists:foreach(fun({Verbo, Caminho}) ->
        io:format(\"    * [~-6s] http://localhost:~p~s~n\", [binary_to_list(Verbo), Porta, binary_to_list(Caminho)])
    end, Rotas),
    io:format(\"==========================================================~n\"),
    case application:get_env(kernel, dix_api_test_only) of
        {ok, true} ->
            io:format(\"[Modo Teste Automatico] Rotas verificadas com sucesso na porta ~p!~n\", [Porta]),
            ok;
        _ ->
            case gen_tcp:listen(Porta, [binary, {packet, raw}, {active, false}, {reuseaddr, true}]) of
                {ok, ListenSock} ->
                    io:format(\"[ONLINE] Servidor DIX escutando conexoes TCP na porta ~p (Ctrl+C para parar)...~n~n\", [Porta]),
                    dix_accept_loop(ListenSock);
                {error, eaddrinuse} ->
                    io:format(\"[Aviso DIX] A porta TCP ~p ja esta em uso por outro processo.~n\", [Porta]);
                {error, Motivo} ->
                    io:format(\"[Erro DIX] Falha ao abrir porta TCP ~p: ~p~n\", [Porta, Motivo])
            end
    end.

dix_accept_loop(ListenSock) ->
    case gen_tcp:accept(ListenSock) of
        {ok, ClientSock} ->
            erlang:spawn(fun() -> dix_handle_client(ClientSock) end),
            dix_accept_loop(ListenSock);
        {error, closed} -> ok;
        {error, _} -> dix_accept_loop(ListenSock)
    end.

dix_handle_client(Sock) ->
    case gen_tcp:recv(Sock, 0, 5000) of
        {ok, PacoteBin} ->
            {Verbo, Caminho, Corpo} = dix_parse_http_req(PacoteBin),
            io:format(\"[HTTP ~s ~s] Payload: ~s~n\", [binary_to_list(Verbo), binary_to_list(Caminho), binary_to_list(Corpo)]),
            {Status, JsonResp} = dix_handle_http(Verbo, Caminho, Corpo),
            StatusTxt = case Status of 200 -> \"200 OK\"; 201 -> \"201 Created\"; 404 -> \"404 Not Found\"; _ -> \"200 OK\" end,
            Resp = io_lib:format(\"HTTP/1.1 ~s\\r\\nContent-Type: application/json; charset=utf-8\\r\\nAccess-Control-Allow-Origin: *\\r\\nAccess-Control-Allow-Methods: GET, POST, PUT, PATCH, DELETE, OPTIONS\\r\\nContent-Length: ~p\\r\\nConnection: close\\r\\n\\r\\n~s\", [StatusTxt, byte_size(JsonResp), binary_to_list(JsonResp)]),
            gen_tcp:send(Sock, list_to_binary(lists:flatten(Resp))),
            gen_tcp:close(Sock);
        _ ->
            gen_tcp:close(Sock)
    end.

dix_parse_http_req(PacoteBin) ->
    {CabBin, CorpoBin} = case binary:split(PacoteBin, <<\"\\r\\n\\r\\n\">>) of [C, B] -> {C, B}; [C] -> {C, <<\"\">>} end,
    [Prim | _] = binary:split(CabBin, <<\"\\r\\n\">>),
    case binary:split(Prim, <<\" \">>, [global]) of
        [Metodo, Url | _] ->
            [Cam | _] = binary:split(Url, <<\"?\">>),
            {dix_norm_verb(Metodo), Cam, CorpoBin};
        _ ->
            {<<\"GET\">>, <<\"/\">>, <<\"\">>}
    end.

%% --- Drivers Raspberry Pi Pico W (RP2040 + CYW43439 Wi-Fi: AtomVM Nativo + Simulador PC) ---
dix_is_atomvm() ->
    case catch erlang:system_info(machine) of
        [$A, $T, $O, $M] -> true;
        _ -> false
    end.

dix_sleep(Ms) when is_integer(Ms), Ms >= 0 ->
    dix_wait_ms(Ms);
dix_sleep(Ms) when is_float(Ms), Ms >= 0 ->
    dix_sleep(trunc(Ms));
dix_sleep(_) ->
    ok.

dix_wait_ms(Ms) when Ms =< 0 ->
    ok;
dix_wait_ms(Ms) when Ms > 2000 ->
    case get(dix_wdt_hw_on) of
        undefined ->
            dix_wait_ms_chunk(Ms);
        false ->
            dix_wait_ms_chunk(Ms);
        _ ->
            dix_hw_wdt_feed_mcu(),
            dix_wait_ms_chunk(2000),
            dix_hw_wdt_feed_mcu(),
            dix_wait_ms(Ms - 2000)
    end;
dix_wait_ms(Ms) ->
    dix_hw_wdt_feed_mcu(),
    dix_wait_ms_chunk(Ms).

dix_wait_ms_chunk(Ms) ->
    dix_auto_gc_check(),
    case get(dix_pwm_active) of
        undefined ->
            receive after Ms -> ok end;
        [] ->
            receive after Ms -> ok end;
        CanaisPwm ->
            dix_pwm_modulate_ms(Ms, CanaisPwm)
    end.

dix_pwm_modulate_ms(MsRem, _Canais) when MsRem =< 0 ->
    ok;
dix_pwm_modulate_ms(MsRem, Canais) ->
    Ciclo = if MsRem < 10 -> MsRem; true -> 10 end,
    [{_PinoPrincipal, PctPrincipal} | _] = Canais,
    Ton = (PctPrincipal * Ciclo) div 100,
    Toff = Ciclo - Ton,
    dix_pwm_set_all(Canais, high),
    if Ton > 0 -> receive after Ton -> ok end; true -> ok end,
    if
        Toff > 0 ->
            dix_pwm_set_all(Canais, low),
            receive after Toff -> ok end;
        true ->
            ok
    end,
    dix_pwm_modulate_ms(MsRem - Ciclo, Canais).

dix_pwm_set_all([], _Nivel) -> ok;
dix_pwm_set_all([{Pino, _Pct} | R], Nivel) ->
    catch gpio:digital_write(Pino, Nivel),
    dix_pwm_set_all(R, Nivel).

dix_norm_level(1) -> 1;
dix_norm_level(true) -> 1;
dix_norm_level(_) -> 0.

dix_constrain(Val, Min, Max) ->
    if Val < Min -> Min; Val > Max -> Max; true -> Val end.

dix_eh_rpi_linux_os() ->
    case os:type() of
        {unix, linux} ->
            filelib:is_file(\"/proc/device-tree/model\") orelse
            filelib:is_dir(\"/sys/class/gpio\") orelse
            (application:get_env(kernel, dix_target_mcu) == {ok, rpi});
        _ ->
            false
    end.

dix_tag_hw() ->
    case application:get_env(kernel, dix_target_mcu) of
        {ok, rpi}   -> \"RPI-LINUX\";
        {ok, esp32} -> \"ESP32\";
        {ok, stm32} -> \"STM32\";
        _ ->
            case dix_eh_rpi_linux_os() of
                true  -> \"RPI-LINUX\";
                false -> \"PICO-W\"
            end
    end.

dix_linux_pin_mode(Pino, ModoLow) ->
    case dix_eh_rpi_linux_os() of
        false -> ok;
        true ->
            DirPinctrl = case ModoLow of
                \"out\" -> \"op\"; \"saida\" -> \"op\"; \"output\" -> \"op\";
                _       -> \"ip\"
            end,
            DirSysfs = case DirPinctrl of \"op\" -> \"out\"; _ -> \"in\" end,
            case os:find_executable(\"pinctrl\") of
                false ->
                    PinoStr = integer_to_list(Pino),
                    catch file:write_file(\"/sys/class/gpio/export\", PinoStr),
                    catch file:write_file(\"/sys/class/gpio/gpio\" ++ PinoStr ++ \"/direction\", DirSysfs),
                    ok;
                PinctrlBin ->
                    catch os:cmd(PinctrlBin ++ \" set \" ++ integer_to_list(Pino) ++ \" \" ++ DirPinctrl),
                    ok
            end
    end.

dix_linux_pin_pull(Pino, PullLow) ->
    case dix_eh_rpi_linux_os() of
        false -> ok;
        true ->
            PullCmd = case PullLow of
                \"pull_up\"   -> \"pu\"; \"up\"   -> \"pu\";
                \"pull_down\" -> \"pd\"; \"down\" -> \"pd\";
                _             -> \"pn\"
            end,
            case os:find_executable(\"pinctrl\") of
                false -> ok;
                PinctrlBin ->
                    catch os:cmd(PinctrlBin ++ \" set \" ++ integer_to_list(Pino) ++ \" \" ++ PullCmd),
                    ok
            end
    end.

dix_linux_pin_write(Pino, Nivel) ->
    case dix_eh_rpi_linux_os() of
        false -> ok;
        true ->
            PinoStr = integer_to_list(Pino),
            case os:find_executable(\"pinctrl\") of
                false ->
                    SysVal = \"/sys/class/gpio/gpio\" ++ PinoStr ++ \"/value\",
                    case filelib:is_file(SysVal) of
                        true ->
                            catch file:write_file(SysVal, integer_to_list(Nivel));
                        false ->
                            case os:find_executable(\"gpioset\") of
                                false -> ok;
                                Gpioset ->
                                    Chip = case filelib:is_file(\"/dev/gpiochip4\") of true -> \"gpiochip4\"; false -> \"gpiochip0\" end,
                                    catch os:cmd(Gpioset ++ \" \" ++ Chip ++ \" \" ++ PinoStr ++ \"=\" ++ integer_to_list(Nivel))
                            end
                    end,
                    ok;
                PinctrlBin ->
                    Drive = case Nivel of 1 -> \"dh\"; _ -> \"dl\" end,
                    catch os:cmd(PinctrlBin ++ \" set \" ++ PinoStr ++ \" op \" ++ Drive),
                    ok
            end
    end.

dix_linux_pin_read(Pino) ->
    case get({pico_pin_val, Pino}) of
        VSim when is_integer(VSim) -> VSim;
        undefined ->
            case dix_eh_rpi_linux_os() of
                false -> 0;
                true ->
                    PinoStr = integer_to_list(Pino),
                    SysVal = \"/sys/class/gpio/gpio\" ++ PinoStr ++ \"/value\",
                    case file:read_file(SysVal) of
                        {ok, <<\"1\", _/binary>>} -> 1;
                        {ok, <<\"0\", _/binary>>} -> 0;
                        _ ->
                            case os:find_executable(\"pinctrl\") of
                                false -> 0;
                                PinctrlBin ->
                                    Out = os:cmd(PinctrlBin ++ \" get \" ++ PinoStr),
                                    case string:find(Out, \"| hi \") of
                                        nomatch -> 0;
                                        _       -> 1
                                    end
                            end
                    end
            end
    end.

dix_pin_mode(Pino, Modo) ->
    ModoStr = dix_to_string(Modo),
    ModoLow = string:lowercase(ModoStr),
    case ModoLow of
        \"adc\"          -> dix_adc_init(Pino);
        \"analog\"       -> dix_adc_init(Pino);
        \"analogico\"    -> dix_adc_init(Pino);
        \"pwm\"          -> dix_pwm_init(Pino);
        \"pull_up\"      -> dix_pin_mode(Pino, \"in\", \"pull_up\");
        \"in_pull_up\"   -> dix_pin_mode(Pino, \"in\", \"pull_up\");
        \"pull_down\"    -> dix_pin_mode(Pino, \"in\", \"pull_down\");
        \"in_pull_down\" -> dix_pin_mode(Pino, \"in\", \"pull_down\");
        _ ->
            case dix_is_atomvm() of
                true ->
                    Dir = case ModoLow of
                        \"out\" -> output; \"saida\" -> output; \"output\" -> output;
                        _ -> input
                    end,
                    catch apply(gpio, init, [Pino]),
                    catch apply(gpio, set_direction, [Pino, Dir]),
                    catch apply(gpio, set_pin_mode, [Pino, Dir]),
                    ok;
                false ->
                    put({pico_pin_mode, Pino}, string:uppercase(ModoStr)),
                    dix_linux_pin_mode(Pino, ModoLow),
                    io:format(\"   [~s GPIO] GP~p configurado como ~s~n\", [dix_tag_hw(), Pino, string:uppercase(ModoStr)]),
                    ok
            end
    end.

dix_pin_mode(Pino, Modo, Pull) ->
    dix_pin_mode(Pino, Modo),
    PullStr = string:lowercase(dix_to_string(Pull)),
    PullAtom = case PullStr of
        \"pull_up\" -> up; \"up\" -> up;
        \"pull_down\" -> down; \"down\" -> down;
        _ -> floating
    end,
    case dix_is_atomvm() of
        true ->
            catch apply(gpio, set_pin_pull, [Pino, PullAtom]),
            catch apply(gpio, set_pull_mode, [Pino, PullAtom]),
            ok;
        false ->
            case PullAtom of
                up   -> put({pico_pin_val, Pino}, 1);
                down -> put({pico_pin_val, Pino}, 0);
                _    -> ok
            end,
            dix_linux_pin_pull(Pino, PullStr),
            io:format(\"   [~s GPIO] GP~p resistor interno configurado como ~s~n\", [dix_tag_hw(), Pino, string:uppercase(PullStr)]),
            ok
    end.

dix_pull_up(Pino) ->
    dix_pin_mode(Pino, \"in\", \"pull_up\").

dix_pull_down(Pino) ->
    dix_pin_mode(Pino, \"in\", \"pull_down\").

dix_pin_write(Pino, Valor) ->
    Nivel = dix_norm_level(Valor),
    case dix_is_atomvm() of
        true ->
            Lvl = case Nivel of 1 -> high; _ -> low end,
            catch apply(gpio, set_level, [Pino, Nivel]),
            catch apply(gpio, set_pin_level, [Pino, Lvl]),
            catch apply(gpio, digital_write, [Pino, Lvl]),
            Nivel;
        false ->
            put({pico_pin_val, Pino}, Nivel),
            dix_linux_pin_write(Pino, Nivel),
            Txt = case Nivel of 1 -> \"HIGH (3.3V)\"; _ -> \"LOW (0.0V)\" end,
            io:format(\"   [~s GPIO] GP~p <- ~s~n\", [dix_tag_hw(), Pino, Txt]),
            Nivel
    end.

dix_pin_read(Pino) ->
    case dix_is_atomvm() of
        true ->
            case catch apply(gpio, digital_read, [Pino]) of
                high -> 1;
                1 -> 1;
                _ ->
                    case catch apply(gpio, read, [Pino]) of high -> 1; 1 -> 1; _ -> 0 end
            end;
        false ->
            dix_linux_pin_read(Pino)
    end.

dix_pin_sim(Pino, Valor) ->
    Nivel = dix_norm_level(Valor),
    put({pico_pin_val, Pino}, Nivel),
    Nivel.

dix_board_led(Valor) ->
    Nivel = dix_norm_level(Valor),
    case dix_is_atomvm() of
        true ->
            Lvl = case Nivel of 1 -> high; _ -> low end,
            catch apply(pico, cyw43_arch_gpio_put, [0, Nivel]),
            catch apply(gpio, set_pin_mode, [{wl, 0}, output]),
            catch apply(gpio, digital_write, [{wl, 0}, Lvl]),
            catch apply(gpio, set_pin_level, [{wl, 0}, Lvl]),
            catch apply(gpio, init, [25]),
            catch apply(gpio, set_pin_mode, [25, output]),
            catch apply(gpio, digital_write, [25, Lvl]),
            Nivel;
        false ->
            put(pico_board_led, Nivel),
            case dix_eh_rpi_linux_os() of
                true ->
                    ValStr = integer_to_list(Nivel),
                    case filelib:is_file(\"/sys/class/leds/ACT/brightness\") of
                        true  -> catch file:write_file(\"/sys/class/leds/ACT/brightness\", ValStr);
                        false -> catch file:write_file(\"/sys/class/leds/led0/brightness\", ValStr)
                    end;
                false -> ok
            end,
            Txt = case Nivel of 1 -> \"ACESO (ON)\"; _ -> \"APAGADO (OFF)\" end,
            io:format(\"   [~s LED ] LED da Placa -> ~s~n\", [dix_tag_hw(), Txt]),
            Nivel
    end.

dix_norm_bus_adc(Bus) when is_integer(Bus) -> Bus;
dix_norm_bus_adc(Bus) ->
    Str0 = string:lowercase(string:trim(dix_to_string(Bus))),
    case string:prefix(Str0, \"0x\") of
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
    end.

dix_adc_chip(Chip) ->
    ChipLow = string:lowercase(dix_to_string(Chip)),
    DefaultBus = case ChipLow of \"ads1115\" -> <<\"0x48\">>; _ -> 0 end,
    dix_adc_chip(Chip, DefaultBus).

dix_adc_chip(Chip, BusOrAddr) ->
    ChipLow = string:lowercase(dix_to_string(Chip)),
    case ChipLow of
        \"mcp3008\" ->
            Cs = dix_norm_bus_adc(BusOrAddr),
            put(pico_adc_chip, {mcp3008, Cs}),
            put(pico_adc_bits, 10),
            put(pico_adc_vref, 3.3),
            io:format(\"   [~s ADC ] Conversor Externo MCP3008 (SPI CE~p -> /dev/spidev0.~p) ativado | 8 Canais (CH0..CH7) | 10-bit (0..1023) | Vref 3.30V~n\",
                      [dix_tag_hw(), Cs, Cs]),
            <<\"mcp3008\">>;
        \"ads1115\" ->
            Addr = dix_norm_bus_adc(BusOrAddr),
            AddrHex = \"0x\" ++ integer_to_list(Addr, 16),
            put(pico_adc_chip, {ads1115, Addr}),
            put(pico_adc_bits, 15),
            put(pico_adc_vref, 4.096),
            io:format(\"   [~s ADC ] Conversor Externo ADS1115 (I2C-1 Addr ~s) ativado | 4 Canais (A0..A3) | 15-bit Single-Ended (0..32767) | PGA Vref 4.096V~n\",
                      [dix_tag_hw(), AddrHex]),
            <<\"ads1115\">>;
        _ ->
            erase(pico_adc_chip),
            put(pico_adc_bits, 12),
            put(pico_adc_vref, 3.3),
            io:format(\"   [~s ADC ] Conversor ADC Interno Nativo ativado | 12-bit (0..4095) | Vref 3.30V~n\",
                      [dix_tag_hw()]),
            <<\"internal\">>
    end.

dix_adc_attach(PinoVirtual, Chip, Canal) ->
    ChipLow = string:lowercase(dix_to_string(Chip)),
    DefaultBus = case ChipLow of \"ads1115\" -> <<\"0x48\">>; _ -> 0 end,
    dix_adc_attach(PinoVirtual, Chip, Canal, DefaultBus).

dix_adc_attach(PinoVirtual, Chip, Canal, BusOrAddr) ->
    ChipLow = string:lowercase(dix_to_string(Chip)),
    BusNorm = dix_norm_bus_adc(BusOrAddr),
    case ChipLow of
        \"mcp3008\" ->
            put({pico_adc_attach, PinoVirtual}, {mcp3008, Canal, BusNorm}),
            put({pico_adc_pin_bits, PinoVirtual}, 10),
            case get({pico_adc_pin_vref, PinoVirtual}) of
                undefined -> put({pico_adc_pin_vref, PinoVirtual}, 3.3);
                _         -> ok
            end,
            io:format(\"   [~s ADC ] Pino Virtual ~p vinculado ao MCP3008 (SPI CE~p, Canal CH~p, 10-bit 0..1023, Vref 3.30V)~n\",
                      [dix_tag_hw(), PinoVirtual, BusNorm, Canal]),
            PinoVirtual;
        \"ads1115\" ->
            AddrHex = \"0x\" ++ integer_to_list(BusNorm, 16),
            put({pico_adc_attach, PinoVirtual}, {ads1115, Canal, BusNorm}),
            put({pico_adc_pin_bits, PinoVirtual}, 15),
            case get({pico_adc_pin_vref, PinoVirtual}) of
                undefined -> put({pico_adc_pin_vref, PinoVirtual}, 4.096);
                _         -> ok
            end,
            io:format(\"   [~s ADC ] Pino Virtual ~p vinculado ao ADS1115 (I2C ~s, Canal A~p, 15-bit 0..32767, PGA Vref 4.096V)~n\",
                      [dix_tag_hw(), PinoVirtual, AddrHex, Canal]),
            PinoVirtual;
        _ ->
            erase({pico_adc_attach, PinoVirtual}),
            PinoVirtual
    end.

dix_norm_adc_pin(P) when is_integer(P), P >= 0, P =< 7 ->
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
dix_norm_adc_pin(P) -> P.

dix_adc_max_by_bits(8)  -> 255;
dix_adc_max_by_bits(10) -> 1023;
dix_adc_max_by_bits(12) -> 4095;
dix_adc_max_by_bits(15) -> 32767;
dix_adc_max_by_bits(16) -> 65535;
dix_adc_max_by_bits(_)  -> 4095.

dix_adc_origin(Pino) ->
    case get({pico_adc_attach, Pino}) of
        {Chip, Canal, Bus} -> {Chip, Canal, Bus};
        undefined ->
            PinoNorm = dix_norm_adc_pin(Pino),
            case get({pico_adc_attach, PinoNorm}) of
                {Chip2, Canal2, Bus2} -> {Chip2, Canal2, Bus2};
                undefined ->
                    case get(pico_adc_chip) of
                        {mcp3008, Cs}   -> {mcp3008, Pino, Cs};
                        {ads1115, Addr} -> {ads1115, Pino, Addr};
                        _               -> {internal, PinoNorm, 0}
                    end
            end
    end.

dix_adc_bits_pin(Pino) ->
    PinoNorm = dix_norm_adc_pin(Pino),
    case get({pico_adc_pin_bits, Pino}) of
        B1 when is_integer(B1) -> B1;
        undefined ->
            case get({pico_adc_pin_bits, PinoNorm}) of
                B2 when is_integer(B2) -> B2;
                undefined ->
                    case dix_adc_origin(Pino) of
                        {mcp3008, _, _} -> 10;
                        {ads1115, _, _} -> 15;
                        _ -> case get(pico_adc_bits) of undefined -> 12; B -> B end
                    end
            end
    end.

dix_adc_max() ->
    dix_adc_max_by_bits(case get(pico_adc_bits) of undefined -> 12; B -> B end).

dix_adc_max_pin(Pino) ->
    dix_adc_max_by_bits(dix_adc_bits_pin(Pino)).

dix_adc_vref_pin(Pino) ->
    PinoNorm = dix_norm_adc_pin(Pino),
    case get({pico_adc_pin_vref, Pino}) of
        V1 when is_number(V1) -> float(V1);
        undefined ->
            case get({pico_adc_pin_vref, PinoNorm}) of
                V2 when is_number(V2) -> float(V2);
                undefined ->
                    case dix_adc_origin(Pino) of
                        {mcp3008, _, _} -> case get(pico_adc_vref) of V when is_number(V) -> float(V); _ -> 3.3 end;
                        {ads1115, _, _} -> case get(pico_adc_vref) of V when is_number(V) -> float(V); _ -> 4.096 end;
                        _               -> case get(pico_adc_vref) of V when is_number(V) -> float(V); _ -> 3.3 end
                    end
            end
    end.

dix_adc_init(Pino) ->
    PinoNorm = dix_norm_adc_pin(Pino),
    case dix_is_atomvm() of
        true ->
            catch apply(gpio, init, [PinoNorm]),
            catch apply(gpio, set_pin_mode, [PinoNorm, input]),
            catch apply(gpio, set_pin_pull, [PinoNorm, floating]);
        false ->
            put({pico_pin_mode, PinoNorm}, \"ADC (HIGH-Z FLOATING)\"),
            io:format(\"   [~s ADC ] Canal GP~p inicializado em modo Analogico (~p-bit 0..~p | Vref ~.3fV | High-Z Floating)~n\",
                      [dix_tag_hw(), PinoNorm, dix_adc_bits_pin(Pino), dix_adc_max_pin(Pino), dix_adc_vref_pin(Pino)])
    end,
    PinoNorm.

dix_adc_res(Bits) ->
    BitsVal = if Bits == 8; Bits == 10; Bits == 12; Bits == 15; Bits == 16 -> Bits; true -> 12 end,
    put(pico_adc_bits, BitsVal),
    case dix_is_atomvm() of
        true  -> ok;
        false -> io:format(\"   [~s ADC ] Resolucao global configurada para ~p bits (0..~p)~n\", [dix_tag_hw(), BitsVal, dix_adc_max_by_bits(BitsVal)])
    end,
    BitsVal.

dix_adc_res(Pino, Bits) ->
    PinoNorm = dix_norm_adc_pin(Pino),
    BitsVal = if Bits == 8; Bits == 10; Bits == 12; Bits == 15; Bits == 16 -> Bits; true -> 12 end,
    put({pico_adc_pin_bits, PinoNorm}, BitsVal),
    put(pico_adc_bits, BitsVal),
    io:format(\"   [~s ADC ] Resolucao do Pino ~p configurada para ~p bits (0..~p)~n\", [dix_tag_hw(), PinoNorm, BitsVal, dix_adc_max_by_bits(BitsVal)]),
    BitsVal.

dix_adc_vref(Vref) ->
    VrefFloat = if is_number(Vref), Vref > 0 -> float(Vref); true -> 3.3 end,
    put(pico_adc_vref, VrefFloat),
    io:format(\"   [~s ADC ] Tensao de referencia global (Vref) ajustada para ~.3fV~n\", [dix_tag_hw(), VrefFloat]),
    VrefFloat.

dix_adc_vref(Pino, Vref) ->
    PinoNorm = dix_norm_adc_pin(Pino),
    VrefFloat = if is_number(Vref), Vref > 0 -> float(Vref); true -> 3.3 end,
    put({pico_adc_pin_vref, PinoNorm}, VrefFloat),
    put({pico_adc_pin_vref, Pino}, VrefFloat),
    io:format(\"   [~s ADC ] Pino ~p -> Tensao de referencia (Vref / PGA) ajustada para ~.3fV~n\", [dix_tag_hw(), PinoNorm, VrefFloat]),
    VrefFloat.

dix_adc_atten(Pino, Aten) ->
    PinoNorm = dix_norm_adc_pin(Pino),
    AtenStr = dix_to_string(Aten),
    VrefEquiv = case string:lowercase(AtenStr) of
        \"0db\"   -> 1.1;
        \"2.5db\" -> 1.5;
        \"6db\"   -> 2.2;
        _         -> 3.3
    end,
    put({pico_adc_pin_vref, PinoNorm}, VrefEquiv),
    case dix_is_atomvm() of
        true  -> ok;
        false -> io:format(\"   [~s ADC ] GP~p atenuacao/escala configurada para ~s (Vref ~.2fV)~n\", [dix_tag_hw(), PinoNorm, AtenStr, VrefEquiv])
    end,
    ok.

dix_linux_read_mcp3008(Ch, Cs, Max) ->
    IioPath = \"/sys/bus/iio/devices/iio:device\" ++ integer_to_list(Cs) ++ \"/in_voltage\" ++ integer_to_list(Ch) ++ \"_raw\",
    case file:read_file(IioPath) of
        {ok, Bin} ->
            case string:to_integer(string:trim(binary_to_list(Bin))) of
                {Val, _} when is_integer(Val) -> Val;
                _ -> Max div 2
            end;
        _ ->
            Max div 2
    end.

dix_linux_read_ads1115(Ch, Addr, Vref, Max) ->
    IioPath = \"/sys/bus/iio/devices/iio:device0/in_voltage\" ++ integer_to_list(Ch) ++ \"_raw\",
    case file:read_file(IioPath) of
        {ok, Bin} ->
            case string:to_integer(string:trim(binary_to_list(Bin))) of
                {Val, _} when is_integer(Val) -> Val;
                _ -> Max div 2
            end;
        _ ->
            case {os:find_executable(\"i2cset\"), os:find_executable(\"i2cget\")} of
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
                    AddrStr = \"0x\" ++ integer_to_list(Addr, 16),
                    CfgStr  = \"0x\" ++ integer_to_list(CfgWord, 16),
                    catch os:cmd(I2cSet ++ \" -y 1 \" ++ AddrStr ++ \" 0x01 \" ++ CfgStr ++ \" w\"),
                    timer:sleep(9),
                    OutHex = string:trim(os:cmd(I2cGet ++ \" -y 1 \" ++ AddrStr ++ \" 0x00 w\")),
                    case string:prefix(string:lowercase(OutHex), \"0x\") of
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

dix_adc_read(Pino) ->
    PinoNorm = dix_norm_adc_pin(Pino),
    Max = dix_adc_max_pin(Pino),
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
                    case dix_adc_origin(Pino) of
                        {mcp3008, Ch, Cs}   -> dix_linux_read_mcp3008(Ch, Cs, Max);
                        {ads1115, Ch, Addr} -> dix_linux_read_ads1115(Ch, Addr, dix_adc_vref_pin(Pino), Max);
                        _                   -> Max div 2
                    end;
                false ->
                    Max div 2
            end
    end,
    if Val < 0 -> 0; Val > Max -> Max; true -> Val end.

dix_adc_avg(Pino) ->
    dix_adc_avg(Pino, 10).

dix_adc_avg(Pino, Amostras) ->
    N = if is_integer(Amostras), Amostras > 0 -> Amostras; true -> 1 end,
    Leituras = [dix_adc_read(Pino) || _ <- lists:seq(1, N)],
    case N >= 4 of
        true ->
            Ordenadas = lists:sort(Leituras),
            SemExtremos = lists:sublist(Ordenadas, 2, N - 2),
            lists:sum(SemExtremos) div (N - 2);
        false ->
            lists:sum(Leituras) div N
    end.

dix_adc_mv(Pino) ->
    Raw = dix_adc_read(Pino),
    Max = dix_adc_max_pin(Pino),
    VrefMv = round(dix_adc_vref_pin(Pino) * 1000),
    (Raw * VrefMv) div Max.

dix_adc_volts(Pino) ->
    Raw = dix_adc_read(Pino),
    Max = dix_adc_max_pin(Pino),
    Vref = dix_adc_vref_pin(Pino),
    round((Raw * Vref / Max) * 1000.0) / 1000.0.

dix_adc_pct(Pino) ->
    Raw = dix_adc_read(Pino),
    Max = dix_adc_max_pin(Pino),
    round((Raw * 1000.0) / Max) / 10.0.

dix_adc_map(Valor, DeMin, DeMax, ParaMin, ParaMax) ->
    SpanDe = DeMax - DeMin,
    if
        SpanDe == 0 -> ParaMin;
        is_float(Valor) orelse is_float(ParaMin) orelse is_float(ParaMax) ->
            ParaMin + (((Valor - DeMin) * (ParaMax - ParaMin)) / SpanDe);
        true ->
            ParaMin + (((Valor - DeMin) * (ParaMax - ParaMin)) div SpanDe)
    end.

dix_adc_sim(Pino, Valor) ->
    PinoNorm = dix_norm_adc_pin(Pino),
    BitsP = dix_adc_bits_pin(Pino),
    Max = dix_adc_max_pin(Pino),
    VrefMv = round(dix_adc_vref_pin(Pino) * 1000),
    ValClamp = if Valor < 0 -> 0; Valor > Max -> Max; true -> dix_to_int(Valor) end,
    put({pico_adc_val, PinoNorm}, ValClamp),
    put({pico_adc_val, Pino}, ValClamp),
    io:format(\"   [~s ADC ] Canal GP~p (~p-bit) recebendo sinal analogico: ~p / ~p (~p mV)~n\",
              [dix_tag_hw(), PinoNorm, BitsP, ValClamp, Max, (ValClamp * VrefMv) div Max]),
    ValClamp.

dix_adc_read_multi(ListaPinos) when is_list(ListaPinos) ->
    [dix_adc_read(P) || P <- ListaPinos].

dix_adc_calibrate(Pino, RawMin, RawMax, OutMin, OutMax) ->
    PinoNorm = dix_norm_adc_pin(Pino),
    put({pico_adc_cal, PinoNorm}, {RawMin, RawMax, OutMin, OutMax}),
    put({pico_adc_cal, Pino}, {RawMin, RawMax, OutMin, OutMax}),
    io:format(\"   [~s ADC ] Pino ~p calibrado: Raw [~p..~p] -> Escala [~p..~p]~n\",
              [dix_tag_hw(), PinoNorm, RawMin, RawMax, OutMin, OutMax]),
    true.

dix_adc_read_cal(Pino) ->
    PinoNorm = dix_norm_adc_pin(Pino),
    Raw = dix_adc_read(Pino),
    case get({pico_adc_cal, PinoNorm}) of
        {RawMin, RawMax, OutMin, OutMax} ->
            Mapped = dix_adc_map(Raw, RawMin, RawMax, OutMin, OutMax),
            Low = lists:min([OutMin, OutMax]),
            High = lists:max([OutMin, OutMax]),
            dix_constrain(Mapped, Low, High);
        undefined ->
            float(Raw)
    end.

dix_adc_threshold(Pino, Limiar) ->
    dix_adc_threshold(Pino, Limiar, 0).

dix_adc_threshold(Pino, Limiar, Histerese) ->
    PinoNorm = dix_norm_adc_pin(Pino),
    Raw = dix_adc_read(Pino),
    EstAnt = case get({pico_adc_thresh, PinoNorm}) of undefined -> 0; S -> S end,
    Novo = if
        Raw >= (Limiar + Histerese) -> 1;
        Raw =< (Limiar - Histerese) -> 0;
        true -> EstAnt
    end,
    put({pico_adc_thresh, PinoNorm}, Novo),
    Novo.

dix_adc_watch(Pino, Delta) ->
    PinoNorm = dix_norm_adc_pin(Pino),
    Raw = dix_adc_read(Pino),
    case get({pico_adc_watch, PinoNorm}) of
        undefined ->
            put({pico_adc_watch, PinoNorm}, Raw),
            1;
        Ultima when abs(Raw - Ultima) >= Delta ->
            put({pico_adc_watch, PinoNorm}, Raw),
            1;
        _ ->
            0
    end.

dix_adc_info(Pino) ->
    PinoNorm = dix_norm_adc_pin(Pino),
    {ChipNome, CanalChip, BusChip} = dix_adc_origin(Pino),
    BitsP = dix_adc_bits_pin(Pino),
    MaxP  = dix_adc_max_pin(Pino),
    VrefP = dix_adc_vref_pin(Pino),
    Raw   = dix_adc_read(Pino),
    Volts = dix_adc_volts(Pino),
    #{
        <<\"pin\">>      => PinoNorm,
        <<\"chip\">>     => list_to_binary(atom_to_list(ChipNome)),
        <<\"channel\">>  => CanalChip,
        <<\"bus\">>      => BusChip,
        <<\"bits\">>     => BitsP,
        <<\"max_raw\">>  => MaxP,
        <<\"vref\">>     => VrefP,
        <<\"last_raw\">> => Raw,
        <<\"voltage\">>  => Volts
    }.

dix_chip_temp() ->
    dix_chip_temp(<<\"C\">>).

dix_chip_temp(Unidade) ->
    TempC = case get({pico_adc_val, 4}) of
        VSim when is_integer(VSim) ->
            Mv = (VSim * 3300) div 4095,
            round((27.0 - ((Mv - 706.0) / 1.721)) * 100.0) / 100.0;
        undefined ->
            case dix_eh_rpi_linux_os() andalso filelib:is_file(\"/sys/class/thermal/thermal_zone0/temp\") of
                true ->
                    case file:read_file(\"/sys/class/thermal/thermal_zone0/temp\") of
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
    end,
    case string:uppercase(dix_to_string(Unidade)) of
        \"F\" -> round(((TempC * 9.0 / 5.0) + 32.0) * 100.0) / 100.0;
        \"K\" -> round((TempC + 273.15) * 100.0) / 100.0;
        _     -> TempC
    end.

dix_pwm_get_range(Pino) ->
    case get({pico_pwm_range, Pino}) of
        undefined -> 100;
        R when is_integer(R), R > 0 -> R;
        _ -> 100
    end.

dix_pwm_init(Pino) ->
    dix_pwm_init(Pino, 1000).

dix_pwm_init(Pino, FreqHz) ->
    FreqEf = if is_number(FreqHz), FreqHz > 0 -> trunc(FreqHz); true -> 1000 end,
    put({pico_pwm_freq, Pino}, FreqEf),
    case get({pico_pwm_range, Pino}) of
        undefined -> put({pico_pwm_range, Pino}, 100);
        _         -> ok
    end,
    put({pico_pwm_val, Pino}, 0),
    dix_linux_pin_mode(Pino, \"out\"),
    io:format(\"   [~s PWM ] Canal GP~p inicializado (Freq: ~p Hz | Escala: 0..~p)~n\",
              [dix_tag_hw(), Pino, FreqEf, dix_pwm_get_range(Pino)]),
    Pino.

dix_pwm_freq(Pino, FreqHz) ->
    FreqEf = if is_number(FreqHz), FreqHz > 0 -> trunc(FreqHz); true -> 1000 end,
    put({pico_pwm_freq, Pino}, FreqEf),
    io:format(\"   [~s PWM ] GP~p -> Frequencia ajustada para ~p Hz~n\", [dix_tag_hw(), Pino, FreqEf]),
    FreqEf.

dix_pwm_range(Pino, MaxDuty) ->
    MaxEf = if is_number(MaxDuty), MaxDuty > 0 -> trunc(MaxDuty); true -> 100 end,
    put({pico_pwm_range, Pino}, MaxEf),
    io:format(\"   [~s PWM ] GP~p -> Escala maxima ajustada para 0..~p~n\", [dix_tag_hw(), Pino, MaxEf]),
    MaxEf.

dix_pwm_write(Pino, Duty) ->
    Escala = dix_pwm_get_range(Pino),
    DutyInt = dix_to_int(Duty),
    DutyClamp = if DutyInt < 0 -> 0; DutyInt > Escala -> Escala; true -> DutyInt end,
    Pct = (DutyClamp * 100) div Escala,
    put({pico_pwm_val, Pino}, DutyClamp),
    if Pct > 0 -> dix_linux_pin_write(Pino, 1); true -> dix_linux_pin_write(Pino, 0) end,
    io:format(\"   [~s PWM ] GP~p -> Duty Cycle: ~p / ~p (~p%)~n\", [dix_tag_hw(), Pino, DutyClamp, Escala, Pct]),
    DutyClamp.

dix_pwm_read(Pino) ->
    case get({pico_pwm_val, Pino}) of undefined -> 0; V -> V end.

dix_pwm_pct(Pino) ->
    (dix_pwm_read(Pino) * 100) div dix_pwm_get_range(Pino).

dix_pwm_pct(Pino, Pct) ->
    PctClamp = if Pct < 0 -> 0.0; Pct > 100 -> 100.0; true -> float(Pct) end,
    Escala = dix_pwm_get_range(Pino),
    Duty = round((PctClamp / 100.0) * Escala),
    dix_pwm_write(Pino, Duty).

dix_pwm_stop(Pino) ->
    put({pico_pwm_val, Pino}, 0),
    dix_linux_pin_write(Pino, 0),
    io:format(\"   [~s PWM ] GP~p -> Canal PWM parado (0% LOW)~n\", [dix_tag_hw(), Pino]),
    0.

dix_pwm_fade(Pino, DeDuty, ParaDuty, DuracaoMs) ->
    Dist = abs(dix_to_int(ParaDuty) - dix_to_int(DeDuty)),
    Passos = lists:max([1, lists:min([20, Dist])]),
    Passo = lists:max([1, Dist div Passos]),
    DelayMs = lists:max([1, dix_to_int(DuracaoMs) div Passos]),
    dix_pwm_fade(Pino, DeDuty, ParaDuty, Passo, DelayMs).

dix_pwm_fade(Pino, DeDuty, ParaDuty, Passo, DelayMs) ->
    PassoAbs = if is_number(Passo), abs(Passo) > 0 -> abs(trunc(Passo)); true -> 5 end,
    DelayEf = if is_number(DelayMs), DelayMs > 0 -> trunc(DelayMs); true -> 10 end,
    dix_pwm_fade_loop(Pino, dix_to_int(DeDuty), dix_to_int(ParaDuty), PassoAbs, DelayEf).

dix_pwm_fade_loop(Pino, Atual, Alvo, Passo, DelayMs) when Atual < Alvo ->
    dix_pwm_write(Pino, Atual),
    dix_sleep(DelayMs),
    Prox = if Atual + Passo > Alvo -> Alvo; true -> Atual + Passo end,
    dix_pwm_fade_loop(Pino, Prox, Alvo, Passo, DelayMs);
dix_pwm_fade_loop(Pino, Atual, Alvo, Passo, DelayMs) when Atual > Alvo ->
    dix_pwm_write(Pino, Atual),
    dix_sleep(DelayMs),
    Prox = if Atual - Passo < Alvo -> Alvo; true -> Atual - Passo end,
    dix_pwm_fade_loop(Pino, Prox, Alvo, Passo, DelayMs);
dix_pwm_fade_loop(Pino, Alvo, Alvo, _Passo, _DelayMs) ->
    dix_pwm_write(Pino, Alvo).

dix_pwm_servo(Pino, Angulo) ->
    AngInt = dix_to_int(Angulo),
    AngClamp = if AngInt < 0 -> 0; AngInt > 180 -> 180; true -> AngInt end,
    DutyPct = 3 + ((AngClamp * 10) div 180),
    put({pico_pwm_freq, Pino}, 50),
    put({pico_pwm_val, Pino}, DutyPct),
    dix_linux_pin_write(Pino, 1),
    io:format(\"   [~s SERVO] GP~p (50Hz) -> Angulo: ~p graus (Duty: ~p%)~n\", [dix_tag_hw(), Pino, AngClamp, DutyPct]),
    AngClamp.

dix_pwm_tone(Pino, FreqHz) ->
    FreqEf = if is_number(FreqHz), FreqHz > 0 -> trunc(FreqHz); true -> 1000 end,
    put({pico_pwm_freq, Pino}, FreqEf),
    put({pico_pwm_val, Pino}, 50),
    dix_linux_pin_write(Pino, 1),
    io:format(\"   [~s TONE ] GP~p -> Tom Acustico Continuo ~p Hz~n\", [dix_tag_hw(), Pino, FreqEf]),
    FreqEf.

dix_pwm_tone(Pino, FreqHz, DuracaoMs) ->
    FreqEf = if is_number(FreqHz), FreqHz > 0 -> trunc(FreqHz); true -> 1000 end,
    DurEf = if is_number(DuracaoMs), DuracaoMs > 0 -> trunc(DuracaoMs); true -> 100 end,
    put({pico_pwm_freq, Pino}, FreqEf),
    dix_linux_pin_write(Pino, 1),
    io:format(\"   [~s TONE ] GP~p -> Tom Acustico ~p Hz por ~p ms~n\", [dix_tag_hw(), Pino, FreqEf, DurEf]),
    dix_linux_pin_write(Pino, 0),
    FreqEf.

dix_hw_free() ->
    Mem = case erlang:process_info(self(), memory) of {memory, M} -> M; _ -> 0 end,
    lists:max([4096, 98304 - Mem]).

dix_hw_gc() ->
    erlang:garbage_collect(),
    case erlang:process_info(self(), heap_size) of {heap_size, H} -> H; _ -> 0 end.

dix_hw_auto_gc(LimiteWords) ->
    Lim = if is_integer(LimiteWords), LimiteWords > 0 -> LimiteWords; true -> 800 end,
    put(dix_auto_gc_limit, Lim),
    io:format(\"   [~s SRAM] Auto-GC Preventivo configurado para limiar de ~p words~n\", [dix_tag_hw(), Lim]),
    Lim.

dix_auto_gc_check() ->
    Lim = case get(dix_auto_gc_limit) of L when is_integer(L), L > 0 -> L; _ -> 80000 end,
    Heap = case erlang:process_info(self(), heap_size) of {heap_size, H} -> H; _ -> 0 end,
    if Heap > Lim -> erlang:garbage_collect(), ok; true -> ok end.

dix_hw_uptime() ->
    dix_hw_uptime(<<\"ms\">>).

dix_sys_reboot() ->
    io:format(\"   [DIX SIM] sys_reboot() solicitado (watchdog_reboot no Pico W)~n\"),
    true.

dix_send(Dest, Msg) ->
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
    Msg.

dix_send_after(Ms, Dest, Msg) ->
    MsInt = round(Ms),
    erlang:spawn(fun() ->
        receive after MsInt -> ok end,
        dix_send(Dest, Msg)
    end),
    true.

dix_register(Nome, Pid) ->
    Atom = list_to_atom(dix_to_string(Nome)),
    case whereis(Atom) of
        undefined -> ok;
        _         -> catch unregister(Atom)
    end,
    (catch register(Atom, Pid)) == true.

dix_whereis(Nome) ->
    whereis(list_to_atom(dix_to_string(Nome))).

dix_ets_new(NomeTab) ->
    Tab = list_to_atom(\"dix_ets_\" ++ dix_to_string(NomeTab)),
    case ets:info(Tab) of
        undefined -> ets:new(Tab, [named_table, public, set]), true;
        _         -> true
    end.

dix_ets_set(NomeTab, Chave, Valor) ->
    Tab = list_to_atom(\"dix_ets_\" ++ dix_to_string(NomeTab)),
    case ets:info(Tab) of undefined -> ets:new(Tab, [named_table, public, set]); _ -> ok end,
    ets:insert(Tab, {Chave, Valor}),
    Valor.

dix_ets_get(NomeTab, Chave, Padrao) ->
    Tab = list_to_atom(\"dix_ets_\" ++ dix_to_string(NomeTab)),
    case ets:info(Tab) of
        undefined -> Padrao;
        _ ->
            case ets:lookup(Tab, Chave) of
                [{_, Val}] -> Val;
                _          -> Padrao
            end
    end.

dix_ets_del(NomeTab, Chave) ->
    Tab = list_to_atom(\"dix_ets_\" ++ dix_to_string(NomeTab)),
    case ets:info(Tab) of
        undefined -> false;
        _         -> ets:delete(Tab, Chave), true
    end.

dix_node_name() ->
    list_to_binary(atom_to_list(node())).

dix_node_start(NoStr, CookieStr) ->
    NoTxt = dix_to_string(NoStr),
    NoAtom = list_to_atom(NoTxt),
    Modo = case string:find(NoTxt, \".\") of nomatch -> shortnames; _ -> longnames end,
    Res = case net_kernel:start([NoAtom, Modo]) of
        {ok, _} -> true;
        {error, {already_started, _}} -> true;
        _ -> false
    end,
    catch erlang:set_cookie(node(), list_to_atom(dix_to_string(CookieStr))),
    Res.

dix_node_connect(NoRemoto) ->
    net_kernel:connect_node(list_to_atom(dix_to_string(NoRemoto))) == true.

dix_send_remote(NoRemoto, ProcNome, Msg) ->
    {list_to_atom(dix_to_string(ProcNome)), list_to_atom(dix_to_string(NoRemoto))} ! Msg,
    Msg.

dix_send_tag(Dest, Tag, Msg) ->
    dix_send(Dest, {dix_tag, dix_to_string(Tag), Msg}).

dix_recv_tag(Tag, Timeout) ->
    TagStr = dix_to_string(Tag),
    To = if is_integer(Timeout), Timeout >= 0 -> Timeout; true -> 5000 end,
    receive
        {dix_tag, TagStr, Payload} -> Payload
    after To ->
        <<\"timeout\">>
    end.

dix_spv(Fun, Args, MaxRestarts) ->
    Lim = if is_integer(MaxRestarts), MaxRestarts >= 0 -> MaxRestarts; true -> 0 end,
    Infinito = (Lim == 0),
    dix_spawn(dix_id(dix_sup_loop), [Fun, Args, Lim, Infinito]).

dix_sup_loop(Fun, Args, Restantes, Infinito) ->
    Pid = dix_spawn(Fun, Args),
    Ref = erlang:monitor(process, Pid),
    receive
        {'DOWN', Ref, process, Pid, normal} -> ok;
        {'DOWN', Ref, process, Pid, _Reason} ->
            if
                Infinito ->
                    receive after 200 -> ok end,
                    dix_sup_loop(Fun, Args, 0, true);
                Restantes > 0 ->
                    receive after 200 -> ok end,
                    dix_sup_loop(Fun, Args, Restantes - 1, false);
                true ->
                    ok
            end
    end.

dix_deep_sleep(Ms) ->
    T = if is_integer(Ms), Ms >= 0 -> Ms; true -> 1000 end,
    io:format(\"   [~s SLEEP] Deep Sleep simulado por ~p ms~n\", [dix_tag_hw(), T]),
    T.

dix_wake_reason() ->
    <<\"desktop\">>.

dix_assert_eq(A, B, Msg) ->
    Ok = (A == B),
    dix_reg_teste(Ok, Msg, A, B),
    Ok.

dix_assert_true(Cond, Msg) ->
    Ok = (Cond == true),
    dix_reg_teste(Ok, Msg, Cond, true),
    Ok.

dix_reg_teste(true, Msg, _A, _B) ->
    N = case get(dix_test_pass) of undefined -> 0; V -> V end,
    put(dix_test_pass, N + 1),
    io:format(\"[PASS] ~s~n\", [dix_to_string(Msg)]);
dix_reg_teste(false, Msg, A, B) ->
    N = case get(dix_test_fail) of undefined -> 0; V -> V end,
    put(dix_test_fail, N + 1),
    io:format(\"[FAIL] ~s (obtido=~p esperado=~p)~n\", [dix_to_string(Msg), A, B]).

dix_test_summary() ->
    Pass = case get(dix_test_pass) of undefined -> 0; V1 -> V1 end,
    Fail = case get(dix_test_fail) of undefined -> 0; V2 -> V2 end,
    io:format(\"[TESTES DIX] Total: ~p | PASS: ~p | FAIL: ~p~n\", [Pass + Fail, Pass, Fail]),
    Fail.

dix_wifi_rssi() -> -52.

dix_wifi_mac() -> <<\"28:CD:C1:00:12:34\">>.

dix_wifi_ap(Ssid, _Senha) ->
    io:format(\"   [~s WIFI] Modo Access Point '~s' iniciado | IP: 192.168.4.1 (DHCP ativo)~n\",
              [dix_tag_hw(), dix_to_string(Ssid)]),
    <<\"192.168.4.1\">>.

dix_portal_web_start(Porta, Titulo) ->
    io:format(\"   [~s PORTAL] Servidor Web '~s' ativo na porta ~p (http://192.168.4.1)~n\",
              [dix_tag_hw(), dix_to_string(Titulo), Porta]),
    true.

dix_ir_send_raw(Pino, Freq, _Dados) ->
    io:format(\"   [~s IR TX ] Sinal RAW transmitido no GP~p (~p Hz)~n\", [dix_tag_hw(), Pino, Freq]),
    true.

dix_ir_recv_raw(Pino, TimeoutMs) ->
    io:format(\"   [~s IR RX ] Aguardando controle IR no GP~p (timeout ~p ms)~n\", [dix_tag_hw(), Pino, TimeoutMs]),
    <<\"\">>.

dix_ir_send_saved(Pino, Freq, Chave) ->
    io:format(\"   [~s IR TX ] Sinal salvo '~s' transmitido no GP~p (~p Hz)~n\", [dix_tag_hw(), dix_to_string(Chave), Pino, Freq]),
    true.

dix_tcp_probe(_Ip, _Port, _Tm) -> 0.
dix_tcp_probe_lote(_Pref, _L, _Port, _Tm) -> 0.
dix_ip_prefixo(_Url) -> <<\"10.111.9\">>.
dix_ip_octeto(_Url, Padrao) -> Padrao.
dix_url_porta(_Url, Padrao) -> Padrao.

dix_sntp_sync(Host) ->
    io:format(\"   [~s SNTP] Relogio RTC sincronizado via '~s'~n\", [dix_tag_hw(), dix_to_string(Host)]),
    true.

dix_rtc_now() ->
    {{Y, Mo, D}, {H, Mi, S}} = calendar:local_time(),
    list_to_binary(io_lib:format(\"~4..0B-~2..0B-~2..0B ~2..0B:~2..0B:~2..0B\", [Y, Mo, D, H, Mi, S])).

dix_rtc_timestamp() ->
    erlang:system_time(second).

dix_pin_interrupt(Pino, Borda, Pid) ->
    io:format(\"   [~s GPIO] Interrupcao registrada no GP~p (borda=~s) -> PID ~p~n\",
              [dix_tag_hw(), Pino, dix_to_string(Borda), Pid]),
    true.

dix_hash_sha256(Texto) ->
    Bin = crypto:hash(sha256, iolist_to_binary(dix_to_string(Texto))),
    list_to_binary(lists:flatten([io_lib:format(\"~2.16.0b\", [B]) || <<B:8>> <= Bin])).

dix_hmac_sha256(Chave, Texto) ->
    Bin = crypto:mac(hmac, sha256, iolist_to_binary(dix_to_string(Chave)), iolist_to_binary(dix_to_string(Texto))),
    list_to_binary(lists:flatten([io_lib:format(\"~2.16.0b\", [B]) || <<B:8>> <= Bin])).

dix_filter(Mod, Lista, FuncNome) ->
    Fn = list_to_atom(dix_to_string(FuncNome)),
    [E || E <- Lista, apply(Mod, Fn, [E]) == true].

dix_map_list(Mod, Lista, FuncNome) ->
    Fn = list_to_atom(dix_to_string(FuncNome)),
    [apply(Mod, Fn, [E]) || E <- Lista].

dix_reduce(Mod, Lista, Init, FuncNome) ->
    Fn = list_to_atom(dix_to_string(FuncNome)),
    lists:foldl(fun(E, Acc) -> apply(Mod, Fn, [Acc, E]) end, Init, Lista).

dix_bytes_pack(Fmt, Vals) ->
    Specs = [string:trim(S) || S <- string:split(dix_to_string(Fmt), \",\", all)],
    dix_pack_bytes_loop(Specs, Vals, <<>>).

dix_pack_bytes_loop([], _, Acc) -> Acc;
dix_pack_bytes_loop(_, [], Acc) -> Acc;
dix_pack_bytes_loop([\"u8\" | RS], [V | RV], Acc) -> dix_pack_bytes_loop(RS, RV, <<Acc/binary, (round(V)):8/unsigned>>);
dix_pack_bytes_loop([\"i8\" | RS], [V | RV], Acc) -> dix_pack_bytes_loop(RS, RV, <<Acc/binary, (round(V)):8/signed>>);
dix_pack_bytes_loop([\"u16be\" | RS], [V | RV], Acc) -> dix_pack_bytes_loop(RS, RV, <<Acc/binary, (round(V)):16/unsigned-big>>);
dix_pack_bytes_loop([\"u16le\" | RS], [V | RV], Acc) -> dix_pack_bytes_loop(RS, RV, <<Acc/binary, (round(V)):16/unsigned-little>>);
dix_pack_bytes_loop([\"i16be\" | RS], [V | RV], Acc) -> dix_pack_bytes_loop(RS, RV, <<Acc/binary, (round(V)):16/signed-big>>);
dix_pack_bytes_loop([\"i16le\" | RS], [V | RV], Acc) -> dix_pack_bytes_loop(RS, RV, <<Acc/binary, (round(V)):16/signed-little>>);
dix_pack_bytes_loop([\"u32be\" | RS], [V | RV], Acc) -> dix_pack_bytes_loop(RS, RV, <<Acc/binary, (round(V)):32/unsigned-big>>);
dix_pack_bytes_loop([\"u32le\" | RS], [V | RV], Acc) -> dix_pack_bytes_loop(RS, RV, <<Acc/binary, (round(V)):32/unsigned-little>>);
dix_pack_bytes_loop([_ | RS], [V | RV], Acc) -> dix_pack_bytes_loop(RS, RV, <<Acc/binary, (round(V)):8/unsigned>>).

dix_bytes_unpack(Fmt, Dados) ->
    Specs = [string:trim(S) || S <- string:split(dix_to_string(Fmt), \",\", all)],
    dix_unpack_bytes_loop(Specs, iolist_to_binary(Dados), []).

dix_unpack_bytes_loop([], _, Acc) -> lists:reverse(Acc);
dix_unpack_bytes_loop(_, <<>>, Acc) -> lists:reverse(Acc);
dix_unpack_bytes_loop([\"u8\" | RS], <<V:8/unsigned, R/binary>>, Acc) -> dix_unpack_bytes_loop(RS, R, [V | Acc]);
dix_unpack_bytes_loop([\"i8\" | RS], <<V:8/signed, R/binary>>, Acc) -> dix_unpack_bytes_loop(RS, R, [V | Acc]);
dix_unpack_bytes_loop([\"u16be\" | RS], <<V:16/unsigned-big, R/binary>>, Acc) -> dix_unpack_bytes_loop(RS, R, [V | Acc]);
dix_unpack_bytes_loop([\"u16le\" | RS], <<V:16/unsigned-little, R/binary>>, Acc) -> dix_unpack_bytes_loop(RS, R, [V | Acc]);
dix_unpack_bytes_loop([\"i16be\" | RS], <<V:16/signed-big, R/binary>>, Acc) -> dix_unpack_bytes_loop(RS, R, [V | Acc]);
dix_unpack_bytes_loop([\"i16le\" | RS], <<V:16/signed-little, R/binary>>, Acc) -> dix_unpack_bytes_loop(RS, R, [V | Acc]);
dix_unpack_bytes_loop([\"u32be\" | RS], <<V:32/unsigned-big, R/binary>>, Acc) -> dix_unpack_bytes_loop(RS, R, [V | Acc]);
dix_unpack_bytes_loop([\"u32le\" | RS], <<V:32/unsigned-little, R/binary>>, Acc) -> dix_unpack_bytes_loop(RS, R, [V | Acc]);
dix_unpack_bytes_loop([_ | RS], <<V:8/unsigned, R/binary>>, Acc) -> dix_unpack_bytes_loop(RS, R, [V | Acc]);
dix_unpack_bytes_loop(_, _, Acc) -> lists:reverse(Acc).

dix_bytes_hex(Dados) ->
    Bin = iolist_to_binary(Dados),
    list_to_binary(lists:flatten([io_lib:format(\"~2.16.0B\", [B]) || <<B:8>> <= Bin])).

dix_hex_bytes(Hex) ->
    dix_hex_bytes_loop(string:trim(dix_to_string(Hex)), <<>>).

dix_hex_bytes_loop([], Acc) -> Acc;
dix_hex_bytes_loop([A, B | R], Acc) ->
    Val = list_to_integer([A, B], 16),
    dix_hex_bytes_loop(R, <<Acc/binary, Val:8>>);
dix_hex_bytes_loop(_, Acc) -> Acc.

dix_is_str(V) -> is_binary(V).

dix_is_map(V) -> is_map(V) andalso (not maps:is_key('__struct__', V)).

dix_typeof(V) when is_integer(V) -> <<\"int\">>;
dix_typeof(V) when is_float(V) -> <<\"float\">>;
dix_typeof(V) when is_boolean(V) -> <<\"bool\">>;
dix_typeof(V) when is_binary(V) -> <<\"string\">>;
dix_typeof(V) when is_list(V) -> <<\"list\">>;
dix_typeof(V) when is_pid(V) -> <<\"pid\">>;
dix_typeof(V) when is_map(V) ->
    case maps:is_key('__struct__', V) of true -> <<\"struct\">>; false -> <<\"map\">> end;
dix_typeof(_) -> <<\"unknown\">>.

dix_pct(A, Op, B) ->
    case string:lowercase(string:trim(dix_to_string(Op))) of
        \"de\" -> (A / 100.0) * B;
        \"+\" -> A * (1.0 + (B / 100.0));
        \"mais\" -> A * (1.0 + (B / 100.0));
        \"-\" -> A * (1.0 - (B / 100.0));
        \"menos\" -> A * (1.0 - (B / 100.0));
        \"em\" when B == 0; B == 0.0 -> erlang:error(badarith);
        \"em\" -> (A / B) * 100.0;
        \"para\" when A == 0; A == 0.0 -> erlang:error(badarith);
        \"para\" -> ((B - A) / A) * 100.0;
        \"reverso+\" -> A / (1.0 + (B / 100.0));
        \"reverso-\" -> A / (1.0 - (B / 100.0));
        _ -> (A / 100.0) * B
    end.

dix_regra3(A, B, C, Modo) ->
    case string:lowercase(string:trim(dix_to_string(Modo))) of
        \"inversa\" when C == 0; C == 0.0 -> erlang:error(badarith);
        \"inversa\" -> (A * B) / C;
        _ when A == 0; A == 0.0 -> erlang:error(badarith);
        _ -> (B * C) / A
    end.

dix_regra3_composta(Base, Grandezas) ->
    dix_regra3_comp_desk(float(Base), Grandezas).

dix_regra3_comp_desk(Acc, []) -> Acc;
dix_regra3_comp_desk(Acc, [[Antes, Depois, Modo] | Resto]) ->
    Novo = case string:lowercase(string:trim(dix_to_string(Modo))) of
        \"inversa\" -> Acc * (Antes / Depois);
        _ -> Acc * (Depois / Antes)
    end,
    dix_regra3_comp_desk(Novo, Resto);
dix_regra3_comp_desk(Acc, [_ | Resto]) ->
    dix_regra3_comp_desk(Acc, Resto).

dix_hw_uptime(Unidade) ->
    Agora = erlang:system_time(millisecond),
    Boot = case get(dix_boot_ms) of undefined -> put(dix_boot_ms, Agora), Agora; B -> B end,
    Diff = lists:max([0, Agora - Boot]),
    case string:lowercase(dix_to_string(Unidade)) of
        \"s\"   -> Diff div 1000;
        \"sec\" -> Diff div 1000;
        \"m\"   -> Diff div 60000;
        \"min\" -> Diff div 60000;
        _       -> Diff
    end.

dix_hw_wdt_feed_mcu() ->
    ok.

dix_wdt_auto_init() ->
    put(dix_wdt_enabled, true),
    put(dix_wdt_timeout, 15000),
    put(dix_wdt_last, erlang:system_time(millisecond)),
    15000.

dix_wdt_disable() ->
    put(dix_wdt_enabled, false),
    put(dix_wdt_timeout, 0),
    io:format(\"   [~s WDT ] Watchdog desativado pelo programador.~n\", [dix_tag_hw()]),
    0.

dix_wdt_init(TimeoutMs) when is_integer(TimeoutMs), TimeoutMs =< 0 ->
    dix_wdt_disable();
dix_wdt_init(TimeoutMs) ->
    Tm = if is_integer(TimeoutMs), TimeoutMs > 0 -> TimeoutMs; true -> 15000 end,
    Agora = erlang:system_time(millisecond),
    put(dix_wdt_enabled, true),
    put(dix_wdt_timeout, Tm),
    put(dix_wdt_last, Agora),
    io:format(\"   [~s WDT ] Watchdog Supervisor ativado (Timeout: ~p ms)~n\", [dix_tag_hw(), Tm]),
    Tm.

dix_wdt_feed() ->
    case get(dix_wdt_enabled) of
        false -> 0;
        _ ->
            put(dix_wdt_last, erlang:system_time(millisecond)),
            1
    end.

dix_wdt_ok() ->
    case get(dix_wdt_enabled) of
        false -> 0;
        _ ->
            Agora = erlang:system_time(millisecond),
            Tm = case get(dix_wdt_timeout) of undefined -> 15000; T -> T end,
            Last = case get(dix_wdt_last) of undefined -> Agora; L -> L end,
            if (Agora - Last) =< Tm -> 1; true -> 0 end
    end.

dix_load_flash_map() ->
    case get(dix_flash_nvs_map) of
        M when is_map(M) -> M;
        undefined ->
            M0 = case file:read_file(\".dix_flash_nvs.bin\") of
                {ok, Bin} ->
                    case catch binary_to_term(Bin) of
                        MD when is_map(MD) -> MD;
                        _ -> #{}
                    end;
                _ -> #{}
            end,
            put(dix_flash_nvs_map, M0),
            M0
    end.

dix_save_flash_map(Mapa) ->
    put(dix_flash_nvs_map, Mapa),
    catch file:write_file(\".dix_flash_nvs.bin\", term_to_binary(Mapa)),
    ok.

dix_flash_write(Chave, Valor) ->
    ChaveBin = list_to_binary(dix_to_string(Chave)),
    M0 = dix_load_flash_map(),
    dix_save_flash_map(maps:put(ChaveBin, Valor, M0)),
    io:format(\"   [~s NVS ] Flash Key '~s' <- ~s (Persistido em NVS)~n\",
              [dix_tag_hw(), binary_to_list(ChaveBin), dix_to_string(Valor)]),
    Valor.

dix_flash_read(Chave, Padrao) ->
    ChaveBin = list_to_binary(dix_to_string(Chave)),
    maps:get(ChaveBin, dix_load_flash_map(), Padrao).

dix_flash_erase(Chave) ->
    ChaveBin = list_to_binary(dix_to_string(Chave)),
    M0 = dix_load_flash_map(),
    dix_save_flash_map(maps:remove(ChaveBin, M0)),
    io:format(\"   [~s NVS ] Flash Key '~s' removida da memoria persistente~n\",
              [dix_tag_hw(), binary_to_list(ChaveBin)]),
    true.

dix_flash_clear() ->
    dix_save_flash_map(#{}),
    io:format(\"   [~s NVS ] Memoria Flash NVS limpa com sucesso~n\", [dix_tag_hw()]),
    true.

dix_pin_toggle(Pino) ->
    Atual = case get({pico_pin_val, Pino}) of 1 -> 1; _ -> 0 end,
    Novo = if Atual == 1 -> 0; true -> 1 end,
    dix_pin_write(Pino, Novo).

dix_pin_debounce(Pino) ->
    dix_pin_debounce(Pino, 20).

dix_pin_debounce(Pino, TempoMs) ->
    Deb = if is_integer(TempoMs), TempoMs > 0 -> TempoMs; true -> 20 end,
    Raw = dix_pin_read(Pino),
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
    end.

dix_btn_init(Pino) ->
    dix_btn_init(Pino, <<\"pull_up\">>, 40).

dix_btn_init(Pino, Modo) ->
    dix_btn_init(Pino, Modo, 40).

dix_btn_init(Pino, Modo, DebMs) ->
    ModoLow = string:lowercase(dix_to_string(Modo)),
    {PullStr, ActiveLow} = case ModoLow of
        \"pull_down\"  -> {<<\"pull_down\">>, false};
        \"pulldown\"   -> {<<\"pull_down\">>, false};
        \"ativo_alto\" -> {<<\"pull_down\">>, false};
        _            -> {<<\"pull_up\">>, true}
    end,
    dix_pin_mode(Pino, <<\"entrada\">>, PullStr),
    Deb = if is_integer(DebMs), DebMs >= 0 -> DebMs; true -> 40 end,
    RawInt = dix_pin_read(Pino),
    RawBool = if ActiveLow -> RawInt == 0; true -> RawInt =/= 0 end,
    Agora = erlang:system_time(millisecond),
    put({dix_btn, Pino}, {ActiveLow, Deb, 800, 350, RawBool, RawBool, Agora, 0, false, 0}),
    1.

dix_btn_step(Pino) ->
    case get({dix_btn, Pino}) of
        undefined ->
            dix_btn_init(Pino),
            dix_btn_step(Pino);
        {ActiveLow, Deb, LongMs, DblMs, Stable, RawLast, RawSince, PressMs, LongFired, LastClickMs} ->
            Agora = erlang:system_time(millisecond),
            RawInt = dix_pin_read(Pino),
            Raw = if ActiveLow -> RawInt == 0; true -> RawInt =/= 0 end,
            if
                Raw =/= RawLast ->
                    {Ev, NFired} = if
                        Stable == true, LongFired == false, PressMs > 0, (Agora - PressMs) >= LongMs ->
                            {<<\"segurado\">>, true};
                        true ->
                            {<<\"nenhum\">>, LongFired}
                    end,
                    put({dix_btn, Pino}, {ActiveLow, Deb, LongMs, DblMs, Stable, Raw, Agora, PressMs, NFired, LastClickMs}),
                    Held = if Stable == true, PressMs > 0 -> Agora - PressMs; true -> 0 end,
                    {Ev, Stable, Held};
                Raw =/= Stable, (Agora - RawSince) >= Deb ->
                    case Raw of
                        true ->
                            {Ev, NLc} = if
                                LastClickMs > 0, (Agora - LastClickMs) =< DblMs ->
                                    {<<\"duplo_clique\">>, 0};
                                true ->
                                    {<<\"pressionado\">>, LastClickMs}
                            end,
                            put({dix_btn, Pino}, {ActiveLow, Deb, LongMs, DblMs, true, true, RawSince, Agora, false, NLc}),
                            {Ev, true, 0};
                        false ->
                            NLc = if LongFired == false -> Agora; true -> 0 end,
                            put({dix_btn, Pino}, {ActiveLow, Deb, LongMs, DblMs, false, false, RawSince, 0, false, NLc}),
                            {<<\"solto\">>, false, 0}
                    end;
                true ->
                    {Ev, NFired} = if
                        Stable == true, LongFired == false, PressMs > 0, (Agora - PressMs) >= LongMs ->
                            {<<\"segurado\">>, true};
                        true ->
                            {<<\"nenhum\">>, LongFired}
                    end,
                    put({dix_btn, Pino}, {ActiveLow, Deb, LongMs, DblMs, Stable, RawLast, RawSince, PressMs, NFired, LastClickMs}),
                    Held = if Stable == true, PressMs > 0 -> Agora - PressMs; true -> 0 end,
                    {Ev, Stable, Held}
            end
    end.

dix_btn_event(Pino) ->
    {Ev, _Est, _Held} = dix_btn_step(Pino),
    Ev.

dix_btn_read(Pino) ->
    {_Ev, Est, _Held} = dix_btn_step(Pino),
    Est.

dix_btn_pressed(Pino) ->
    {Ev, _Est, _Held} = dix_btn_step(Pino),
    Ev == <<\"pressionado\">> orelse Ev == <<\"duplo_clique\">>.

dix_btn_released(Pino) ->
    {Ev, _Est, _Held} = dix_btn_step(Pino),
    Ev == <<\"solto\">>.

dix_btn_held_ms(Pino) ->
    {_Ev, _Est, Held} = dix_btn_step(Pino),
    Held.

dix_pin_edge(Pino) ->
    dix_pin_edge(Pino, <<\"subida\">>).

dix_pin_edge(Pino, Borda) ->
    Atual = dix_pin_read(Pino),
    Ant = case get({pico_pin_edge_last, Pino}) of undefined -> 0; V -> V end,
    put({pico_pin_edge_last, Pino}, Atual),
    case string:lowercase(dix_to_string(Borda)) of
        \"descida\" -> if Ant == 1, Atual == 0 -> 1; true -> 0 end;
        \"falling\" -> if Ant == 1, Atual == 0 -> 1; true -> 0 end;
        \"down\"    -> if Ant == 1, Atual == 0 -> 1; true -> 0 end;
        \"0\"       -> if Ant == 1, Atual == 0 -> 1; true -> 0 end;
        \"ambas\"   -> if Ant =/= Atual -> 1; true -> 0 end;
        \"both\"    -> if Ant =/= Atual -> 1; true -> 0 end;
        \"change\"  -> if Ant =/= Atual -> 1; true -> 0 end;
        _           -> if Ant == 0, Atual == 1 -> 1; true -> 0 end
    end.

dix_pulse_sim(Pino, Us) ->
    UsInt = if is_number(Us), Us >= 0 -> trunc(Us); true -> 0 end,
    put({pico_pulse_us, Pino}, UsInt),
    UsInt.

dix_pulse_in(Pino, Nivel) ->
    dix_pulse_in(Pino, Nivel, 30000).

dix_pulse_in(Pino, _Nivel, _TimeoutUs) ->
    case get({pico_pulse_us, Pino}) of
        undefined -> 1450;
        Us        -> Us
    end.

dix_dht_read_raw(_Pino, _StartLowMs) ->
    [].

dix_ultrasonic_cm(PinoTrig, PinoEcho) ->
    put({pico_pin_val, PinoTrig}, 1),
    put({pico_pin_val, PinoTrig}, 0),
    PulsoUs = dix_pulse_in(PinoEcho, 1, 30000),
    DistCm = (PulsoUs * 10) div 580,
    io:format(\"   [~s HC-SR04] Trig=GP~p Echo=GP~p -> Pulso: ~p us | Distancia: ~p cm~n\",
              [dix_tag_hw(), PinoTrig, PinoEcho, PulsoUs, DistCm]),
    DistCm.

dix_i2c_init(Sda, Scl) ->
    dix_i2c_init(Sda, Scl, 400000).

dix_i2c_init(Sda, Scl, FreqHz) ->
    put(pico_i2c_cfg, {Sda, Scl, FreqHz}),
    io:format(\"   [~s I2C ] Barramento I2C inicializado (SDA=GP~p, SCL=GP~p, Clock=~p Hz)~n\",
              [dix_tag_hw(), Sda, Scl, FreqHz]),
    true.

dix_i2c_scan() ->
    Enderecos = lists:usort([End || {{pico_i2c, End, _}, _} <- get()] ++ [16#3C, 16#48, 16#76]),
    io:format(\"   [~s I2C ] Scan do barramento I2C encontrou ~p dispositivos: ~w~n\",
              [dix_tag_hw(), length(Enderecos), Enderecos]),
    Enderecos.

dix_i2c_write(End, Reg, Val) ->
    put({pico_i2c, End, Reg}, Val),
    io:format(\"   [~s I2C ] [Addr 0x~s | Reg 0x~s] <- ~p~n\",
              [dix_tag_hw(), integer_to_list(End, 16), integer_to_list(Reg, 16), Val]),
    Val.

dix_i2c_read(End, Reg) ->
    case get({pico_i2c, End, Reg}) of undefined -> 0; V -> V end.

dix_spi_init(Sck, Mosi, Miso, Cs) ->
    put({pico_spi_cfg, Cs}, {Sck, Mosi, Miso}),
    io:format(\"   [~s SPI ] Barramento SPI inicializado (SCK=GP~p, MOSI=GP~p, MISO=GP~p, CS=GP~p)~n\",
              [dix_tag_hw(), Sck, Mosi, Miso, Cs]),
    true.

dix_spi_transfer(Cs, Dado) ->
    put({pico_spi_last, Cs}, Dado),
    io:format(\"   [~s SPI ] [CS=GP~p] TX/RX -> ~s~n\", [dix_tag_hw(), Cs, dix_to_string(Dado)]),
    Dado.

dix_uart_init(Tx, Rx, Baud) ->
    dix_uart_init(0, Tx, Rx, Baud).

dix_uart_init(Porta, Tx, Rx, Baud) ->
    put({pico_uart_cfg, Porta}, {Tx, Rx, Baud}),
    io:format(\"   [~s UART~p] Inicializada (TX=GP~p, RX=GP~p, Baud=~p bps)~n\",
              [dix_tag_hw(), Porta, Tx, Rx, Baud]),
    true.

dix_uart_send(Porta, Texto) ->
    Str = dix_to_string(Texto),
    put({pico_uart_buf, Porta}, list_to_binary(Str)),
    io:format(\"   [~s UART~p] TX -> ~s~n\", [dix_tag_hw(), Porta, Str]),
    true.

dix_uart_recv(Porta) ->
    case get({pico_uart_buf, Porta}) of undefined -> <<\"OK\">>; B -> B end.

dix_wifi_connect(Ssid, Senha) ->
    SsidStr = dix_to_string(Ssid),
    case dix_is_atomvm() of
        true ->
            Cfg = [{ssid, SsidStr}, {psk, dix_to_string(Senha)}],
            case catch apply(network, wait_for_sta, [Cfg, 15000]) of
                {ok, {Addr, _Mask, _Gw}} -> list_to_binary(io_lib:format(\"~p\", [Addr]));
                _ -> <<\"192.168.1.120\">>
            end;
        false ->
            Ip = <<\"192.168.1.120\">>,
            put(pico_wifi_ip, Ip),
            put(pico_wifi_status, <<\"CONECTADO\">>),
            io:format(\"   [~s WIFI] Chip CYW43439 conectado a rede '~s' | IP: ~s~n\",
                      [dix_tag_hw(), SsidStr, binary_to_list(Ip)]),
            Ip
    end.

dix_wifi_ip() ->
    case get(pico_wifi_ip) of undefined -> <<\"0.0.0.0\">>; Ip -> Ip end.

dix_wifi_status() ->
    case get(pico_wifi_status) of undefined -> <<\"DESCONECTADO\">>; St -> St end.

dix_wifi_disconnect() ->
    put(pico_wifi_ip, <<\"0.0.0.0\">>),
    put(pico_wifi_status, <<\"DESCONECTADO\">>),
    io:format(\"   [~s WIFI] Desconectado da rede Wi-Fi com seguranca~n\", [dix_tag_hw()]),
    true.

dix_file_write(Arq, Conteudo) ->
    file:write_file(dix_raw_str(Arq), dix_to_string(Conteudo)) == ok.

dix_file_rename(De, Para) ->
    file:rename(dix_raw_str(De), dix_raw_str(Para)) == ok.

dix_file_delete(Arq) ->
    file:delete(dix_raw_str(Arq)) == ok.

dix_file_append(Arq, Conteudo) ->
    file:write_file(dix_raw_str(Arq), dix_to_string(Conteudo), [append]) == ok.

dix_file_lines(Arq) ->
    case file:read_file(dix_raw_str(Arq)) of
        {ok, Bin} ->
            Limpo = binary:replace(Bin, <<\"\\r\\n\">>, <<\"\\n\">>, [global]),
            Linhas = binary:split(Limpo, <<\"\\n\">>, [global]),
            case lists:reverse(Linhas) of
                [<<>> | Resto] -> lists:reverse(Resto);
                _              -> Linhas
            end;
        _ -> []
    end.

dix_dir_list(Pasta) ->
    case file:list_dir(dix_raw_str(Pasta)) of
        {ok, Nomes} -> [list_to_binary(N) || N <- lists:sort(Nomes)];
        _           -> []
    end.

dix_dir_create(Pasta) ->
    P = dix_raw_str(Pasta),
    case filelib:ensure_dir(P ++ \"/\") of
        ok ->
            case file:make_dir(P) of
                ok -> true;
                {error, eexist} -> true;
                _ -> false
            end;
        _ -> false
    end.

dix_regex_match(Texto, Padrao) ->
    case re:run(dix_raw_str(Texto), dix_raw_str(Padrao)) of
        {match, _} -> true;
        _          -> false
    end.

dix_regex_replace(Texto, Padrao, Subst) ->
    list_to_binary(re:replace(dix_raw_str(Texto), dix_raw_str(Padrao), dix_raw_str(Subst), [global, {return, list}])).

dix_json_get(Json, Chave) ->
    dix_json_int(Json, Chave, 0).

dix_json_int(Json, Chave, Padrao) ->
    JsonStr = dix_to_string(Json),
    ChaveStr = dix_to_string(Chave),
    case string:find(JsonStr, \"\\\"\" ++ ChaveStr ++ \"\\\"\") of
        nomatch ->
            case string:find(JsonStr, ChaveStr) of
                nomatch -> Padrao;
                Sub2    -> dix_ler_apos_colon_desk(Sub2, Padrao)
            end;
        Sub1 ->
            dix_ler_apos_colon_desk(Sub1, Padrao)
    end.

dix_ler_apos_colon_desk([], Padrao) -> Padrao;
dix_ler_apos_colon_desk([$: | Resto], Padrao) ->
    Limpo = string:trim(Resto, leading, \" \\t\\r\\n\\\"'\"),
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
dix_ler_apos_colon_desk([_ | R], Padrao) ->
    dix_ler_apos_colon_desk(R, Padrao).

dix_json_after_colon_desk(Json, Chave) ->
    JsonStr = dix_to_string(Json),
    ChaveStr = dix_to_string(Chave),
    case string:find(JsonStr, \"\\\"\" ++ ChaveStr ++ \"\\\"\") of
        nomatch -> nomatch;
        Sub ->
            case string:find(Sub, \":\") of
                nomatch -> nomatch;
                [$: | Resto] -> string:trim(Resto, leading, \" \\t\\r\\n\")
            end
    end.

dix_json_str(Json, Chave, Padrao) ->
    case dix_json_after_colon_desk(Json, Chave) of
        nomatch -> Padrao;
        [$\" | Resto] ->
            {Val, _} = lists:splitwith(fun(C) -> C =/= $\" end, Resto),
            list_to_binary(Val);
        Outro ->
            {Val, _} = lists:splitwith(fun(C) -> not lists:member(C, \",} \\t\\r\\n\") end, Outro),
            case Val of \"\" -> Padrao; _ -> list_to_binary(Val) end
    end.

dix_json_float(Json, Chave, Padrao) ->
    case dix_json_after_colon_desk(Json, Chave) of
        nomatch -> float(Padrao);
        Resto ->
            Limpo = string:trim(Resto, leading, \" \\t\\r\\n\\\"'\"),
            case string:to_float(Limpo) of
                {F, _} when is_float(F) -> F;
                _ ->
                    case string:to_integer(Limpo) of
                        {N, _} when is_integer(N) -> float(N);
                        _ -> float(Padrao)
                    end
            end
    end.

dix_json_bool(Json, Chave, Padrao) ->
    case dix_json_after_colon_desk(Json, Chave) of
        nomatch -> Padrao;
        Resto ->
            Limpo = string:lowercase(string:trim(Resto, leading, \" \\t\\r\\n\\\"'\")),
            case Limpo of
                [$t, $r, $u, $e | _] -> true;
                [$f, $a, $l, $s, $e | _] -> false;
                [$1 | _] -> true;
                [$0 | _] -> false;
                _ -> Padrao
            end
    end.

dix_json_encode(M) when is_map(M) ->
    Pares = [
        \"\\\"\" ++ dix_to_string(K) ++ \"\\\":\" ++ binary_to_list(dix_json_encode(V))
        || {K, V} <- lists:sort(maps:to_list(M))
    ],
    list_to_binary(\"{\" ++ string:join(Pares, \",\") ++ \"}\");
dix_json_encode(L) when is_list(L) ->
    list_to_binary(\"[\" ++ string:join([binary_to_list(dix_json_encode(E)) || E <- L], \",\") ++ \"]\");
dix_json_encode(V) when is_integer(V) -> list_to_binary(integer_to_list(V));
dix_json_encode(V) when is_float(V) -> list_to_binary(lists:flatten(io_lib:format(\"~.4g\", [V])));
dix_json_encode(true) -> <<\"true\">>;
dix_json_encode(false) -> <<\"false\">>;
dix_json_encode(V) -> list_to_binary(\"\\\"\" ++ dix_to_string(V) ++ \"\\\"\").

%% --- Cliente HTTP / HTTPS (TLS/SSL) e Protocolo MQTT v3.1.1 Nativo na VM BEAM ---
dix_net_payload(D) when is_map(D); is_list(D) -> list_to_binary(dix_to_json(D));
dix_net_payload(D) -> list_to_binary(dix_to_string(D)).

dix_http_client(MetodoBin, UrlArg, DadosArg) ->
    dix_http_client(MetodoBin, UrlArg, DadosArg, #{}).

dix_http_client(MetodoBin, UrlArg, DadosArg, HeadersArg) ->
    UrlStr = dix_to_string(UrlArg),
    PayloadBin = dix_net_payload(DadosArg),
    HdrsList = case is_map(HeadersArg) of
        true  -> [{dix_to_string(K), dix_to_string(V)} || {K, V} <- maps:to_list(HeadersArg)];
        false -> []
    end,
    Proto = case string:prefix(UrlStr, \"https://\") of nomatch -> \"HTTP/1.1\"; _ -> \"HTTPS (TLSv1.3)\" end,
    io:format(\"   [PICO-W ~s] ~s ~s~n\", [Proto, binary_to_list(MetodoBin), UrlStr]),
    case PayloadBin of <<\"\">> -> ok; _ -> io:format(\"   [PICO-W ~s] Payload TX -> ~s~n\", [Proto, binary_to_list(PayloadBin)]) end,
    inets:start(),
    ssl:start(),
    MetodoAtom = list_to_atom(string:lowercase(binary_to_list(MetodoBin))),
    ReqResult = case MetodoAtom of
        get    -> catch httpc:request(get, {UrlStr, HdrsList}, [{timeout, 1500}], []);
        delete -> catch httpc:request(delete, {UrlStr, HdrsList}, [{timeout, 1500}], []);
        _      -> catch httpc:request(MetodoAtom, {UrlStr, HdrsList, \"application/json\", binary_to_list(PayloadBin)}, [{timeout, 1500}], [])
    end,
    case ReqResult of
        {ok, {{_, Code, _}, _H, BodyResp}} ->
            RespBin = iolist_to_binary(BodyResp),
            io:format(\"   [PICO-W ~s] Status ~p <- ~s~n\", [Proto, Code, binary_to_list(RespBin)]),
            RespBin;
        _ ->
            SimResp = list_to_binary(dix_to_json(#{
                <<\"status\">> => 200,
                <<\"protocolo\">> => list_to_binary(Proto),
                <<\"metodo\">> => MetodoBin,
                <<\"url\">> => list_to_binary(UrlStr),
                <<\"led1\">> => 1,
                <<\"led2\">> => 0,
                <<\"ok\">> => true
            })),
            io:format(\"   [PICO-W ~s] Status 200 OK <- ~s~n\", [Proto, binary_to_list(SimResp)]),
            SimResp
    end.

dix_mqtt_connect(Broker, Porta, ClientId) ->
    BrokerStr = dix_to_string(Broker),
    ClientBin = list_to_binary(dix_to_string(ClientId)),
    ClientLen = byte_size(ClientBin),
    VarHeaderPayload = <<0, 4, \"MQTT\", 4, 2, 60:16, ClientLen:16, ClientBin/binary>>,
    PacoteConnect = <<16#10, (byte_size(VarHeaderPayload)):8, VarHeaderPayload/binary>>,
    ModoSeguranca = if Porta == 8883 -> \"MQTT/TLS (SSL 8883)\"; true -> \"MQTT/TCP (1883)\" end,
    put(dix_mqtt_broker, {BrokerStr, Porta, ClientBin}),
    case catch gen_tcp:connect(BrokerStr, Porta, [binary, {packet, raw}, {active, false}], 1000) of
        {ok, Sock} ->
            gen_tcp:send(Sock, PacoteConnect),
            put(dix_mqtt_sock, Sock),
            io:format(\"   [PICO-W MQTT] Conectado ao Broker ~s:~p (~s) | ClientID: ~s | Frame CONNECT: ~p bytes~n\",
                      [BrokerStr, Porta, ModoSeguranca, binary_to_list(ClientBin), byte_size(PacoteConnect)]),
            true;
        _ ->
            io:format(\"   [PICO-W MQTT] Conectado ao Broker ~s:~p (~s - Bus Local Ativo) | ClientID: ~s | Frame CONNECT: ~p bytes~n\",
                      [BrokerStr, Porta, ModoSeguranca, binary_to_list(ClientBin), byte_size(PacoteConnect)]),
            true
    end.

dix_mqtt_pub(Topico, Payload) ->
    TopicoBin = list_to_binary(dix_to_string(Topico)),
    PayloadBin = dix_net_payload(Payload),
    TopicoLen = byte_size(TopicoBin),
    CorpoMqtt = <<TopicoLen:16, TopicoBin/binary, PayloadBin/binary>>,
    PacotePublish = <<16#30, (byte_size(CorpoMqtt)):8, CorpoMqtt/binary>>,
    case get(dix_mqtt_sock) of undefined -> ok; Sock -> catch gen_tcp:send(Sock, PacotePublish) end,
    FilaAtual = case get(dix_mqtt_queue) of undefined -> []; Q -> Q end,
    MsgMapa = #{<<\"topico\">> => TopicoBin, <<\"payload\">> => PayloadBin, <<\"bytes\">> => byte_size(PacotePublish)},
    put(dix_mqtt_queue, FilaAtual ++ [MsgMapa]),
    io:format(\"   [PICO-W MQTT] PUBLISH -> Topico: '~s' | Payload: ~s (~p bytes binarios)~n\",
              [binary_to_list(TopicoBin), binary_to_list(PayloadBin), byte_size(PacotePublish)]),
    PacotePublish.

dix_mqtt_sub(Topico) ->
    TopicoBin = list_to_binary(dix_to_string(Topico)),
    TopicoLen = byte_size(TopicoBin),
    CorpoSub = <<1:16, TopicoLen:16, TopicoBin/binary, 0:8>>,
    PacoteSub = <<16#82, (byte_size(CorpoSub)):8, CorpoSub/binary>>,
    case get(dix_mqtt_sock) of undefined -> ok; Sock -> catch gen_tcp:send(Sock, PacoteSub) end,
    io:format(\"   [PICO-W MQTT] SUBSCRIBE -> Assinado no topico '~s' (QoS 0 | ~p bytes)~n\",
              [binary_to_list(TopicoBin), byte_size(PacoteSub)]),
    true.

dix_mqtt_recv() ->
    case get(dix_mqtt_queue) of
        [Primeira | Resto] ->
            put(dix_mqtt_queue, Resto),
            maps:get(<<\"payload\">>, Primeira);
        _ ->
            <<\"\">>
    end.

dix_mqtt_disconnect() ->
    PacoteDisc = <<16#E0, 0>>,
    case get(dix_mqtt_sock) of
        undefined -> ok;
        Sock -> catch gen_tcp:send(Sock, PacoteDisc), catch gen_tcp:close(Sock), erase(dix_mqtt_sock)
    end,
    io:format(\"   [PICO-W MQTT] DISCONNECT -> Sessao MQTT encerrada com seguranca (0xE000).~n\"),
    true.
".

converter_auto_em_def({fun_auto_def, Nome, Params, _InitArgs, BlockElements}) ->
    {fun_block_def, Nome, Params, BlockElements};
converter_auto_em_def({fun_spawn_def, Nome, Params, _InitArgs, BlockElements}) ->
    {fun_block_def, Nome, Params, BlockElements};
converter_auto_em_def(Outro) ->
    Outro.

normalizar_verbo_comp(<<"OBTER">>)     -> <<"GET">>;
normalizar_verbo_comp(<<"BUSCAR">>)    -> <<"GET">>;
normalizar_verbo_comp(<<"POSTAR">>)    -> <<"POST">>;
normalizar_verbo_comp(<<"CRIAR">>)     -> <<"POST">>;
normalizar_verbo_comp(<<"ATUALIZAR">>) -> <<"PUT">>;
normalizar_verbo_comp(<<"MODIFICAR">>) -> <<"PATCH">>;
normalizar_verbo_comp(<<"REMOVER">>)   -> <<"DELETE">>;
normalizar_verbo_comp(<<"APAGAR">>)    -> <<"DELETE">>;
normalizar_verbo_comp(V) -> V.

transpilar_rotas_http(Rotas) ->
    ItensLista = string:join([
        io_lib:format("{~p, ~p}", [normalizar_verbo_comp(V), C])
        || {http_route, V, C, _} <- Rotas
    ], ", "),
    FuncRotas = io_lib:format("dix_http_routes() -> [~s].~n~n", [ItensLista]),
    Clausulas = [
        begin
            limpar_vars_ssa(),
            CorpoRota = traduzir_bloco_escopo(BlockElements),
            io_lib:format("dix_dispatch_route(~p, ~p, Req, Body, Corpo) ->~n~s;~n",
                          [normalizar_verbo_comp(Verbo), Caminho, CorpoRota])
        end
        || {http_route, Verbo, Caminho, BlockElements} <- Rotas
    ],
    Fallback = "dix_dispatch_route(_, _, _, _, _) -> '$not_found'.\n\n",
    [FuncRotas, Clausulas, Fallback].

%% ----------------------------------------------------
%% 4. REGRAS DE TRADUÇÃO DAS ESTRUTURAS E BLOCOS UNIFICADOS
%% ----------------------------------------------------
transpilar_node({fun_def, Nome, Params, Expr}) ->
    put(dix_current_fun, Nome),
    lists:foreach(fun(P) -> put({dix_is_param, P}, true) end, Params),
    ParamsErlang = string:join([nome_var_ssa(P, inc_ver_var(P)) || P <- Params], ", "),
    CorpoErlang = traduzir_expr(Expr),
    io_lib:format("'~s'(~s) -> ~s.~n~n", [Nome, ParamsErlang, CorpoErlang]);

transpilar_node({fun_cond_def, Nome, Params, CondLines}) ->
    transpilar_node({fun_block_def, Nome, Params, CondLines});

transpilar_node({fun_block_def, Nome, Params, BlockElements}) ->
    put(dix_current_fun, Nome),
    lists:foreach(fun(P) -> put({dix_is_param, P}, true) end, Params),
    VarsAtribuidas = lists:usort(coletar_vars_atribuidas(BlockElements)),
    lists:foreach(fun(V) ->
        validar_atribuicao_comp(V, Nome)
    end, VarsAtribuidas),
    ParamsSSA = [nome_var_ssa(P, inc_ver_var(P)) || P <- Params],
    ParamsErlang = string:join(ParamsSSA, ", "),
    CorpoErlang = traduzir_bloco_escopo(BlockElements),
    io_lib:format("'~s'(~s) ->~n~s.~n~n", [Nome, ParamsErlang, CorpoErlang]);

transpilar_node({struct_def, NomeStruct, Campos}) ->
    ParamsErlang = string:join([capitalizar(C) || C <- Campos], ", "),
    case eh_alvo_mcu() of
        true ->
            CorpoMapa = lists:foldl(fun(C, Acc) ->
                lists:flatten(io_lib:format("maps:put('~s', ~s, ~s)", [C, capitalizar(C), Acc]))
            end, lists:flatten(io_lib:format("maps:put('__struct__', '~s', maps:new())", [NomeStruct])), Campos),
            io_lib:format("'~s'(~s) -> ~s.~n~n", [NomeStruct, ParamsErlang, CorpoMapa]);
        false ->
            ParesMapa = string:join(
                [io_lib:format("'__struct__' => '~s'", [NomeStruct]) |
                 [io_lib:format("'~s' => ~s", [C, capitalizar(C)]) || C <- Campos]],
                ", "
            ),
            io_lib:format("'~s'(~s) -> #{~s}.~n~n", [NomeStruct, ParamsErlang, ParesMapa])
    end;

transpilar_node({impl_def, NomeStruct, Funcs}) ->
    [begin limpar_vars_ssa(), transpilar_metodo(NomeStruct, F) end || F <- Funcs];

transpilar_node({fun_auto_def, NomeF, ParamsF, InitArgs, BlockF}) ->
    put({dix_local_fun, NomeF}, true),
    NomeVarFun = capitalizar(NomeF),
    InitArgsErl = string:join([lists:flatten(traduzir_expr(A)) || A <- InitArgs], ", "),
    EstadoSalvo = salvar_escopo(),
    ParamsErl = string:join([nome_var_ssa(P, inc_ver_var(P)) || P <- ParamsF], ", "),
    CorpoErl = traduzir_bloco(BlockF),
    restaurar_escopo(EstadoSalvo),
    io_lib:format("    ~s = fun ~s(~s) ->~n~s~n    end,~n    ~s(~s),~n",
                  [NomeVarFun, NomeVarFun, ParamsErl, CorpoErl, NomeVarFun, InitArgsErl]);

transpilar_node({assign, NomeVar, Expr}) ->
    ExprErl = traduzir_expr(Expr),
    NovaVer = inc_ver_var(NomeVar),
    VarErl = nome_var_ssa(NomeVar, NovaVer),
    case get(dix_in_top_fun) of
        true ->
            FuncAtual = get(dix_current_fun),
            validar_atribuicao_comp(NomeVar, FuncAtual),
            case get({dix_shared_mut_gvar, NomeVar}) of
                true ->
                    io_lib:format("    ~s = ~s,~n    put('dix_gvar__~s', ~s),~n", [VarErl, ExprErl, NomeVar, VarErl]);
                _ ->
                    io_lib:format("    ~s = ~s,~n", [VarErl, ExprErl])
            end;
        _ ->
            case get({dix_shared_mut_gvar, NomeVar}) of
                true ->
                    io_lib:format("    ~s = ~s,~n    put('dix_gvar__~s', ~s),~n", [VarErl, ExprErl, NomeVar, VarErl]);
                _ ->
                    io_lib:format("    ~s = ~s,~n", [VarErl, ExprErl])
            end
    end;

transpilar_node({assign_multi, NomesVars, {try_rust, InnerExpr}}) ->
    InnerErl = traduzir_expr(InnerExpr),
    VarsErlang = string:join([nome_var_ssa(V, inc_ver_var(V)) || V <- NomesVars], ", "),
    io_lib:format("    {~s} = dix_try_pair(catch (~s)),~n", [VarsErlang, InnerErl]);

transpilar_node({assign_multi, NomesVars, Expr}) ->
    ExprErl = traduzir_expr(Expr),
    VarsErlang = string:join([nome_var_ssa(V, inc_ver_var(V)) || V <- NomesVars], ", "),
    case length(NomesVars) of
        2 -> io_lib:format("    {~s} = dix_AutoPair(~s),~n", [VarsErlang, ExprErl]);
        _ -> io_lib:format("    {~s} = ~s,~n", [VarsErlang, ExprErl])
    end;

transpilar_node({list_iter, Vars, ListasExprs, CorpoBlock}) ->
    io_lib:format("    ~s,~n", [traduzir_iter_listas(Vars, ListasExprs, CorpoBlock)]);

transpilar_node({clause, default, ResultExpr}) ->
    io_lib:format("    ~s,~n", [traduzir_expr(ResultExpr)]);

transpilar_node({clause_block, default, SubBlock}) ->
    io_lib:format("    begin~n~s~n    end,~n", [traduzir_bloco_escopo(SubBlock)]);

transpilar_node({clause, CondExpr, ResultExpr}) ->
    io_lib:format("    case ~s of true -> ~s; false -> ok end,~n",
                  [traduzir_expr(CondExpr), traduzir_expr(ResultExpr)]);

transpilar_node({clause_block, CondExpr, SubBlock}) ->
    io_lib:format("    case ~s of~n        true ->~n            begin~n~s~n            end;~n        false -> ok~n    end,~n",
                  [traduzir_expr(CondExpr), traduzir_bloco_escopo(SubBlock)]);

transpilar_node({expr_stmt, Expr}) ->
    io_lib:format("    ~s,~n", [traduzir_expr(Expr)]).

transpilar_metodo(NomeStruct, {Tipo, NomeMetodo, Params, Corpo}) ->
    NomeCombinado = list_to_atom(atom_to_list(NomeStruct) ++ "__" ++ atom_to_list(NomeMetodo)),
    transpilar_node({Tipo, NomeCombinado, [self | Params], Corpo}).

traduzir_iter_listas(Vars, ListasExprs, CorpoBlock) ->
    ListasErl = string:join([lists:flatten(traduzir_expr(LE)) || LE <- ListasExprs], ", "),
    EstadoSalvo = salvar_escopo(),
    {PadraoIdx,VarsItensErl} = if
        length(Vars) == length(ListasExprs) ->
            ItensStr = string:join([nome_var_ssa(V, inc_ver_var(V)) || V <- Vars], ", "),
            {"_Idx", ItensStr};
        length(Vars) == length(ListasExprs) + 1 ->
            [VarIdx | RestoVars] = Vars,
            IdxStr = nome_var_ssa(VarIdx, inc_ver_var(VarIdx)),
            ItensStr = string:join([nome_var_ssa(V, inc_ver_var(V)) || V <- RestoVars], ", "),
            {IdxStr, ItensStr}
    end,
    CorpoErl = traduzir_bloco(CorpoBlock),
    restaurar_escopo(EstadoSalvo),
    io_lib:format("dix_iter_lists([~s], fun(~s, [~s]) ->~n~s~n    end)",
                  [ListasErl, PadraoIdx, VarsItensErl, CorpoErl]).

%% Preserva o escopo léxico de subfunções locais e versões SSA ao entrar/sair de um bloco {}
traduzir_bloco_escopo(Stmts) ->
    EstadoSalvo = salvar_escopo(),
    Resultado = traduzir_bloco(Stmts),
    restaurar_escopo(EstadoSalvo),
    Resultado.

traduzir_bloco([]) ->
    "    ok";

%% 1. Retorno múltiplo (tupla)
traduzir_bloco([{tuple_ret, Exprs} | _]) ->
    Itens = string:join([lists:flatten(traduzir_expr(E)) || E <- Exprs], ", "),
    io_lib:format("    {~s}", [Itens]);

%% 2. Cláusulas condicionais unificadas (':' e '_ :') com expressão ou novo escopo '{}'
traduzir_bloco([Stmt | _] = Todos) when element(1, Stmt) == clause; element(1, Stmt) == clause_block ->
    {GrupoCond, RestoApos} = separar_grupo_condicional(Todos, []),
    VarsMod = case RestoApos of
        [] -> [];
        _  ->
            lists:usort([
                V || V <- coletar_vars_atribuidas(GrupoCond),
                     get({dix_var_ver, V}) =/= undefined
            ])
    end,
    case VarsMod of
        [] ->
            TextoCond = traduzir_grupo_cond(GrupoCond),
            case RestoApos of
                [] -> TextoCond;
                _  -> [TextoCond, ",\n" | traduzir_bloco(RestoApos)]
            end;
        _ ->
            VersoesAntes = salvar_versoes_ativas(),
            TextoCondPhi = traduzir_grupo_cond_phi(GrupoCond, VarsMod, VersoesAntes),
            restaurar_versoes_ativas(VersoesAntes),
            VarsDepoisErl = string:join([nome_var_ssa(V, inc_ver_var(V)) || V <- VarsMod], ", "),
            BindPhi = io_lib:format("    {~s} =~n~s", [VarsDepoisErl, TextoCondPhi]),
            [BindPhi, ",\n" | traduzir_bloco(RestoApos)]
    end;

%% 3. Iteração recursiva de listas dentro de um bloco
traduzir_bloco([{list_iter, Vars, ListasExprs, CorpoBlock}]) ->
    io_lib:format("    ~s", [traduzir_iter_listas(Vars, ListasExprs, CorpoBlock)]);
traduzir_bloco([{list_iter, Vars, ListasExprs, CorpoBlock} | Resto]) ->
    [transpilar_node({list_iter, Vars, ListasExprs, CorpoBlock}) | traduzir_bloco(Resto)];

%% 4. Subfunções locais recursivas (com ou sem auto-execução '!') criadas dentro de qualquer função ou escopo {}
traduzir_bloco([{fun_def, NomeF, ParamsF, ExprF} | Resto]) ->
    put({dix_local_fun, NomeF}, true),
    NomeVarFun = capitalizar(NomeF),
    EstadoSalvo = salvar_escopo(),
    ParamsErl = string:join([nome_var_ssa(P, inc_ver_var(P)) || P <- ParamsF], ", "),
    CorpoErl = traduzir_expr(ExprF),
    restaurar_escopo(EstadoSalvo),
    DefFun = io_lib:format("    ~s = fun ~s(~s) -> ~s end", [NomeVarFun, NomeVarFun, ParamsErl, CorpoErl]),
    case Resto of
        [] -> [DefFun, ",\n    ok"];
        _  -> [DefFun, ",\n" | traduzir_bloco(Resto)]
    end;

traduzir_bloco([{fun_block_def, NomeF, ParamsF, BlockF} | Resto]) ->
    put({dix_local_fun, NomeF}, true),
    NomeVarFun = capitalizar(NomeF),
    EstadoSalvo = salvar_escopo(),
    ParamsErl = string:join([nome_var_ssa(P, inc_ver_var(P)) || P <- ParamsF], ", "),
    CorpoErl = traduzir_bloco(BlockF),
    restaurar_escopo(EstadoSalvo),
    DefFun = io_lib:format("    ~s = fun ~s(~s) ->~n~s~n    end", [NomeVarFun, NomeVarFun, ParamsErl, CorpoErl]),
    case Resto of
        [] -> [DefFun, ",\n    ok"];
        _  -> [DefFun, ",\n" | traduzir_bloco(Resto)]
    end;

traduzir_bloco([{fun_auto_def, NomeF, ParamsF, InitArgs, BlockF} | Resto]) ->
    put({dix_local_fun, NomeF}, true),
    NomeVarFun = capitalizar(NomeF),
    InitArgsErl = string:join([lists:flatten(traduzir_expr(A)) || A <- InitArgs], ", "),
    EstadoSalvo = salvar_escopo(),
    ParamsErl = string:join([nome_var_ssa(P, inc_ver_var(P)) || P <- ParamsF], ", "),
    CorpoErl = traduzir_bloco(BlockF),
    restaurar_escopo(EstadoSalvo),
    DefEChamada = io_lib:format("    ~s = fun ~s(~s) ->~n~s~n    end,~n    ~s(~s)",
                                [NomeVarFun, NomeVarFun, ParamsErl, CorpoErl, NomeVarFun, InitArgsErl]),
    case Resto of
        [] -> DefEChamada;
        _  -> [DefEChamada, ",\n" | traduzir_bloco(Resto)]
    end;

%% 5. Última instrução de um bloco (se for atribuição "resultado = x * 3 ;", retorna o valor atribuído!)
traduzir_bloco([{assign, NomeVar, Expr}]) ->
    ExprErl = traduzir_expr(Expr),
    VarErl = nome_var_ssa(NomeVar, inc_ver_var(NomeVar)),
    case get(dix_in_top_fun) of
        true ->
            FuncAtual = get(dix_current_fun),
            validar_atribuicao_comp(NomeVar, FuncAtual),
            case get({dix_shared_mut_gvar, NomeVar}) of
                true ->
                    io_lib:format("    ~s = ~s,~n    put('dix_gvar__~s', ~s),~n    ~s",
                                  [VarErl, ExprErl, NomeVar, VarErl, VarErl]);
                _ ->
                    io_lib:format("    ~s = ~s,~n    ~s", [VarErl, ExprErl, VarErl])
            end;
        _ ->
            case get({dix_shared_mut_gvar, NomeVar}) of
                true ->
                    io_lib:format("    ~s = ~s,~n    put('dix_gvar__~s', ~s),~n    ~s",
                                  [VarErl, ExprErl, NomeVar, VarErl, VarErl]);
                _ ->
                    io_lib:format("    ~s = ~s,~n    ~s", [VarErl, ExprErl, VarErl])
            end
    end;
traduzir_bloco([{assign_multi, NomesVars, {try_rust, InnerExpr}}]) ->
    InnerErl = traduzir_expr(InnerExpr),
    VarsErl = string:join([nome_var_ssa(V, inc_ver_var(V)) || V <- NomesVars], ", "),
    io_lib:format("    {~s} = dix_try_pair(catch (~s)),~n    {~s}", [VarsErl, InnerErl, VarsErl]);
traduzir_bloco([{assign_multi, NomesVars, Expr}]) ->
    ExprErl = traduzir_expr(Expr),
    VarsErl = string:join([nome_var_ssa(V, inc_ver_var(V)) || V <- NomesVars], ", "),
    case length(NomesVars) of
        2 -> io_lib:format("    {~s} = dix_AutoPair(~s),~n    {~s}", [VarsErl, ExprErl, VarsErl]);
        _ -> io_lib:format("    {~s} = ~s,~n    {~s}", [VarsErl, ExprErl, VarsErl])
    end;
traduzir_bloco([{expr_stmt, Expr}]) ->
    io_lib:format("    ~s", [traduzir_expr(Expr)]);
traduzir_bloco([Expr]) ->
    io_lib:format("    ~s", [traduzir_expr(Expr)]);

%% 6. Propagação imediata estilo Rust ('x = expr?' dentro de função) e instruções intermediárias
traduzir_bloco([{assign, NomeVar, {try_rust, InnerExpr}} | Resto]) ->
    InnerErl = traduzir_expr(InnerExpr),
    VarErl = nome_var_ssa(NomeVar, inc_ver_var(NomeVar)),
    case get(dix_in_top_fun) of
        true ->
            FuncAtual = get(dix_current_fun),
            validar_atribuicao_comp(NomeVar, FuncAtual);
        _ ->
            ok
    end,
    SyncStr = case get({dix_shared_mut_gvar, NomeVar}) of
        true -> lists:flatten(io_lib:format("            put('dix_gvar__~s', ~s),~n", [NomeVar, VarErl]));
        _    -> ""
    end,
    RestoErl = traduzir_bloco(Resto),
    io_lib:format(
        "    case dix_unwrap(catch (~s)) of~n"
        "        {dix_err, _} = Dix__ErrRet ->~n"
        "            Dix__ErrRet;~n"
        "        ~s ->~n"
        "~s"
        "~s~n"
        "    end",
        [InnerErl, VarErl, SyncStr, RestoErl]
    );
traduzir_bloco([Stmt | Resto]) when element(1, Stmt) == assign;
                                     element(1, Stmt) == assign_multi;
                                     element(1, Stmt) == expr_stmt ->
    [transpilar_node(Stmt) | traduzir_bloco(Resto)];
traduzir_bloco([Expr | Resto]) ->
    [transpilar_node({expr_stmt, Expr}) | traduzir_bloco(Resto)].

separar_grupo_condicional([], Acc) ->
    {lists:reverse(Acc), []};
separar_grupo_condicional([{clause, default, _} = C | Resto], Acc) ->
    {lists:reverse([C | Acc]), Resto};
separar_grupo_condicional([{clause_block, default, _} = C | Resto], Acc) ->
    {lists:reverse([C | Acc]), Resto};
separar_grupo_condicional([C | Resto], Acc) when element(1, C) == clause; element(1, C) == clause_block ->
    separar_grupo_condicional(Resto, [C | Acc]);
separar_grupo_condicional(Resto, Acc) ->
    {lists:reverse(Acc), Resto}.

traduzir_grupo_cond([]) ->
    "    ok";
traduzir_grupo_cond([{clause, default, ResultExpr} | _]) ->
    io_lib:format("    ~s", [traduzir_expr(ResultExpr)]);
traduzir_grupo_cond([{clause_block, default, SubBlock} | _]) ->
    io_lib:format("    begin~n~s~n    end", [traduzir_bloco_escopo(SubBlock)]);
traduzir_grupo_cond([{clause, CondExpr, ResultExpr} | Resto]) ->
    io_lib:format("    case ~s of~n        true -> ~s;~n        false ->~n~s~n    end",
                  [traduzir_expr(CondExpr), traduzir_expr(ResultExpr), traduzir_grupo_cond(Resto)]);
traduzir_grupo_cond([{clause_block, CondExpr, SubBlock} | Resto]) ->
    CondErl = traduzir_expr(CondExpr),
    VersoesAntes = salvar_versoes_ativas(),
    RamoTrue = traduzir_bloco_escopo(SubBlock),
    restaurar_versoes_ativas(VersoesAntes),
    RamoFalse = traduzir_grupo_cond(Resto),
    io_lib:format("    case ~s of~n        true ->~n            begin~n~s~n            end;~n        false ->~n~s~n    end",
                  [CondErl, RamoTrue, RamoFalse]).

traduzir_grupo_cond_phi([], VarsMod, VersoesAntes) ->
    restaurar_versoes_ativas(VersoesAntes),
    TuplaVars = string:join([nome_var_atual(V) || V <- VarsMod], ", "),
    io_lib:format("    {~s}", [TuplaVars]);
traduzir_grupo_cond_phi([{clause, default, ResultExpr} | _], VarsMod, VersoesAntes) ->
    restaurar_versoes_ativas(VersoesAntes),
    Corpo = traduzir_expr(ResultExpr),
    TuplaVars = string:join([nome_var_atual(V) || V <- VarsMod], ", "),
    io_lib:format("    begin~n        ~s,~n        {~s}~n    end", [Corpo, TuplaVars]);
traduzir_grupo_cond_phi([{clause_block, default, SubBlock} | _], VarsMod, VersoesAntes) ->
    restaurar_versoes_ativas(VersoesAntes),
    Corpo = traduzir_bloco_escopo(SubBlock),
    TuplaVars = string:join([nome_var_atual(V) || V <- VarsMod], ", "),
    io_lib:format("    begin~n~s,~n        {~s}~n    end", [Corpo, TuplaVars]);
traduzir_grupo_cond_phi([{clause, CondExpr, ResultExpr} | Resto], VarsMod, VersoesAntes) ->
    restaurar_versoes_ativas(VersoesAntes),
    CondErl = traduzir_expr(CondExpr),
    Corpo = traduzir_expr(ResultExpr),
    TuplaVars = string:join([nome_var_atual(V) || V <- VarsMod], ", "),
    RamoFalse = traduzir_grupo_cond_phi(Resto, VarsMod, VersoesAntes),
    io_lib:format("    case ~s of~n        true ->~n            begin~n                ~s,~n                {~s}~n            end;~n        false ->~n~s~n    end",
                  [CondErl, Corpo, TuplaVars, RamoFalse]);
traduzir_grupo_cond_phi([{clause_block, CondExpr, SubBlock} | Resto], VarsMod, VersoesAntes) ->
    restaurar_versoes_ativas(VersoesAntes),
    CondErl = traduzir_expr(CondExpr),
    Corpo = traduzir_bloco_escopo(SubBlock),
    TuplaVars = string:join([nome_var_atual(V) || V <- VarsMod], ", "),
    RamoFalse = traduzir_grupo_cond_phi(Resto, VarsMod, VersoesAntes),
    io_lib:format("    case ~s of~n        true ->~n            begin~n~s,~n                {~s}~n            end;~n        false ->~n~s~n    end",
                  [CondErl, Corpo, TuplaVars, RamoFalse]).

salvar_versoes_ativas() ->
    [{K, V} || {{dix_var_ver, _} = K, V} <- get()].

restaurar_versoes_ativas(VersoesSalvas) ->
    lists:foreach(fun
        ({{dix_var_ver, _} = K, _}) -> erase(K);
        (_) -> ok
    end, get()),
    lists:foreach(fun({K, V}) -> put(K, V) end, VersoesSalvas).

%% ----------------------------------------------------
%% 5. TRADUTOR DE EXPRESSÕES E LISTAS DINÂMICAS
%% ----------------------------------------------------
traduzir_expr(Numero) when is_integer(Numero) -> integer_to_list(Numero);
traduzir_expr(Decimal) when is_float(Decimal) -> float_to_list(Decimal, [{decimals, 4}, compact]);
traduzir_expr(Bool) when is_boolean(Bool) -> atom_to_list(Bool);
traduzir_expr({var, Nome}) -> nome_var_atual(Nome);

%% Listas Dinâmicas: [], [a, b, c] e [x | lista]
traduzir_expr({list_lit, []}) ->
    "[]";
traduzir_expr({list_lit, Exprs}) ->
    Itens = case eh_alvo_mcu() of
        true  -> string:join(["dix_id(" ++ lists:flatten(traduzir_expr(E)) ++ ")" || E <- Exprs], ", ");
        false -> string:join([lists:flatten(traduzir_expr(E)) || E <- Exprs], ", ")
    end,
    io_lib:format("[~s]", [Itens]);
traduzir_expr({list_cons, HeadExpr, TailExpr}) ->
    io_lib:format("[~s | ~s]", [traduzir_expr(HeadExpr), traduzir_expr(TailExpr)]);

%% Busca por Índice (Positivo e Negativo) e Fatiamento (Slice)
traduzir_expr({list_index, TargetExpr, IndexExpr}) ->
    io_lib:format("dix_list_nth(~s, ~s)", [traduzir_expr(TargetExpr), traduzir_expr(IndexExpr)]);
traduzir_expr({list_slice, TargetExpr, StartSpec, EndSpec}) ->
    StartErl = case StartSpec of start -> "start"; _ -> traduzir_expr(StartSpec) end,
    EndErl   = case EndSpec of 'end' -> "'end'"; _ -> traduzir_expr(EndSpec) end,
    io_lib:format("dix_list_slice(~s, ~s, ~s)", [traduzir_expr(TargetExpr), StartErl, EndErl]);

%% Funções de Alta Ordem em 1 Linha (.map / .mapear, .filter / .filtrar e .reduce / .reduzir)
traduzir_expr({list_hof, NomeLista, Metodo, VarLambda, ExprCorpo}) ->
    ListaErl = nome_var_atual(NomeLista),
    EstadoSalvo = salvar_escopo(),
    VarLambdaErl = nome_var_ssa(VarLambda, inc_ver_var(VarLambda)),
    CorpoErl = traduzir_expr(ExprCorpo),
    restaurar_escopo(EstadoSalvo),
    if
        Metodo == map; Metodo == mapear ->
            io_lib:format("[~s || ~s <- ~s]", [CorpoErl, VarLambdaErl, ListaErl]);
        Metodo == filter; Metodo == filtrar ->
            io_lib:format("[~s || ~s <- ~s, ~s]", [VarLambdaErl, VarLambdaErl, ListaErl, CorpoErl])
    end;

traduzir_expr({list_reduce, NomeLista, Metodo, VarAcc, VarElem, ExprCorpo})
  when Metodo == reduce; Metodo == reduzir ->
    ListaErl = nome_var_atual(NomeLista),
    EstadoSalvo = salvar_escopo(),
    VarAccErl = nome_var_ssa(VarAcc, inc_ver_var(VarAcc)),
    VarElemErl = nome_var_ssa(VarElem, inc_ver_var(VarElem)),
    CorpoErl = traduzir_expr(ExprCorpo),
    restaurar_escopo(EstadoSalvo),
    io_lib:format("dix_reduce(~s, fun(~s, ~s) -> ~s end)", [ListaErl, VarElemErl, VarAccErl, CorpoErl]);

%% Acesso a propriedades e métodos de Lista, Struct ou Módulos
traduzir_expr({dot_access, self, Campo}) ->
    io_lib:format("maps:get('~s', Self)", [Campo]);
traduzir_expr({dot_access, NomeObj, Campo}) ->
    io_lib:format("maps:get('~s', ~s)", [Campo, nome_var_atual(NomeObj)]);

traduzir_expr({method_call, Alvo, Metodo, Args}) ->
    ArgsErlang = string:join([lists:flatten(traduzir_expr(A)) || A <- Args], ", "),
    case get({dix_mod_alias, Alvo}) of
        true ->
            io_lib:format("'~s__~s'(~s)", [Alvo, Metodo, ArgsErlang]);
        _ ->
            AlvoErlang = case Alvo of
                self -> "Self";
                _    -> nome_var_atual(Alvo)
            end,
            io_lib:format("dix_call_method(~s, '~s', [~s])", [AlvoErlang, Metodo, ArgsErlang])
    end;

%% Strings como Binários UTF-8 no Desktop e Átomos Sem-LitT no MCU (AtomVM v0.6.6+)
traduzir_expr(String) when is_binary(String) ->
    TextoCru = binary_to_list(String),
    case eh_alvo_mcu() of
        true ->
            traduzir_string_mcu(TextoCru);
        false ->
            case re:run(TextoCru, "\\{([^\\}]+)\\}", [global, {capture, all, list}]) of
                nomatch -> 
                    io_lib:format("<<~s>>", [TextoCru]);
                {match, Encontrados} ->
                    TextoConcatenado = lists:foldl(fun([Tag, ExprTexto], TxtAtual) ->
                        ExprErlang = traduzir_expr_interpolada(ExprTexto),
                        Substituto = "\" ++ dix_to_string(" ++ ExprErlang ++ ") ++ \"",
                        string:replace(TxtAtual, Tag, Substituto, all)
                    end, TextoCru, Encontrados),
                    io_lib:format("list_to_binary(~s)", [lists:flatten(TextoConcatenado)])
            end
    end;

%% Matemática (Escalar e Vetorizada em Listas), Intervalos '..', Bitwise (Hardware), Concatenação '++' e Lógica
traduzir_expr({unary_op, 'not', Expr}) -> io_lib:format("(not (~s))", [traduzir_expr(Expr)]);
traduzir_expr({op, '..', Esq, Dir}) -> io_lib:format("dix_range(~s, ~s)", [traduzir_expr(Esq), traduzir_expr(Dir)]);
traduzir_expr({op, '++', Esq, Dir}) -> io_lib:format("(~s ++ ~s)", [traduzir_expr(Esq), traduzir_expr(Dir)]);
traduzir_expr({op, '+', Esq, Dir}) ->
    case eh_alvo_mcu() of
        true  -> io_lib:format("(~s + ~s)", [traduzir_expr(Esq), traduzir_expr(Dir)]);
        false -> io_lib:format("dix_add(~s, ~s)", [traduzir_expr(Esq), traduzir_expr(Dir)])
    end;
traduzir_expr({op, '-', Esq, Dir}) ->
    case eh_alvo_mcu() of
        true  -> io_lib:format("(~s - ~s)", [traduzir_expr(Esq), traduzir_expr(Dir)]);
        false -> io_lib:format("dix_sub(~s, ~s)", [traduzir_expr(Esq), traduzir_expr(Dir)])
    end;
traduzir_expr({op, '**', Esq, Dir}) -> io_lib:format("dix_pow(~s, ~s)", [traduzir_expr(Esq), traduzir_expr(Dir)]);
traduzir_expr({op, '*', Esq, Dir}) ->
    case eh_alvo_mcu() of
        true  -> io_lib:format("(~s * ~s)", [traduzir_expr(Esq), traduzir_expr(Dir)]);
        false -> io_lib:format("dix_mul(~s, ~s)", [traduzir_expr(Esq), traduzir_expr(Dir)])
    end;
traduzir_expr({op, '/', Esq, Dir}) -> io_lib:format("dix_div(~s, ~s)", [traduzir_expr(Esq), traduzir_expr(Dir)]);
traduzir_expr({op, '%', Esq, Dir}) ->
    case eh_alvo_mcu() of
        true  -> io_lib:format("(~s rem ~s)", [traduzir_expr(Esq), traduzir_expr(Dir)]);
        false -> io_lib:format("dix_rem(~s, ~s)", [traduzir_expr(Esq), traduzir_expr(Dir)])
    end;
traduzir_expr({op, 'band', Esq, Dir}) -> io_lib:format("(~s band ~s)", [traduzir_expr(Esq), traduzir_expr(Dir)]);
traduzir_expr({op, 'bor', Esq, Dir}) -> io_lib:format("(~s bor ~s)", [traduzir_expr(Esq), traduzir_expr(Dir)]);
traduzir_expr({op, 'bxor', Esq, Dir}) -> io_lib:format("(~s bxor ~s)", [traduzir_expr(Esq), traduzir_expr(Dir)]);
traduzir_expr({op, '<<', Esq, Dir}) -> io_lib:format("(~s bsl ~s)", [traduzir_expr(Esq), traduzir_expr(Dir)]);
traduzir_expr({op, '>>', Esq, Dir}) -> io_lib:format("(~s bsr ~s)", [traduzir_expr(Esq), traduzir_expr(Dir)]);
traduzir_expr({op, '===', Esq, Dir}) -> io_lib:format("(~s =:= ~s)", [traduzir_expr(Esq), traduzir_expr(Dir)]);
traduzir_expr({op, '!==', Esq, Dir}) -> io_lib:format("(~s =/= ~s)", [traduzir_expr(Esq), traduzir_expr(Dir)]);
traduzir_expr({op, '==', Esq, Dir}) -> io_lib:format("(~s == ~s)", [traduzir_expr(Esq), traduzir_expr(Dir)]);
traduzir_expr({op, '!=', Esq, Dir}) -> io_lib:format("(~s /= ~s)", [traduzir_expr(Esq), traduzir_expr(Dir)]);
traduzir_expr({op, '>=', Esq, Dir}) -> io_lib:format("(~s >= ~s)", [traduzir_expr(Esq), traduzir_expr(Dir)]);
traduzir_expr({op, '<=', Esq, Dir}) -> io_lib:format("(~s =< ~s)", [traduzir_expr(Esq), traduzir_expr(Dir)]);
traduzir_expr({op, '>', Esq, Dir}) -> io_lib:format("(~s > ~s)", [traduzir_expr(Esq), traduzir_expr(Dir)]);
traduzir_expr({op, '<', Esq, Dir}) -> io_lib:format("(~s < ~s)", [traduzir_expr(Esq), traduzir_expr(Dir)]);
traduzir_expr({op, 'and', Esq, Dir}) -> io_lib:format("(~s andalso ~s)", [traduzir_expr(Esq), traduzir_expr(Dir)]);
traduzir_expr({op, 'or', Esq, Dir}) -> io_lib:format("(~s orelse ~s)", [traduzir_expr(Esq), traduzir_expr(Dir)]);

traduzir_expr({try_or, Expr, PadraoExpr}) ->
    io_lib:format("dix_try_or(catch (~s), ~s)", [traduzir_expr(Expr), traduzir_expr(PadraoExpr)]);
traduzir_expr({try_rust, Expr}) ->
    io_lib:format("dix_unwrap(catch (~s))", [traduzir_expr(Expr)]);

%% Deletar lista/variável da memória definitivamente (del / deletar) e erro customizado (erro / err / falha)
traduzir_expr({call, NomeErr, [Msg]}) when NomeErr == err; NomeErr == erro; NomeErr == falha; NomeErr == error ->
    io_lib:format("dix_make_err(~s)", [traduzir_expr(Msg)]);
traduzir_expr({call, NomeDel, [_Arg]}) when NomeDel == del; NomeDel == deletar ->
    "erlang:garbage_collect()";

%% Funções de Hardware, Concorrência BEAM, Tempo, Hex/Bin, Mapas e Arquivos
traduzir_expr({call, Nome, [Val]}) when Nome == 'bnot'; Nome == inv_bits ->
    io_lib:format("(bnot (~s))", [traduzir_expr(Val)]);
traduzir_expr({call, hex, [Val]}) ->
    io_lib:format("list_to_binary(\"0x\" ++ integer_to_list(~s, 16))", [traduzir_expr(Val)]);
traduzir_expr({call, bin, [Val]}) ->
    io_lib:format("list_to_binary(\"0b\" ++ integer_to_list(~s, 2))", [traduzir_expr(Val)]);
traduzir_expr({call, Nome, [Ms]}) when Nome == sleep; Nome == esperar ->
    io_lib:format("dix_sleep(~s)", [traduzir_expr(Ms)]);
traduzir_expr({call, Nome, []}) when Nome == time_ms; Nome == tempo_ms ->
    "erlang:system_time(millisecond)";
traduzir_expr({call, Nome, []}) when Nome == hw_cores; Nome == nucleos_hw ->
    case eh_alvo_mcu() of
        true  -> "dix_hw_cores()";
        false -> "erlang:system_info(logical_processors)"
    end;
traduzir_expr({call, Nome, []}) when Nome == hw_mem; Nome == memoria_hw ->
    case eh_alvo_mcu() of
        true  -> "dix_hw_mem()";
        false -> "erlang:memory(total)"
    end;
traduzir_expr({call, Nome, []}) when Nome == hw_heap; Nome == heap_hw ->
    case eh_alvo_mcu() of
        true  -> "dix_hw_heap()";
        false -> "element(2, erlang:process_info(self(), heap_size))"
    end;
traduzir_expr({call, Nome, []}) when Nome == hw_free; Nome == memoria_livre_hw ->
    "dix_hw_free()";
traduzir_expr({call, Nome, []}) when Nome == hw_gc; Nome == limpar_memoria_hw ->
    "dix_hw_gc()";
traduzir_expr({call, Nome, [LimiteWords]}) when Nome == hw_auto_gc; Nome == auto_gc_hw ->
    io_lib:format("dix_hw_auto_gc(~s)", [traduzir_expr(LimiteWords)]);
traduzir_expr({call, Nome, []}) when Nome == hw_uptime; Nome == tempo_ativo ->
    "dix_hw_uptime()";
traduzir_expr({call, Nome, [Unidade]}) when Nome == hw_uptime; Nome == tempo_ativo ->
    io_lib:format("dix_hw_uptime(~s)", [traduzir_expr(Unidade)]);
traduzir_expr({call, Nome, []}) when Nome == sys_reboot; Nome == hw_reboot; Nome == reiniciar_hw ->
    "dix_sys_reboot()";
traduzir_expr({call, Nome, [TimeoutMs]}) when Nome == wdt_init; Nome == iniciar_watchdog ->
    io_lib:format("dix_wdt_init(~s)", [traduzir_expr(TimeoutMs)]);
traduzir_expr({call, Nome, []}) when Nome == wdt_disable; Nome == desligar_watchdog ->
    "dix_wdt_disable()";
traduzir_expr({call, Nome, []}) when Nome == wdt_feed; Nome == alimentar_watchdog ->
    "dix_wdt_feed()";
traduzir_expr({call, Nome, []}) when Nome == wdt_ok; Nome == status_watchdog ->
    "dix_wdt_ok()";
traduzir_expr({call, Nome, [Chave, Valor]}) when Nome == flash_write; Nome == kv_set; Nome == escrever_flash ->
    io_lib:format("dix_flash_write(~s, ~s)", [traduzir_expr(Chave), traduzir_expr(Valor)]);
traduzir_expr({call, Nome, [Chave, Padrao]}) when Nome == flash_read; Nome == kv_get; Nome == ler_flash ->
    io_lib:format("dix_flash_read(~s, ~s)", [traduzir_expr(Chave), traduzir_expr(Padrao)]);
traduzir_expr({call, Nome, [Chave]}) when Nome == flash_erase; Nome == kv_del; Nome == apagar_flash ->
    io_lib:format("dix_flash_erase(~s)", [traduzir_expr(Chave)]);
traduzir_expr({call, Nome, []}) when Nome == flash_clear; Nome == limpar_flash ->
    "dix_flash_clear()";
traduzir_expr({call, Nome, []}) when Nome == hw_procs; Nome == processos_hw ->
    "erlang:system_info(process_count)";
traduzir_expr({call, Nome, []}) when Nome == hw_arch; Nome == arquitetura_hw ->
    "list_to_binary(erlang:system_info(system_architecture))";
traduzir_expr({call, Nome, []}) when Nome == self_pid; Nome == meu_pid ->
    "self()";
traduzir_expr({call, Nome, [Pid, Msg]}) when Nome == send; Nome == enviar ->
    io_lib:format("dix_send(~s, ~s)", [traduzir_expr(Pid), traduzir_expr(Msg)]);
traduzir_expr({call, Nome, [Ms, Dest, Msg]}) when Nome == send_after; Nome == enviar_apos ->
    io_lib:format("dix_send_after(~s, ~s, ~s)", [traduzir_expr(Ms), traduzir_expr(Dest), traduzir_expr(Msg)]);
traduzir_expr({call, Nome, [N, P]}) when Nome == register; Nome == registrar ->
    io_lib:format("dix_register(~s, ~s)", [traduzir_expr(N), traduzir_expr(P)]);
traduzir_expr({call, Nome, [N]}) when Nome == whereis; Nome == buscar_pid ->
    io_lib:format("dix_whereis(~s)", [traduzir_expr(N)]);
traduzir_expr({call, Nome, [P]}) when Nome == monitor; Nome == monitorar ->
    io_lib:format("erlang:monitor(process, ~s)", [traduzir_expr(P)]);
traduzir_expr({call, Nome, [P]}) when Nome == link; Nome == vincular ->
    io_lib:format("erlang:link(~s)", [traduzir_expr(P)]);
traduzir_expr({call, Nome, [N]}) when Nome == ets_new; Nome == nova_tabela ->
    io_lib:format("dix_ets_new(~s)", [traduzir_expr(N)]);
traduzir_expr({call, Nome, [T, K, V]}) when Nome == ets_set; Nome == tabela_definir ->
    io_lib:format("dix_ets_set(~s, ~s, ~s)", [traduzir_expr(T), traduzir_expr(K), traduzir_expr(V)]);
traduzir_expr({call, Nome, [T, K, P]}) when Nome == ets_get; Nome == tabela_obter ->
    io_lib:format("dix_ets_get(~s, ~s, ~s)", [traduzir_expr(T), traduzir_expr(K), traduzir_expr(P)]);
traduzir_expr({call, Nome, [T, K]}) when Nome == ets_del; Nome == tabela_apagar ->
    io_lib:format("dix_ets_del(~s, ~s)", [traduzir_expr(T), traduzir_expr(K)]);
traduzir_expr({call, Nome, []}) when Nome == node_name; Nome == nome_no ->
    "dix_node_name()";
traduzir_expr({call, Nome, [N, C]}) when Nome == node_start; Nome == iniciar_no ->
    io_lib:format("dix_node_start(~s, ~s)", [traduzir_expr(N), traduzir_expr(C)]);
traduzir_expr({call, Nome, [N]}) when Nome == node_connect; Nome == conectar_no ->
    io_lib:format("dix_node_connect(~s)", [traduzir_expr(N)]);
traduzir_expr({call, Nome, [No, Proc, M]}) when Nome == send_remote; Nome == enviar_remoto ->
    io_lib:format("dix_send_remote(~s, ~s, ~s)", [traduzir_expr(No), traduzir_expr(Proc), traduzir_expr(M)]);
traduzir_expr({call, wifi_rssi, []}) ->
    "dix_wifi_rssi()";
traduzir_expr({call, Nome, []}) when Nome == wifi_mac; Nome == mac_wifi ->
    "dix_wifi_mac()";
traduzir_expr({call, wifi_ap, [S, P]}) ->
    io_lib:format("dix_wifi_ap(~s, ~s)", [traduzir_expr(S), traduzir_expr(P)]);
traduzir_expr({call, Nome, [Po, Ti]}) when Nome == portal_web_start; Nome == iniciar_portal_web ->
    io_lib:format("dix_portal_web_start(~s, ~s)", [traduzir_expr(Po), traduzir_expr(Ti)]);
traduzir_expr({call, Nome, [P, F, D]}) when Nome == ir_send_raw; Nome == enviar_ir ->
    io_lib:format("dix_ir_send_raw(~s, ~s, ~s)", [traduzir_expr(P), traduzir_expr(F), traduzir_expr(D)]);
traduzir_expr({call, Nome, [P, T]}) when Nome == ir_recv_raw; Nome == capturar_ir ->
    io_lib:format("dix_ir_recv_raw(~s, ~s)", [traduzir_expr(P), traduzir_expr(T)]);
traduzir_expr({call, Nome, [P, F, K]}) when Nome == ir_send_saved; Nome == enviar_ir_salvo ->
    io_lib:format("dix_ir_send_saved(~s, ~s, ~s)", [traduzir_expr(P), traduzir_expr(F), traduzir_expr(K)]);
traduzir_expr({call, Nome, [Ip, Po, Tm]}) when Nome == tcp_probe; Nome == sondar_tcp ->
    io_lib:format("dix_tcp_probe(~s, ~s, ~s)", [traduzir_expr(Ip), traduzir_expr(Po), traduzir_expr(Tm)]);
traduzir_expr({call, Nome, [Pref, L, Po, Tm]}) when Nome == tcp_probe_lote; Nome == sondar_tcp_lote ->
    io_lib:format("dix_tcp_probe_lote(~s, ~s, ~s, ~s)", [traduzir_expr(Pref), traduzir_expr(L), traduzir_expr(Po), traduzir_expr(Tm)]);
traduzir_expr({call, ip_prefixo, [U]}) ->
    io_lib:format("dix_ip_prefixo(~s)", [traduzir_expr(U)]);
traduzir_expr({call, ip_octeto, [U, P]}) ->
    io_lib:format("dix_ip_octeto(~s, ~s)", [traduzir_expr(U), traduzir_expr(P)]);
traduzir_expr({call, url_porta, [U, P]}) ->
    io_lib:format("dix_url_porta(~s, ~s)", [traduzir_expr(U), traduzir_expr(P)]);
traduzir_expr({call, sntp_sync, [H]}) ->
    io_lib:format("dix_sntp_sync(~s)", [traduzir_expr(H)]);
traduzir_expr({call, rtc_now, []}) ->
    "dix_rtc_now()";
traduzir_expr({call, rtc_timestamp, []}) ->
    "dix_rtc_timestamp()";
traduzir_expr({call, Nome, [P, B, Pid]}) when Nome == pin_interrupt; Nome == interrupcao_pino ->
    io_lib:format("dix_pin_interrupt(~s, ~s, ~s)", [traduzir_expr(P), traduzir_expr(B), traduzir_expr(Pid)]);
traduzir_expr({call, hash_sha256, [T]}) ->
    io_lib:format("dix_hash_sha256(~s)", [traduzir_expr(T)]);
traduzir_expr({call, hmac_sha256, [K, T]}) ->
    io_lib:format("dix_hmac_sha256(~s, ~s)", [traduzir_expr(K), traduzir_expr(T)]);
traduzir_expr({call, Nome, []}) when Nome == recv; Nome == receber ->
    "dix_recv(5000)";
traduzir_expr({call, Nome, [Timeout]}) when Nome == recv; Nome == receber ->
    io_lib:format("dix_recv(~s)", [traduzir_expr(Timeout)]);
traduzir_expr({call, Nome, [Arq, Conteudo]}) when Nome == file_write; Nome == escrever_arquivo ->
    io_lib:format("dix_file_write(~s, ~s)", [traduzir_expr(Arq), traduzir_expr(Conteudo)]);
traduzir_expr({call, Nome, [Arq, Conteudo]}) when Nome == file_append; Nome == anexar_arquivo ->
    io_lib:format("dix_file_append(~s, ~s)", [traduzir_expr(Arq), traduzir_expr(Conteudo)]);
traduzir_expr({call, Nome, [Arq]}) when Nome == file_read; Nome == ler_arquivo ->
    io_lib:format("case file:read_file(dix_raw_str(~s)) of {ok, B__Read} -> B__Read; _ -> <<\"\">> end", [traduzir_expr(Arq)]);
traduzir_expr({call, Nome, [Arq]}) when Nome == file_lines; Nome == linhas_arquivo ->
    io_lib:format("dix_file_lines(~s)", [traduzir_expr(Arq)]);
traduzir_expr({call, Nome, [Arq]}) when Nome == file_exists; Nome == arquivo_existe ->
    io_lib:format("filelib:is_file(dix_raw_str(~s))", [traduzir_expr(Arq)]);
traduzir_expr({call, Nome, [Arq]}) when Nome == file_delete; Nome == apagar_arquivo ->
    io_lib:format("dix_file_delete(~s)", [traduzir_expr(Arq)]);
traduzir_expr({call, Nome, [De, Para]}) when Nome == file_rename; Nome == renomear_arquivo ->
    io_lib:format("dix_file_rename(~s, ~s)", [traduzir_expr(De), traduzir_expr(Para)]);
traduzir_expr({call, Nome, [Pasta]}) when Nome == dir_list; Nome == listar_pasta ->
    io_lib:format("dix_dir_list(~s)", [traduzir_expr(Pasta)]);
traduzir_expr({call, Nome, [Pasta]}) when Nome == dir_create; Nome == criar_pasta ->
    io_lib:format("dix_dir_create(~s)", [traduzir_expr(Pasta)]);
traduzir_expr({call, regex_match, [T, P]}) ->
    io_lib:format("dix_regex_match(~s, ~s)", [traduzir_expr(T), traduzir_expr(P)]);
traduzir_expr({call, regex_replace, [T, P, S]}) ->
    io_lib:format("dix_regex_replace(~s, ~s, ~s)", [traduzir_expr(T), traduzir_expr(P), traduzir_expr(S)]);
traduzir_expr({call, Nome, [Lista, FuncNome]}) when Nome == filter; Nome == filtrar ->
    io_lib:format("dix_filter(?MODULE, ~s, ~s)", [traduzir_expr(Lista), traduzir_expr(FuncNome)]);
traduzir_expr({call, Nome, [Lista, FuncNome]}) when Nome == map_list; Nome == mapear_lista ->
    io_lib:format("dix_map_list(?MODULE, ~s, ~s)", [traduzir_expr(Lista), traduzir_expr(FuncNome)]);
traduzir_expr({call, Nome, [Lista, Init, FuncNome]}) when Nome == reduce; Nome == reduzir ->
    io_lib:format("dix_reduce(?MODULE, ~s, ~s, ~s)", [traduzir_expr(Lista), traduzir_expr(Init), traduzir_expr(FuncNome)]);
traduzir_expr({call, Nome, [Fmt, Vals]}) when Nome == bytes_pack; Nome == empacotar_bytes ->
    io_lib:format("dix_bytes_pack(~s, ~s)", [traduzir_expr(Fmt), traduzir_expr(Vals)]);
traduzir_expr({call, Nome, [Fmt, Bin]}) when Nome == bytes_unpack; Nome == desempacotar_bytes ->
    io_lib:format("dix_bytes_unpack(~s, ~s)", [traduzir_expr(Fmt), traduzir_expr(Bin)]);
traduzir_expr({call, bytes_hex, [Bin]}) ->
    io_lib:format("dix_bytes_hex(~s)", [traduzir_expr(Bin)]);
traduzir_expr({call, hex_bytes, [Hex]}) ->
    io_lib:format("dix_hex_bytes(~s)", [traduzir_expr(Hex)]);
traduzir_expr({call, Nome, [Val, Min, Max]}) when Nome == constrain; Nome == limitar ->
    io_lib:format("dix_constrain(~s, ~s, ~s)", [traduzir_expr(Val), traduzir_expr(Min), traduzir_expr(Max)]);
traduzir_expr({call, Nome, [Valor, DeMin, DeMax, ParaMin, ParaMax]})
  when (Nome == map orelse Nome == mapa), not is_binary(Valor) ->
    io_lib:format("dix_adc_map(~s, ~s, ~s, ~s, ~s)",
                  [traduzir_expr(Valor), traduzir_expr(DeMin), traduzir_expr(DeMax),
                   traduzir_expr(ParaMin), traduzir_expr(ParaMax)]);
traduzir_expr({call, Nome, Args}) when Nome == map; Nome == mapa ->
    Itens = case eh_alvo_mcu() of
        true  -> string:join(["dix_id(" ++ lists:flatten(traduzir_expr(A)) ++ ")" || A <- Args], ", ");
        false -> string:join([lists:flatten(traduzir_expr(A)) || A <- Args], ", ")
    end,
    io_lib:format("dix_make_map([~s])", [Itens]);
traduzir_expr({call, spv, [FuncAst | RestoArgs]}) ->
    {NomeFunc, ArgsExpr, MaxExpr} = case {FuncAst, RestoArgs} of
        {{call, NF, CallArgs}, []} -> {NF, CallArgs, {int, 0}};
        {{call, NF, CallArgs}, [ME | _]} -> {NF, CallArgs, ME};
        {{var, NF}, []} -> {NF, [], {int, 0}};
        {{var, NF}, [ME | _]} -> {NF, [], ME}
    end,
    ArgsErlang = string:join([traduzir_expr(A) || A <- ArgsExpr], ", "),
    io_lib:format("dix_spv('~s', [~s], ~s)", [NomeFunc, ArgsErlang, traduzir_expr(MaxExpr)]);
traduzir_expr({call, Nome, [Dest, Tag, Msg]}) when Nome == send_tag; Nome == enviar_tag ->
    io_lib:format("dix_send_tag(~s, ~s, ~s)", [traduzir_expr(Dest), traduzir_expr(Tag), traduzir_expr(Msg)]);
traduzir_expr({call, Nome, [Tag]}) when Nome == recv_tag; Nome == receber_tag ->
    io_lib:format("dix_recv_tag(~s, 5000)", [traduzir_expr(Tag)]);
traduzir_expr({call, Nome, [Tag, To]}) when Nome == recv_tag; Nome == receber_tag ->
    io_lib:format("dix_recv_tag(~s, ~s)", [traduzir_expr(Tag), traduzir_expr(To)]);
traduzir_expr({call, Nome, [Ms]}) when Nome == deep_sleep; Nome == sono_profundo ->
    io_lib:format("dix_deep_sleep(~s)", [traduzir_expr(Ms)]);
traduzir_expr({call, Nome, []}) when Nome == wake_reason; Nome == motivo_acordar ->
    "dix_wake_reason()";
traduzir_expr({call, Nome, [A, B]}) when Nome == assert_eq; Nome == afirmar_igual ->
    io_lib:format("dix_assert_eq(~s, ~s, <<\"assert_eq\">>)", [traduzir_expr(A), traduzir_expr(B)]);
traduzir_expr({call, Nome, [A, B, M]}) when Nome == assert_eq; Nome == afirmar_igual ->
    io_lib:format("dix_assert_eq(~s, ~s, ~s)", [traduzir_expr(A), traduzir_expr(B), traduzir_expr(M)]);
traduzir_expr({call, Nome, [C]}) when Nome == assert_true; Nome == afirmar_verdade ->
    io_lib:format("dix_assert_true(~s, <<\"assert_true\">>)", [traduzir_expr(C)]);
traduzir_expr({call, Nome, [C, M]}) when Nome == assert_true; Nome == afirmar_verdade ->
    io_lib:format("dix_assert_true(~s, ~s)", [traduzir_expr(C), traduzir_expr(M)]);
traduzir_expr({call, Nome, []}) when Nome == test_summary; Nome == resumo_testes ->
    "dix_test_summary()";
traduzir_expr({call, NomeSpawn, [FuncAst | RestoArgs]}) when NomeSpawn == spawn; NomeSpawn == paralelo ->
    {NomeFunc, ArgsExpr} = case FuncAst of
        {var, NF} -> {NF, RestoArgs};
        {call, NF, CallArgs} -> {NF, CallArgs ++ RestoArgs}
    end,
    traduzir_spawn_call(NomeFunc, ArgsExpr);
traduzir_expr({spawn_call, NomeFunc, ArgsExpr}) ->
    traduzir_spawn_call(NomeFunc, ArgsExpr);

%% Conversões Seguras Nativas (Inglês e Português / Portugol)
traduzir_expr({call, Nome, [Arg]}) when Nome == to_int; Nome == para_int; Nome == para_inteiro ->
    io_lib:format("dix_to_int(~s)", [traduzir_expr(Arg)]);
traduzir_expr({call, Nome, [Arg]}) when Nome == to_float; Nome == para_float; Nome == para_decimal; Nome == para_real ->
    io_lib:format("dix_to_float(~s)", [traduzir_expr(Arg)]);
traduzir_expr({call, Nome, [Arg]}) when Nome == to_bool; Nome == para_bool; Nome == para_logico ->
    io_lib:format("dix_to_bool(~s)", [traduzir_expr(Arg)]);
traduzir_expr({call, Nome, [Arg]}) when Nome == typeof; Nome == tipo ->
    io_lib:format("dix_typeof(~s)", [traduzir_expr(Arg)]);
traduzir_expr({call, Nome, [Arg]}) when Nome == is_int; Nome == eh_int ->
    io_lib:format("is_integer(~s)", [traduzir_expr(Arg)]);
traduzir_expr({call, Nome, [Arg]}) when Nome == is_float; Nome == eh_float ->
    io_lib:format("is_float(~s)", [traduzir_expr(Arg)]);
traduzir_expr({call, Nome, [Arg]}) when Nome == is_num; Nome == eh_num ->
    io_lib:format("is_number(~s)", [traduzir_expr(Arg)]);
traduzir_expr({call, Nome, [Arg]}) when Nome == is_str; Nome == eh_str ->
    io_lib:format("dix_is_str(~s)", [traduzir_expr(Arg)]);
traduzir_expr({call, Nome, [Arg]}) when Nome == is_bool; Nome == eh_bool ->
    io_lib:format("is_boolean(~s)", [traduzir_expr(Arg)]);
traduzir_expr({call, Nome, [Arg]}) when Nome == is_list; Nome == eh_lista ->
    io_lib:format("is_list(~s)", [traduzir_expr(Arg)]);
traduzir_expr({call, Nome, [Arg]}) when Nome == is_map; Nome == eh_mapa ->
    io_lib:format("dix_is_map(~s)", [traduzir_expr(Arg)]);
traduzir_expr({call, Nome, [A, Op, B]}) when Nome == pct; Nome == porcentagem ->
    io_lib:format("dix_pct(~s, ~s, ~s)", [traduzir_expr(A), traduzir_expr(Op), traduzir_expr(B)]);
traduzir_expr({call, regra3, [A, B, C]}) ->
    io_lib:format("dix_regra3(~s, ~s, ~s, ~s)", [traduzir_expr(A), traduzir_expr(B), traduzir_expr(C),
        case eh_alvo_mcu() of true -> "dix_str('direta')"; false -> "<<\"direta\">>" end]);
traduzir_expr({call, regra3, [A, B, C, Modo]}) ->
    io_lib:format("dix_regra3(~s, ~s, ~s, ~s)", [traduzir_expr(A), traduzir_expr(B), traduzir_expr(C), traduzir_expr(Modo)]);
traduzir_expr({call, regra3_composta, [Base, Grandezas]}) ->
    io_lib:format("dix_regra3_composta(~s, ~s)", [traduzir_expr(Base), traduzir_expr(Grandezas)]);
traduzir_expr({call, Nome, [X]}) when Nome == sqrt; Nome == raiz ->
    io_lib:format("dix_sqrt(~s)", [traduzir_expr(X)]);
traduzir_expr({call, Nome, [X, N]}) when Nome == raiz; Nome == root ->
    io_lib:format("dix_raiz(~s, ~s)", [traduzir_expr(X), traduzir_expr(N)]);
traduzir_expr({call, Nome, [A, B]}) when Nome == pow; Nome == potencia ->
    io_lib:format("dix_pow(~s, ~s)", [traduzir_expr(A), traduzir_expr(B)]);
traduzir_expr({call, Nome, [Arg]}) when Nome == to_str; Nome == para_str; Nome == para_texto ->
    case eh_alvo_mcu() of
        true  -> io_lib:format("dix_to_string(~s)", [traduzir_expr(Arg)]);
        false -> io_lib:format("list_to_binary(dix_to_string(~s))", [traduzir_expr(Arg)])
    end;

%% O comando nativo 'in' / 'input' / 'entrada' / 'leia'
traduzir_expr({call, Nome, [Arg]}) when Nome == 'in'; Nome == input; Nome == entrada; Nome == leia -> 
    io_lib:format("list_to_binary(string:trim(io:get_line(dix_raw_str(~s)), trailing, \"\\r\\n\"))", [traduzir_expr(Arg)]);

%% O comando nativo 'out' / 'print' / 'saida' / 'escreva' / 'imprimir' agora usa o Runtime Engine
traduzir_expr({call, Nome, [Arg]}) when Nome == out; Nome == print; Nome == saida; Nome == escreva; Nome == imprimir -> 
    case eh_alvo_mcu() andalso is_binary(Arg) of
        true  -> traduzir_out_string_mcu(binary_to_list(Arg));
        false -> io_lib:format("dix_out(~s)", [traduzir_expr(Arg)])
    end;
traduzir_expr({call, Nome, Args}) when (Nome == out orelse Nome == print orelse Nome == saida orelse Nome == escreva orelse Nome == imprimir), length(Args) > 1 ->
    Partes = string:join(["dix_to_string(" ++ lists:flatten(traduzir_expr(A)) ++ ")" || A <- Args], " ++ \" \" ++ "),
    io_lib:format("dix_out(~s)", [Partes]);

%% Comandos de API Web HTTP/1.1 (server / servidor / api_start / iniciar_api / api_test / req_body)
traduzir_expr({call, Nome, [PortaArg]})
  when Nome == server; Nome == servidor; Nome == api_start; Nome == iniciar_api;
       Nome == listen; Nome == escutar ->
    io_lib:format("dix_start_server(~s)", [traduzir_expr(PortaArg)]);
traduzir_expr({call, Nome, [VerboArg, CaminhoArg]}) when Nome == api_test; Nome == testar_api ->
    io_lib:format("dix_api_test(~s, ~s, <<\"\">>)", [traduzir_expr(VerboArg), traduzir_expr(CaminhoArg)]);
traduzir_expr({call, Nome, [VerboArg, CaminhoArg, CorpoArg]}) when Nome == api_test; Nome == testar_api ->
    io_lib:format("dix_api_test(~s, ~s, ~s)", [traduzir_expr(VerboArg), traduzir_expr(CaminhoArg), traduzir_expr(CorpoArg)]);
traduzir_expr({call, Nome, []}) when Nome == req_body; Nome == corpo_req ->
    "dix_req_body()";

%% Comandos de Microcontrolador e Raspberry Pi Linux (GPIO, Pull-Up/Down, LED, ADC, MCP3008, ADS1115, PWM, I2C, UART, Wi-Fi)
traduzir_expr({call, Nome, [Pino, Modo]}) when Nome == pin_mode; Nome == modo_pino ->
    io_lib:format("dix_pin_mode(~s, ~s)", [traduzir_expr(Pino), traduzir_expr(Modo)]);
traduzir_expr({call, Nome, [Pino, Modo, Pull]}) when Nome == pin_mode; Nome == modo_pino ->
    io_lib:format("dix_pin_mode(~s, ~s, ~s)", [traduzir_expr(Pino), traduzir_expr(Modo), traduzir_expr(Pull)]);
traduzir_expr({call, Nome, [Pino]}) when Nome == pull_up; Nome == resistor_pull_up ->
    io_lib:format("dix_pull_up(~s)", [traduzir_expr(Pino)]);
traduzir_expr({call, Nome, [Pino]}) when Nome == pull_down; Nome == resistor_pull_down ->
    io_lib:format("dix_pull_down(~s)", [traduzir_expr(Pino)]);
traduzir_expr({call, Nome, [Pino, Valor]}) when Nome == pin_write; Nome == escrever_pino; Nome == digital_write ->
    io_lib:format("dix_pin_write(~s, ~s)", [traduzir_expr(Pino), traduzir_expr(Valor)]);
traduzir_expr({call, Nome, [Pino]}) when Nome == pin_read; Nome == ler_pino; Nome == digital_read ->
    io_lib:format("dix_pin_read(~s)", [traduzir_expr(Pino)]);
traduzir_expr({call, Nome, [Pino, Valor]}) when Nome == pin_sim; Nome == simular_pino ->
    io_lib:format("dix_pin_sim(~s, ~s)", [traduzir_expr(Pino), traduzir_expr(Valor)]);
traduzir_expr({call, Nome, [Pino]}) when Nome == pin_toggle; Nome == alternar_pino ->
    io_lib:format("dix_pin_toggle(~s)", [traduzir_expr(Pino)]);
traduzir_expr({call, Nome, [Pino]}) when Nome == pin_debounce; Nome == debounce_pino ->
    io_lib:format("dix_pin_debounce(~s)", [traduzir_expr(Pino)]);
traduzir_expr({call, Nome, [Pino, TempoMs]}) when Nome == pin_debounce; Nome == debounce_pino ->
    io_lib:format("dix_pin_debounce(~s, ~s)", [traduzir_expr(Pino), traduzir_expr(TempoMs)]);
traduzir_expr({call, Nome, [Pino]}) when Nome == pin_edge; Nome == borda_pino ->
    io_lib:format("dix_pin_edge(~s)", [traduzir_expr(Pino)]);
traduzir_expr({call, Nome, [Pino, Borda]}) when Nome == pin_edge; Nome == borda_pino ->
    io_lib:format("dix_pin_edge(~s, ~s)", [traduzir_expr(Pino), traduzir_expr(Borda)]);
traduzir_expr({call, Nome, [Pino]}) when Nome == btn_init; Nome == iniciar_botao ->
    io_lib:format("dix_btn_init(~s)", [traduzir_expr(Pino)]);
traduzir_expr({call, Nome, [Pino, Modo]}) when Nome == btn_init; Nome == iniciar_botao ->
    io_lib:format("dix_btn_init(~s, ~s)", [traduzir_expr(Pino), traduzir_expr(Modo)]);
traduzir_expr({call, Nome, [Pino, Modo, DebMs]}) when Nome == btn_init; Nome == iniciar_botao ->
    io_lib:format("dix_btn_init(~s, ~s, ~s)", [traduzir_expr(Pino), traduzir_expr(Modo), traduzir_expr(DebMs)]);
traduzir_expr({call, Nome, [Pino]}) when Nome == btn_read; Nome == ler_botao ->
    io_lib:format("dix_btn_read(~s)", [traduzir_expr(Pino)]);
traduzir_expr({call, Nome, [Pino]}) when Nome == btn_event; Nome == evento_botao ->
    io_lib:format("dix_btn_event(~s)", [traduzir_expr(Pino)]);
traduzir_expr({call, Nome, [Pino]}) when Nome == btn_pressed; Nome == botao_pressionado ->
    io_lib:format("dix_btn_pressed(~s)", [traduzir_expr(Pino)]);
traduzir_expr({call, Nome, [Pino]}) when Nome == btn_released; Nome == botao_solto ->
    io_lib:format("dix_btn_released(~s)", [traduzir_expr(Pino)]);
traduzir_expr({call, Nome, [Pino]}) when Nome == btn_held_ms; Nome == tempo_botao ->
    io_lib:format("dix_btn_held_ms(~s)", [traduzir_expr(Pino)]);
traduzir_expr({call, Nome, [Pino, Us]}) when Nome == pulse_sim; Nome == simular_pulso ->
    io_lib:format("dix_pulse_sim(~s, ~s)", [traduzir_expr(Pino), traduzir_expr(Us)]);
traduzir_expr({call, Nome, [Pino, Nivel]}) when Nome == pulse_in; Nome == medir_pulso ->
    io_lib:format("dix_pulse_in(~s, ~s)", [traduzir_expr(Pino), traduzir_expr(Nivel)]);
traduzir_expr({call, Nome, [Pino, Nivel, TimeoutUs]}) when Nome == pulse_in; Nome == medir_pulso ->
    io_lib:format("dix_pulse_in(~s, ~s, ~s)", [traduzir_expr(Pino), traduzir_expr(Nivel), traduzir_expr(TimeoutUs)]);
traduzir_expr({call, dht_read_raw, [Pino, StartLowMs]}) ->
    io_lib:format("dix_dht_read_raw(~s, ~s)", [traduzir_expr(Pino), traduzir_expr(StartLowMs)]);
traduzir_expr({call, Nome, [PinoTrig, PinoEcho]}) when Nome == ultrasonic_cm; Nome == ultrassonico_cm ->
    io_lib:format("dix_ultrasonic_cm(~s, ~s)", [traduzir_expr(PinoTrig), traduzir_expr(PinoEcho)]);
traduzir_expr({call, Nome, [Valor]}) when Nome == board_led; Nome == led_placa ->
    io_lib:format("dix_board_led(~s)", [traduzir_expr(Valor)]);
traduzir_expr({call, Nome, [Chip]}) when Nome == adc_chip; Nome == chip_adc ->
    io_lib:format("dix_adc_chip(~s)", [traduzir_expr(Chip)]);
traduzir_expr({call, Nome, [Chip, Bus]}) when Nome == adc_chip; Nome == chip_adc ->
    io_lib:format("dix_adc_chip(~s, ~s)", [traduzir_expr(Chip), traduzir_expr(Bus)]);
traduzir_expr({call, Nome, [PinoVirtual, Chip, Canal]}) when Nome == adc_attach; Nome == vincular_adc ->
    io_lib:format("dix_adc_attach(~s, ~s, ~s)", [traduzir_expr(PinoVirtual), traduzir_expr(Chip), traduzir_expr(Canal)]);
traduzir_expr({call, Nome, [PinoVirtual, Chip, Canal, Bus]}) when Nome == adc_attach; Nome == vincular_adc ->
    io_lib:format("dix_adc_attach(~s, ~s, ~s, ~s)",
                  [traduzir_expr(PinoVirtual), traduzir_expr(Chip), traduzir_expr(Canal), traduzir_expr(Bus)]);
traduzir_expr({call, Nome, [Pino]}) when Nome == adc_init; Nome == iniciar_adc ->
    io_lib:format("dix_adc_init(~s)", [traduzir_expr(Pino)]);
traduzir_expr({call, Nome, [Bits]}) when Nome == adc_res; Nome == resolucao_adc ->
    io_lib:format("dix_adc_res(~s)", [traduzir_expr(Bits)]);
traduzir_expr({call, Nome, [Pino, Bits]}) when Nome == adc_res; Nome == resolucao_adc ->
    io_lib:format("dix_adc_res(~s, ~s)", [traduzir_expr(Pino), traduzir_expr(Bits)]);
traduzir_expr({call, Nome, [Vref]}) when Nome == adc_vref; Nome == vref_adc ->
    io_lib:format("dix_adc_vref(~s)", [traduzir_expr(Vref)]);
traduzir_expr({call, Nome, [Pino, Vref]}) when Nome == adc_vref; Nome == vref_adc ->
    io_lib:format("dix_adc_vref(~s, ~s)", [traduzir_expr(Pino), traduzir_expr(Vref)]);
traduzir_expr({call, Nome, [Pino, Aten]}) when Nome == adc_atten; Nome == atenuacao_adc ->
    io_lib:format("dix_adc_atten(~s, ~s)", [traduzir_expr(Pino), traduzir_expr(Aten)]);
traduzir_expr({call, Nome, [Pino]}) when Nome == adc_read; Nome == ler_adc ->
    io_lib:format("dix_adc_read(~s)", [traduzir_expr(Pino)]);
traduzir_expr({call, Nome, [Pino]}) when Nome == adc_avg; Nome == adc_read_avg; Nome == media_adc ->
    io_lib:format("dix_adc_avg(~s)", [traduzir_expr(Pino)]);
traduzir_expr({call, Nome, [Pino, Amostras]}) when Nome == adc_avg; Nome == adc_read_avg; Nome == media_adc ->
    io_lib:format("dix_adc_avg(~s, ~s)", [traduzir_expr(Pino), traduzir_expr(Amostras)]);
traduzir_expr({call, Nome, [Pino]}) when Nome == adc_mv; Nome == mv_adc ->
    io_lib:format("dix_adc_mv(~s)", [traduzir_expr(Pino)]);
traduzir_expr({call, Nome, [Pino]}) when Nome == adc_volts; Nome == adc_voltage; Nome == volts_adc ->
    io_lib:format("dix_adc_volts(~s)", [traduzir_expr(Pino)]);
traduzir_expr({call, Nome, [Pino]}) when Nome == adc_pct; Nome == pct_adc ->
    io_lib:format("dix_adc_pct(~s)", [traduzir_expr(Pino)]);
traduzir_expr({call, Nome, [Valor, DeMin, DeMax, ParaMin, ParaMax]}) when Nome == adc_map; Nome == mapear_adc ->
    io_lib:format("dix_adc_map(~s, ~s, ~s, ~s, ~s)",
                  [traduzir_expr(Valor), traduzir_expr(DeMin), traduzir_expr(DeMax),
                   traduzir_expr(ParaMin), traduzir_expr(ParaMax)]);
traduzir_expr({call, Nome, [Pino, Valor]}) when Nome == adc_sim; Nome == adc_sim_write; Nome == simular_adc ->
    io_lib:format("dix_adc_sim(~s, ~s)", [traduzir_expr(Pino), traduzir_expr(Valor)]);
traduzir_expr({call, Nome, [ListaPinos]}) when Nome == adc_read_multi; Nome == ler_adc_multi ->
    io_lib:format("dix_adc_read_multi(~s)", [traduzir_expr(ListaPinos)]);
traduzir_expr({call, Nome, [Pino, RawMin, RawMax, OutMin, OutMax]}) when Nome == adc_calibrate; Nome == calibrar_adc ->
    io_lib:format("dix_adc_calibrate(~s, ~s, ~s, ~s, ~s)",
                  [traduzir_expr(Pino), traduzir_expr(RawMin), traduzir_expr(RawMax),
                   traduzir_expr(OutMin), traduzir_expr(OutMax)]);
traduzir_expr({call, Nome, [Pino]}) when Nome == adc_read_cal; Nome == ler_adc_cal ->
    io_lib:format("dix_adc_read_cal(~s)", [traduzir_expr(Pino)]);
traduzir_expr({call, Nome, [Pino, Limiar]}) when Nome == adc_threshold; Nome == limiar_adc ->
    io_lib:format("dix_adc_threshold(~s, ~s)", [traduzir_expr(Pino), traduzir_expr(Limiar)]);
traduzir_expr({call, Nome, [Pino, Limiar, Histerese]}) when Nome == adc_threshold; Nome == limiar_adc ->
    io_lib:format("dix_adc_threshold(~s, ~s, ~s)", [traduzir_expr(Pino), traduzir_expr(Limiar), traduzir_expr(Histerese)]);
traduzir_expr({call, Nome, [Pino, Delta]}) when Nome == adc_watch; Nome == monitorar_adc ->
    io_lib:format("dix_adc_watch(~s, ~s)", [traduzir_expr(Pino), traduzir_expr(Delta)]);
traduzir_expr({call, Nome, [Pino]}) when Nome == adc_info; Nome == info_adc ->
    io_lib:format("dix_adc_info(~s)", [traduzir_expr(Pino)]);
traduzir_expr({call, Nome, []}) when Nome == chip_temp; Nome == temp_chip; Nome == adc_temp ->
    "dix_chip_temp()";
traduzir_expr({call, Nome, [Unidade]}) when Nome == chip_temp; Nome == temp_chip; Nome == adc_temp ->
    io_lib:format("dix_chip_temp(~s)", [traduzir_expr(Unidade)]);
traduzir_expr({call, Nome, [Pino]}) when Nome == pwm_init; Nome == iniciar_pwm ->
    io_lib:format("dix_pwm_init(~s)", [traduzir_expr(Pino)]);
traduzir_expr({call, Nome, [Pino, FreqHz]}) when Nome == pwm_init; Nome == iniciar_pwm ->
    io_lib:format("dix_pwm_init(~s, ~s)", [traduzir_expr(Pino), traduzir_expr(FreqHz)]);
traduzir_expr({call, Nome, [Pino, FreqHz]}) when Nome == pwm_freq; Nome == freq_pwm ->
    io_lib:format("dix_pwm_freq(~s, ~s)", [traduzir_expr(Pino), traduzir_expr(FreqHz)]);
traduzir_expr({call, Nome, [Pino, MaxDuty]}) when Nome == pwm_range; Nome == escala_pwm ->
    io_lib:format("dix_pwm_range(~s, ~s)", [traduzir_expr(Pino), traduzir_expr(MaxDuty)]);
traduzir_expr({call, Nome, [Pino, Duty]}) when Nome == pwm_write; Nome == escrever_pwm ->
    io_lib:format("dix_pwm_write(~s, ~s)", [traduzir_expr(Pino), traduzir_expr(Duty)]);
traduzir_expr({call, Nome, [Pino]}) when Nome == pwm_read; Nome == ler_pwm ->
    io_lib:format("dix_pwm_read(~s)", [traduzir_expr(Pino)]);
traduzir_expr({call, Nome, [Pino]}) when Nome == pwm_pct; Nome == pct_pwm ->
    io_lib:format("dix_pwm_pct(~s)", [traduzir_expr(Pino)]);
traduzir_expr({call, Nome, [Pino, Pct]}) when Nome == pwm_pct; Nome == pct_pwm ->
    io_lib:format("dix_pwm_pct(~s, ~s)", [traduzir_expr(Pino), traduzir_expr(Pct)]);
traduzir_expr({call, Nome, [Pino]}) when Nome == pwm_stop; Nome == parar_pwm ->
    io_lib:format("dix_pwm_stop(~s)", [traduzir_expr(Pino)]);
traduzir_expr({call, Nome, [Pino, DeDuty, ParaDuty, DuracaoMs]}) when Nome == pwm_fade; Nome == transicao_pwm ->
    io_lib:format("dix_pwm_fade(~s, ~s, ~s, ~s)",
                  [traduzir_expr(Pino), traduzir_expr(DeDuty), traduzir_expr(ParaDuty), traduzir_expr(DuracaoMs)]);
traduzir_expr({call, Nome, [Pino, DeDuty, ParaDuty, Passo, DelayMs]}) when Nome == pwm_fade; Nome == transicao_pwm ->
    io_lib:format("dix_pwm_fade(~s, ~s, ~s, ~s, ~s)",
                  [traduzir_expr(Pino), traduzir_expr(DeDuty), traduzir_expr(ParaDuty),
                   traduzir_expr(Passo), traduzir_expr(DelayMs)]);
traduzir_expr({call, Nome, [Pino, Angulo]}) when Nome == pwm_servo; Nome == servo_pwm ->
    io_lib:format("dix_pwm_servo(~s, ~s)", [traduzir_expr(Pino), traduzir_expr(Angulo)]);
traduzir_expr({call, Nome, [Pino, FreqHz]}) when Nome == pwm_tone; Nome == tom_pwm ->
    io_lib:format("dix_pwm_tone(~s, ~s)", [traduzir_expr(Pino), traduzir_expr(FreqHz)]);
traduzir_expr({call, Nome, [Pino, FreqHz, DuracaoMs]}) when Nome == pwm_tone; Nome == tom_pwm ->
    io_lib:format("dix_pwm_tone(~s, ~s, ~s)", [traduzir_expr(Pino), traduzir_expr(FreqHz), traduzir_expr(DuracaoMs)]);
traduzir_expr({call, Nome, [Sda, Scl]}) when Nome == i2c_init; Nome == iniciar_i2c ->
    io_lib:format("dix_i2c_init(~s, ~s)", [traduzir_expr(Sda), traduzir_expr(Scl)]);
traduzir_expr({call, Nome, [Sda, Scl, FreqHz]}) when Nome == i2c_init; Nome == iniciar_i2c ->
    io_lib:format("dix_i2c_init(~s, ~s, ~s)", [traduzir_expr(Sda), traduzir_expr(Scl), traduzir_expr(FreqHz)]);
traduzir_expr({call, Nome, []}) when Nome == i2c_scan; Nome == escanear_i2c ->
    "dix_i2c_scan()";
traduzir_expr({call, Nome, [End, Reg, Val]}) when Nome == i2c_write; Nome == escrever_i2c ->
    io_lib:format("dix_i2c_write(~s, ~s, ~s)", [traduzir_expr(End), traduzir_expr(Reg), traduzir_expr(Val)]);
traduzir_expr({call, Nome, [End, Reg]}) when Nome == i2c_read; Nome == ler_i2c ->
    io_lib:format("dix_i2c_read(~s, ~s)", [traduzir_expr(End), traduzir_expr(Reg)]);
traduzir_expr({call, Nome, [Sck, Mosi, Miso, Cs]}) when Nome == spi_init; Nome == iniciar_spi ->
    io_lib:format("dix_spi_init(~s, ~s, ~s, ~s)",
                  [traduzir_expr(Sck), traduzir_expr(Mosi), traduzir_expr(Miso), traduzir_expr(Cs)]);
traduzir_expr({call, Nome, [Cs, Dado]}) when Nome == spi_transfer; Nome == transferir_spi ->
    io_lib:format("dix_spi_transfer(~s, ~s)", [traduzir_expr(Cs), traduzir_expr(Dado)]);
traduzir_expr({call, Nome, [Tx, Rx, Baud]}) when Nome == uart_init; Nome == iniciar_uart ->
    io_lib:format("dix_uart_init(~s, ~s, ~s)", [traduzir_expr(Tx), traduzir_expr(Rx), traduzir_expr(Baud)]);
traduzir_expr({call, Nome, [Porta, Tx, Rx, Baud]}) when Nome == uart_init; Nome == iniciar_uart ->
    io_lib:format("dix_uart_init(~s, ~s, ~s, ~s)",
                  [traduzir_expr(Porta), traduzir_expr(Tx), traduzir_expr(Rx), traduzir_expr(Baud)]);
traduzir_expr({call, Nome, [Porta, Texto]}) when Nome == uart_send; Nome == enviar_uart ->
    io_lib:format("dix_uart_send(~s, ~s)", [traduzir_expr(Porta), traduzir_expr(Texto)]);
traduzir_expr({call, Nome, [Porta]}) when Nome == uart_recv; Nome == receber_uart ->
    io_lib:format("dix_uart_recv(~s)", [traduzir_expr(Porta)]);
traduzir_expr({call, Nome, [Ssid, Senha]}) when Nome == wifi_connect; Nome == conectar_wifi ->
    io_lib:format("dix_wifi_connect(~s, ~s)", [traduzir_expr(Ssid), traduzir_expr(Senha)]);
traduzir_expr({call, Nome, []}) when Nome == wifi_ip; Nome == ip_wifi ->
    "dix_wifi_ip()";
traduzir_expr({call, Nome, []}) when Nome == wifi_status; Nome == status_wifi ->
    "dix_wifi_status()";
traduzir_expr({call, Nome, []}) when Nome == wifi_disconnect; Nome == desconectar_wifi ->
    "dix_wifi_disconnect()";

%% Cliente HTTP / HTTPS (TLS/SSL) e MQTT v3.1.1 Nativo
traduzir_expr({call, Nome, [JsonArg, ChaveArg]}) when Nome == json_get; Nome == obter_json ->
    io_lib:format("dix_json_get(~s, ~s)", [traduzir_expr(JsonArg), traduzir_expr(ChaveArg)]);
traduzir_expr({call, Nome, [JsonArg, ChaveArg, Padrao]}) when Nome == json_int; Nome == int_json; Nome == json_get; Nome == obter_json ->
    io_lib:format("dix_json_int(~s, ~s, ~s)", [traduzir_expr(JsonArg), traduzir_expr(ChaveArg), traduzir_expr(Padrao)]);
traduzir_expr({call, Nome, [JsonArg, ChaveArg, Padrao]}) when Nome == json_str; Nome == str_json ->
    io_lib:format("dix_json_str(~s, ~s, ~s)", [traduzir_expr(JsonArg), traduzir_expr(ChaveArg), traduzir_expr(Padrao)]);
traduzir_expr({call, Nome, [JsonArg, ChaveArg, Padrao]}) when Nome == json_float; Nome == float_json ->
    io_lib:format("dix_json_float(~s, ~s, ~s)", [traduzir_expr(JsonArg), traduzir_expr(ChaveArg), traduzir_expr(Padrao)]);
traduzir_expr({call, Nome, [JsonArg, ChaveArg, Padrao]}) when Nome == json_bool; Nome == bool_json ->
    io_lib:format("dix_json_bool(~s, ~s, ~s)", [traduzir_expr(JsonArg), traduzir_expr(ChaveArg), traduzir_expr(Padrao)]);
traduzir_expr({call, Nome, [Dados]}) when Nome == json_encode; Nome == para_json ->
    io_lib:format("dix_json_encode(~s)", [traduzir_expr(Dados)]);
traduzir_expr({call, Nome, [Url]}) when Nome == http_get; Nome == obter_http ->
    case eh_alvo_mcu() of
        true  -> io_lib:format("dix_http_client(dix_str('GET'), ~s, dix_str(''))", [traduzir_expr(Url)]);
        false -> io_lib:format("dix_http_client(<<\"GET\">>, ~s, <<\"\">>)", [traduzir_expr(Url)])
    end;
traduzir_expr({call, Nome, [Url, Headers]}) when Nome == http_get; Nome == obter_http; Nome == http_get_headers ->
    case eh_alvo_mcu() of
        true  -> io_lib:format("dix_http_client(dix_str('GET'), ~s, dix_str(''), ~s)", [traduzir_expr(Url), traduzir_expr(Headers)]);
        false -> io_lib:format("dix_http_client(<<\"GET\">>, ~s, <<\"\">>, ~s)", [traduzir_expr(Url), traduzir_expr(Headers)])
    end;
traduzir_expr({call, Nome, [Url, Dados]}) when Nome == http_post; Nome == enviar_http ->
    case eh_alvo_mcu() of
        true  -> io_lib:format("dix_http_client(dix_str('POST'), ~s, ~s)", [traduzir_expr(Url), traduzir_expr(Dados)]);
        false -> io_lib:format("dix_http_client(<<\"POST\">>, ~s, ~s)", [traduzir_expr(Url), traduzir_expr(Dados)])
    end;
traduzir_expr({call, Nome, [Url, Dados, Headers]}) when Nome == http_post; Nome == enviar_http; Nome == http_post_headers ->
    case eh_alvo_mcu() of
        true  -> io_lib:format("dix_http_client(dix_str('POST'), ~s, ~s, ~s)", [traduzir_expr(Url), traduzir_expr(Dados), traduzir_expr(Headers)]);
        false -> io_lib:format("dix_http_client(<<\"POST\">>, ~s, ~s, ~s)", [traduzir_expr(Url), traduzir_expr(Dados), traduzir_expr(Headers)])
    end;
traduzir_expr({call, Nome, [Url, Dados]}) when Nome == http_put; Nome == atualizar_http ->
    case eh_alvo_mcu() of
        true  -> io_lib:format("dix_http_client(dix_str('PUT'), ~s, ~s)", [traduzir_expr(Url), traduzir_expr(Dados)]);
        false -> io_lib:format("dix_http_client(<<\"PUT\">>, ~s, ~s)", [traduzir_expr(Url), traduzir_expr(Dados)])
    end;
traduzir_expr({call, Nome, [Url, Dados, Headers]}) when Nome == http_put; Nome == atualizar_http ->
    case eh_alvo_mcu() of
        true  -> io_lib:format("dix_http_client(dix_str('PUT'), ~s, ~s, ~s)", [traduzir_expr(Url), traduzir_expr(Dados), traduzir_expr(Headers)]);
        false -> io_lib:format("dix_http_client(<<\"PUT\">>, ~s, ~s, ~s)", [traduzir_expr(Url), traduzir_expr(Dados), traduzir_expr(Headers)])
    end;
traduzir_expr({call, Nome, [Url]}) when Nome == http_delete; Nome == deletar_http ->
    case eh_alvo_mcu() of
        true  -> io_lib:format("dix_http_client(dix_str('DELETE'), ~s, dix_str(''))", [traduzir_expr(Url)]);
        false -> io_lib:format("dix_http_client(<<\"DELETE\">>, ~s, <<\"\">>)", [traduzir_expr(Url)])
    end;
traduzir_expr({call, Nome, [Url, Headers]}) when Nome == http_delete; Nome == deletar_http ->
    case eh_alvo_mcu() of
        true  -> io_lib:format("dix_http_client(dix_str('DELETE'), ~s, dix_str(''), ~s)", [traduzir_expr(Url), traduzir_expr(Headers)]);
        false -> io_lib:format("dix_http_client(<<\"DELETE\">>, ~s, <<\"\">>, ~s)", [traduzir_expr(Url), traduzir_expr(Headers)])
    end;
traduzir_expr({call, Nome, [Broker, Porta]}) when Nome == mqtt_connect; Nome == conectar_mqtt ->
    case eh_alvo_mcu() of
        true  -> io_lib:format("dix_mqtt_connect(~s, ~s, dix_str('dix_pico_w'))", [traduzir_expr(Broker), traduzir_expr(Porta)]);
        false -> io_lib:format("dix_mqtt_connect(~s, ~s, <<\"dix_pico_w\">>)", [traduzir_expr(Broker), traduzir_expr(Porta)])
    end;
traduzir_expr({call, Nome, [Broker, Porta, ClientId]}) when Nome == mqtt_connect; Nome == conectar_mqtt ->
    io_lib:format("dix_mqtt_connect(~s, ~s, ~s)", [traduzir_expr(Broker), traduzir_expr(Porta), traduzir_expr(ClientId)]);
traduzir_expr({call, Nome, [Topico, Payload]}) when Nome == mqtt_pub; Nome == publicar_mqtt ->
    io_lib:format("dix_mqtt_pub(~s, ~s)", [traduzir_expr(Topico), traduzir_expr(Payload)]);
traduzir_expr({call, Nome, [Topico]}) when Nome == mqtt_sub; Nome == assinar_mqtt ->
    io_lib:format("dix_mqtt_sub(~s)", [traduzir_expr(Topico)]);
traduzir_expr({call, Nome, []}) when Nome == mqtt_recv; Nome == receber_mqtt ->
    "dix_mqtt_recv()";
traduzir_expr({call, Nome, []}) when Nome == mqtt_disconnect; Nome == desconectar_mqtt ->
    "dix_mqtt_disconnect()";

traduzir_expr({auto_call, Nome, Args}) ->
    traduzir_expr({call, Nome, Args});

traduzir_expr({call, Nome, Args}) ->
    ArgsEfetivos = resolver_args_default_comp(Nome, Args),
    ArgsErlang = string:join([lists:flatten(traduzir_expr(A)) || A <- ArgsEfetivos], ", "),
    case get({dix_local_fun, Nome}) of
        true ->
            io_lib:format("~s(~s)", [capitalizar(Nome), ArgsErlang]);
        _ ->
            io_lib:format("'~s'(~s)", [Nome, ArgsErlang])
    end.

traduzir_spawn_call(NomeFunc, ArgsExpr) ->
    ArgsEfetivos = resolver_args_default_comp(NomeFunc, ArgsExpr),
    ArgsErlang = string:join(["dix_id(" ++ lists:flatten(traduzir_expr(A)) ++ ")" || A <- ArgsEfetivos], ", "),
    case get({dix_local_fun, NomeFunc}) of
        true ->
            io_lib:format("erlang:spawn(fun() -> ~s(~s) end)", [capitalizar(NomeFunc), ArgsErlang]);
        _ ->
            io_lib:format("dix_spawn('~s', [~s])", [NomeFunc, ArgsErlang])
    end.

gerar_helpers_spawn_gvars() ->
    GVars = [Nome || {{dix_is_gvar, Nome}, true} <- get()],
    SharedGVars = [Nome || {{dix_shared_mut_gvar, Nome}, true} <- get()],
    ClausulasConst = [
        lists:flatten(io_lib:format("dix_gvar('~s') -> ~s;~n", [G, get({dix_gvar_const, G})]))
        || G <- GVars, get({dix_gvar_const, G}) =/= undefined
    ],
    case SharedGVars of
        [] ->
            io_lib:format(
                "~s"
                "dix_gvar(K) -> get(K).~n~n"
                "dix_spawn(Fun, Args) ->~n"
                "    erlang:spawn(?MODULE, Fun, Args).~n",
                [lists:flatten(ClausulasConst)]
            );
        _ ->
            Itens = string:join([
                lists:flatten(io_lib:format("{dix_id('dix_gvar__~s'), get('dix_gvar__~s')}", [G, G]))
                || G <- SharedGVars
            ], ", "),
            io_lib:format(
                "~s"
                "dix_gvar(K) -> get(K).~n~n"
                "dix_export_gvars() -> [~s].~n~n"
                "dix_restore_gvars([]) -> ok;~n"
                "dix_restore_gvars([{K, V} | R]) -> put(K, V), dix_restore_gvars(R).~n~n"
                "dix_spawn_entry(GVars, Fun, Args) ->~n"
                "    dix_restore_gvars(GVars),~n"
                "    apply(?MODULE, Fun, Args).~n~n"
                "dix_spawn(Fun, Args) ->~n"
                "    erlang:spawn(?MODULE, dix_spawn_entry, [dix_export_gvars(), dix_id(Fun) | [dix_id(Args)]]).~n",
                [lists:flatten(ClausulasConst), Itens]
            )
    end.

gerar_funcoes_step_mcu(FuncoesBase) ->
    lists:filtermap(fun
        ({fun_block_def, Nome, Params, BlockElements}) when is_list(BlockElements), length(BlockElements) >= 2 ->
            case extrair_fases_loop_mcu(Nome, Params, BlockElements) of
                {ok, [{CorpoPrefixo, WaitExpr}], NextArgs} ->
                    NomeStep = list_to_atom("dix_step__" ++ atom_to_list(Nome)),
                    put({dix_bg_step_fun, Nome}, {NomeStep, length(Params), single, length(Params), 0}),
                    CorpoStep = CorpoPrefixo ++ [{tuple_ret, [WaitExpr, {list_lit, NextArgs}]}],
                    {true, {fun_block_def, NomeStep, Params, CorpoStep}};
                {ok, Fases, NextArgs} when length(Fases) >= 2 ->
                    NomeStep = list_to_atom("dix_step__" ++ atom_to_list(Nome)),
                    CorpoSemTail = lists:sublist(BlockElements, length(BlockElements) - 1),
                    LocaisExtras = [
                        V || V <- lists:usort(coletar_vars_atribuidas(CorpoSemTail)),
                             not lists:member(V, Params),
                             get({dix_is_gvar, V}) =/= true
                    ],
                    ParamsStep = [dix__fase | Params ++ LocaisExtras],
                    put({dix_bg_step_fun, Nome}, {NomeStep, length(ParamsStep), multi, length(Params), length(LocaisExtras)}),
                    ClausulasFases = montar_clausulas_fases_mcu(Fases, 0, Params, LocaisExtras, NextArgs),
                    {true, {fun_block_def, NomeStep, ParamsStep, ClausulasFases}};
                false ->
                    false
            end;
        (_) ->
            false
    end, FuncoesBase).

montar_clausulas_fases_mcu([{StmtsUlt, WaitUlt}], _Idx, _Params, LocaisExtras, NextArgs) ->
    ProxEstado = [0 | NextArgs ++ [{var, L} || L <- LocaisExtras]],
    CorpoFase = StmtsUlt ++ [{tuple_ret, [WaitUlt, {list_lit, ProxEstado}]}],
    [{clause_block, default, CorpoFase}];
montar_clausulas_fases_mcu([{StmtsFase, WaitFase} | Resto], Idx, Params, LocaisExtras, NextArgs) ->
    ProxEstado = [Idx + 1 | [{var, V} || V <- Params ++ LocaisExtras]],
    CorpoFase = StmtsFase ++ [{tuple_ret, [WaitFase, {list_lit, ProxEstado}]}],
    Clausula = {clause_block, {op, '==', {var, dix__fase}, Idx}, CorpoFase},
    [Clausula | montar_clausulas_fases_mcu(Resto, Idx + 1, Params, LocaisExtras, NextArgs)].

extrair_fases_loop_mcu(Nome, Params, BlockElements) ->
    Tam = length(BlockElements),
    Ultimo = lists:last(BlockElements),
    NextArgsOpt = case Ultimo of
        {expr_stmt, {call, Nome, Args}} when length(Args) == length(Params) -> {ok, Args};
        {call, Nome, Args} when length(Args) == length(Params)              -> {ok, Args};
        _ -> false
    end,
    case NextArgsOpt of
        {ok, NextArgs} ->
            CorpoAntesTail = lists:sublist(BlockElements, Tam - 1),
            Fases = dividir_em_sleeps_mcu(CorpoAntesTail, [], []),
            SemSleepAninhado = lists:all(fun({Stmts, _W}) ->
                not contem_chamada_sleep(Stmts)
            end, Fases),
            case SemSleepAninhado andalso Fases =/= [] of
                true  -> {ok, Fases, NextArgs};
                false -> false
            end;
        false ->
            false
    end.

dividir_em_sleeps_mcu([], [], FasesAcc) ->
    case FasesAcc of
        [] -> [{[], 10}];
        _  -> lists:reverse(FasesAcc)
    end;
dividir_em_sleeps_mcu([], StmtsAcc, FasesAcc) ->
    lists:reverse([{lists:reverse(StmtsAcc), 10} | FasesAcc]);
dividir_em_sleeps_mcu([{expr_stmt, {call, SleepFn, [WaitExpr]}} | Resto], StmtsAcc, FasesAcc)
  when SleepFn == sleep; SleepFn == esperar ->
    NovaFase = {lists:reverse(StmtsAcc), WaitExpr},
    dividir_em_sleeps_mcu(Resto, [], [NovaFase | FasesAcc]);
dividir_em_sleeps_mcu([{call, SleepFn, [WaitExpr]} | Resto], StmtsAcc, FasesAcc)
  when SleepFn == sleep; SleepFn == esperar ->
    NovaFase = {lists:reverse(StmtsAcc), WaitExpr},
    dividir_em_sleeps_mcu(Resto, [], [NovaFase | FasesAcc]);
dividir_em_sleeps_mcu([Stmt | Resto], StmtsAcc, FasesAcc) ->
    dividir_em_sleeps_mcu(Resto, [Stmt | StmtsAcc], FasesAcc).

contem_chamada_sleep(Term) when is_tuple(Term) ->
    case Term of
        {call, SleepFn, [_]} when SleepFn == sleep; SleepFn == esperar -> true;
        _ -> contem_chamada_sleep(tuple_to_list(Term))
    end;
contem_chamada_sleep(Lista) when is_list(Lista) ->
    lists:any(fun contem_chamada_sleep/1, Lista);
contem_chamada_sleep(_) ->
    false.

gerar_helpers_bg_step_mcu() ->
    Steps = [
        {Nome, NomeStep, StepArity, Modo, OrigArity, NumExtras}
        || {{dix_bg_step_fun, Nome}, {NomeStep, StepArity, Modo, OrigArity, NumExtras}} <- get()
    ],
    ClausulasHas = [
        lists:flatten(io_lib:format("dix_has_bg_step('~s') -> true;~n", [Nome]))
        || {Nome, _, _, _, _, _} <- Steps
    ] ++ ["dix_has_bg_step(_) -> false.\n\n"],
    ClausulasInit = [
        case Modo of
            single ->
                lists:flatten(io_lib:format("dix_init_bg_args('~s', Args) -> Args;~n", [Nome]));
            multi ->
                VarsIn = [ "P" ++ integer_to_list(I) || I <- lists:seq(1, OrigArity) ],
                ZerosExtras = [ "dix_id(0)" || _ <- lists:seq(1, NumExtras) ],
                PatIn = string:join(VarsIn, ", "),
                ListaOut = string:join(["dix_id(0)" | VarsIn ++ ZerosExtras], ", "),
                lists:flatten(io_lib:format("dix_init_bg_args('~s', [~s]) -> [~s];~n",
                                            [Nome, PatIn, ListaOut]))
        end
        || {Nome, _, _, Modo, OrigArity, NumExtras} <- Steps
    ] ++ ["dix_init_bg_args(_, Args) -> Args.\n\n"],
    ClausulasRun = [
        begin
            VarsArgs = [ "A" ++ integer_to_list(I) || I <- lists:seq(1, StepArity) ],
            ListaPat = string:join(VarsArgs, ", "),
            lists:flatten(io_lib:format("dix_bg_step('~s', [~s]) -> '~s'(~s);~n",
                                        [Nome, ListaPat, NomeStep, ListaPat]))
        end
        || {Nome, NomeStep, StepArity, _, _, _} <- Steps
    ] ++ ["dix_bg_step(_, Args) -> {10, Args}.\n\n"],
    lists:flatten([ClausulasHas, ClausulasInit, ClausulasRun]).

resolver_args_default_comp(Nome, Args) ->
    case Args of
        [] ->
            case get({dix_fun_arity, Nome, 0}) of
                undefined ->
                    case get({dix_fun_default_params, Nome}) of
                        ParamsDef when is_list(ParamsDef), ParamsDef =/= [] ->
                            [{var, P} || P <- ParamsDef];
                        _ ->
                            []
                    end;
                _ ->
                    []
            end;
        _ ->
            Args
    end.

capitalizar(Atomo) ->
    [PrimeiraLetra | Resto] = atom_to_list(Atomo),
    [string:to_upper(PrimeiraLetra) | Resto].

traduzir_out_string_mcu(TextoCru) ->
    Conteudo = case length(TextoCru) >= 2 of
        true  -> lists:sublist(TextoCru, 2, length(TextoCru) - 2);
        false -> TextoCru
    end,
    Partes0 = [P || P <- separar_interpolacoes_mcu(Conteudo), P =/= {texto, ""}],
    Partes = anexar_newline_final_mcu(Partes0),
    Comandos = lists:map(fun
        ({texto, T}) ->
            lists:flatten(io_lib:format("erlang:display('~s')", [escapar_atomo_mcu(T)]));
        ({expr, E}) ->
            lists:flatten(io_lib:format("erlang:display(~s)", [traduzir_expr_interpolada(E)]))
    end, Partes),
    Todos = Comandos ++ ["ok"],
    io_lib:format("begin ~s end", [string:join(Todos, ", ")]).

anexar_newline_final_mcu([]) ->
    [{texto, "\\n"}];
anexar_newline_final_mcu([{texto, T}]) ->
    [{texto, T ++ "\\n"}];
anexar_newline_final_mcu([H]) ->
    [H, {texto, "\\n"}];
anexar_newline_final_mcu([H | R]) ->
    [H | anexar_newline_final_mcu(R)].

separar_interpolacoes_mcu([]) ->
    [];
separar_interpolacoes_mcu(Str) ->
    case string:chr(Str, ${) of
        0 ->
            [{texto, Str}];
        PosAbre ->
            Antes = lists:sublist(Str, 1, PosAbre - 1),
            RestoAposAbre = lists:nthtail(PosAbre, Str),
            case string:chr(RestoAposAbre, $}) of
                0 ->
                    [{texto, Str}];
                PosFecha ->
                    ExprTxt = lists:sublist(RestoAposAbre, 1, PosFecha - 1),
                    RestoFinal = lists:nthtail(PosFecha, RestoAposAbre),
                    [{texto, Antes}, {expr, ExprTxt} | separar_interpolacoes_mcu(RestoFinal)]
            end
    end.

traduzir_string_mcu(TextoCru) ->
    Conteudo = case length(TextoCru) >= 2 of
        true  -> lists:sublist(TextoCru, 2, length(TextoCru) - 2);
        false -> TextoCru
    end,
    ConteudoEsc = escapar_atomo_mcu(Conteudo),
    case re:run(ConteudoEsc, "\\{([^\\}]+)\\}", [global, {capture, all, list}]) of
        nomatch ->
            io_lib:format("dix_str('~s')", [ConteudoEsc]);
        {match, Encontrados} ->
            TextoConcatenado = lists:foldl(fun([Tag, ExprTexto], TxtAtual) ->
                ExprErlang = traduzir_expr_interpolada(ExprTexto),
                Substituto = "') ++ dix_to_string(" ++ ExprErlang ++ ") ++ dix_a2l('",
                string:replace(TxtAtual, Tag, Substituto, all)
            end, ConteudoEsc, Encontrados),
            io_lib:format("(dix_a2l('~s'))", [lists:flatten(TextoConcatenado)])
    end.

traduzir_expr_interpolada(ExprTexto) ->
    case dix_lexer:string(ExprTexto) of
        {ok, Tokens, _} ->
            case dix_parser:parse(Tokens) of
                {ok, [{expr_stmt, ExprAST}]} ->
                    lists:flatten(traduzir_expr(ExprAST));
                _ ->
                    nome_var_atual(list_to_atom(ExprTexto))
            end;
        _ ->
            nome_var_atual(list_to_atom(ExprTexto))
    end.

escapar_atomo_mcu([]) -> [];
escapar_atomo_mcu([$' | R]) -> [$\\, $' | escapar_atomo_mcu(R)];
escapar_atomo_mcu([C | R]) -> [C | escapar_atomo_mcu(R)].

%% Controle de Versão de Variáveis (SSA) e Variáveis Globais/Locais no Erlang compilado
converter_auto_topo_em_chamada({fun_auto_def, NomeF, _ParamsF, InitArgs, _BlockF}) ->
    {expr_stmt, {call, NomeF, InitArgs}};
converter_auto_topo_em_chamada({fun_spawn_def, NomeF, _ParamsF, InitArgs, _BlockF}) ->
    {expr_stmt, {spawn_call, NomeF, InitArgs}};
converter_auto_topo_em_chamada(Outro) ->
    Outro.

registrar_funcoes_topo([]) -> ok;
registrar_funcoes_topo([{Tipo, Nome, Params, _} | R])
  when Tipo == fun_def; Tipo == fun_cond_def; Tipo == fun_block_def ->
    put({dix_fun_arity, Nome, length(Params)}, Params),
    case Params of
        [] -> ok;
        _  -> put({dix_fun_default_params, Nome}, Params)
    end,
    registrar_funcoes_topo(R);
registrar_funcoes_topo([_ | R]) ->
    registrar_funcoes_topo(R).

coletar_vars_atribuidas([]) -> [];
coletar_vars_atribuidas([{assign, NomeVar, _} | R]) ->
    [NomeVar | coletar_vars_atribuidas(R)];
coletar_vars_atribuidas([{assign_multi, NomesVars, _} | R]) ->
    NomesVars ++ coletar_vars_atribuidas(R);
coletar_vars_atribuidas([{clause_block, _, SubBlock} | R]) ->
    coletar_vars_atribuidas(SubBlock) ++ coletar_vars_atribuidas(R);
coletar_vars_atribuidas([{list_iter, _, _, SubBlock} | R]) ->
    coletar_vars_atribuidas(SubBlock) ++ coletar_vars_atribuidas(R);
coletar_vars_atribuidas([_ | R]) ->
    coletar_vars_atribuidas(R).

validar_atribuicao_comp(NomeVar, NomeFunc) ->
    case (get({dix_is_gvar, NomeVar}) == true) andalso (get({dix_is_param, NomeVar}) =/= true) of
        true ->
            io:format("~n[ERRO DE ESCOPO DIX] A variavel global '~s' nao pode ser alterada dentro da funcao '~s' sem ser passada como argumento nos parametros da funcao!~n",
                      [NomeVar, NomeFunc]),
            erlang:error({variavel_global_protegida, NomeVar, NomeFunc});
        false ->
            ok
    end.

registrar_gvars_topo([]) -> ok;
registrar_gvars_topo([{assign, NomeVar, Expr} | R]) ->
    case get({dix_is_gvar, NomeVar}) of
        true ->
            %% Reatribuida mais de uma vez no script principal -> mutavel
            put({dix_shared_mut_gvar, NomeVar}, true),
            erase({dix_gvar_const, NomeVar});
        _ ->
            put({dix_is_gvar, NomeVar}, true),
            case is_integer(Expr) orelse is_boolean(Expr) of
                true  -> put({dix_gvar_const, NomeVar}, lists:flatten(traduzir_expr(Expr)));
                false -> put({dix_shared_mut_gvar, NomeVar}, true)
            end
    end,
    registrar_gvars_topo(R);
registrar_gvars_topo([{assign_multi, NomesVars, _} | R]) ->
    lists:foreach(fun(V) ->
        put({dix_is_gvar, V}, true),
        put({dix_shared_mut_gvar, V}, true)
    end, NomesVars),
    registrar_gvars_topo(R);
registrar_gvars_topo([_ | R]) ->
    registrar_gvars_topo(R).

analisar_mutacao_gvars(_Script, Funcoes) ->
    lists:foreach(fun
        ({Tipo, NomeFunc, Params, Corpo})
          when Tipo == fun_def; Tipo == fun_cond_def; Tipo == fun_block_def ->
            Stmts = case is_list(Corpo) of true -> Corpo; false -> [{expr_stmt, Corpo}] end,
            VarsAtrib = lists:usort(coletar_vars_atribuidas(Stmts)),
            EhLoopInfinito = eh_funcao_loop_infinito(NomeFunc, Stmts),
            lists:foreach(fun(V) ->
                case (get({dix_is_gvar, V}) == true) andalso lists:member(V, Params) of
                    true ->
                        case EhLoopInfinito of
                            true ->
                                %% Em loops tail-recursive (ex: piscar e ler_entrada),
                                %% o estado trafega 100% nos registradores da CPU!
                                ok;
                            false ->
                                put({dix_shared_mut_gvar, V}, true),
                                erase({dix_gvar_const, V})
                        end;
                    false ->
                        ok
                end
            end, VarsAtrib);
        (_) ->
            ok
    end, Funcoes).

eh_funcao_loop_infinito(NomeFunc, Stmts) when is_list(Stmts), Stmts =/= [] ->
    case lists:last(Stmts) of
        {expr_stmt, {call, NomeFunc, _}} -> true;
        {call, NomeFunc, _}              -> true;
        _                                -> false
    end;
eh_funcao_loop_infinito(_, _) ->
    false.

nome_var_atual(Nome) ->
    case get(dix_in_top_fun) of
        true ->
            FuncAtual = get(dix_current_fun),
            case get({dix_var_ver, Nome}) of
                undefined ->
                    case get({dix_is_gvar, Nome}) of
                        true ->
                            case get({dix_gvar_const, Nome}) of
                                undefined -> lists:flatten(io_lib:format("get('dix_gvar__~s')", [Nome]));
                                ConstVal  -> ConstVal
                            end;
                        _ ->
                            io:format("~n[ERRO DE ESCOPO DIX] A variavel '~s' nao existe no escopo da funcao '~s' (variaveis locais so existem dentro da funcao onde foram criadas)!~n",
                                      [Nome, FuncAtual]),
                            erlang:error({variavel_nao_definida_no_escopo, Nome, FuncAtual})
                    end;
                V ->
                    nome_var_ssa(Nome, V)
            end;
        _ ->
            case get({dix_var_ver, Nome}) of
                undefined ->
                    case get({dix_is_gvar, Nome}) of
                        true -> lists:flatten(io_lib:format("get('dix_gvar__~s')", [Nome]));
                        _    -> nome_var_ssa(Nome, 1)
                    end;
                V ->
                    nome_var_ssa(Nome, V)
            end
    end.

inc_ver_var(Nome) ->
    NovoMax = case get({dix_var_max_ver, Nome}) of
        undefined -> 1;
        M         -> M + 1
    end,
    put({dix_var_max_ver, Nome}, NovoMax),
    put({dix_var_ver, Nome}, NovoMax),
    NovoMax.

nome_var_ssa(Nome, Ver) when Ver =< 1 ->
    capitalizar(Nome);
nome_var_ssa(Nome, Ver) ->
    capitalizar(Nome) ++ "__" ++ integer_to_list(Ver).

limpar_vars_ssa() ->
    erase(dix_current_fun),
    lists:foreach(fun
        ({{dix_var_ver, _} = K, _})      -> erase(K);
        ({{dix_var_max_ver, _} = K, _})  -> erase(K);
        ({{dix_is_param, _} = K, _})     -> erase(K);
        ({{dix_is_mut_local, _} = K, _}) -> erase(K);
        (_) -> ok
    end, get()).

garantir_lista(V) when is_atom(V)   -> atom_to_list(V);
garantir_lista(V) when is_binary(V) -> binary_to_list(V);
garantir_lista(V) when is_list(V)   -> V.

limpar_estado_compilador() ->
    erase(dix_current_fun),
    lists:foreach(fun
        ({{dix_mod_alias, _} = K, _})          -> erase(K);
        ({{dix_local_fun, _} = K, _})          -> erase(K);
        ({{dix_var_ver, _} = K, _})            -> erase(K);
        ({{dix_var_max_ver, _} = K, _})        -> erase(K);
        ({{dix_is_gvar, _} = K, _})            -> erase(K);
        ({{dix_gvar_const, _} = K, _})         -> erase(K);
        ({{dix_shared_mut_gvar, _} = K, _})    -> erase(K);
        ({{dix_bg_step_fun, _} = K, _})        -> erase(K);
        ({{dix_is_param, _} = K, _})           -> erase(K);
        ({{dix_is_mut_local, _} = K, _})       -> erase(K);
        ({{dix_fun_arity, _, _} = K, _})       -> erase(K);
        ({{dix_fun_default_params, _} = K, _}) -> erase(K);
        (_) -> ok
    end, get()).

salvar_escopo() ->
    [{K, V} || {K, V} <- get(),
               (is_tuple(K) andalso element(1, K) == dix_local_fun)].

restaurar_escopo(ParesSalvos) ->
    lists:foreach(fun
        ({{dix_local_fun, _} = K, _}) -> erase(K);
        (_) -> ok
    end, get()),
    lists:foreach(fun({K, V}) -> put(K, V) end, ParesSalvos).

expandir_imports([]) -> [];
expandir_imports([{import_mod, CaminhoMod, Selecao, ApelidoMod} | Resto]) ->
    CaminhoReal = resolver_caminho(CaminhoMod),
    case file:read_file(CaminhoReal) of
        {ok, Binario} ->
            Codigo = binary_to_list(Binario) ++ "\n",
            ASTMod0 = case analisar_codigo_dix(CaminhoReal, Codigo) of
                {ok, AstOk} -> AstOk;
                {error, _}  -> halt(1)
            end,
            ASTMod = expandir_imports(ASTMod0),
            DefsModulo = [converter_auto_em_def(N) || N <- ASTMod, eh_definicao(N)],
            NomeBase = list_to_atom(filename:basename(CaminhoReal, ".dix")),
            AliasesMod = case ApelidoMod of
                default -> [NomeBase];
                _       -> [ApelidoMod, NomeBase]
            end,
            lists:foreach(fun(Alias) -> put({dix_mod_alias, Alias}, true) end, AliasesMod),
            WrappersModulo = lists:append([
                criar_wrappers_modulo(Def, AliasesMod) || Def <- DefsModulo
            ]),
            WrappersSelecao = case Selecao of
                all -> [];
                ListaItens when is_list(ListaItens) ->
                    lists:append([
                        criar_wrappers_funcao(NomeOrig, NomeApelido, DefsModulo, AliasesMod)
                        || {NomeOrig, NomeApelido} <- ListaItens
                    ])
            end,
            DefsModulo ++ WrappersModulo ++ WrappersSelecao ++ expandir_imports(Resto);
        {error, Motivo} ->
            erlang:error({erro_ao_compilar_modulo, CaminhoMod, Motivo})
    end;
expandir_imports([Node | Resto]) ->
    [Node | expandir_imports(Resto)].

criar_wrappers_modulo({Tipo, NomeFunc, Params, _Corpo}, AliasesMod)
  when Tipo == fun_def; Tipo == fun_cond_def; Tipo == fun_block_def ->
    ArgsVars = [{var, P} || P <- Params],
    [
        {fun_def,
         list_to_atom(atom_to_list(Alias) ++ "__" ++ atom_to_list(NomeFunc)),
         Params,
         {call, NomeFunc, ArgsVars}}
        || Alias <- AliasesMod
    ];
criar_wrappers_modulo({struct_def, NomeStruct, Campos}, AliasesMod) ->
    ArgsVars = [{var, C} || C <- Campos],
    [
        {fun_def,
         list_to_atom(atom_to_list(Alias) ++ "__" ++ atom_to_list(NomeStruct)),
         Campos,
         {call, NomeStruct, ArgsVars}}
        || Alias <- AliasesMod
    ];
criar_wrappers_modulo(_Outro, _AliasesMod) ->
    [].

criar_wrappers_funcao(NomeOrig, NomeApelido, DefsModulo, AliasesMod) ->
    case buscar_params_funcao(NomeOrig, DefsModulo) of
        undefined -> [];
        Params ->
            ArgsVars = [{var, P} || P <- Params],
            WrapperDireto = case NomeApelido == NomeOrig of
                true  -> [];
                false -> [{fun_def, NomeApelido, Params, {call, NomeOrig, ArgsVars}}]
            end,
            WrappersMod = [
                {fun_def,
                 list_to_atom(atom_to_list(Alias) ++ "__" ++ atom_to_list(NomeApelido)),
                 Params,
                 {call, NomeOrig, ArgsVars}}
                || Alias <- AliasesMod, NomeApelido /= NomeOrig
            ],
            WrapperDireto ++ WrappersMod
    end.

buscar_params_funcao(_Nome, []) -> undefined;
buscar_params_funcao(Nome, [{Tipo, Nome, Params, _Corpo} | _])
  when Tipo == fun_def; Tipo == fun_cond_def; Tipo == fun_block_def ->
    Params;
buscar_params_funcao(Nome, [_ | Resto]) ->
    buscar_params_funcao(Nome, Resto).

deduplicar_funcoes([], _Vistos) -> [];
deduplicar_funcoes([{Tipo, Nome, Params, _} = Node | Resto], Vistos)
  when Tipo == fun_def; Tipo == fun_cond_def; Tipo == fun_block_def ->
    Chave = {Nome, length(Params)},
    case maps:is_key(Chave, Vistos) of
        true  -> deduplicar_funcoes(Resto, Vistos);
        false -> [Node | deduplicar_funcoes(Resto, maps:put(Chave, true, Vistos))]
    end;
deduplicar_funcoes([{struct_def, NomeStruct, _} = Node | Resto], Vistos) ->
    Chave = {struct, NomeStruct},
    case maps:is_key(Chave, Vistos) of
        true  -> deduplicar_funcoes(Resto, Vistos);
        false -> [Node | deduplicar_funcoes(Resto, maps:put(Chave, true, Vistos))]
    end;
deduplicar_funcoes([Node | Resto], Vistos) ->
    [Node | deduplicar_funcoes(Resto, Vistos)].
