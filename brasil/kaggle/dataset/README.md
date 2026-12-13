# Diabetes in Deaths and Hospital Admissions — Brazil (2015–2024)

Record-level microdata from Brazil's public health information systems for **all 27 federative units**, covering **10 years (2015–2024)**. Every death certificate and every hospital admission bill of the period is included, with ready-made flags for diabetes mellitus (ICD-10 **E10–E14**).

| Files | Source | Rows | Columns | Unit |
|---|---|---|---|---|
| `sim_obitos_brasil_<year>.parquet` (10 files, 0.6 GB) | **SIM** — Mortality Information System (death certificates) | 14,484,496 | 92 | one death, filed by state of **residence** |
| `sih_internacoes_brasil_<year>.parquet` (10 files, 5.3 GB) | **SIH/SUS** — Hospital Information System of the public health system (AIH, reduced layout) | 121,564,255 | 114 | one admission bill, filed by state of the **hospital** |
| `data_dictionary.csv` | — | 206 | — | one row per column, in English and Portuguese |
| `arquivos.csv` | — | 20 | — | rows, columns and size of each yearly file |

All yearly files of a system share one schema, so they can be read together as a single table (see Quick start). Files are split by year only to keep each download manageable.

This is the national extension of [Diabetes Deaths & Admissions - Sergipe 2015-2024](https://www.kaggle.com/datasets/tucoteixeira/diabetes-deaths-admissions-sergipe-2015-2024). The same processing rules were applied; the Sergipe rows of this dataset were checked value by value against that dataset.

## What this dataset adds to the raw DATASUS files

DATASUS publishes one compressed `.dbc` file per state and year (SIM) or per state and month (SIH), with every field stored as text. This dataset:

- **consolidates** 270 SIM files and about 3,240 SIH files into one Parquet file per system and year;
- **unifies the schema** across states and years (a column missing from one source file is added as null) and adds `UF_ARQUIVO`, the state of the source file;
- **types every column**: dates as `date`, counts as `integer`, monetary values as `float`, the SIH death indicator as `boolean`; codes (sex, municipality, ICD-10, CNES, procedures) stay as `string` because they are labels with leading zeros. Conversion is strict: a non-empty value that fails to convert stops the processing, so nothing was silently turned into null;
- **decodes age** into `IDADE_ANOS` (completed years) for both systems;
- **adds diabetes flags** for each case definition (below) and SIH helper columns `CHAVE_PACIENTE` (approximate patient key) and `CONTINUACAO_INTERNACAO_LONGA` (long-stay continuation bills);
- converts empty strings and the "99 = unknown" sentinel in `QTDFILVIVO`, `QTDFILMORT` and `SEMAGESTAC` (SIM) to null.

## Diabetes flags

| System | Column | TRUE when ICD-10 E10–E14 appears in… |
|---|---|---|
| SIM | `DIABETES_CAUSA_BASICA` | the underlying cause of death (`CAUSABAS`) |
| SIM | `DIABETES_PARTE1_LINHAS` | Part I of the certificate (`LINHAA`–`LINHAD`) |
| SIM | `DIABETES_PARTE2_ASSOCIADA` | Part II, contributing causes (`LINHAII`) |
| SIM | `DIABETES_QUALQUER` | any of the above |
| SIH | `DIABETES_DIAG_PRINC` | the main diagnosis (`DIAG_PRINC`) |
| SIH | `DIABETES_DIAG_SEC` | any secondary diagnosis (`DIAGSEC1`–`DIAGSEC9`) |
| SIH | `DIABETES_QUALQUER` | either of the above |

Over 2015–2024, **1,679,700 deaths (11.6%)** mention diabetes anywhere on the certificate, and **688,529 (41.0% of those)** have it as the underlying cause. Among admissions, **1,975,234 (1.6%)** mention diabetes, and the main diagnosis alone captures **67.7%** of them.

### By year

| Year | Deaths | mentioning diabetes | % | Admissions | mentioning diabetes | % |
|---|---|---|---|---|---|---|
| 2015 | 1,264,175 | 122,092 | 9.7 | 11,638,853 | 174,753 | 1.5 |
| 2016 | 1,309,774 | 127,936 | 9.8 | 11,527,712 | 178,110 | 1.5 |
| 2017 | 1,312,663 | 133,031 | 10.1 | 11,675,269 | 185,679 | 1.6 |
| 2018 | 1,316,719 | 137,860 | 10.5 | 12,000,838 | 187,459 | 1.6 |
| 2019 | 1,349,801 | 143,265 | 10.6 | 12,356,283 | 195,843 | 1.6 |
| 2020 | 1,556,824 | 213,089 | 13.7 | 10,688,203 | 195,148 | 1.8 |
| 2021 | 1,832,649 | 245,261 | 13.4 | 11,629,005 | 206,698 | 1.8 |
| 2022 | 1,544,266 | 191,508 | 12.4 | 12,520,914 | 211,986 | 1.7 |
| 2023 | 1,465,610 | 179,235 | 12.2 | 13,355,814 | 215,523 | 1.6 |
| 2024 | 1,532,015 | 186,423 | 12.2 | 14,171,364 | 224,035 | 1.6 |

### By state (2015–2024)

Deaths are counted by state of residence; admissions by state of the hospital.

| UF | State | Deaths | % any mention | % underlying cause | Admissions | % any mention |
|---|---|---|---|---|---|---|
| AC | Acre | 42,275 | 9.9 | 3.8 | 489,995 | 1.1 |
| AL | Alagoas | 217,874 | 15.9 | 7.1 | 1,701,688 | 1.0 |
| AM | Amazonas | 201,402 | 11.8 | 5.4 | 1,933,034 | 1.6 |
| AP | Amapá | 37,010 | 10.0 | 4.9 | 407,049 | 0.9 |
| BA | Bahia | 989,111 | 12.2 | 5.8 | 8,280,485 | 1.4 |
| CE | Ceará | 614,395 | 9.2 | 3.7 | 5,116,274 | 1.0 |
| DF | Distrito Federal | 141,211 | 14.6 | 3.8 | 2,159,954 | 1.0 |
| ES | Espírito Santo | 262,604 | 12.7 | 5.3 | 2,546,784 | 1.1 |
| GO | Goiás | 446,644 | 11.4 | 4.2 | 3,621,037 | 1.0 |
| MA | Maranhão | 379,707 | 12.0 | 6.9 | 4,527,894 | 2.1 |
| MG | Minas Gerais | 1,507,389 | 10.3 | 4.1 | 12,831,466 | 1.4 |
| MS | Mato Grosso do Sul | 185,588 | 11.7 | 3.8 | 1,782,107 | 1.1 |
| MT | Mato Grosso | 207,229 | 10.6 | 5.1 | 2,007,053 | 1.1 |
| PA | Pará | 435,477 | 10.8 | 5.2 | 4,881,278 | 1.3 |
| PB | Paraíba | 292,576 | 11.6 | 6.3 | 1,966,168 | 1.6 |
| PE | Pernambuco | 688,776 | 14.9 | 6.0 | 5,731,612 | 1.6 |
| PI | Piauí | 219,120 | 12.5 | 6.3 | 2,132,077 | 1.5 |
| PR | Paraná | 823,200 | 11.9 | 4.9 | 8,610,430 | 0.9 |
| RJ | Rio de Janeiro | 1,501,345 | 11.2 | 4.5 | 7,592,279 | 1.5 |
| RN | Rio Grande do Norte | 227,953 | 14.1 | 6.2 | 1,804,662 | 1.4 |
| RO | Rondônia | 95,682 | 10.8 | 5.1 | 1,183,334 | 1.6 |
| RR | Roraima | 29,773 | 11.4 | 4.6 | 418,324 | 1.6 |
| RS | Rio Grande do Sul | 943,634 | 11.2 | 5.4 | 7,601,021 | 1.1 |
| SC | Santa Catarina | 460,195 | 12.2 | 4.7 | 5,068,006 | 1.0 |
| SE | Sergipe | 142,586 | 14.9 | 6.0 | 1,000,143 | 1.2 |
| SP | São Paulo | 3,304,486 | 11.1 | 3.7 | 25,334,170 | 2.9 |
| TO | Tocantins | 87,254 | 14.6 | 6.3 | 835,931 | 1.5 |

## Quick start

Python (reads all years as one table without loading everything into memory):

```python
from glob import glob
import pyarrow.dataset as ds

sim = ds.dataset(sorted(glob("/kaggle/input/*/sim_obitos_brasil_*.parquet")),
                 format="parquet")
diab = sim.to_table(filter=ds.field("DIABETES_QUALQUER"),
                    columns=["DTOBITO", "UF_ARQUIVO", "CODMUNRES", "SEXO",
                             "IDADE_ANOS", "CAUSABAS"]).to_pandas()
```

R:

```r
library(arrow); library(dplyr)

sih <- open_dataset(Sys.glob("/kaggle/input/*/sih_internacoes_brasil_*.parquet"))
sih |>
  filter(DIABETES_QUALQUER) |>
  count(UF_ARQUIVO, ANO_ARQUIVO) |>
  collect()
```

The SIH files are large (121,564,255 rows in total): filter and select columns before collecting.

## Caveats — read before analysing

- **Coverage differs between systems.** SIM files are organised by state of **residence**: a death of a São Paulo resident that occurred in Minas Gerais is in the SP rows (`CODMUNOCOR` gives the place of death). SIH files are organised by state of the **hospital**: use `MUNIC_RES` for the patient's residence. Summed nationally, both cover the whole country.
- **SIH rows are bills, not patients.** Long stays produce one bill per month (`IDENT = 5`, flagged in `CONTINUACAO_INTERNACAO_LONGA`). Public SIH data have no patient identifier; `CHAVE_PACIENTE` (birth date + sex + municipality of residence) is an approximation and can merge different people. SIH covers only admissions paid by SUS.
- **Secondary diagnoses are filled unevenly across states.** Among admissions that mention diabetes, the share with diabetes as the main diagnosis ranges from 29.9% (SP) to 99.6% (PA) by state, mostly because some states record secondary diagnoses far more often. For comparisons between states or over time, prefer `DIABETES_DIAG_PRINC`; use `DIABETES_QUALQUER` within a state.
- **Municipality codes.** Codes are the 6-digit IBGE codes used by DATASUS. A few records carry codes of Federal District administrative regions (53xxxx), codes for "ignored" municipality (`xx0000`, `000000`) or codes of municipalities that were later merged or extinguished; map them before joining with population data.
- **Age.** Use `IDADE_ANOS`. The SIM age units were verified against birth and death dates (0 minutes, 1 hours, 2 days, 3 months, 4 years, 5 = 100 + years).
- **Sex codes differ:** SIM uses 1 male / 2 female; SIH uses 1 male / 3 female.
- **Zeroed fields.** Several SIH fields are always zero in the public files (`UTI_MES_IN`, `VAL_SADT`, `RUBRICA`, …); they are kept for layout fidelity and marked in the dictionary.
- **Preliminary years.** DATASUS revises past files; the most recent years may still change after the collection date below.

## Columns removed from the public edition

Columns that are empty in every row nationally were dropped. The following were removed because they identify individual people or are free text: `CRM` (SIM; certifying physician), `GESTOR_CPF` (SIH; taxpayer ID of the authorising official), `INSC_PN` (SIH; prenatal-programme registration) `AUD_JUST`, `SIS_JUST` (SIH; free-text justifications) and `ESTABDESCR` (SIM; free-text facility name, filled in only 638 records of 2015; use `CODESTAB`). The remaining record-level fields are the same ones DATASUS publishes openly.

## Provenance

- Source: DATASUS FTP (`ftp.datasus.gov.br`) — `SIM/CID10/DORES` (DO files) and `SIHSUS/200801_/Dados` (RD files), all 27 states.
- Download: `baixar_datasus_brasil.py` fetches each `.dbc` file from the DATASUS FTP or, when the FTP is unreachable (it only accepts connections from Brazil), from the public HTTPS mirror of the same folder tree maintained by Raphael Saldanha (Fiocruz). Files are converted with `pyreaddbc` + `dbfread`, keeping every field as text; the source and MD5 of every file are logged. Collected in December 2026.
- Processing: R 4.5 (`arrow`, `dplyr`), one source file at a time (`tratamento_brasil.R`), then this public edition (`edicao_publica_brasil.R`). The scripts are included for transparency; the full code is on GitHub: <https://github.com/TucoTeixeira/simsihconsolidadodiabetes>.

## Source, citation and licence

Original data: Brazil, Ministry of Health, Department of Informatics of the Unified Health System (DATASUS) — SIM and SIH/SUS. These are public microdata. This compilation (processing, typing, flags, documentation and code) is released under the [Creative Commons Attribution 4.0 International licence (CC BY 4.0)](https://creativecommons.org/licenses/by/4.0/): you may share and adapt it for any purpose, including commercial, as long as you give appropriate credit. Please cite both the original source and this dataset.

Suggested citation: SANTANA, Arthur Teixeira Lima de. *Diabetes in Deaths and Hospital Admissions — Brazil (2015–2024)* [dataset]. Kaggle, 2026. Compiled from DATASUS/SIM and DATASUS/SIH-SUS microdata.

---

## Resumo em português

Microdados do **SIM** (declarações de óbito, organizadas por UF de residência) e do **SIH/SUS** (AIH reduzida, organizadas por UF do estabelecimento) das **27 unidades da federação**, de **2015 a 2024**: 14,484,496 óbitos e 121,564,255 internações, em um arquivo Parquet por sistema e ano, com o mesmo esquema em todos os anos. As bases contêm a população inteira de registros, com colunas de sinalização de diabetes mellitus (CID-10 E10–E14) por critério. As colunas foram tipadas, a idade foi decodificada em `IDADE_ANOS`, foi acrescentada a coluna `UF_ARQUIVO` e os campos que identificam pessoas (`CRM`, `GESTOR_CPF`, `INSC_PN`) e os textos livres foram retirados desta edição pública. O dicionário (`data_dictionary.csv`) descreve cada coluna em inglês e em português. Versão apenas de Sergipe: <https://www.kaggle.com/datasets/tucoteixeira/diabetes-deaths-admissions-sergipe-2015-2024>.
