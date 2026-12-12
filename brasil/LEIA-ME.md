# Coleta de dados de Diabetes — SIM e SIH/SUS, Brasil, 2015–2024

Extensão nacional do projeto. Usa as **mesmas regras de tratamento** da consolidação de Sergipe (pasta `..\sergipe\`), mas é independente dela: scripts, dados, logs e relatório próprios. Nada desta pasta altera a parte de Sergipe.

## O que muda em relação a Sergipe

| | Sergipe | Brasil |
|---|---|---|
| Registros (2015–2024) | 142.586 óbitos; 1.000.143 internações | ≈ 13,9 milhões de óbitos; ≈ 127 milhões de internações |
| Download | 84 MB | 10,3 GB |
| Base consolidada | 1 arquivo Parquet por sistema | 1 arquivo por UF e ano (SIM) ou por UF e mês (SIH), com esquema único, lidos juntos com `arrow::open_dataset()` |
| Memória | base inteira na memória (1,6 GB) | arquivo a arquivo; ≈ 1,6 GB por processo |
| SIH | internações em hospitais de Sergipe | internações em todos os hospitais do país (inclui residentes internados fora do próprio estado) |
| Edição pública (Kaggle) | sim | não |

## Estrutura

```
brasil/
├── scripts/
│   ├── baixar_datasus_brasil.py   1. coleta (várias UFs, conversão em paralelo)
│   ├── tratamento_brasil.R        2. tratamento arquivo a arquivo -> dados/consolidado/
│   ├── agregacao_brasil.R         3. agregação por município e por UF de residência
│   └── testes/conferir_sergipe.R  conferência com a parte de Sergipe
├── dados/
│   ├── brutos/SIM/<ano>/DO<UF><ano>.parquet
│   ├── brutos/SIH/<ano>/RD<UF><aa><mm>.parquet
│   ├── consolidado/SIM/<ano>/DO<UF><ano>.parquet    (+ esquema_SIM.txt)
│   ├── consolidado/SIH/<ano>/RD<UF><aa><mm>.parquet (+ esquema_SIH.txt)
│   └── agregados/   SIM/SIH_diabetes_municipio_ano e _uf_ano (.csv e .parquet)
├── dicionarios/   CADMUN e TABUF (DATASUS) e lista de municípios do IBGE
├── apresentacoes/ relatório nacional (a fazer, após a coleta completa)
└── logs/          coleta e tratamento: origem, md5, linhas, tempo e erros de cada arquivo
```

## Requisitos

- Disco: cerca de 25 GB livres (≈ 7 GB de brutos + ≈ 6 GB consolidados, com folga).
- Memória: cerca de 1,6 GB por processo (`--processos 2` pede ≈ 3,2 GB).
- Python 3.9 a 3.13: `pip install pyreaddbc dbfread pandas pyarrow`
- R 4.4+: `install.packages(c("arrow", "dplyr", "stringr", "tidyr", "purrr", "foreign", "jsonlite"))`

## Como rodar

Na pasta `brasil` (por padrão `C:\ColetaDiabetes\brasil`; para outra pasta, defina `COLETA_DIABETES_BRASIL_ROOT`):

```
python scripts\baixar_datasus_brasil.py --processos 2
Rscript scripts\tratamento_brasil.R --processos 2
Rscript scripts\agregacao_brasil.R
```

As duas primeiras etapas aceitam `--ufs`, `--anos` e `--sistema` e pulam o que já foi feito, então podem ser interrompidas e retomadas. Um erro de conversão num arquivo não interrompe os outros: ele é listado no fim e no log.

Para conferir com a parte de Sergipe (com as pastas `sergipe` e `brasil` lado a lado):

```
Rscript scripts\testes\conferir_sergipe.R
```

## Tempos medidos (máquina de 2 núcleos, 2 processos)

| Etapa | Teste | Estimativa para o Brasil |
|---|---|---|
| Coleta | SE + AC, 10 anos (1,7 milhão de registros): 1 min | ≈ 1 a 1,5 h, dependendo da internet |
| Tratamento | SP 2024 (3,2 milhões de registros): 88 s, 3,2 GB de pico | ≈ 1 a 1,5 h |
| Agregação | SE + AC + SP 2024: 8 s | poucos minutos |

## Decisões de tratamento próprias da base nacional

- **Esquema único:** todos os arquivos consolidados têm as mesmas colunas, na mesma ordem e com os mesmos tipos; colunas que faltam num arquivo entram como vazias.
- **Nova coluna `UF_ARQUIVO`:** UF do arquivo de origem (no SIM, UF de residência; no SIH, UF do hospital).
- **Municípios:** a lista do IBGE (5.571) é a referência, porque o CADMUN do DATASUS não tem os municípios criados em 2013 (por exemplo, Pescaria Brava/SC e Paraíso das Águas/MS). Do CADMUN vêm a região de saúde, os códigos de município ignorado (UF0000 e 000000) e os sucessores de códigos transferidos ou extintos. Os códigos de regiões administrativas do Distrito Federal são somados a Brasília (530010). Códigos que não constem de nenhuma tabela são mantidos e marcados (`FORA_DA_TABELA`).
