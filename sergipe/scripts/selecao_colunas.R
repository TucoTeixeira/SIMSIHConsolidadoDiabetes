# ============================================================================
# Selecao de colunas para analise (definida na analise exploratoria)
# ============================================================================
#
# Criterios decididos em scripts/exploratória.R (18/10/2026), usados tanto
# na analise exploratoria quanto no relatorio resultados_diabetes.qmd, para
# que os dois trabalhem exatamente com as mesmas colunas.
#
#   SIM: exclui as colunas inteiramente vazias e as com mais de 85% de NA,
#        exceto as colunas de causa do obito (LINHAA-LINHAD, LINHAII,
#        CAUSABAS, CAUSABAS_O, CAUSA_ASSOCIADA_1/2).
#   SIH: exclui as colunas inteiramente vazias e SIS_JUST, AUD_JUST,
#        FAEC_TP e CID_NOTIF.
#
# As flags de diabetes ja foram calculadas no tratamento
# (tratamento_consolidacao.R) e nao sao afetadas. As bases consolidadas em
# disco nao sao alteradas: a selecao vale para o objeto carregado no R.

LIMIAR_NA_SIM <- 85
PADRAO_COLUNAS_CAUSA_SIM <- "^(LINHA|CAUSABAS|CAUSA_ASSOCIADA)"
EXCLUIR_SIH <- c("SIS_JUST", "AUD_JUST", "FAEC_TP", "CID_NOTIF")

pct_na_colunas <- function(df) {
  vapply(df, function(x) 100 * mean(is.na(x)), numeric(1))
}

selecionar_colunas_sim <- function(df) {
  p <- pct_na_colunas(df)
  vazias <- names(p)[p == 100]
  acima_limiar <- names(p)[p > LIMIAR_NA_SIM & !grepl(PADRAO_COLUNAS_CAUSA_SIM, names(p))]
  excluidas <- union(vazias, acima_limiar)
  list(dados = df[, setdiff(names(df), excluidas), drop = FALSE],
       excluidas = excluidas, pct_na = p[excluidas])
}

selecionar_colunas_sih <- function(df) {
  p <- pct_na_colunas(df)
  vazias <- names(p)[p == 100]
  excluidas <- union(vazias, intersect(EXCLUIR_SIH, names(df)))
  list(dados = df[, setdiff(names(df), excluidas), drop = FALSE],
       excluidas = excluidas, pct_na = p[excluidas])
}
