# ============================================================================
# Agregacao por municipio de residencia - Sergipe, 2015-2024
#   - obitos (SIM): residentes de Sergipe (CODMUNRES)
#   - internacoes (SIH/SUS): residentes de Sergipe internados em
#     estabelecimentos de Sergipe (MUNIC_RES)
# ============================================================================
#
# Quantidade e proporcao de registros com diabetes pelos dois criterios de
# identificacao de cada base, lado a lado:
#   SIM: qualquer mencao (DIABETES_QUALQUER) e causa basica (DIABETES_CAUSA_BASICA)
#   SIH: qualquer mencao (DIABETES_QUALQUER) e diagnostico principal
#        (DIABETES_DIAG_PRINC)
#
# No SIH a unidade e a internacao (AIH), e nao o paciente: a mesma pessoa
# pode aparecer mais de uma vez, e as internacoes longas geram AIHs de
# continuacao. A base cobre apenas internacoes em estabelecimentos de
# Sergipe, de modo que residentes internados em outros estados nao entram;
# as internacoes de residentes de outros estados sao separadas da agregacao
# (ver resumir_nao_residentes_sih()).
#
# Uso:
#   - source("scripts/agregacao_municipios.R") apenas define as funcoes
#     (usado pela exploratoria e pelo relatorio Quarto);
#   - Rscript scripts/agregacao_municipios.R gera os arquivos de saida:
#       SIM/SIM_diabetes_municipio_ano_2015_2024.csv e .parquet
#       SIH/SIH_diabetes_municipio_ano_2015_2024.csv e .parquet
#
# Taxas por 100 mil habitantes: dependem da base de populacao por municipio
# e ano, de responsabilidade de outro integrante do projeto. Enquanto ela
# nao for integrada, as tabelas trazem quantidade e proporcao (% dos
# registros do municipio). Para integrar, basta passar a tabela de populacao
# para adicionar_populacao() (serve para as duas bases), no formato abaixo:
#
#   data.frame com uma linha por municipio e ano e as colunas
#     COD_IBGE   texto, codigo IBGE de 7 digitos (ex.: "2800308" = Aracaju)
#     ANO        inteiro, 2015 a 2024
#     POPULACAO  numerico, populacao residente estimada no ano
#   cobrindo os 75 municipios de Sergipe nos 10 anos (750 linhas).
#
# Requisitos: install.packages(c("arrow", "dplyr", "tidyr", "foreign"))

suppressPackageStartupMessages({
  library(dplyr)
  library(tidyr)
})

ANOS_ANALISE <- 2015:2024
COD_MUNICIPIO_IGNORADO <- "280000"
COLUNAS_ID_MUNICIPIO <- c("CODMUNRES", "COD_IBGE", "MUNICIPIO", "REGIAO_SAUDE", "IGNORADO")
PADRAO_CONTAGEM <- "^(OBITOS|INTERNACOES)_"

# ----------------------------------------------------------------------------
# Tabela de referencia dos municipios (CADMUN.DBF, tabela oficial do DATASUS)
# ----------------------------------------------------------------------------
# Texto gravado em CP850 (como os demais arquivos DBF do DATASUS).
carregar_municipios_se <- function(raiz) {
  arquivo <- file.path(raiz, "dicionarios", "SIM", "cid10_docs", "TABELAS", "CADMUN.DBF")
  cad <- foreign::read.dbf(arquivo, as.is = TRUE)
  cad <- cad[substr(cad$MUNCOD, 1, 2) == "28", ]
  tibble(
    CODMUNRES    = as.character(cad$MUNCOD),
    COD_IBGE     = as.character(cad$MUNCODDV),
    MUNICIPIO    = iconv(cad$MUNNOME, from = "CP850", to = "UTF-8"),
    REGIAO_SAUDE = as.character(cad$RSAUDCOD),
    IGNORADO     = cad$MUNCOD == COD_MUNICIPIO_IGNORADO
  ) %>% arrange(CODMUNRES)
}

# ----------------------------------------------------------------------------
# Nucleo generico: conta registros e flags por municipio e ano
# ----------------------------------------------------------------------------
# dados: data.frame com as colunas CODMUNRES, ANO e as flags logicas
# flags: vetor nomeado c(SUFIXO = "COLUNA_FLAG"), ex.: c(DIABETES_QUALQUER = "DIABETES_QUALQUER")
# prefixo: "OBITOS" ou "INTERNACOES"
agregar_municipio_ano <- function(dados, municipios, flags, prefixo) {
  desconhecidos <- setdiff(unique(dados$CODMUNRES), municipios$CODMUNRES)
  if (length(desconhecidos)) {
    stop("Codigos de municipio fora da tabela de referencia: ", paste(desconhecidos, collapse = ", "))
  }

  col_total <- paste0(prefixo, "_TOTAL")
  col_flags <- paste0(prefixo, "_", names(flags))

  anual <- dados %>%
    group_by(CODMUNRES, ANO) %>%
    summarise(
      !!col_total := n(),
      across(all_of(unname(flags)), ~ sum(.x), .names = "{.col}"),
      .groups = "drop"
    ) %>%
    rename(!!!setNames(unname(flags), col_flags))

  # municipio sem nenhum registro em algum ano entra com zero
  zeros <- setNames(as.list(rep(0L, length(c(col_total, col_flags)))), c(col_total, col_flags))
  anual <- anual %>%
    complete(CODMUNRES = municipios$CODMUNRES, ANO = ANOS_ANALISE, fill = zeros) %>%
    calcular_proporcoes() %>%
    left_join(municipios, by = "CODMUNRES") %>%
    relocate(all_of(COLUNAS_ID_MUNICIPIO[-1]), .after = CODMUNRES) %>%
    arrange(CODMUNRES, ANO)

  # conferencia: a agregacao preserva os totais da base
  stopifnot(sum(anual[[col_total]]) == nrow(dados))
  for (i in seq_along(flags)) stopifnot(sum(anual[[col_flags[i]]]) == sum(dados[[flags[i]]]))
  anual
}

# Proporcao (%) de cada contagem de diabetes sobre o total do municipio:
# OBITOS_DIABETES_X / OBITOS_TOTAL -> PROP_DIABETES_X (idem para INTERNACOES)
calcular_proporcoes <- function(df) {
  col_total <- grep(paste0(PADRAO_CONTAGEM, "TOTAL$"), names(df), value = TRUE)
  stopifnot(length(col_total) == 1)
  for (col in grep(paste0(PADRAO_CONTAGEM, "DIABETES_"), names(df), value = TRUE)) {
    prop <- sub(PADRAO_CONTAGEM, "PROP_", col)
    df[[prop]] <- ifelse(df[[col_total]] > 0, 100 * df[[col]] / df[[col_total]], NA_real_)
  }
  df
}

# ----------------------------------------------------------------------------
# SIM: obitos por municipio de residencia e ano
# ----------------------------------------------------------------------------
agregar_obitos_municipio_ano <- function(sim, municipios) {
  necessarias <- c("CODMUNRES", "ANO_ARQUIVO", "DIABETES_QUALQUER", "DIABETES_CAUSA_BASICA")
  faltando <- setdiff(necessarias, names(sim))
  if (length(faltando)) stop("Colunas ausentes na base do SIM: ", paste(faltando, collapse = ", "))

  dados <- tibble(CODMUNRES = sim$CODMUNRES, ANO = as.integer(sim$ANO_ARQUIVO),
                  DIABETES_QUALQUER = sim$DIABETES_QUALQUER,
                  DIABETES_CAUSA_BASICA = sim$DIABETES_CAUSA_BASICA)
  agregar_municipio_ano(dados, municipios,
                        flags = c(DIABETES_QUALQUER = "DIABETES_QUALQUER",
                                  DIABETES_CAUSA_BASICA = "DIABETES_CAUSA_BASICA"),
                        prefixo = "OBITOS")
}

# ----------------------------------------------------------------------------
# SIH: internacoes de residentes de Sergipe por municipio de residencia e ano
# ----------------------------------------------------------------------------
# O ano e o da competencia do arquivo (ANO_ARQUIVO), o mesmo da serie anual
# do relatorio. Residentes de outros estados ficam fora da agregacao.
residente_se <- function(munic_res) substr(munic_res, 1, 2) == "28"

agregar_internacoes_municipio_ano <- function(sih, municipios) {
  necessarias <- c("MUNIC_RES", "ANO_ARQUIVO", "DIABETES_QUALQUER", "DIABETES_DIAG_PRINC")
  faltando <- setdiff(necessarias, names(sih))
  if (length(faltando)) stop("Colunas ausentes na base do SIH: ", paste(faltando, collapse = ", "))
  if (anyNA(sih$MUNIC_RES)) stop("MUNIC_RES com valores ausentes")

  se <- residente_se(sih$MUNIC_RES)
  dados <- tibble(CODMUNRES = sih$MUNIC_RES[se], ANO = as.integer(sih$ANO_ARQUIVO[se]),
                  DIABETES_QUALQUER = sih$DIABETES_QUALQUER[se],
                  DIABETES_DIAG_PRINC = sih$DIABETES_DIAG_PRINC[se])
  agregar_municipio_ano(dados, municipios,
                        flags = c(DIABETES_QUALQUER = "DIABETES_QUALQUER",
                                  DIABETES_DIAG_PRINC = "DIABETES_DIAG_PRINC"),
                        prefixo = "INTERNACOES")
}

# Internacoes de residentes de outros estados (excluidas da agregacao)
resumir_nao_residentes_sih <- function(sih) {
  fora <- !residente_se(sih$MUNIC_RES)
  list(internacoes = sum(fora),
       diabetes_qualquer = sum(sih$DIABETES_QUALQUER[fora]),
       diabetes_diag_princ = sum(sih$DIABETES_DIAG_PRINC[fora]))
}

# ----------------------------------------------------------------------------
# Resumo do periodo (soma dos anos) por municipio - serve para as duas bases
# ----------------------------------------------------------------------------
# Se a tabela anual ja tiver POPULACAO, soma pessoas-ano e calcula a taxa
# media anual do periodo por 100 mil habitantes.
resumir_periodo <- function(anual) {
  periodo <- anual %>%
    group_by(across(all_of(COLUNAS_ID_MUNICIPIO))) %>%
    summarise(
      across(matches(PADRAO_CONTAGEM), ~ sum(.x)),
      across(any_of("POPULACAO"), ~ sum(.x), .names = "PESSOAS_ANO"),
      .groups = "drop"
    ) %>%
    calcular_proporcoes()
  if ("PESSOAS_ANO" %in% names(periodo)) periodo <- calcular_taxas(periodo, "PESSOAS_ANO")
  periodo
}

# ----------------------------------------------------------------------------
# Integracao futura da populacao (base do colega) -> taxas por 100 mil hab.
# ----------------------------------------------------------------------------
adicionar_populacao <- function(anual, populacao) {
  exigidas <- c("COD_IBGE", "ANO", "POPULACAO")
  faltando <- setdiff(exigidas, names(populacao))
  if (length(faltando)) stop("Tabela de populacao sem as colunas: ", paste(faltando, collapse = ", "))

  populacao <- populacao %>%
    transmute(COD_IBGE = as.character(COD_IBGE), ANO = as.integer(ANO), POPULACAO = as.numeric(POPULACAO))
  if (anyDuplicated(populacao[, c("COD_IBGE", "ANO")])) stop("Populacao com municipio/ano duplicado")

  esperados <- anual %>% filter(!IGNORADO) %>% distinct(COD_IBGE, ANO)
  sem_pop <- anti_join(esperados, populacao, by = c("COD_IBGE", "ANO"))
  if (nrow(sem_pop)) stop(nrow(sem_pop), " combinacoes municipio/ano sem populacao (ex.: ",
                          paste(head(paste(sem_pop$COD_IBGE, sem_pop$ANO), 3), collapse = "; "), ")")

  anual %>%
    left_join(populacao, by = c("COD_IBGE", "ANO")) %>%
    calcular_taxas("POPULACAO")
}

# Taxas por 100 mil habitantes:
#   OBITOS_DIABETES_X      -> TAXA_DIABETES_X_100MIL (mortalidade)
#   INTERNACOES_DIABETES_X -> TAXA_INTERNACAO_DIABETES_X_100MIL
calcular_taxas <- function(df, denominador) {
  for (col in grep(paste0(PADRAO_CONTAGEM, "DIABETES_"), names(df), value = TRUE)) {
    taxa <- paste0(sub("^OBITOS_", "TAXA_", sub("^INTERNACOES_", "TAXA_INTERNACAO_", col)), "_100MIL")
    df[[taxa]] <- 1e5 * df[[col]] / df[[denominador]]
  }
  df
}

# ----------------------------------------------------------------------------
# Execucao direta: gera os arquivos de saida
# ----------------------------------------------------------------------------
if (sys.nframe() == 0L) {
  suppressPackageStartupMessages(library(arrow))
  raiz <- Sys.getenv("COLETA_DIABETES_ROOT", unset = "C:/ColetaDiabetes/sergipe")
  municipios <- carregar_municipios_se(raiz)

  salvar <- function(df, base, nome) {
    saida <- file.path(raiz, base, nome)
    write.csv(df, paste0(saida, ".csv"), row.names = FALSE, fileEncoding = "UTF-8")
    write_parquet(df, paste0(saida, ".parquet"))
    cat("Salvo em:", paste0(saida, c(".csv", ".parquet")), sep = "\n  ")
    cat("\n")
  }

  # SIM
  sim <- read_parquet(file.path(raiz, "SIM", "SIM_consolidado_2015_2024.parquet"),
                      col_select = c("CODMUNRES", "ANO_ARQUIVO", "DIABETES_QUALQUER", "DIABETES_CAUSA_BASICA"))
  obitos <- agregar_obitos_municipio_ano(sim, municipios)
  cat(sprintf("SIM | linhas municipio x ano: %d | %d obitos, %d com qualquer mencao, %d com causa basica\n",
              nrow(obitos), sum(obitos$OBITOS_TOTAL), sum(obitos$OBITOS_DIABETES_QUALQUER),
              sum(obitos$OBITOS_DIABETES_CAUSA_BASICA)))
  salvar(obitos, "SIM", "SIM_diabetes_municipio_ano_2015_2024")
  rm(sim)

  # SIH
  sih <- read_parquet(file.path(raiz, "SIH", "SIH_consolidado_2015_2024.parquet"),
                      col_select = c("MUNIC_RES", "ANO_ARQUIVO", "DIABETES_QUALQUER", "DIABETES_DIAG_PRINC"))
  internacoes <- agregar_internacoes_municipio_ano(sih, municipios)
  fora <- resumir_nao_residentes_sih(sih)
  cat(sprintf("SIH | linhas municipio x ano: %d | %d internacoes de residentes, %d com qualquer mencao, %d com diagnostico principal\n",
              nrow(internacoes), sum(internacoes$INTERNACOES_TOTAL),
              sum(internacoes$INTERNACOES_DIABETES_QUALQUER), sum(internacoes$INTERNACOES_DIABETES_DIAG_PRINC)))
  cat(sprintf("SIH | excluidas (residentes de outros estados): %d internacoes, %d com qualquer mencao\n",
              fora$internacoes, fora$diabetes_qualquer))
  salvar(internacoes, "SIH", "SIH_diabetes_municipio_ano_2015_2024")
}
