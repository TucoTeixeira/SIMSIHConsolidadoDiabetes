
suppressPackageStartupMessages({
  library(arrow)
  library(dplyr)
  library(stringr)
  library(tidyr)
  library(purrr)
})

# Leitura das bases consolidadas internas (todas as colunas).
# Para escolher o arquivo manualmente, troque o caminho por file.choose().
raiz <- Sys.getenv("COLETA_DIABETES_ROOT", unset = "C:/ColetaDiabetes/sergipe")
dadosim <- read_parquet(file.path(raiz, "SIM", "SIM_consolidado_2015_2024.parquet"))
dadosih <- read_parquet(file.path(raiz, "SIH", "SIH_consolidado_2015_2024.parquet"))

if (interactive()) {
  View(dadosim)
  View(dadosih)
}

str(dadosim)

str(dadosih)

# ============================================================================
# 1. Perfil de valores ausentes (NA) por coluna
# ============================================================================
# A contagem e feita coluna a coluna (sem is.na(df) na base inteira, que
# criaria uma matriz logica de 1 milhao x 120 no SIH).

perfil_na <- function(df, base) {
  n <- nrow(df)
  tibble(
    base = base,
    coluna = names(df),
    tipo = map_chr(df, ~ class(.x)[1]),
    n_na = map_dbl(df, ~ sum(is.na(.x))),
    n_preenchido = n - n_na,
    pct_na = round(100 * n_na / n, 2)
  )
}

perfil <- bind_rows(perfil_na(dadosim, "SIM"), perfil_na(dadosih, "SIH"))

perfil %>%
  count(base, faixa_na = cut(pct_na, c(-Inf, 0, 50, 99.99, 100),
                             labels = c("sem NA", "ate 50%", "mais de 50%", "100%"))) %>%
  pivot_wider(names_from = base, values_from = n, values_fill = 0) %>%
  print()

# ============================================================================
# 2. Colunas com 100% de NA: exclusao
# ============================================================================
# Criterio exato (n_na == n): colunas com poucos valores preenchidos
# aparecem como "100,0%" quando arredondadas, mas NAO sao vazias e ficam de
# fora desta etapa (ex.: EXAME e CIRURGIA no SIM, DIAGSEC5 no SIH).

vazias <- perfil %>% filter(n_preenchido == 0)
cat("\nColunas inteiramente vazias:\n")
print(vazias %>% select(base, coluna, tipo), n = Inf)

dadosim <- dadosim %>% select(-any_of(vazias$coluna[vazias$base == "SIM"]))
dadosih <- dadosih %>% select(-any_of(vazias$coluna[vazias$base == "SIH"]))
cat(sprintf("\nApos a exclusao: SIM com %d colunas; SIH com %d colunas\n",
            ncol(dadosim), ncol(dadosih)))

# ============================================================================
# 3. Colunas com maioria de NA (mais de 50%): avaliacao do impacto da exclusao
# ============================================================================
# Para cada coluna, avalia-se:
#   a) quanto ela e preenchida entre os casos de diabetes (DIABETES_QUALQUER);
#   b) se alimenta as flags de diabetes e, nesse caso, quantos casos so sao
#      identificados por ela (casos perdidos se a coluna for excluida);
#   c) se o NA e estrutural ("nao se aplica"): a coluna e muito mais
#      preenchida no subgrupo em que o campo se aplica do que fora dele.

cid_diabetes <- "E1[0-4]"
tem_diabetes <- function(x) str_detect(replace_na(as.character(x), ""), cid_diabetes)

# Colunas de origem das flags de diabetes
fontes_flag <- list(
  SIM = c("CAUSABAS", "LINHAA", "LINHAB", "LINHAC", "LINHAD", "LINHAII"),
  SIH = c("DIAG_PRINC", paste0("DIAGSEC", 1:9))
)

# Casos de diabetes identificados SOMENTE por cada coluna de origem
casos_exclusivos <- function(df, fontes) {
  fontes <- intersect(fontes, names(df))
  m <- sapply(fontes, function(col) tem_diabetes(df[[col]]))
  so_esta <- m & (rowSums(m) == 1)
  tibble(coluna = fontes, casos_diab_exclusivos = colSums(so_esta))
}

# Subgrupos em que cada campo se aplica (regras do leiaute oficial)
cond_sim <- list(
  obito_fetal_ou_menor_1_ano = with(dadosim, TIPOBITO == "1" | IDADE_ANOS == 0),
  mulher_10_a_49_anos        = with(dadosim, SEXO == "2" & IDADE_ANOS >= 10 & IDADE_ANOS <= 49),
  causa_externa_V01_Y98      = str_detect(replace_na(dadosim$CAUSABAS, ""), "^[V-Y]"),
  obito_investigado          = dadosim$TPPOS %in% "S",
  atestado_por_IML_ou_SVO    = dadosim$ATESTANTE %in% c("3", "4"),
  anos_2015_a_2018           = dadosim$ANO_ARQUIVO <= 2018,
  ensino_fundamental         = dadosim$ESC2010 %in% c("1", "2")
)
cond_sih <- list(
  financiamento_FAEC = dadosih$FINANC %in% "04",
  sem_CNPJ_do_hospital = is.na(dadosih$CGC_HOSP)
)

grupo_sim <- c(
  IDADEMAE = "obito_fetal_ou_menor_1_ano", ESCMAE = "obito_fetal_ou_menor_1_ano",
  ESCMAE2010 = "obito_fetal_ou_menor_1_ano", ESCMAEAGR1 = "obito_fetal_ou_menor_1_ano",
  SERIESCMAE = "obito_fetal_ou_menor_1_ano", OCUPMAE = "obito_fetal_ou_menor_1_ano",
  QTDFILVIVO = "obito_fetal_ou_menor_1_ano", QTDFILMORT = "obito_fetal_ou_menor_1_ano",
  GRAVIDEZ = "obito_fetal_ou_menor_1_ano", SEMAGESTAC = "obito_fetal_ou_menor_1_ano",
  GESTACAO = "obito_fetal_ou_menor_1_ano", PARTO = "obito_fetal_ou_menor_1_ano",
  OBITOPARTO = "obito_fetal_ou_menor_1_ano", PESO = "obito_fetal_ou_menor_1_ano",
  TPMORTEOCO = "mulher_10_a_49_anos", OBITOGRAV = "mulher_10_a_49_anos",
  OBITOPUERP = "mulher_10_a_49_anos",
  CIRCOBITO = "causa_externa_V01_Y98", ACIDTRAB = "causa_externa_V01_Y98",
  FONTE = "causa_externa_V01_Y98",
  # investigacao de obito (qualquer)
  DTINVESTIG = "obito_investigado", FONTEINV = "obito_investigado",
  TPRESGINFO = "obito_investigado", NUDIASOBIN = "obito_investigado",
  # investigacao de obito de mulher em idade fertil
  DTCADINV = "mulher_10_a_49_anos", TPOBITOCOR = "mulher_10_a_49_anos",
  DTCONINV = "mulher_10_a_49_anos", NUDIASOBCO = "mulher_10_a_49_anos",
  TPNIVELINV = "mulher_10_a_49_anos",
  # investigacao de obito fetal e infantil
  FONTES = "obito_fetal_ou_menor_1_ano", DTCADINF = "obito_fetal_ou_menor_1_ano",
  MORTEPARTO = "obito_fetal_ou_menor_1_ano", ALTCAUSA = "obito_fetal_ou_menor_1_ano",
  DTCONCASO = "obito_fetal_ou_menor_1_ano",
  COMUNSVOIM = "atestado_por_IML_ou_SVO",
  CRM = "anos_2015_a_2018",
  SERIESCFAL = "ensino_fundamental"
)
grupo_sih <- c(FAEC_TP = "financiamento_FAEC", CNPJ_MANT = "sem_CNPJ_do_hospital")

aplicabilidade <- function(df, cols, grupos, conds) {
  map_dfr(cols, function(col) {
    g <- unname(grupos[col])
    if (is.na(g)) {
      return(tibble(coluna = col, subgrupo = NA_character_,
                    pct_preench_no_subgrupo = NA_real_, pct_preench_fora = NA_real_))
    }
    dentro <- conds[[g]] %in% TRUE
    preench <- !is.na(df[[col]])
    tibble(coluna = col, subgrupo = g,
           pct_preench_no_subgrupo = round(100 * mean(preench[dentro]), 1),
           pct_preench_fora = round(100 * mean(preench[!dentro]), 1))
  })
}

avaliar_maioria_na <- function(df, base, grupos, conds) {
  cols <- perfil %>% filter(base == !!base, pct_na > 50, n_preenchido > 0) %>% pull(coluna)
  diab <- df$DIABETES_QUALQUER
  tibble(coluna = cols) %>%
    left_join(perfil %>% filter(base == !!base) %>% select(coluna, pct_na, n_preenchido), by = "coluna") %>%
    mutate(
      n_preench_diabetes = map_dbl(coluna, ~ sum(!is.na(df[[.x]][diab]))),
      pct_preench_diabetes = round(100 * n_preench_diabetes / sum(diab), 1),
      alimenta_flag = coluna %in% fontes_flag[[base]]
    ) %>%
    left_join(casos_exclusivos(df, fontes_flag[[base]]), by = "coluna") %>%
    left_join(aplicabilidade(df, cols, grupos, conds), by = "coluna") %>%
    mutate(
      na_estrutural = !is.na(subgrupo) & pct_preench_no_subgrupo >= 50 &
        pct_preench_no_subgrupo >= 5 * pct_preench_fora,
      recomendacao = case_when(
        alimenta_flag ~ "manter: alimenta a flag de diabetes",
        coluna %in% c("CAUSA_ASSOCIADA_1", "CAUSA_ASSOCIADA_2") ~ "manter: derivada de LINHAII",
        n_preenchido < 100 ~ "excluir: quase vazia (menos de 100 valores)",
        na_estrutural ~ "manter: NA estrutural (campo nao se aplica)",
        TRUE ~ "avaliar: NA sem regra de aplicabilidade confirmada"
      ),
      base = base
    ) %>%
    arrange(desc(pct_na))
}

impacto <- bind_rows(
  avaliar_maioria_na(dadosim, "SIM", grupo_sim, cond_sim),
  avaliar_maioria_na(dadosih, "SIH", grupo_sih, cond_sih)
)

options(width = 200, pillar.width = 200)
cat("\nColunas com mais de 50% de NA -- impacto da exclusao:\n")
impacto %>%
  select(base, coluna, pct_na, n_preenchido, pct_preench_diabetes, casos_diab_exclusivos,
         subgrupo, pct_preench_no_subgrupo, pct_preench_fora, recomendacao) %>%
  print(n = Inf)

cat("\nResumo das recomendacoes:\n")
impacto %>% count(base, recomendacao) %>% print(n = Inf)

# Impacto sobre a identificacao de diabetes caso TODAS as colunas com mais
# de 50% de NA fossem excluidas (regra automatica por limiar)
casos_perdidos <- function(df, fontes, excluidas) {
  restantes <- setdiff(intersect(fontes, names(df)), excluidas)
  ainda_identificado <- Reduce(`|`, lapply(restantes, function(col) tem_diabetes(df[[col]])))
  c(casos = sum(df$DIABETES_QUALQUER),
    perdidos = sum(df$DIABETES_QUALQUER & !ainda_identificado))
}
p_sim <- casos_perdidos(dadosim, fontes_flag$SIM, impacto$coluna[impacto$base == "SIM"])
p_sih <- casos_perdidos(dadosih, fontes_flag$SIH, impacto$coluna[impacto$base == "SIH"])
cat(sprintf(paste0("\nSe todas as colunas com mais de 50%% de NA fossem excluidas:\n",
                   "  SIM: %d de %d obitos com diabetes (%.1f%%) deixariam de ser identificados\n",
                   "  SIH: %d de %d internacoes com diabetes (%.1f%%) deixariam de ser identificadas\n"),
            p_sim[["perdidos"]], p_sim[["casos"]], 100 * p_sim[["perdidos"]] / p_sim[["casos"]],
            p_sih[["perdidos"]], p_sih[["casos"]], 100 * p_sih[["perdidos"]] / p_sih[["casos"]]))

# Exclusao aplicada: apenas as colunas recomendadas como "excluir"
excluir <- impacto %>% filter(str_starts(recomendacao, "excluir"))
cat("\nColunas quase vazias excluidas:\n")
print(excluir %>% select(base, coluna, n_preenchido), n = Inf)
dadosim <- dadosim %>% select(-any_of(excluir$coluna[excluir$base == "SIM"]))
dadosih <- dadosih %>% select(-any_of(excluir$coluna[excluir$base == "SIH"]))
cat(sprintf("Bases de trabalho: SIM com %d colunas; SIH com %d colunas\n",
            ncol(dadosim), ncol(dadosih)))

# ============================================================================
# 4. Exclusoes definidas apos a avaliacao (18/10/2026)
# ============================================================================
# SIM: colunas com mais de 85% de NA, exceto as de causa do obito.
# SIH: SIS_JUST, AUD_JUST, FAEC_TP e CID_NOTIF.
# Os criterios ficam em scripts/selecao_colunas.R, usado tambem pelo
# relatorio Quarto, para que os dois trabalhem com as mesmas colunas.

source(file.path(raiz, "scripts", "selecao_colunas.R"))

sel_sim <- selecionar_colunas_sim(dadosim)
sel_sih <- selecionar_colunas_sih(dadosih)

# Garantia: nenhuma coluna usada nas flags de diabetes pode ser excluida
stopifnot(!any(sel_sim$excluidas %in% fontes_flag$SIM),
          !any(sel_sih$excluidas %in% fontes_flag$SIH))

cat("\nColunas excluidas nesta etapa:\n")
print(tibble(base = c(rep("SIM", length(sel_sim$excluidas)), rep("SIH", length(sel_sih$excluidas))),
             coluna = c(sel_sim$excluidas, sel_sih$excluidas),
             pct_na = round(c(sel_sim$pct_na, sel_sih$pct_na), 2)), n = Inf)

dadosim <- sel_sim$dados
dadosih <- sel_sih$dados
cat(sprintf("Bases de trabalho finais: SIM com %d colunas; SIH com %d colunas\n",
            ncol(dadosim), ncol(dadosih)))

# ============================================================================
# 5. Obitos por municipio de residencia (02/11/2026)
# ============================================================================
# Funcoes em scripts/agregacao_municipios.R (usadas tambem pelo relatorio).
# Quantidade e proporcao (% dos obitos do municipio), pelos dois criterios.
# A taxa por 100 mil habitantes entra quando a base de populacao for
# integrada (ver adicionar_populacao() no script).

source(file.path(raiz, "scripts", "agregacao_municipios.R"))

municipios <- carregar_municipios_se(raiz)
obitos_municipio_ano <- agregar_obitos_municipio_ano(dadosim, municipios)
obitos_municipio <- resumir_periodo(obitos_municipio_ano)

cat("\nObitos de residentes por municipio, 2015-2024 (ordenado por proporcao, qualquer mencao):\n")
obitos_municipio %>%
  filter(!IGNORADO) %>%
  arrange(desc(PROP_DIABETES_QUALQUER)) %>%
  transmute(MUNICIPIO, OBITOS_TOTAL,
            QUALQUER_N = OBITOS_DIABETES_QUALQUER, QUALQUER_PCT = round(PROP_DIABETES_QUALQUER, 1),
            CAUSA_BASICA_N = OBITOS_DIABETES_CAUSA_BASICA, CAUSA_BASICA_PCT = round(PROP_DIABETES_CAUSA_BASICA, 1)) %>%
  print(n = Inf)

ignorado <- obitos_municipio %>% filter(IGNORADO)
cat(sprintf("\nMunicipio ignorado: %d obitos, %d com diabetes (qualquer mencao)\n",
            ignorado$OBITOS_TOTAL, ignorado$OBITOS_DIABETES_QUALQUER))

# ============================================================================
# 6. Internacoes por municipio de residencia (06/11/2026)
# ============================================================================
# Mesmas funcoes da secao 5. Somente residentes de Sergipe (MUNIC_RES
# comecando por 28); as internacoes de residentes de outros estados ficam
# fora. Unidade: internacao (AIH), nao paciente. Criterios lado a lado:
# qualquer mencao e diagnostico principal.

internacoes_municipio_ano <- agregar_internacoes_municipio_ano(dadosih, municipios)
internacoes_municipio <- resumir_periodo(internacoes_municipio_ano)

cat("\nInternacoes de residentes por municipio, 2015-2024 (ordenado por proporcao, qualquer mencao):\n")
internacoes_municipio %>%
  filter(!IGNORADO) %>%
  arrange(desc(PROP_DIABETES_QUALQUER)) %>%
  transmute(MUNICIPIO, INTERNACOES_TOTAL,
            QUALQUER_N = INTERNACOES_DIABETES_QUALQUER, QUALQUER_PCT = round(PROP_DIABETES_QUALQUER, 2),
            DIAG_PRINC_N = INTERNACOES_DIABETES_DIAG_PRINC, DIAG_PRINC_PCT = round(PROP_DIABETES_DIAG_PRINC, 2)) %>%
  print(n = Inf)

fora_se <- resumir_nao_residentes_sih(dadosih)
cat(sprintf("\nResidentes de outros estados (excluidos): %d internacoes, %d com diabetes (qualquer mencao)\n",
            fora_se$internacoes, fora_se$diabetes_qualquer))

# Concentracao por estabelecimento no municipio com a maior proporcao
maior <- internacoes_municipio %>% filter(!IGNORADO) %>% slice_max(PROP_DIABETES_QUALQUER, n = 1)
dadosih %>%
  filter(DIABETES_QUALQUER, MUNIC_RES == maior$CODMUNRES) %>%
  count(CNES, MUNIC_MOV, DIAG_PRINC, sort = TRUE) %>%
  head(10) %>%
  print()

# Relacao entre os municipios: proporcao de internacoes x de obitos
comparacao <- inner_join(
  internacoes_municipio %>% filter(!IGNORADO) %>% select(COD_IBGE, PROP_INT = PROP_DIABETES_QUALQUER),
  obitos_municipio %>% filter(!IGNORADO) %>% select(COD_IBGE, PROP_OBITO = PROP_DIABETES_QUALQUER),
  by = "COD_IBGE"
)
print(cor.test(comparacao$PROP_INT, comparacao$PROP_OBITO, method = "spearman", exact = FALSE))

# ============================================================================
# Leitura dos resultados (base consolidada de 08/10/2026)
# ============================================================================
# - Colunas 100% NA: 4 no SIM (ESTABDESCR, CB_PRE, NUDIASINF, FONTESINF) e
#   6 no SIH (NUM_PROC, CPF_AUT, GESTOR_DT, INFEHOSP, DIAGSEC8, DIAGSEC9).
#   Excluidas acima, sem perda de informacao.
# - Colunas com mais de 50% de NA: 44 no SIM e 12 no SIH. Excluir todas por
#   limiar seria um erro: LINHAD, LINHAII e DIAGSEC1-7 alimentam as flags de
#   diabetes, e sem elas 58,6% dos obitos com diabetes (12.473 de 21.294) e
#   3,7% das internacoes com diabetes (435 de 11.713) deixariam de ser
#   identificados. So LINHAII responde por 12.128 obitos.
# - Na maior parte dessas colunas o NA e estrutural (o campo nao se aplica):
#   blocos de obito fetal/infantil (dados da mae, gestacao, parto, peso),
#   de mulher em idade fertil (gravidez/puerperio, investigacao), de causa
#   externa (CIRCOBITO, FONTE), de atestado por IML/SVO (COMUNSVOIM), de
#   obito investigado (DTINVESTIG, FONTEINV), CRM (so existe em 2015-2018),
#   FAEC_TP (so com financiamento FAEC) e CNPJ_MANT (preenchido exatamente
#   quando CGC_HOSP esta ausente). Nesses subgrupos a coluna e preenchida em
#   64% a 100% dos registros e praticamente nunca fora deles: manter.
# - Excluidas por estarem quase vazias: CAUSAMAT (2 valores), EXAME e
#   CIRURGIA (30 valores cada), nenhuma com caso de diabetes.
# - Decisao (18/10/2026, secao 4): no SIM, excluir todas as colunas com mais
#   de 85% de NA que nao sejam de causa do obito (inclui os blocos
#   materno-infantil, de mulher em idade fertil, de investigacao e de morte
#   violenta); no SIH, excluir SIS_JUST, AUD_JUST, FAEC_TP e CID_NOTIF.
#   Nenhuma das colunas excluidas e usada nas flags de diabetes.
# - Municipios (secao 5): os 21.294 obitos com diabetes distribuem-se pelos
#   75 municipios de residencia; os 110 obitos de municipio ignorado nao
#   tem mencao a diabetes. A proporcao por municipio no periodo varia de
#   8,6% (Feira Nova) a 22,1% (Amparo de Sao Francisco). As maiores sao de
#   municipios pequenos, em que poucos obitos mudam muito a proporcao; entre
#   as menores ha municipios com mais de mil obitos (Poco Redondo, Poco Verde).
# - Internacoes por municipio (secao 6): 970.069 internacoes de residentes
#   de Sergipe (11.390 com diabetes); 30.074 de residentes de outros estados
#   ficam fora (323 com diabetes). As 11.390 internacoes correspondem a
#   8.575 pacientes distintos (chave aproximada). Proporcao estadual de
#   1,17%, variando de 0,26% (Monte Alegre de Sergipe) a 6,13% (Aquidaba).
#   Aquidaba e alto em todos os anos (3,7% a 7,5%): 93% das internacoes com
#   diabetes de residentes ocorreram em um unico hospital do municipio,
#   quase todas com E14.8/E14.9 e tratamento clinico de diabetes; Riachuelo
#   repete o padrao. Indica pratica de internacao/codificacao do hospital
#   local, nao so carga da doenca. Correlacao de Spearman entre a proporcao
#   de internacoes e a de obitos por municipio: 0,35 (p = 0,002).
