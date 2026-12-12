# ============================================================================
# Agregacao por municipio e por UF de residencia - Brasil, 2015-2024
# ============================================================================
#
# Versao nacional de sergipe/scripts/agregacao_municipios.R, com as mesmas
# colunas de saida (quantidade e proporcao, dois criterios lado a lado):
#   SIM: qualquer mencao (DIABETES_QUALQUER) e causa basica (DIABETES_CAUSA_BASICA)
#   SIH: qualquer mencao (DIABETES_QUALQUER) e diagnostico principal (DIABETES_DIAG_PRINC)
#
# As contagens sao feitas pelo arrow direto nos arquivos de
# dados/consolidado/ (open_dataset): so a tabela agregada (municipio x ano)
# vai para a memoria.
#
# Diferencas em relacao a Sergipe:
#   - no SIH nacional estao as internacoes de todos os hospitais do pais,
#     entao entram os residentes internados fora do proprio estado; nao ha
#     exclusao de nao residentes;
#   - codigos de municipio "ignorado" (UF0000) e "ignorado ou exterior"
#     (000000) ficam como linhas proprias (IGNORADO = TRUE);
#   - codigos marcados no CADMUN como transferidos ou extintos sao somados ao
#     municipio sucessor;
#   - codigos que nao constam do CADMUN sao mantidos (FORA_DA_TABELA = TRUE)
#     e listados na execucao, nunca descartados.
#
# Uso (na pasta brasil/):
#   source("scripts/agregacao_brasil.R")  -> so define as funcoes
#   Rscript scripts/agregacao_brasil.R    -> grava dados/agregados/:
#     SIM_diabetes_municipio_ano_2015_2024.csv/.parquet
#     SIH_diabetes_municipio_ano_2015_2024.csv/.parquet
#     SIM_diabetes_uf_ano_2015_2024.csv/.parquet
#     SIH_diabetes_uf_ano_2015_2024.csv/.parquet
#
# Taxas por 100 mil habitantes: adicionar_populacao(), com o mesmo contrato
# da parte de Sergipe (COD_IBGE com 7 digitos, ANO, POPULACAO).
#
# Requisitos: install.packages(c("arrow", "dplyr", "tidyr", "foreign"))

suppressPackageStartupMessages({
  library(arrow)
  library(dplyr)
  library(tidyr)
})

ANOS_ANALISE <- 2015:2024
REGIOES <- c("1" = "Norte", "2" = "Nordeste", "3" = "Sudeste", "4" = "Sul", "5" = "Centro-Oeste")
PADRAO_CONTAGEM <- "^(OBITOS|INTERNACOES)_"

# ----------------------------------------------------------------------------
# Tabela de municipios
# ----------------------------------------------------------------------------
# Base: lista oficial do IBGE (dicionarios/ibge_municipios.json, baixada pela
# coleta), que inclui os municipios criados depois da ultima atualizacao do
# CADMUN do DATASUS (ex.: Pescaria Brava/SC e Paraiso das Aguas/MS, de 2013).
# Do CADMUN vem: regiao de saude, capital, os codigos de "municipio ignorado"
# (UF0000 e 000000) e os sucessores de codigos transferidos ou extintos.
# Os sistemas usam o codigo de 6 digitos (sem o digito verificador).
carregar_municipios_br <- function(raiz) {
  pasta <- file.path(raiz, "dicionarios", "SIM", "cid10_docs", "TABELAS")
  cad <- foreign::read.dbf(file.path(pasta, "CADMUN.DBF"), as.is = TRUE)
  ibge <- jsonlite::fromJSON(file.path(raiz, "dicionarios", "ibge_municipios.json"))
  ufs <- foreign::read.dbf(file.path(pasta, "TABUF.DBF"), as.is = TRUE)

  ativos <- tibble(
    CODMUN    = substr(as.character(ibge$`municipio-id`), 1, 6),
    COD_IBGE  = as.character(ibge$`municipio-id`),
    MUNICIPIO = ibge$`municipio-nome`,
    UF_COD    = as.character(ibge$`UF-id`),
    UF        = ibge$`UF-sigla`,
    REGIAO    = ibge$`regiao-nome`,
    SITUACAO  = "ATIVO", SUCESSOR = NA_character_, IGNORADO = FALSE
  ) %>%
    left_join(tibble(CODMUN = cad$MUNCOD, REGIAO_SAUDE = as.character(cad$RSAUDCOD), CAPITAL = cad$CAPITAL == "S"),
              by = "CODMUN") %>%
    mutate(CAPITAL = coalesce(CAPITAL, FALSE))

  outros <- tibble(
    CODMUN = cad$MUNCOD, COD_IBGE = cad$MUNCODDV,
    MUNICIPIO = iconv(cad$MUNNOME, from = "CP850", to = "UTF-8"),
    UF_COD = substr(cad$MUNCOD, 1, 2),
    UF = ufs$SIGLA_UF[match(substr(cad$MUNCOD, 1, 2), ufs$CODIGO)],
    REGIAO = unname(REGIOES[substr(cad$MUNCOD, 1, 1)]),
    SITUACAO = cad$SITUACAO, SUCESSOR = substr(cad$SUCESSOR, 1, 6),
    IGNORADO = cad$SITUACAO == "IGNOR", REGIAO_SAUDE = as.character(cad$RSAUDCOD), CAPITAL = FALSE
  ) %>% filter(SITUACAO %in% c("IGNOR", "TRANS", "EXTIN"), !CODMUN %in% ativos$CODMUN)

  bind_rows(ativos, outros) %>%
    select(CODMUN, COD_IBGE, MUNICIPIO, UF_COD, UF, REGIAO, REGIAO_SAUDE, CAPITAL, SITUACAO, SUCESSOR, IGNORADO) %>%
    arrange(CODMUN)
}

# O Distrito Federal e um unico municipio (Brasilia, 530010); os codigos de
# regioes administrativas (53xxxx) que aparecem nos sistemas sao somados a ele.
normalizar_codmun <- function(cod) {
  ifelse(!is.na(cod) & substr(cod, 1, 2) == "53" & !cod %in% c("530000", "530010"), "530010", cod)
}

# ----------------------------------------------------------------------------
# Agregacao por municipio e ano, direto nos arquivos consolidados
# ----------------------------------------------------------------------------
# ds: arrow Dataset; col_mun: coluna do municipio de residencia;
# flags: c(SUFIXO = "COLUNA_FLAG"); prefixo: "OBITOS" ou "INTERNACOES"
agregar_municipio_ano_br <- function(ds, col_mun, flags, prefixo, municipios) {
  col_total <- paste0(prefixo, "_TOTAL")
  col_flags <- paste0(prefixo, "_", names(flags))

  expr <- c(list(rlang::expr(n())),
            lapply(unname(flags), function(f) rlang::expr(sum(as.integer(!!rlang::sym(f)), na.rm = TRUE))))
  names(expr) <- c(col_total, col_flags)
  bruto <- ds %>%
    select(all_of(c(col_mun, "ANO_ARQUIVO", unname(flags)))) %>%
    group_by(CODMUN = !!rlang::sym(col_mun), ANO = ANO_ARQUIVO) %>%
    summarise(!!!expr, .groups = "drop") %>%
    collect() %>%
    mutate(CODMUN = coalesce(CODMUN, "000000"), ANO = as.integer(ANO))

  total_base <- ds %>% count() %>% collect() %>% pull(n)
  stopifnot(sum(bruto[[col_total]]) == total_base)

  df_rae <- bruto %>% filter(normalizar_codmun(CODMUN) != CODMUN)
  if (nrow(df_rae))
    cat(sprintf("  %s: %d registro(s) com codigo de regiao administrativa do DF somados a Brasilia (530010)\n",
                prefixo, sum(df_rae[[col_total]])))
  bruto$CODMUN <- normalizar_codmun(bruto$CODMUN)

  # codigos transferidos/extintos -> sucessor
  sucessao <- municipios %>% filter(SITUACAO %in% c("TRANS", "EXTIN"), !is.na(SUCESSOR))
  remapeados <- bruto %>% filter(CODMUN %in% sucessao$CODMUN)
  if (nrow(remapeados))
    cat(sprintf("  %s: %d registro(s) com codigo transferido/extinto somados ao sucessor\n",
                prefixo, sum(remapeados[[col_total]])))
  bruto$CODMUN <- ifelse(bruto$CODMUN %in% sucessao$CODMUN,
                         sucessao$SUCESSOR[match(bruto$CODMUN, sucessao$CODMUN)], bruto$CODMUN)

  validos <- municipios %>% filter(SITUACAO %in% c("ATIVO", "IGNOR"))
  fora <- bruto %>% filter(!CODMUN %in% validos$CODMUN)
  if (nrow(fora))
    cat(sprintf("  %s: %d registro(s) com %d codigo(s) fora do CADMUN, mantidos como FORA_DA_TABELA: %s\n",
                prefixo, sum(fora[[col_total]]), n_distinct(fora$CODMUN),
                paste(head(sort(unique(fora$CODMUN)), 10), collapse = ", ")))

  zeros <- setNames(as.list(rep(0L, length(c(col_total, col_flags)))), c(col_total, col_flags))
  anual <- bruto %>%
    group_by(CODMUN, ANO) %>%
    summarise(across(all_of(c(col_total, col_flags)), ~ as.integer(sum(.x))), .groups = "drop") %>%
    complete(CODMUN = validos$CODMUN, ANO = ANOS_ANALISE, fill = zeros) %>%
    left_join(select(municipios, -SITUACAO, -SUCESSOR), by = "CODMUN") %>%
    mutate(FORA_DA_TABELA = is.na(COD_IBGE),
           UF_COD = coalesce(UF_COD, substr(CODMUN, 1, 2)),
           IGNORADO = coalesce(IGNORADO, FALSE)) %>%
    calcular_proporcoes() %>%
    relocate(COD_IBGE, MUNICIPIO, UF_COD, UF, REGIAO, REGIAO_SAUDE, CAPITAL, IGNORADO, FORA_DA_TABELA, .after = CODMUN) %>%
    arrange(CODMUN, ANO)

  stopifnot(sum(anual[[col_total]]) == total_base)
  anual
}

calcular_proporcoes <- function(df) {
  col_total <- grep(paste0(PADRAO_CONTAGEM, "TOTAL$"), names(df), value = TRUE)
  for (col in grep(paste0(PADRAO_CONTAGEM, "DIABETES_"), names(df), value = TRUE)) {
    df[[sub(PADRAO_CONTAGEM, "PROP_", col)]] <- ifelse(df[[col_total]] > 0, 100 * df[[col]] / df[[col_total]], NA_real_)
  }
  df
}

# UF de residencia x ano (inclui a linha "ignorado" de cada UF; o codigo
# 000000, sem UF, fica com UF_COD "00")
agregar_uf_ano <- function(anual) {
  anual %>%
    group_by(UF_COD, UF, REGIAO, ANO) %>%
    summarise(across(matches(paste0(PADRAO_CONTAGEM, "(TOTAL|DIABETES_)")), sum), .groups = "drop") %>%
    calcular_proporcoes() %>%
    arrange(UF_COD, ANO)
}

resumir_periodo <- function(anual, chaves = c("CODMUN", "COD_IBGE", "MUNICIPIO", "UF", "REGIAO", "IGNORADO", "FORA_DA_TABELA")) {
  anual %>%
    group_by(across(all_of(intersect(chaves, names(anual))))) %>%
    summarise(across(matches(PADRAO_CONTAGEM), sum),
              across(any_of("POPULACAO"), sum, .names = "PESSOAS_ANO"), .groups = "drop") %>%
    calcular_proporcoes() %>%
    { if ("PESSOAS_ANO" %in% names(.)) calcular_taxas(., "PESSOAS_ANO") else . }
}

# ----------------------------------------------------------------------------
# Populacao (etapa futura) -> taxas por 100 mil habitantes
# ----------------------------------------------------------------------------
adicionar_populacao <- function(anual, populacao) {
  faltando <- setdiff(c("COD_IBGE", "ANO", "POPULACAO"), names(populacao))
  if (length(faltando)) stop("Tabela de populacao sem as colunas: ", paste(faltando, collapse = ", "))
  populacao <- transmute(populacao, COD_IBGE = as.character(COD_IBGE), ANO = as.integer(ANO),
                         POPULACAO = as.numeric(POPULACAO))
  if (anyDuplicated(populacao[, c("COD_IBGE", "ANO")])) stop("Populacao com municipio/ano duplicado")
  esperados <- anual %>% filter(!IGNORADO, !FORA_DA_TABELA) %>% distinct(COD_IBGE, ANO)
  sem_pop <- anti_join(esperados, populacao, by = c("COD_IBGE", "ANO"))
  if (nrow(sem_pop)) stop(nrow(sem_pop), " combinacoes municipio/ano sem populacao")
  anual %>% left_join(populacao, by = c("COD_IBGE", "ANO")) %>% calcular_taxas("POPULACAO")
}

calcular_taxas <- function(df, denominador) {
  for (col in grep(paste0(PADRAO_CONTAGEM, "DIABETES_"), names(df), value = TRUE)) {
    taxa <- paste0(sub("^OBITOS_", "TAXA_", sub("^INTERNACOES_", "TAXA_INTERNACAO_", col)), "_100MIL")
    df[[taxa]] <- 1e5 * df[[col]] / df[[denominador]]
  }
  df
}

# ----------------------------------------------------------------------------
# Execucao direta
# ----------------------------------------------------------------------------
if (sys.nframe() == 0L) {
  raiz <- Sys.getenv("COLETA_DIABETES_BRASIL_ROOT", unset = "C:/ColetaDiabetes/brasil")
  saida <- file.path(raiz, "dados", "agregados")
  dir.create(saida, recursive = TRUE, showWarnings = FALSE)
  municipios <- carregar_municipios_br(raiz)

  salvar <- function(df, nome) {
    write.csv(df, file.path(saida, paste0(nome, ".csv")), row.names = FALSE, fileEncoding = "UTF-8", na = "")
    write_parquet(df, file.path(saida, paste0(nome, ".parquet")))
  }
  ufs_na_base <- function(ds) ds %>% distinct(UF_ARQUIVO) %>% collect() %>% pull() %>% sort()

  sim <- open_dataset(file.path(raiz, "dados", "consolidado", "SIM"))
  cat("SIM: arquivos de", length(ufs_na_base(sim)), "UF(s):", paste(ufs_na_base(sim), collapse = ", "), "\n")
  obitos <- agregar_municipio_ano_br(sim, "CODMUNRES",
                                     c(DIABETES_QUALQUER = "DIABETES_QUALQUER", DIABETES_CAUSA_BASICA = "DIABETES_CAUSA_BASICA"),
                                     "OBITOS", municipios)
  salvar(obitos, "SIM_diabetes_municipio_ano_2015_2024")
  salvar(agregar_uf_ano(obitos), "SIM_diabetes_uf_ano_2015_2024")
  cat(sprintf("  %d obitos, %d com qualquer mencao, %d com causa basica\n",
              sum(obitos$OBITOS_TOTAL), sum(obitos$OBITOS_DIABETES_QUALQUER), sum(obitos$OBITOS_DIABETES_CAUSA_BASICA)))

  sih <- open_dataset(file.path(raiz, "dados", "consolidado", "SIH"))
  cat("SIH: arquivos de", length(ufs_na_base(sih)), "UF(s):", paste(ufs_na_base(sih), collapse = ", "), "\n")
  internacoes <- agregar_municipio_ano_br(sih, "MUNIC_RES",
                                          c(DIABETES_QUALQUER = "DIABETES_QUALQUER", DIABETES_DIAG_PRINC = "DIABETES_DIAG_PRINC"),
                                          "INTERNACOES", municipios)
  salvar(internacoes, "SIH_diabetes_municipio_ano_2015_2024")
  salvar(agregar_uf_ano(internacoes), "SIH_diabetes_uf_ano_2015_2024")
  cat(sprintf("  %d internacoes, %d com qualquer mencao, %d com diagnostico principal\n",
              sum(internacoes$INTERNACOES_TOTAL), sum(internacoes$INTERNACOES_DIABETES_QUALQUER),
              sum(internacoes$INTERNACOES_DIABETES_DIAG_PRINC)))
  cat("Salvo em:", saida, "\n")
}
