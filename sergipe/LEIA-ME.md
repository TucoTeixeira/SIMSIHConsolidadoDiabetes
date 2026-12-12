# Coleta de dados de Diabetes — SIM e SIH/SUS, Sergipe, 2015–2024

Esta pasta contém apenas a consolidação de **Sergipe**. A extensão para o Brasil inteiro fica em `..\brasil\`, com scripts, dados e relatório próprios.

Projeto de pesquisa sobre diabetes mellitus (CID-10 E10–E14) a partir dos microdados do DATASUS.
A documentação metodológica completa está em `docs/dicionario-variaveis-sim-sih.md`.

## Estrutura

```
sergipe/
├── SIM/<ano>/DOSE<ano>.parquet            dados brutos do SIM (1 arquivo por ano)
├── SIH/<ano>/RDSE<aa><mm>.parquet         dados brutos do SIH (1 arquivo por mês)
├── SIM/SIM_consolidado_2015_2024.parquet  base tratada do SIM (todos os óbitos + flags)
├── SIH/SIH_consolidado_2015_2024.parquet  base tratada do SIH (todas as internações + flags)
├── SIM/SIM_diabetes_municipio_ano_2015_2024.csv/.parquet   óbitos por município e ano
├── SIH/SIH_diabetes_municipio_ano_2015_2024.csv/.parquet   internações por município e ano
├── scripts/
│   ├── baixar_datasus.py          1. coleta (FTP do DATASUS ou espelho HTTPS)
│   ├── tratamento_consolidacao.R  2. consolidação, flags, tipagem, edição pública
│   ├── agregacao_municipios.R     3. agregação por município de residência
│   ├── selecao_colunas.R          (usado pela exploratória e pelo relatório)
│   ├── exploratória.R             análise exploratória (valores ausentes, municípios)
│   └── gerar_dicionario_kaggle.py dicionário de colunas da edição pública
├── apresentacoes/resultados_diabetes.qmd  relatório (resultados e conclusões, ABNT)
├── dicionarios/                    tabelas do DATASUS (CADMUN) e malha municipal do IBGE
├── kaggle/                         pacote da edição pública
├── docs/dicionario-variaveis-sim-sih.md
└── logs/                           registro de cada coleta (origem e md5 de cada arquivo)
```

## Requisitos

- Python 3.9 a 3.13: `pip install pyreaddbc dbfread pandas pyarrow`
- R 4.4 ou mais recente:
  `install.packages(c("arrow", "dplyr", "stringr", "tidyr", "purrr", "foreign", "ggplot2", "scales", "knitr", "rmarkdown", "sf"))`
- Quarto (o PDF usa o Typst, que já vem com o Quarto)

## Reconstruir tudo do zero

Na pasta desta parte do projeto (por padrão `C:\ColetaDiabetes\sergipe`; para outra pasta, defina a variável de ambiente `COLETA_DIABETES_ROOT`):

```
python scripts\baixar_datasus.py
Rscript scripts\tratamento_consolidacao.R
Rscript scripts\agregacao_municipios.R
cd apresentacoes
quarto render resultados_diabetes.qmd --to html
quarto render resultados_diabetes.qmd --to typst
```

A coleta pula os arquivos que já existem, então pode ser interrompida e retomada. No fim ela compara
o número de registros de cada ano com os totais da coleta original (out/2026).

Totais de referência: SIM 142.586 óbitos (21.294 com menção a diabetes); SIH 1.000.143 internações
(11.713 com menção a diabetes).
