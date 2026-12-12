# ============================================================================
# Tratamento e consolidacao das bases SIM e SIH - Brasil (27 UFs), 2015-2024
# Diabetes (CID-10 E10-E14)
# ============================================================================
#
# Versao nacional de sergipe/scripts/tratamento_consolidacao.R. As REGRAS
# sao as mesmas (flags de diabetes, tipagem estrita, IDADE_ANOS, sentinela
# 99, correcao de CP850, chave aproximada de paciente); o que muda e a
# ORGANIZACAO, por causa do volume (cerca de 14 milhoes de obitos e 127
# milhoes de internacoes, contra 1,1 milhao em Sergipe):
#
#   - cada arquivo bruto (SIM: UF x ano; SIH: UF x mes) e tratado e gravado
#     sozinho, de modo que a memoria usada e a do maior arquivo (SIH de Sao
#     Paulo, ~250 mil linhas), nunca a da base inteira;
#   - a base consolidada e um CONJUNTO de arquivos Parquet com o mesmo
#     esquema, lido como uma tabela so por arrow::open_dataset() (ou DuckDB),
#     sem carregar tudo na memoria:
#       dados/consolidado/SIM/<ano>/DO<UF><ano>.parquet
#       dados/consolidado/SIH/<ano>/RD<UF><aa><mm>.parquet
#   - todos os arquivos recebem as mesmas colunas, na mesma ordem e com os
#     mesmos tipos (colunas ausentes em algum arquivo entram como NA);
#   - um erro de conversao em um arquivo nao interrompe os demais: o arquivo
#     e listado no fim e o script termina com codigo de erro;
#   - arquivos ja tratados sao pulados (use --forcar para refazer);
#   - colunas novas: UF_ARQUIVO (UF do arquivo de origem; no SIM, UF de
#     residencia; no SIH, UF do hospital).
#
# A edicao publica (Kaggle) feita para Sergipe nao e gerada aqui.
#
# Uso (na pasta brasil/):
#   Rscript scripts/tratamento_brasil.R                       # tudo o que foi baixado
#   Rscript scripts/tratamento_brasil.R --ufs SE AC --processos 2
#   Rscript scripts/tratamento_brasil.R --sistema SIH --anos 2024 --forcar
#
# Requisitos: install.packages(c("arrow", "dplyr", "stringr", "tidyr", "purrr"))

suppressPackageStartupMessages({
  library(arrow)
  library(dplyr)
  library(stringr)
  library(tidyr)
  library(purrr)
  library(parallel)
})

raiz <- Sys.getenv("COLETA_DIABETES_BRASIL_ROOT", unset = "C:/ColetaDiabetes/brasil")
pasta_brutos <- file.path(raiz, "dados", "brutos")
pasta_consolidado <- file.path(raiz, "dados", "consolidado")

# ----------------------------------------------------------------------------
# Argumentos de linha de comando
# ----------------------------------------------------------------------------
ler_argumentos <- function(args) {
  opcoes <- list(sistema = c("SIM", "SIH"), ufs = NULL, anos = NULL, processos = 1L, forcar = FALSE)
  i <- 1
  while (i <= length(args)) {
    chave <- args[i]
    valores <- character(0)
    j <- i + 1
    while (j <= length(args) && !startsWith(args[j], "--")) { valores <- c(valores, args[j]); j <- j + 1 }
    switch(chave,
      "--sistema"   = { opcoes$sistema <- if (toupper(valores) == "TODOS") c("SIM", "SIH") else toupper(valores) },
      "--ufs"       = { opcoes$ufs <- toupper(valores) },
      "--anos"      = { opcoes$anos <- as.integer(valores) },
      "--processos" = { opcoes$processos <- as.integer(valores) },
      "--forcar"    = { opcoes$forcar <- TRUE },
      stop("Argumento desconhecido: ", chave))
    i <- j
  }
  opcoes
}
opcoes <- ler_argumentos(commandArgs(trailingOnly = TRUE))

# ============================================================================
# Regras de tratamento (identicas as de Sergipe)
# ============================================================================
cid_diabetes <- "E1[0-4]"
contem_diabetes <- function(x) str_detect(replace_na(as.character(x), ""), cid_diabetes)

vazio_para_na <- function(df) {
  for (col in names(df)) {
    if (is.character(df[[col]])) {
      x <- df[[col]]
      x[!is.na(x) & trimws(x) == ""] <- NA_character_
      df[[col]] <- x
    }
  }
  df
}

para_data_dmy <- function(x) as.Date(x, format = "%d%m%Y")
para_data_ymd <- function(x) as.Date(x, format = "%Y%m%d")
para_inteiro  <- function(x) as.integer(x)
para_decimal  <- function(x) as.numeric(x)

converter_estrito <- function(df, cols, conversor, rotulo) {
  for (col in cols) {
    if (!col %in% names(df)) stop("Coluna inexistente: ", col)
    original <- df[[col]]
    if (is.numeric(original) && !identical(conversor, para_data_dmy) && !identical(conversor, para_data_ymd)) {
      convertido <- suppressWarnings(conversor(original))
    } else {
      convertido <- suppressWarnings(conversor(as.character(original)))
    }
    falhas <- !is.na(original) & is.na(convertido)
    if (any(falhas)) {
      exemplos <- paste(head(unique(original[falhas]), 5), collapse = ", ")
      stop(sprintf("%s: %d valor(es) nao convertido(s) para %s (ex.: %s)", col, sum(falhas), rotulo, exemplos))
    }
    df[[col]] <- convertido
  }
  df
}

corrigir_cp850 <- function(x) {
  bytes_latin1 <- iconv(x, from = "UTF-8", to = "latin1")
  corrigido <- iconv(bytes_latin1, from = "CP850", to = "UTF-8")
  ifelse(is.na(corrigido), x, corrigido)
}

anos_completos <- function(nasc, ref) {
  idade <- as.integer(format(ref, "%Y")) - as.integer(format(nasc, "%Y"))
  idade - as.integer(format(ref, "%m%d") < format(nasc, "%m%d"))
}

contar_validacao <- function(idade_anos, nasc, ref) {
  calc <- anos_completos(nasc, ref)
  ok <- !is.na(calc) & !is.na(idade_anos)
  c(comparaveis = sum(ok), iguais = sum(calc[ok] == idade_anos[ok]),
    ate_1_ano = sum(abs(calc[ok] - idade_anos[ok]) <= 1))
}

# Causas associadas a partir de LINHAII ("*COD1*COD2*..."): mesmos valores
# da versao de Sergipe (partes entre "*" que nao sao vazias nem so espacos),
# mas vetorizado, porque o SIM nacional tem ~14 milhoes de linhas.
PADRAO_PARTE <- "[^*]*[^*[:space:]][^*]*"
causa_associada_1 <- function(x) str_extract(x, PADRAO_PARTE)
causa_associada_2 <- function(x) str_extract(str_remove(x, PADRAO_PARTE), PADRAO_PARTE)

# Colunas tipadas
sim_datas <- c("DTOBITO", "DTNASC", "DTATESTADO", "DTINVESTIG", "DTCADASTRO", "DTRECEBIM",
               "DTRECORIGA", "DTCADINV", "DTCONINV", "DTCADINF", "DTCONCASO")
sim_inteiros <- c("CONTADOR", "IDADEMAE", "QTDFILVIVO", "QTDFILMORT", "SEMAGESTAC", "PESO",
                  "DIFDATA", "NUDIASOBCO", "NUDIASOBIN", "NUDIASINF")
sim_sentinela_99 <- c("QTDFILVIVO", "QTDFILMORT", "SEMAGESTAC")
derivadas_sim <- c("ANO_ARQUIVO", "UF_ARQUIVO", "DIABETES_CAUSA_BASICA", "DIABETES_PARTE1_LINHAS",
                   "DIABETES_PARTE2_ASSOCIADA", "DIABETES_QUALQUER", "CAUSA_ASSOCIADA_1",
                   "CAUSA_ASSOCIADA_2", "IDADE_ANOS")

sih_datas <- c("NASC", "DT_INTER", "DT_SAIDA", "GESTOR_DT")
sih_inteiros <- c("ANO_CMPT", "MES_CMPT", "UTI_MES_IN", "UTI_MES_AN", "UTI_MES_AL", "UTI_MES_TO",
                  "UTI_INT_IN", "UTI_INT_AN", "UTI_INT_AL", "UTI_INT_TO", "DIAR_ACOM", "QT_DIARIAS",
                  "IDADE", "DIAS_PERM", "NUM_FILHOS", "TOT_PT_SP", "SEQUENCIA", "RUBRICA")
sih_decimais <- c("VAL_SH", "VAL_SP", "VAL_SADT", "VAL_RN", "VAL_ACOMP", "VAL_ORTP", "VAL_SANGUE",
                  "VAL_SADTSR", "VAL_TRANSP", "VAL_OBSANG", "VAL_PED1AC", "VAL_TOT", "VAL_UTI",
                  "US_TOT", "VAL_SH_FED", "VAL_SP_FED", "VAL_SH_GES", "VAL_SP_GES", "VAL_UCI")
sih_tipados <- c(sih_datas, sih_inteiros, sih_decimais, "MORTE")
derivadas_sih <- c("ANO_ARQUIVO", "MES_ARQUIVO", "UF_ARQUIVO", "DIABETES_DIAG_PRINC", "DIABETES_DIAG_SEC",
                   "DIABETES_QUALQUER", "CHAVE_PACIENTE", "CONTINUACAO_INTERNACAO_LONGA", "IDADE_ANOS")

# Garante as mesmas colunas, na mesma ordem, em todos os arquivos.
completar_colunas <- function(df, colunas_brutas, derivadas) {
  for (col in setdiff(colunas_brutas, names(df))) df[[col]] <- NA_character_
  extras <- setdiff(names(df), c(colunas_brutas, derivadas))
  if (length(extras)) stop("Colunas fora do esquema: ", paste(extras, collapse = ", "))
  df[, c(colunas_brutas, derivadas)]
}

# ----------------------------------------------------------------------------
# SIM: um arquivo = uma UF x um ano
# ----------------------------------------------------------------------------
tratar_sim <- function(df, uf, ano, colunas_brutas) {
  for (col in names(df)) if (!is.character(df[[col]])) df[[col]] <- as.character(df[[col]])
  df <- vazio_para_na(df)
  for (col in setdiff(c(sim_datas, sim_inteiros, "LINHAA", "LINHAB", "LINHAC", "LINHAD", "LINHAII"), names(df)))
    df[[col]] <- NA_character_

  parte1 <- contem_diabetes(df$LINHAA) | contem_diabetes(df$LINHAB) |
            contem_diabetes(df$LINHAC) | contem_diabetes(df$LINHAD)
  df$DIABETES_CAUSA_BASICA <- contem_diabetes(df$CAUSABAS)
  df$DIABETES_PARTE1_LINHAS <- parte1
  df$DIABETES_PARTE2_ASSOCIADA <- contem_diabetes(df$LINHAII)
  df$DIABETES_QUALQUER <- df$DIABETES_CAUSA_BASICA | df$DIABETES_PARTE1_LINHAS | df$DIABETES_PARTE2_ASSOCIADA
  df$CAUSA_ASSOCIADA_1 <- causa_associada_1(df$LINHAII)
  df$CAUSA_ASSOCIADA_2 <- causa_associada_2(df$LINHAII)

  df <- converter_estrito(df, sim_datas, para_data_dmy, "Date (ddmmaaaa)")
  df <- converter_estrito(df, sim_inteiros, para_inteiro, "integer")
  sentinelas <- vapply(sim_sentinela_99, function(col) sum(df[[col]] == 99L, na.rm = TRUE), numeric(1))
  for (col in sim_sentinela_99) df[[col]][!is.na(df[[col]]) & df[[col]] == 99L] <- NA_integer_

  unidade <- substr(df$IDADE, 1, 1)
  quantidade <- suppressWarnings(as.integer(substr(df$IDADE, 2, 3)))
  df$IDADE_ANOS <- case_when(unidade == "4" ~ quantidade, unidade == "5" ~ 100L + quantidade,
                             unidade %in% c("0", "1", "2", "3") ~ 0L, TRUE ~ NA_integer_)
  df$ANO_ARQUIVO <- as.integer(ano)
  df$UF_ARQUIVO <- uf

  list(df = completar_colunas(df, colunas_brutas, derivadas_sim),
       estat = c(linhas = nrow(df), diabetes_qualquer = sum(df$DIABETES_QUALQUER),
                 diabetes_causa_basica = sum(df$DIABETES_CAUSA_BASICA),
                 sentinelas_99 = sum(sentinelas),
                 contar_validacao(df$IDADE_ANOS, df$DTNASC, df$DTOBITO)))
}

# ----------------------------------------------------------------------------
# SIH: um arquivo = uma UF (do hospital) x um mes
# ----------------------------------------------------------------------------
tratar_sih <- function(df, uf, ano, mes, colunas_brutas) {
  for (col in setdiff(names(df), sih_tipados)) if (!is.character(df[[col]])) df[[col]] <- as.character(df[[col]])
  df <- vazio_para_na(df)
  for (col in setdiff(c(sih_tipados, "AUD_JUST", "SIS_JUST", paste0("DIAGSEC", 1:9)), names(df)))
    df[[col]] <- NA_character_

  df$CHAVE_PACIENTE <- paste(df$NASC, df$SEXO, df$MUNIC_RES, sep = "_")
  df$CONTINUACAO_INTERNACAO_LONGA <- as.character(df$IDENT) == "5"

  df <- converter_estrito(df, sih_datas, para_data_ymd, "Date (aaaammdd)")
  df <- converter_estrito(df, sih_inteiros, para_inteiro, "integer")
  df <- converter_estrito(df, sih_decimais, para_decimal, "double")
  morte <- as.character(df$MORTE)
  if (any(!morte %in% c("0", "1", NA))) stop("MORTE com valores fora de 0/1")
  df$MORTE <- morte == "1"
  for (col in c("AUD_JUST", "SIS_JUST")) df[[col]] <- corrigir_cp850(df[[col]])

  sec <- rep(FALSE, nrow(df))
  for (col in paste0("DIAGSEC", 1:9)) sec <- sec | contem_diabetes(df[[col]])
  df$DIABETES_DIAG_PRINC <- contem_diabetes(df$DIAG_PRINC)
  df$DIABETES_DIAG_SEC <- sec
  df$DIABETES_QUALQUER <- df$DIABETES_DIAG_PRINC | df$DIABETES_DIAG_SEC

  df$IDADE_ANOS <- case_when(df$COD_IDADE == "4" ~ df$IDADE, df$COD_IDADE == "5" ~ 100L + df$IDADE,
                             df$COD_IDADE %in% c("2", "3") ~ 0L, TRUE ~ NA_integer_)
  df$ANO_ARQUIVO <- as.integer(ano)
  df$MES_ARQUIVO <- as.integer(mes)
  df$UF_ARQUIVO <- uf

  list(df = completar_colunas(df, colunas_brutas, derivadas_sih),
       estat = c(linhas = nrow(df), diabetes_qualquer = sum(df$DIABETES_QUALQUER),
                 diabetes_diag_princ = sum(df$DIABETES_DIAG_PRINC),
                 contar_validacao(df$IDADE_ANOS, df$NASC, df$DT_INTER)))
}

# Uma tarefa: le, trata e grava um arquivo; nunca interrompe as demais.
processar_arquivo <- function(tarefa, colunas_brutas) {
  inicio <- Sys.time()
  res <- tryCatch({
    bruto <- as.data.frame(read_parquet(tarefa$entrada))
    r <- if (tarefa$sistema == "SIM") tratar_sim(bruto, tarefa$uf, tarefa$ano, colunas_brutas)
         else tratar_sih(bruto, tarefa$uf, tarefa$ano, tarefa$mes, colunas_brutas)
    dir.create(dirname(tarefa$saida), recursive = TRUE, showWarnings = FALSE)
    temporario <- paste0(tarefa$saida, ".parcial")
    write_parquet(r$df, temporario)
    file.rename(temporario, tarefa$saida)
    c(as.list(r$estat), erro = NA_character_)
  }, error = function(e) list(erro = conditionMessage(e)))
  c(list(sistema = tarefa$sistema, uf = tarefa$uf, ano = tarefa$ano, mes = tarefa$mes,
         arquivo = basename(tarefa$entrada),
         segundos = round(as.numeric(difftime(Sys.time(), inicio, units = "secs")), 1)), res)
}

# ============================================================================
# Execucao
# ============================================================================
listar_tarefas <- function(sistema) {
  arquivos <- list.files(file.path(pasta_brutos, sistema), pattern = "\\.parquet$", recursive = TRUE, full.names = TRUE)
  nomes <- basename(arquivos)
  if (sistema == "SIM") {
    uf <- substr(nomes, 3, 4); ano <- as.integer(substr(nomes, 5, 8)); mes <- NA_integer_
  } else {
    uf <- substr(nomes, 3, 4); ano <- 2000L + as.integer(substr(nomes, 5, 6)); mes <- as.integer(substr(nomes, 7, 8))
  }
  tarefas <- tibble(sistema = sistema, uf = uf, ano = ano, mes = mes, entrada = arquivos,
                    saida = file.path(pasta_consolidado, sistema, ano, nomes))
  if (!is.null(opcoes$ufs)) tarefas <- filter(tarefas, uf %in% opcoes$ufs)
  if (!is.null(opcoes$anos)) tarefas <- filter(tarefas, ano %in% opcoes$anos)
  arrange(tarefas, ano, uf, mes)
}

# Esquema de colunas brutas: uniao das colunas de TODOS os arquivos brutos do
# sistema, na ordem em que aparecem (2015 primeiro). Fica registrado em
# dados/consolidado/esquema_<SIS>.txt; se uma coleta posterior trouxer
# colunas novas, o script para e pede --forcar (para refazer tudo com o
# mesmo esquema).
definir_esquema <- function(sistema) {
  todos <- sort(list.files(file.path(pasta_brutos, sistema), pattern = "\\.parquet$", recursive = TRUE, full.names = TRUE))
  colunas <- character(0)
  for (a in todos) colunas <- union(colunas, names(open_dataset(a)$schema))
  arquivo_esquema <- file.path(pasta_consolidado, paste0("esquema_", sistema, ".txt"))
  if (file.exists(arquivo_esquema) && !opcoes$forcar) {
    anterior <- readLines(arquivo_esquema)
    novas <- setdiff(colunas, anterior)
    if (length(novas)) stop(sistema, ": colunas novas nos dados brutos (", paste(novas, collapse = ", "),
                            "). Rode de novo com --forcar para refazer todos os arquivos com o novo esquema.")
    colunas <- anterior
  }
  dir.create(pasta_consolidado, recursive = TRUE, showWarnings = FALSE)
  writeLines(colunas, arquivo_esquema)
  colunas
}

inicio_total <- Sys.time()
dir.create(file.path(raiz, "logs"), showWarnings = FALSE)
log_csv <- file.path(raiz, "logs", paste0("tratamento_", format(Sys.time(), "%Y%m%d_%H%M%S"), ".csv"))
resultados <- list()

for (sistema in opcoes$sistema) {
  tarefas <- listar_tarefas(sistema)
  if (!nrow(tarefas)) { cat(sistema, ": nenhum arquivo bruto encontrado\n"); next }
  colunas_brutas <- definir_esquema(sistema)
  pendentes <- if (opcoes$forcar) tarefas else filter(tarefas, !file.exists(saida))
  cat(sprintf("== %s: %d arquivos (%d ja tratados), %d coluna(s) brutas no esquema, %d processo(s) ==\n",
              sistema, nrow(tarefas), nrow(tarefas) - nrow(pendentes), length(colunas_brutas), opcoes$processos))
  if (!nrow(pendentes)) next
  lista <- split(pendentes, seq_len(nrow(pendentes)))

  if (opcoes$processos > 1) {
    cl <- makePSOCKcluster(opcoes$processos)
    clusterEvalQ(cl, suppressPackageStartupMessages({
      library(arrow); library(dplyr); library(stringr); library(tidyr); library(purrr) }))
    clusterExport(cl, setdiff(ls(globalenv()), "cl"), envir = globalenv())
    res <- parLapplyLB(cl, lista, processar_arquivo, colunas_brutas = colunas_brutas)
    stopCluster(cl)
  } else {
    res <- lapply(lista, processar_arquivo, colunas_brutas = colunas_brutas)
  }
  resultados[[sistema]] <- bind_rows(lapply(res, as_tibble))
}

if (!length(resultados)) quit(status = 0)
tabela <- bind_rows(resultados)
write.csv(tabela, log_csv, row.names = FALSE, fileEncoding = "UTF-8", na = "")

# ----------------------------------------------------------------------------
# Resumo
# ----------------------------------------------------------------------------
erros <- filter(tabela, !is.na(erro))
ok <- filter(tabela, is.na(erro))
cat("\nResumo dos arquivos tratados nesta execucao (por UF):\n")
if (nrow(ok)) {
  resumo <- ok %>% group_by(sistema, uf) %>%
    summarise(arquivos = n(), registros = sum(linhas), diabetes = sum(diabetes_qualquer),
              pct = round(100 * diabetes / registros, 2), segundos = sum(segundos), .groups = "drop")
  print(as.data.frame(resumo), row.names = FALSE)
  for (s in unique(ok$sistema)) {
    v <- filter(ok, sistema == s)
    cat(sprintf("  Validacao %s: IDADE_ANOS igual a idade pelas datas em %.2f%% e com diferenca <= 1 ano em %.2f%% de %d registros comparaveis\n",
                s, 100 * sum(v$iguais) / sum(v$comparaveis), 100 * sum(v$ate_1_ano) / sum(v$comparaveis), sum(v$comparaveis)))
  }
  if ("sentinelas_99" %in% names(ok))
    cat(sprintf("  SIM: %d valor(es) 99 (ignorado) -> NA em QTDFILVIVO, QTDFILMORT e SEMAGESTAC\n",
                sum(ok$sentinelas_99, na.rm = TRUE)))
}
cat(sprintf("Tempo total: %.1f min | log: %s\n", as.numeric(difftime(Sys.time(), inicio_total, units = "mins")), log_csv))
if (nrow(erros)) {
  cat("\nARQUIVOS COM ERRO (nao gravados):\n")
  for (i in seq_len(nrow(erros))) cat(sprintf("  - %s: %s\n", erros$arquivo[i], erros$erro[i]))
  quit(status = 1)
}
