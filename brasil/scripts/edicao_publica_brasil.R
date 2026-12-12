# ============================================================================
# Edicao publica (Kaggle) da base nacional - SIM e SIH/SUS, Brasil, 2015-2024
# ============================================================================
#
# Mesmas regras da edicao publica de Sergipe:
#   - SIM: sem CRM (registro profissional do medico atestante);
#   - SIH: sem GESTOR_CPF (CPF do gestor), INSC_PN (numero da gestante no
#     pre-natal) e os textos livres AUD_JUST e SIS_JUST;
#   - sem colunas inteiramente vazias no pais inteiro.
#
# Diferenca: em vez de um arquivo por sistema, um arquivo por ANO, para que
# quem baixar do Kaggle possa pegar so os anos de interesse:
#   kaggle/dataset/sim_obitos_brasil_<ano>.parquet
#   kaggle/dataset/sih_internacoes_brasil_<ano>.parquet
#
# Os arquivos sao escritos em fluxo pelo arrow (write_dataset), sem carregar
# um ano inteiro do SIH na memoria.
#
# Uso (na pasta brasil/, depois de tratamento_brasil.R):
#   Rscript scripts/edicao_publica_brasil.R

suppressPackageStartupMessages({ library(arrow); library(dplyr) })

raiz <- Sys.getenv("COLETA_DIABETES_BRASIL_ROOT", unset = "C:/ColetaDiabetes/brasil")
pasta_saida <- file.path(raiz, "kaggle", "dataset")
dir.create(pasta_saida, recursive = TRUE, showWarnings = FALSE)

RETIRADAS <- list(SIM = "CRM", SIH = c("GESTOR_CPF", "INSC_PN", "AUD_JUST", "SIS_JUST"))
NOMES <- c(SIM = "sim_obitos_brasil", SIH = "sih_internacoes_brasil")

colunas_vazias <- function(ds) {
  total <- ds %>% count() %>% collect() %>% pull(n)
  nulos <- ds %>% summarise(across(everything(), ~ sum(as.integer(is.na(.x))))) %>% collect()
  names(nulos)[unlist(nulos[1, ]) == total]
}

resumo <- list()
for (sistema in c("SIM", "SIH")) {
  ds <- open_dataset(file.path(raiz, "dados", "consolidado", sistema))
  vazias <- colunas_vazias(ds)
  manter <- setdiff(names(ds), c(RETIRADAS[[sistema]], vazias))
  cat(sprintf("%s: %d colunas na base interna; retiradas %s e %d vazia(s) (%s); ficam %d\n",
              sistema, length(names(ds)), paste(RETIRADAS[[sistema]], collapse = ", "),
              length(vazias), paste(vazias, collapse = ", "), length(manter)))

  anos <- ds %>% distinct(ANO_ARQUIVO) %>% collect() %>% pull() %>% sort()
  for (ano in anos) {
    temporario <- file.path(pasta_saida, paste0(".tmp_", sistema, "_", ano))
    unlink(temporario, recursive = TRUE)
    ds %>% filter(ANO_ARQUIVO == ano) %>% select(all_of(manter)) %>%
      write_dataset(temporario, format = "parquet", basename_template = "parte-{i}.parquet")
    partes <- list.files(temporario, full.names = TRUE)
    stopifnot(length(partes) == 1)
    destino <- file.path(pasta_saida, sprintf("%s_%d.parquet", NOMES[[sistema]], ano))
    file.rename(partes, destino)
    unlink(temporario, recursive = TRUE)
    linhas <- open_dataset(destino) %>% count() %>% collect() %>% pull(n)
    resumo[[length(resumo) + 1]] <- data.frame(sistema = sistema, ano = ano, arquivo = basename(destino),
                                               linhas = linhas, colunas = length(manter),
                                               megabytes = round(file.size(destino) / 1e6, 1))
    cat(sprintf("  %s: %d linhas, %.0f MB\n", basename(destino), linhas, file.size(destino) / 1e6))
  }
  stopifnot(sum(sapply(Filter(function(r) r$sistema == sistema, resumo), `[[`, "linhas")) ==
              (ds %>% count() %>% collect() %>% pull(n)))
}
resumo <- do.call(rbind, resumo)
write.csv(resumo, file.path(pasta_saida, "arquivos.csv"), row.names = FALSE)
cat(sprintf("Total: %d arquivos, %.1f GB\n", nrow(resumo), sum(resumo$megabytes) / 1000))
