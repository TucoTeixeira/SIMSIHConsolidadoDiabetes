# Diabetes in Deaths and Hospital Admissions — Sergipe, Brazil (2015–2024)

Record-level microdata from Brazil's public health information systems for the state of **Sergipe**, covering **10 years (2015–2024)**:

| File | Source | Rows | Columns | Unit |
|---|---|---|---|---|
| `sim_obitos_sergipe_2015_2024.parquet` | **SIM** — Mortality Information System (death certificates) | 142,586 | 91 | one death of a Sergipe resident |
| `sih_internacoes_sergipe_2015_2024.parquet` | **SIH/SUS** — Hospital Information System of the Brazilian public health system (AIH, reduced layout) | 1,000,143 | 111 | one hospital admission bill (AIH) in a Sergipe facility |
| `data_dictionary.csv` | — | 202 | — | one row per column, in English and Portuguese |

Both files contain the **whole population** of records (not only diabetes cases) plus ready-made flags for diabetes mellitus (ICD-10 **E10–E14**), so you can compute proportions, compare diabetic and non-diabetic records, or ignore the flags and use the data for any other question.

## What this dataset adds to the raw DATASUS files

The raw data are published by DATASUS as one compressed `.dbc` file per year (SIM) or per month (SIH), with every field stored as text. This dataset:

- **consolidates** 10 yearly SIM files and 120 monthly SIH files into one Parquet file per system;
- **types every column**: dates as `date`, counts as `integer`, monetary values as `float`, the SIH death indicator as `boolean`; codes (sex, municipality, ICD-10, CNES, procedures) stay as `string` because they are labels and many have leading zeros. Conversion was strict: the processing script stops if any non-empty value fails to convert, so no value was silently turned into null;
- **types every month the same way**: the raw files are read with every field as text and each column is converted explicitly, so all 120 SIH months share one schema;
- **decodes age** into `IDADE_ANOS` (completed years) for both systems — the raw age fields are composite codes;
- **adds diabetes flags** for each case definition (see below);
- **adds helper columns** for SIH: `CHAVE_PACIENTE` (approximate patient key) and `CONTINUACAO_INTERNACAO_LONGA` (long-stay continuation bills);
- converts empty strings to null and the "99 = unknown" sentinel to null in `QTDFILVIVO`, `QTDFILMORT` and `SEMAGESTAC` (SIM).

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

The definition matters a lot for deaths: over 2015–2024, **21,294 deaths (14.9%)** mention diabetes anywhere on the certificate, but only **8,512 (40.0% of those)** have it as the underlying cause. For admissions, the main diagnosis alone captures **96.3%** of the **11,713** admissions that mention diabetes.

| Year | Deaths | mentioning diabetes | % | Admissions | mentioning diabetes | % |
|---|---|---|---|---|---|---|
| 2015 | 13,453 | 1,855 | 13.8 | 95,858 | 1,057 | 1.1 |
| 2016 | 13,516 | 1,868 | 13.8 | 95,004 | 1,148 | 1.2 |
| 2017 | 13,321 | 2,043 | 15.3 | 92,607 | 1,194 | 1.3 |
| 2018 | 13,024 | 1,786 | 13.7 | 94,777 | 1,255 | 1.3 |
| 2019 | 13,473 | 1,831 | 13.6 | 94,923 | 1,032 | 1.1 |
| 2020 | 15,793 | 2,592 | 16.4 | 86,664 | 1,252 | 1.4 |
| 2021 | 16,675 | 2,694 | 16.2 | 95,533 | 1,187 | 1.2 |
| 2022 | 14,791 | 2,388 | 16.1 | 107,788 | 1,060 | 1.0 |
| 2023 | 14,087 | 2,102 | 14.9 | 116,500 | 1,134 | 1.0 |
| 2024 | 14,453 | 2,135 | 14.8 | 120,489 | 1,394 | 1.2 |

## Quick start

Python:

```python
import pandas as pd

sim = pd.read_parquet("sim_obitos_sergipe_2015_2024.parquet")
sim_diabetes = sim[sim["DIABETES_QUALQUER"]]
sim["DTOBITO"] = pd.to_datetime(sim["DTOBITO"])  # date32 is read as Python date objects
```

R:

```r
library(arrow); library(dplyr)

sih <- read_parquet("sih_internacoes_sergipe_2015_2024.parquet")
sih_diabetes <- sih |> filter(DIABETES_QUALQUER)
```

A getting-started notebook reproduces the table above, the case-definition comparison and basic age and outcome summaries.

## Caveats — read before analysing

- **Coverage differs between files.** SIM rows are deaths of **residents** of Sergipe, wherever they occurred (`CODMUNOCOR` can be outside the state). SIH rows are admissions **in facilities located in** Sergipe, whatever the patient's residence (`MUNIC_RES`).
- **SIH rows are bills, not patients.** `N_AIH` identifies the admission bill. Long stays produce one bill per month (`IDENT = 5`, flagged in `CONTINUACAO_INTERNACAO_LONGA`). Public SIH data have no patient identifier: `CPF_AUT` is always empty. `CHAVE_PACIENTE` (birth date + sex + municipality of residence) is only an approximation and can merge different people.
- **Age.** Use `IDADE_ANOS`. In SIM, the official PDF layout lists the age units incorrectly; the coding used here (0 minutes, 1 hours, 2 days, 3 months, 4 years, 5 = 100 + years) was verified against birth and death dates. `IDADE_ANOS` matches the age computed from the dates in 100% of SIM records and in 99.74% of SIH records (99.93% within one year).
- **Sex codes differ:** SIM uses 1 male / 2 female; SIH uses 1 male / 3 female.
- **Zeroed fields.** Several SIH fields are always zero in the public files (`UTI_MES_IN`, `VAL_SADT`, `RUBRICA`, …) and `DIAG_SECUN` has been filled with zeros since 2015; they are kept for layout fidelity and marked in the dictionary.
- **Layout change.** SIM dropped the attending physician's registration number (`CRM`) from 2019 on; it is not included in this dataset.
- **Code lists.** The dictionary gives code meanings where the official layout documents them. Some SIH code lists (e.g. `RACA_COR`, `CAR_INT`, `COBRANCA`) are not in the layout document and are left undecoded.

## Columns removed from the public edition

Besides columns that are empty in 100% of rows (`ESTABDESCR`, `CB_PRE`, `NUDIASINF`, `FONTESINF` in SIM; `NUM_PROC`, `CPF_AUT`, `GESTOR_DT`, `INFEHOSP`, `DIAGSEC8`, `DIAGSEC9` in SIH), the following were removed because they identify individual people or are free text:

- `CRM` (SIM): professional registration of the certifying physician;
- `GESTOR_CPF` (SIH): taxpayer ID of the official who authorised the bill;
- `INSC_PN` (SIH): prenatal-programme registration number;
- `AUD_JUST`, `SIS_JUST` (SIH): free-text justifications.

The remaining record-level fields (dates of birth and death, sex, municipality, postal code in SIH) are the same ones DATASUS publishes openly.

## Provenance

- Source: DATASUS FTP (`ftp.datasus.gov.br`) — `SIM/CID10/DORES` (DO files, by residence) and `SIHSUS/200801_/Dados` (RD files).
- Download: `baixar_datasus.py` fetches each `.dbc` file from the DATASUS FTP server or, when the FTP is unreachable (it only accepts connections from Brazil), from the public HTTPS mirror of the same folder tree maintained by Raphael Saldanha (Fiocruz), and converts it with `pyreaddbc` + `dbfread`. The source and MD5 of every file are logged. The current files were collected on 10 Dec 2026 and match the yearly record counts of the first collection (Sep–Oct 2026). DATASUS may revise past files; later downloads can differ slightly.
- Processing: R 4.5 (`arrow`, `dplyr`). The download script (`baixar_datasus.py`) and the processing script (`tratamento_consolidacao.R`) are included for transparency; they use the author's local folder layout.

## Source, citation and licence

Original data: Brazil, Ministry of Health, Department of Informatics of the Unified Health System (DATASUS) — Mortality Information System (SIM) and Hospital Information System (SIH/SUS). These are public microdata. This compilation (processing, typing, flags, documentation and code) is released under the [Creative Commons Attribution 4.0 International licence (CC BY 4.0)](https://creativecommons.org/licenses/by/4.0/): you may share and adapt it for any purpose, including commercial, as long as you give appropriate credit. Please cite both the original source and this dataset.

Suggested citation: SANTANA, Arthur Teixeira Lima de. *Diabetes in Deaths and Hospital Admissions — Sergipe, Brazil (2015–2024)* [dataset]. Kaggle, 2026. Compiled from DATASUS/SIM and DATASUS/SIH-SUS microdata.

---

## Resumo em português

Microdados do **SIM** (declarações de óbito de residentes em Sergipe) e do **SIH/SUS** (AIH reduzida de internações em estabelecimentos de Sergipe), de **2015 a 2024**, consolidados em um arquivo Parquet por sistema. As bases contêm a população inteira de registros, com colunas de sinalização de diabetes mellitus (CID-10 E10–E14) por critério (causa básica, parte I e parte II da declaração de óbito; diagnóstico principal e secundários da internação). Todas as colunas foram tipadas (datas, inteiros, valores monetários e lógicos; códigos mantidos como texto), a idade foi decodificada em `IDADE_ANOS` e os campos que identificam pessoas (`CRM`, `GESTOR_CPF`, `INSC_PN`) e os textos livres foram retirados desta edição pública. O dicionário de variáveis (`data_dictionary.csv`) traz a descrição de cada coluna em inglês e em português, a partir dos dicionários oficiais do DATASUS.
