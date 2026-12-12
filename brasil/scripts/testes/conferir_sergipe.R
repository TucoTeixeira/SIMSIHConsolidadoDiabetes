# Confere, celula a celula, se o tratamento nacional aplicado a Sergipe
# reproduz a base consolidada da parte de Sergipe (sergipe/SIM e sergipe/SIH).
# Uso: Rscript scripts/testes/conferir_sergipe.R  (com as duas pastas lado a lado)
suppressPackageStartupMessages({ library(arrow); library(dplyr) })
raiz_br <- Sys.getenv("COLETA_DIABETES_BRASIL_ROOT", unset = "C:/ColetaDiabetes/brasil")
raiz_se <- Sys.getenv("COLETA_DIABETES_ROOT", unset = "C:/ColetaDiabetes/sergipe")

comparar <- function(sistema, arquivo_se, padrao) {
  se <- read_parquet(file.path(raiz_se, sistema, arquivo_se))
  arquivos <- sort(list.files(file.path(raiz_br, "dados", "consolidado", sistema), pattern = padrao,
                              recursive = TRUE, full.names = TRUE))
  # mesma ordem da consolidacao de Sergipe: por ano (SIM) ou por ano e mes (SIH)
  br <- bind_rows(lapply(arquivos, read_parquet))
  cat(sprintf("%s: Sergipe %d x %d | nacional (SE) %d x %d\n", sistema, nrow(se), ncol(se), nrow(br), ncol(br)))
  so_se <- setdiff(names(se), names(br)); so_br <- setdiff(names(br), names(se))
  cat("  colunas so na base de Sergipe:", if (length(so_se)) paste(so_se, collapse = ", ") else "(nenhuma)", "\n")
  cat("  colunas so na base nacional:", if (length(so_br)) paste(so_br, collapse = ", ") else "(nenhuma)", "\n")
  stopifnot(nrow(se) == nrow(br))
  diferentes <- Filter(function(col) !identical(se[[col]], br[[col]]), intersect(names(se), names(br)))
  cat("  colunas com algum valor ou tipo diferente:", if (length(diferentes)) paste(diferentes, collapse = ", ") else "(nenhuma)", "\n")
  invisible(diferentes)
}
d1 <- comparar("SIM", "SIM_consolidado_2015_2024.parquet", "^DOSE")
d2 <- comparar("SIH", "SIH_consolidado_2015_2024.parquet", "^RDSE")
if (length(c(d1, d2))) quit(status = 1)
cat("OK: o tratamento nacional reproduz exatamente a base de Sergipe.\n")

# Agregacao por municipio: os obitos de residentes de Sergipe devem coincidir
# com a agregacao de Sergipe. Nas internacoes, a base nacional soma tambem os
# sergipanos internados em hospitais de outras UFs (que a parte de Sergipe
# nao tem), entao a diferenca deve ser >= 0 e vir so de hospitais de fora.
ag_br <- read_parquet(file.path(raiz_br, "dados", "agregados", "SIM_diabetes_municipio_ano_2015_2024.parquet")) %>%
  filter(UF_COD == "28")
ag_se <- read_parquet(file.path(raiz_se, "SIM", "SIM_diabetes_municipio_ano_2015_2024.parquet"))
m <- inner_join(ag_se, ag_br, by = c("CODMUNRES" = "CODMUN", "ANO"), suffix = c("_se", "_br"))
stopifnot(nrow(m) == nrow(ag_se),
          all(m$OBITOS_TOTAL_se == m$OBITOS_TOTAL_br),
          all(m$OBITOS_DIABETES_QUALQUER_se == m$OBITOS_DIABETES_QUALQUER_br),
          all(m$OBITOS_DIABETES_CAUSA_BASICA_se == m$OBITOS_DIABETES_CAUSA_BASICA_br))
cat("OK: obitos por municipio de Sergipe identicos nas duas agregacoes (", nrow(m), "linhas municipio x ano)\n")

ih_br <- read_parquet(file.path(raiz_br, "dados", "agregados", "SIH_diabetes_municipio_ano_2015_2024.parquet")) %>% filter(UF_COD == "28")
ih_se <- read_parquet(file.path(raiz_se, "SIH", "SIH_diabetes_municipio_ano_2015_2024.parquet"))
h <- inner_join(ih_se, ih_br, by = c("CODMUNRES" = "CODMUN", "ANO"), suffix = c("_se", "_br"))
fora <- open_dataset(file.path(raiz_br, "dados", "consolidado", "SIH")) %>%
  filter(substr(MUNIC_RES, 1, 2) == "28", UF_ARQUIVO != "SE") %>%
  group_by(UF_ARQUIVO) %>% summarise(internacoes = n(), diabetes = sum(as.integer(DIABETES_QUALQUER))) %>% collect()
stopifnot(all(h$INTERNACOES_TOTAL_br >= h$INTERNACOES_TOTAL_se),
          sum(h$INTERNACOES_TOTAL_br) - sum(h$INTERNACOES_TOTAL_se) == sum(fora$internacoes),
          sum(h$INTERNACOES_DIABETES_QUALQUER_br) - sum(h$INTERNACOES_DIABETES_QUALQUER_se) == sum(fora$diabetes))
cat("OK: internacoes de residentes de Sergipe = as da parte de Sergipe + as feitas em hospitais de outras UFs:\n")
print(as.data.frame(fora), row.names = FALSE)
