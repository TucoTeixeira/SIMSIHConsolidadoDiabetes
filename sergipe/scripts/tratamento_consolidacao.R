# ============================================================================
# Tratamento, consolidacao e tipagem das bases SIM e SIH
# Diabetes (CID-10 E10-E14) - Sergipe, 2015-2024
# ============================================================================
#
# Le os arquivos brutos baixados pelo pipeline Python (baixar_datasus.py),
# aplica o tratamento necessario e grava DUAS bases consolidadas (uma por
# sistema), com a POPULACAO INTEIRA de cada ano/mes -- nao so os casos de
# diabetes -- mais colunas de sinalizacao (flags). Os casos de diabetes sao
# obtidos filtrando essas colunas (ver o relatorio Quarto
# resultados_diabetes.qmd), nunca removendo o resto dos dados.
#
# Etapas (para cada sistema, primeiro o SIM e depois o SIH):
#   - empilhamento dos arquivos (10 anuais no SIM, 120 mensais no SIH);
#   - flags de diabetes e colunas derivadas;
#   - tipagem estrita e validacao da idade derivada contra as datas;
#   - gravacao da base interna completa;
#   - gravacao da edicao publica (Kaggle), sem campos de identificacao
#     de pessoas e sem colunas inteiramente vazias.
#
# Tratamentos aplicados (detalhados em docs/dicionario-variaveis-sim-sih.md):
#   - Texto vazio ("" ou so espacos) vira NA em todas as colunas de texto.
#   - Edicao publica omite identificadores de pessoas: CRM (SIM),
#     GESTOR_CPF e INSC_PN (SIH), alem dos textos livres AUD_JUST/SIS_JUST.
#   - Datas viram Date; contagens viram integer; valores monetarios viram
#     double. A conversao e ESTRITA: se algum valor preenchido nao puder
#     ser convertido, o script para com erro (nada vira NA em silencio).
#   - Codigos (sexo, municipio, CID-10, CNES, procedimentos etc.)
#     continuam texto: sao rotulos, e varios tem zeros a esquerda.
#   - Sentinela "99" (ignorado) vira NA em QTDFILVIVO, QTDFILMORT e
#     SEMAGESTAC (SIM), conforme o dicionario oficial.
#   - IDADE_ANOS (nova, nas duas bases): idade em anos completos,
#     decodificada dos campos de idade compostos de cada sistema.
#   - SIM: a coluna CRM so existe em 2015-2018 (removida do leiaute a
#     partir de 2019); fica NA em 2019-2024 por construcao.
#   - SIH: 36 colunas vem ora como numero, ora como texto entre os meses;
#     cada mes e tipado explicitamente antes de empilhar, o que elimina a
#     diferenca e limita o uso de memoria.
#   - SIH: AUD_JUST e SIS_JUST (texto livre) estao gravados em CP850 mas
#     foram lidos como latin1 na origem; a codificacao e corrigida.
#
# Requisitos: install.packages(c("arrow", "dplyr", "stringr", "tidyr", "purrr"))
#
# Saida:
#   SIM/SIM_consolidado_2015_2024.parquet
#   SIH/SIH_consolidado_2015_2024.parquet
#   kaggle/dataset/sim_obitos_sergipe_2015_2024.parquet
#   kaggle/dataset/sih_internacoes_sergipe_2015_2024.parquet

suppressPackageStartupMessages({
  library(arrow)
  library(dplyr)
  library(stringr)
  library(tidyr)
  library(purrr)
})

# Raiz do projeto. Ajuste aqui se mover a pasta; por padrao aponta para
# C:/ColetaDiabetes/sergipe (ou para a variavel de ambiente COLETA_DIABETES_ROOT,
# usada so para testes no ambiente de desenvolvimento).
raiz <- Sys.getenv("COLETA_DIABETES_ROOT", unset = "C:/ColetaDiabetes/sergipe")

cid_diabetes <- "E1[0-4]"

contem_diabetes <- function(x) {
  str_detect(replace_na(as.character(x), ""), cid_diabetes)
}

# ----------------------------------------------------------------------------
# Funcoes auxiliares
# ----------------------------------------------------------------------------

# Converte para texto, em todas as tabelas de uma lista, qualquer coluna
# cujo tipo difira entre as tabelas (sem isso bind_rows falha).
harmonizar_tipos <- function(lista_dfs) {
  todas_colunas <- unique(unlist(map(lista_dfs, names)))
  tipos <- map(todas_colunas, function(col) {
    unique(map_chr(lista_dfs, function(df) {
      if (col %in% names(df)) class(df[[col]])[1] else NA_character_
    }))
  })
  names(tipos) <- todas_colunas
  afetadas <- names(tipos)[map_lgl(tipos, ~ length(stats::na.omit(.x)) > 1)]

  if (length(afetadas) > 0) {
    lista_dfs <- map(lista_dfs, function(df) {
      for (col in afetadas) {
        if (col %in% names(df)) df[[col]] <- as.character(df[[col]])
      }
      df
    })
  }
  list(dados = lista_dfs, colunas_harmonizadas = afetadas)
}

# Texto vazio ou so com espacos -> NA, em todas as colunas de texto.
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

# Conversao estrita: para com erro se algum valor preenchido falhar.
converter_estrito <- function(df, cols, conversor, rotulo) {
  for (col in cols) {
    if (!col %in% names(df)) stop("Coluna inexistente: ", col)
    original <- df[[col]]
    # coluna ja numerica (meses vindos do fallback FTP): converte direto,
    # sem passar por texto (evita notacao cientifica, ex. "1e+05")
    if (is.numeric(original) && !identical(conversor, para_data_dmy) && !identical(conversor, para_data_ymd)) {
      convertido <- suppressWarnings(conversor(original))
    } else {
      convertido <- suppressWarnings(conversor(as.character(original)))
    }
    falhas <- !is.na(original) & is.na(convertido)
    if (any(falhas)) {
      exemplos <- paste(head(unique(original[falhas]), 5), collapse = ", ")
      stop(sprintf("%s: %d valor(es) de %s nao convertido(s) para %s (ex.: %s)",
                   col, sum(falhas), col, rotulo, exemplos))
    }
    df[[col]] <- convertido
  }
  df
}

# Sentinela de "ignorado" -> NA (registra quantos valores foram afetados).
sentinela_para_na <- function(df, cols, sentinela) {
  for (col in cols) {
    n <- sum(df[[col]] == sentinela, na.rm = TRUE)
    df[[col]][!is.na(df[[col]]) & df[[col]] == sentinela] <- NA
    cat(sprintf("  %s: %d valor(es) %s (ignorado) -> NA\n", col, n, sentinela))
  }
  df
}

# Texto gravado em CP850 e lido como latin1: refaz a decodificacao.
corrigir_cp850 <- function(x) {
  bytes_latin1 <- iconv(x, from = "UTF-8", to = "latin1")
  corrigido <- iconv(bytes_latin1, from = "CP850", to = "UTF-8")
  ifelse(is.na(corrigido), x, corrigido)
}

# Anos completos entre duas datas (usado na validacao de IDADE_ANOS)
anos_completos <- function(nasc, ref) {
  idade <- as.integer(format(ref, "%Y")) - as.integer(format(nasc, "%Y"))
  aniversario_nao_ocorreu <- format(ref, "%m%d") < format(nasc, "%m%d")
  idade - as.integer(aniversario_nao_ocorreu)
}

validar_idade <- function(idade_anos, nasc, ref, rotulo) {
  calc <- anos_completos(nasc, ref)
  ok <- !is.na(calc) & !is.na(idade_anos)
  cat(sprintf("  Validacao %s: IDADE_ANOS igual a idade calculada pelas datas em %.2f%% e com diferenca <= 1 ano em %.2f%% dos %d registros comparaveis\n",
              rotulo, 100 * mean(calc[ok] == idade_anos[ok]),
              100 * mean(abs(calc[ok] - idade_anos[ok]) <= 1), sum(ok)))
}

resumo_tipos <- function(df) {
  t <- table(map_chr(df, ~ class(.x)[1]))
  paste(names(t), t, sep = "=", collapse = ", ")
}

# Colunas inteiramente vazias sao omitidas da edicao publica.
remover_vazias <- function(df, nome) {
  vazias <- names(df)[map_lgl(df, ~ all(is.na(.x)))]
  cat(sprintf("  %s: %d coluna(s) inteiramente vazia(s) omitida(s) da edicao publica: %s\n",
              nome, length(vazias), paste(vazias, collapse = ", ")))
  df[, setdiff(names(df), vazias)]
}

pasta_kaggle <- file.path(raiz, "kaggle", "dataset")
dir.create(pasta_kaggle, recursive = TRUE, showWarnings = FALSE)

# ============================================================================
# 1. SIM -- consolidacao dos 10 anos (2015-2024)
# ============================================================================

cat("== SIM ==\n")
anos_sim <- 2015:2024
arquivos_sim <- file.path(raiz, "SIM", anos_sim, paste0("DOSE", anos_sim, ".parquet"))

faltando <- arquivos_sim[!file.exists(arquivos_sim)]
if (length(faltando) > 0) {
  stop("Arquivos do SIM nao encontrados: ", paste(faltando, collapse = ", "))
}

sim_lista <- map(arquivos_sim, read_parquet)
names(sim_lista) <- anos_sim

resultado_sim <- harmonizar_tipos(sim_lista)
sim_lista <- resultado_sim$dados
cat("Colunas com tipo inconsistente entre anos (convertidas p/ texto):",
    if (length(resultado_sim$colunas_harmonizadas)) paste(resultado_sim$colunas_harmonizadas, collapse = ", ") else "(nenhuma)",
    "\n")

sim <- bind_rows(sim_lista, .id = "ANO_ARQUIVO")
rm(sim_lista)
sim$ANO_ARQUIVO <- as.integer(sim$ANO_ARQUIVO)
sim <- vazio_para_na(sim)

# Flags de diabetes: causa basica, Parte I (LINHAA-D) e Parte II (LINHAII)
linhas_parte1 <- c("LINHAA", "LINHAB", "LINHAC", "LINHAD")
match_parte1 <- rep(FALSE, nrow(sim))
for (col in linhas_parte1) {
  match_parte1 <- match_parte1 | contem_diabetes(sim[[col]])
}

sim$DIABETES_CAUSA_BASICA <- contem_diabetes(sim$CAUSABAS)
sim$DIABETES_PARTE1_LINHAS <- match_parte1
sim$DIABETES_PARTE2_ASSOCIADA <- contem_diabetes(sim$LINHAII)
sim$DIABETES_QUALQUER <- sim$DIABETES_CAUSA_BASICA | sim$DIABETES_PARTE1_LINHAS | sim$DIABETES_PARTE2_ASSOCIADA

# Causas associadas individuais, a partir de LINHAII ("*COD1*COD2*...")
dividir_linhaii <- function(x) {
  if (is.na(x) || !nzchar(trimws(x))) return(character(0))
  partes <- strsplit(x, "\\*")[[1]]
  partes[nzchar(trimws(partes))]
}
codigos_parte2 <- map(sim$LINHAII, dividir_linhaii)
sim$CAUSA_ASSOCIADA_1 <- map_chr(codigos_parte2, ~ if (length(.x) >= 1) .x[1] else NA_character_)
sim$CAUSA_ASSOCIADA_2 <- map_chr(codigos_parte2, ~ if (length(.x) >= 2) .x[2] else NA_character_)
rm(codigos_parte2)

# --- Tipagem do SIM ---------------------------------------------------------
cat("Tipagem do SIM:\n")
sim_datas <- c("DTOBITO", "DTNASC", "DTATESTADO", "DTINVESTIG", "DTCADASTRO",
               "DTRECEBIM", "DTRECORIGA", "DTCADINV", "DTCONINV", "DTCADINF",
               "DTCONCASO")
sim_inteiros <- c("CONTADOR", "IDADEMAE", "QTDFILVIVO", "QTDFILMORT",
                  "SEMAGESTAC", "PESO", "DIFDATA", "NUDIASOBCO", "NUDIASOBIN",
                  "NUDIASINF")

sim <- converter_estrito(sim, sim_datas, para_data_dmy, "Date (ddmmaaaa)")
sim <- converter_estrito(sim, sim_inteiros, para_inteiro, "integer")
sim <- sentinela_para_na(sim, c("QTDFILVIVO", "QTDFILMORT", "SEMAGESTAC"), 99L)

# IDADE do SIM: 1o digito = unidade (0 min, 1 h, 2 dias, 3 meses, 4 anos,
# 5 = 100 anos + quantidade, 9 = ignorado); 2 ultimos = quantidade.
# Codificacao verificada contra DTNASC/DTOBITO (o PDF oficial diverge).
unidade_sim <- substr(sim$IDADE, 1, 1)
quantidade_sim <- suppressWarnings(as.integer(substr(sim$IDADE, 2, 3)))
sim$IDADE_ANOS <- case_when(
  unidade_sim == "4" ~ quantidade_sim,
  unidade_sim == "5" ~ 100L + quantidade_sim,
  unidade_sim %in% c("0", "1", "2", "3") ~ 0L,
  TRUE ~ NA_integer_
)
rm(unidade_sim, quantidade_sim)

validar_idade(sim$IDADE_ANOS, sim$DTNASC, sim$DTOBITO, "SIM (DTNASC/DTOBITO)")
cat("  Tipos finais:", resumo_tipos(sim), "\n")
cat("SIM consolidado:", nrow(sim), "obitos,", sum(sim$DIABETES_QUALQUER), "com qualquer mencao a diabetes\n")

saida_sim <- file.path(raiz, "SIM", "SIM_consolidado_2015_2024.parquet")
write_parquet(sim, saida_sim)
cat("Salvo em:", saida_sim, "\n")

# Edicao publica do SIM: sem colunas inteiramente vazias e sem CRM
# (registro profissional do medico atestante -- identifica uma pessoa; o
# proprio DATASUS deixou de divulga-lo a partir de 2019).
sim_publico <- remover_vazias(sim[, setdiff(names(sim), "CRM")], "SIM")
write_parquet(sim_publico, file.path(pasta_kaggle, "sim_obitos_sergipe_2015_2024.parquet"))
cat(sprintf("  Edicao publica: %d linhas x %d colunas\n\n", nrow(sim_publico), ncol(sim_publico)))
rm(sim, sim_publico); invisible(gc())

# ============================================================================
# 2. SIH -- consolidacao dos 10 anos x 12 meses (2015-2024)
# ============================================================================
#
# Para limitar o uso de memoria (1 milhao de linhas x 120 colunas), todo o
# tratamento do SIH e feito MES A MES: cada mes e lido, tipado, recebe as
# flags e colunas derivadas e e convertido em tabela Arrow (colunar e
# compacta). A base completa so existe como tabela Arrow, nunca como
# data.frame do R. Como cada coluna e convertida explicitamente para o
# tipo final, as diferencas de tipo entre meses (numero x texto)
# desaparecem nessa etapa.

cat("== SIH ==\n")
anos_sih <- 2015:2024

combinacoes_sih <- expand.grid(ano = anos_sih, mes = 1:12) %>% arrange(ano, mes)
combinacoes_sih$arquivo <- file.path(
  raiz, "SIH", combinacoes_sih$ano,
  paste0("RDSE", sprintf("%02d", combinacoes_sih$ano %% 100), sprintf("%02d", combinacoes_sih$mes), ".parquet")
)

faltando <- combinacoes_sih$arquivo[!file.exists(combinacoes_sih$arquivo)]
if (length(faltando) > 0) {
  stop("Arquivos do SIH nao encontrados: ", paste(faltando, collapse = ", "))
}

sih_datas <- c("NASC", "DT_INTER", "DT_SAIDA", "GESTOR_DT")
sih_inteiros <- c("ANO_CMPT", "MES_CMPT", "UTI_MES_IN", "UTI_MES_AN",
                  "UTI_MES_AL", "UTI_MES_TO", "UTI_INT_IN", "UTI_INT_AN",
                  "UTI_INT_AL", "UTI_INT_TO", "DIAR_ACOM", "QT_DIARIAS",
                  "IDADE", "DIAS_PERM", "NUM_FILHOS", "TOT_PT_SP", "SEQUENCIA",
                  "RUBRICA")
sih_decimais <- c("VAL_SH", "VAL_SP", "VAL_SADT", "VAL_RN", "VAL_ACOMP",
                  "VAL_ORTP", "VAL_SANGUE", "VAL_SADTSR", "VAL_TRANSP",
                  "VAL_OBSANG", "VAL_PED1AC", "VAL_TOT", "VAL_UTI", "US_TOT",
                  "VAL_SH_FED", "VAL_SP_FED", "VAL_SH_GES", "VAL_SP_GES",
                  "VAL_UCI")
sih_tipados <- c(sih_datas, sih_inteiros, sih_decimais, "MORTE")
diag_secundarios <- paste0("DIAGSEC", 1:9)
derivadas_sih <- c("ANO_ARQUIVO", "MES_ARQUIVO", "DIABETES_DIAG_PRINC", "DIABETES_DIAG_SEC",
                   "DIABETES_QUALQUER", "CHAVE_PACIENTE", "CONTINUACAO_INTERNACAO_LONGA", "IDADE_ANOS")

# Acumuladores de diagnostico (preenchidos mes a mes)
colunas_tipo_variavel <- character(0)
validacao_sih <- c(comparaveis = 0, iguais = 0, ate_1_ano = 0)

processar_mes <- function(arquivo, ano, mes) {
  df <- read_parquet(arquivo)

  # registra colunas que vieram numericas neste mes (diferenca entre
  # meses do catalogo pysus e do fallback FTP)
  numericas <- names(df)[map_lgl(df, is.numeric)]
  colunas_tipo_variavel <<- union(colunas_tipo_variavel, numericas)

  # colunas nao tipadas permanecem texto em todos os meses
  for (col in setdiff(names(df), sih_tipados)) {
    if (!is.character(df[[col]])) df[[col]] <- as.character(df[[col]])
  }
  df <- vazio_para_na(df)

  # derivadas sobre o texto original de NASC/IDENT:
  #   CHAVE_PACIENTE: chave substituta (nao ha CPF/CNS no SIH publico),
  #     aproxima "mesmo paciente" por NASC + SEXO + MUNIC_RES;
  #   CONTINUACAO_INTERNACAO_LONGA: TRUE quando IDENT == 5 (internacao de
  #     longa permanencia fatiada em uma AIH por mes de competencia).
  df$CHAVE_PACIENTE <- paste(df$NASC, df$SEXO, df$MUNIC_RES, sep = "_")
  df$CONTINUACAO_INTERNACAO_LONGA <- as.character(df$IDENT) == "5"

  # tipagem estrita
  df <- converter_estrito(df, sih_datas, para_data_ymd, "Date (aaaammdd)")
  df <- converter_estrito(df, sih_inteiros, para_inteiro, "integer")
  df <- converter_estrito(df, sih_decimais, para_decimal, "double")

  morte <- as.character(df$MORTE)
  if (any(!morte %in% c("0", "1", NA))) stop("MORTE com valores fora de 0/1 em ", basename(arquivo))
  df$MORTE <- morte == "1"

  # texto livre gravado em CP850 e lido como latin1 na origem
  for (col in c("AUD_JUST", "SIS_JUST")) df[[col]] <- corrigir_cp850(df[[col]])

  # flags de diabetes: diagnostico principal OU qualquer secundario
  match_sec <- rep(FALSE, nrow(df))
  for (col in diag_secundarios) {
    if (col %in% names(df)) match_sec <- match_sec | contem_diabetes(df[[col]])
  }
  df$DIABETES_DIAG_PRINC <- contem_diabetes(df$DIAG_PRINC)
  df$DIABETES_DIAG_SEC <- match_sec
  df$DIABETES_QUALQUER <- df$DIABETES_DIAG_PRINC | df$DIABETES_DIAG_SEC

  # IDADE do SIH: COD_IDADE = unidade (2 dias, 3 meses, 4 anos,
  # 5 = 100 anos + IDADE); IDADE = quantidade.
  df$IDADE_ANOS <- case_when(
    df$COD_IDADE == "4" ~ df$IDADE,
    df$COD_IDADE == "5" ~ 100L + df$IDADE,
    df$COD_IDADE %in% c("2", "3") ~ 0L,
    TRUE ~ NA_integer_
  )

  # validacao da idade derivada contra NASC/DT_INTER (acumulada)
  calc <- anos_completos(df$NASC, df$DT_INTER)
  ok <- !is.na(calc) & !is.na(df$IDADE_ANOS)
  validacao_sih <<- validacao_sih + c(sum(ok), sum(calc[ok] == df$IDADE_ANOS[ok]),
                                      sum(abs(calc[ok] - df$IDADE_ANOS[ok]) <= 1))

  # ANO_ARQUIVO/MES_ARQUIVO derivados do nome do arquivo
  df$ANO_ARQUIVO <- as.integer(ano)
  df$MES_ARQUIVO <- as.integer(mes)

  # leiaute original seguido das colunas derivadas
  df <- df[, c(setdiff(names(df), derivadas_sih), derivadas_sih)]
  arrow_table(df)
}

tabelas_mes <- pmap(list(combinacoes_sih$arquivo, combinacoes_sih$ano, combinacoes_sih$mes), processar_mes)
sih <- do.call(concat_tables, tabelas_mes)
rm(tabelas_mes); invisible(gc())

cat("Colunas que vieram numericas em ao menos um mes (tipadas explicitamente):\n  ",
    paste(sort(colunas_tipo_variavel), collapse = ", "), "\n")
cat(sprintf("  Validacao SIH (NASC/DT_INTER): IDADE_ANOS igual a idade calculada pelas datas em %.2f%% e com diferenca <= 1 ano em %.2f%% dos %d registros comparaveis\n",
            100 * validacao_sih[["iguais"]] / validacao_sih[["comparaveis"]],
            100 * validacao_sih[["ate_1_ano"]] / validacao_sih[["comparaveis"]],
            as.integer(validacao_sih[["comparaveis"]])))
tipos_sih <- table(map_chr(sih$schema$fields, ~ .x$type$ToString()))
cat("  Tipos finais (Arrow):", paste(names(tipos_sih), tipos_sih, sep = "=", collapse = ", "), "\n")

n_diabetes_sih <- sum(as.vector(sih$DIABETES_QUALQUER))
cat("SIH consolidado:", sih$num_rows, "internacoes,", n_diabetes_sih, "com qualquer mencao a diabetes\n")

saida_sih <- file.path(raiz, "SIH", "SIH_consolidado_2015_2024.parquet")
write_parquet(sih, saida_sih)
cat("Salvo em:", saida_sih, "\n")

# Edicao publica do SIH. Alem das colunas inteiramente vazias, omite:
#   GESTOR_CPF (CPF do gestor que autorizou a AIH -- dado pessoal),
#   INSC_PN (numero da gestante no pre-natal -- identificador individual),
#   AUD_JUST e SIS_JUST (texto livre, sem valor analitico e com risco de
#   conter informacao identificavel).
vazias_sih <- names(sih)[map_lgl(names(sih), ~ sih[[.x]]$null_count == sih$num_rows)]
cat(sprintf("  SIH: %d coluna(s) inteiramente vazia(s) omitida(s) da edicao publica: %s\n",
            length(vazias_sih), paste(vazias_sih, collapse = ", ")))
colunas_publicas_sih <- setdiff(names(sih), c("GESTOR_CPF", "INSC_PN", "AUD_JUST", "SIS_JUST", vazias_sih))
sih_publico <- sih$SelectColumns(match(colunas_publicas_sih, names(sih)) - 1L)
write_parquet(sih_publico, file.path(pasta_kaggle, "sih_internacoes_sergipe_2015_2024.parquet"))
cat(sprintf("  Edicao publica: %d linhas x %d colunas\n", sih_publico$num_rows, sih_publico$num_columns))
