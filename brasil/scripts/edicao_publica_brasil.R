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

# ESTABDESCR: texto livre (nome do estabelecimento), preenchido só em 638 óbitos de 2015;
# redundante com CODESTAB (CNES). Vazio em Sergipe, por isso lá saiu como coluna vazia.
RETIRADAS <- list(SIM = c("CRM", "ESTABDESCR"), SIH = c("GESTOR_CPF", "INSC_PN", "AUD_JUST", "SIS_JUST"))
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

  # Um arquivo por ano, escrito em fluxo: cada arquivo tratado (UF x ano ou UF x mes)
  # vira um ou mais grupos de linhas do arquivo anual. A memória fica limitada ao maior
  # arquivo de origem; write_dataset() sobre o ano inteiro do SIH esgotou a RAM (8 GB).
  esquema <- arrow::schema(lapply(manter, function(nome) ds$schema$GetFieldByName(nome)))
  pasta_sis <- file.path(raiz, "dados", "consolidado", sistema)
  anos <- sort(as.integer(list.files(pasta_sis, pattern = "^[0-9]{4}$")))
  for (ano in anos) {
    origens <- sort(list.files(file.path(pasta_sis, ano), pattern = "\\.parquet$", full.names = TRUE))
    destino <- file.path(pasta_saida, sprintf("%s_%d.parquet", NOMES[[sistema]], ano))
    temporario <- paste0(destino, ".parcial")
    saida <- FileOutputStream$create(temporario)
    escritor <- ParquetFileWriter$create(
      esquema, saida,
      properties = ParquetWriterProperties$create(names(esquema), compression = "zstd"))
    for (origem in origens) {
      tabela <- read_parquet(origem, col_select = all_of(manter), as_data_frame = FALSE)
      escritor$WriteTable(tabela$cast(esquema), chunk_size = 1e6)
      rm(tabela)
    }
    escritor$Close()
    saida$close()
    file.rename(temporario, destino)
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
