"""Gera README.md e dataset-metadata.json da edição pública nacional (Kaggle).

Todos os números do README são calculados dos próprios arquivos Parquet da
pasta, para que a documentação nunca divirja dos dados publicados.

Uso:  python scripts/gerar_readme_kaggle_brasil.py kaggle/dataset
"""
import csv
import json
import sys
from pathlib import Path

import pyarrow.compute as pc
import pyarrow.dataset as ds
import pyarrow.parquet as pq

ID_KAGGLE = "tucoteixeira/diabetes-deaths-admissions-brazil-2015-2024"
TITULO = "Diabetes Deaths & Admissions - Brazil 2015-2024"
SUBTITULO = "SIM death certificates and SIH/SUS admissions, 27 states, diabetes flags"
SCRIPTS = {
    "baixar_datasus_brasil.py": "Download script (DATASUS FTP, with an HTTPS mirror as fallback)",
    "tratamento_brasil.R": "Per-file typing, age decoding and diabetes flags (R)",
    "edicao_publica_brasil.R": "Builds this public edition: removed columns and yearly files (R)",
}
PUBLICO = True  # decidido por Arthur em 12/12/2026
LICENCA = "Attribution 4.0 International (CC BY 4.0)"  # nome aceito pela API do Kaggle
TIPO_KAGGLE = {"string": "string", "integer": "numeric", "float": "numeric",
               "date": "datetime", "boolean": "boolean"}
FONTES = """- Brazil. Ministry of Health. DATASUS — Mortality Information System (SIM), files `SIM/CID10/DORES/DO<UF><year>.dbc`, 27 states, 2015–2024.
- Brazil. Ministry of Health. DATASUS — Hospital Information System (SIH/SUS), files `SIHSUS/200801_/Dados/RD<UF><yymm>.dbc`, 27 states, 2015–2024.
- Downloaded from the DATASUS FTP (ftp.datasus.gov.br) or its public HTTPS mirror maintained by Raphael Saldanha (Fiocruz) in December 2026; MD5 of every file logged.
- Code: https://github.com/TucoTeixeira/simsihconsolidadodiabetes"""
UFS = {
    "AC": "Acre", "AL": "Alagoas", "AM": "Amazonas", "AP": "Amapá", "BA": "Bahia",
    "CE": "Ceará", "DF": "Distrito Federal", "ES": "Espírito Santo", "GO": "Goiás",
    "MA": "Maranhão", "MG": "Minas Gerais", "MS": "Mato Grosso do Sul",
    "MT": "Mato Grosso", "PA": "Pará", "PB": "Paraíba", "PE": "Pernambuco",
    "PI": "Piauí", "PR": "Paraná", "RJ": "Rio de Janeiro", "RN": "Rio Grande do Norte",
    "RO": "Rondônia", "RR": "Roraima", "RS": "Rio Grande do Sul", "SC": "Santa Catarina",
    "SE": "Sergipe", "SP": "São Paulo", "TO": "Tocantins",
}


def n(x):
    return f"{x:,}"


def pct(a, b):
    return f"{100 * a / b:.1f}" if b else "–"


def contar(dataset, chaves, flags):
    """Conta linhas e TRUE de cada flag por grupo; devolve dict chave -> dict."""
    tab = dataset.to_table(columns=chaves + flags)
    agg = [(f, "sum") for f in flags] + [(chaves[0], "count")]
    for f in flags:
        tab = tab.set_column(tab.schema.get_field_index(f), f,
                             pc.cast(pc.fill_null(tab[f], False), "int64"))
    res = tab.group_by(chaves).aggregate(agg).to_pylist()
    saida = {}
    for r in res:
        k = tuple(r[c] for c in chaves)
        saida[k] = {"linhas": r[f"{chaves[0]}_count"], **{f: r[f"{f}_sum"] for f in flags}}
    return saida


def campos(pasta, arquivo, dicionario):
    """Esquema do arquivo, na ordem do Parquet, com descrição do dicionário."""
    padrao = arquivo.rsplit("_", 1)[0] + "_<ano>.parquet"
    por_nome = {r["column"]: r for r in dicionario if r["files"] == padrao}
    saida = []
    for nome in pq.read_schema(pasta / arquivo).names:
        r = por_nome[nome]  # falha se o dicionário não cobrir a coluna
        desc = r["description_en"] + (f". Values: {r['values_notes']}" if r["values_notes"] else "")
        saida.append({"name": nome, "description": desc[:1000], "type": TIPO_KAGGLE[r["type"]]})
    return saida


def main(pasta: Path):
    sim = ds.dataset(sorted(pasta.glob("sim_obitos_brasil_*.parquet")), format="parquet")
    sih = ds.dataset(sorted(pasta.glob("sih_internacoes_brasil_*.parquet")), format="parquet")
    f_sim = ["DIABETES_CAUSA_BASICA", "DIABETES_QUALQUER"]
    f_sih = ["DIABETES_DIAG_PRINC", "DIABETES_QUALQUER"]
    sim_ano = contar(sim, ["ANO_ARQUIVO"], f_sim)
    sih_ano = contar(sih, ["ANO_ARQUIVO"], f_sih)
    sim_uf = contar(sim, ["UF_ARQUIVO"], f_sim)
    sih_uf = contar(sih, ["UF_ARQUIVO"], f_sih)

    def tot(d, campo):
        return sum(v[campo] for v in d.values())

    S, Sd, Sb = tot(sim_ano, "linhas"), tot(sim_ano, "DIABETES_QUALQUER"), tot(sim_ano, "DIABETES_CAUSA_BASICA")
    H, Hd, Hp = tot(sih_ano, "linhas"), tot(sih_ano, "DIABETES_QUALQUER"), tot(sih_ano, "DIABETES_DIAG_PRINC")
    ncol_sim, ncol_sih = len(sim.schema.names), len(sih.schema.names)
    anos = sorted(k[0] for k in sim_ano)
    ufs = sorted(k[0] for k in sim_uf)

    with open(pasta / "data_dictionary.csv", encoding="utf-8") as fh:
        dicionario = list(csv.DictReader(fh))
    n_dic = len(dicionario)
    mb = {}
    with open(pasta / "arquivos.csv", encoding="utf-8") as fh:
        for r in csv.DictReader(fh):
            mb[r["sistema"]] = mb.get(r["sistema"], 0) + float(r["megabytes"])

    linhas_ano = "\n".join(
        f"| {a} | {n(sim_ano[(a,)]['linhas'])} | {n(sim_ano[(a,)]['DIABETES_QUALQUER'])} | "
        f"{pct(sim_ano[(a,)]['DIABETES_QUALQUER'], sim_ano[(a,)]['linhas'])} | "
        f"{n(sih_ano[(a,)]['linhas'])} | {n(sih_ano[(a,)]['DIABETES_QUALQUER'])} | "
        f"{pct(sih_ano[(a,)]['DIABETES_QUALQUER'], sih_ano[(a,)]['linhas'])} |"
        for a in anos)
    linhas_uf = "\n".join(
        f"| {u} | {UFS.get(u, u)} | {n(sim_uf[(u,)]['linhas'])} | "
        f"{pct(sim_uf[(u,)]['DIABETES_QUALQUER'], sim_uf[(u,)]['linhas'])} | "
        f"{pct(sim_uf[(u,)]['DIABETES_CAUSA_BASICA'], sim_uf[(u,)]['linhas'])} | "
        f"{n(sih_uf.get((u,), {'linhas': 0})['linhas'])} | "
        f"{pct(sih_uf.get((u,), {'DIABETES_QUALQUER': 0})['DIABETES_QUALQUER'], sih_uf.get((u,), {'linhas': 0})['linhas'])} |"
        for u in ufs)

    a0, a1 = anos[0], anos[-1]
    partes = sorted((100 * v["DIABETES_DIAG_PRINC"] / v["DIABETES_QUALQUER"], k[0])
                    for k, v in sih_uf.items() if v["DIABETES_QUALQUER"])
    pd_min = f"{partes[0][0]:.1f}% ({partes[0][1]})"
    pd_max = f"{partes[-1][0]:.1f}% ({partes[-1][1]})"
    readme = f"""# Diabetes in Deaths and Hospital Admissions — Brazil ({a0}–{a1})

Record-level microdata from Brazil's public health information systems for **all {len(ufs)} federative units**, covering **{len(anos)} years ({a0}–{a1})**. Every death certificate and every hospital admission bill of the period is included, with ready-made flags for diabetes mellitus (ICD-10 **E10–E14**).

| Files | Source | Rows | Columns | Unit |
|---|---|---|---|---|
| `sim_obitos_brasil_<year>.parquet` ({len(anos)} files, {mb.get('SIM', 0) / 1024:.1f} GB) | **SIM** — Mortality Information System (death certificates) | {n(S)} | {ncol_sim} | one death, filed by state of **residence** |
| `sih_internacoes_brasil_<year>.parquet` ({len(anos)} files, {mb.get('SIH', 0) / 1024:.1f} GB) | **SIH/SUS** — Hospital Information System of the public health system (AIH, reduced layout) | {n(H)} | {ncol_sih} | one admission bill, filed by state of the **hospital** |
| `data_dictionary.csv` | — | {n_dic} | — | one row per column, in English and Portuguese |
| `arquivos.csv` | — | {len(anos) * 2} | — | rows, columns and size of each yearly file |

All yearly files of a system share one schema, so they can be read together as a single table (see Quick start). Files are split by year only to keep each download manageable.

This is the national extension of [Diabetes Deaths & Admissions - Sergipe 2015-2024](https://www.kaggle.com/datasets/tucoteixeira/diabetes-deaths-admissions-sergipe-2015-2024). The same processing rules were applied; the Sergipe rows of this dataset were checked value by value against that dataset.

## What this dataset adds to the raw DATASUS files

DATASUS publishes one compressed `.dbc` file per state and year (SIM) or per state and month (SIH), with every field stored as text. This dataset:

- **consolidates** {len(ufs) * len(anos)} SIM files and about {len(ufs) * len(anos) * 12:,} SIH files into one Parquet file per system and year;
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

Over {a0}–{a1}, **{n(Sd)} deaths ({pct(Sd, S)}%)** mention diabetes anywhere on the certificate, and **{n(Sb)} ({pct(Sb, Sd)}% of those)** have it as the underlying cause. Among admissions, **{n(Hd)} ({pct(Hd, H)}%)** mention diabetes, and the main diagnosis alone captures **{pct(Hp, Hd)}%** of them.

### By year

| Year | Deaths | mentioning diabetes | % | Admissions | mentioning diabetes | % |
|---|---|---|---|---|---|---|
{linhas_ano}

### By state ({a0}–{a1})

Deaths are counted by state of residence; admissions by state of the hospital.

| UF | State | Deaths | % any mention | % underlying cause | Admissions | % any mention |
|---|---|---|---|---|---|---|
{linhas_uf}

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

The SIH files are large ({n(H)} rows in total): filter and select columns before collecting.

## Caveats — read before analysing

- **Coverage differs between systems.** SIM files are organised by state of **residence**: a death of a São Paulo resident that occurred in Minas Gerais is in the SP rows (`CODMUNOCOR` gives the place of death). SIH files are organised by state of the **hospital**: use `MUNIC_RES` for the patient's residence. Summed nationally, both cover the whole country.
- **SIH rows are bills, not patients.** Long stays produce one bill per month (`IDENT = 5`, flagged in `CONTINUACAO_INTERNACAO_LONGA`). Public SIH data have no patient identifier; `CHAVE_PACIENTE` (birth date + sex + municipality of residence) is an approximation and can merge different people. SIH covers only admissions paid by SUS.
- **Secondary diagnoses are filled unevenly across states.** Among admissions that mention diabetes, the share with diabetes as the main diagnosis ranges from {pd_min} to {pd_max} by state, mostly because some states record secondary diagnoses far more often. For comparisons between states or over time, prefer `DIABETES_DIAG_PRINC`; use `DIABETES_QUALQUER` within a state.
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

Suggested citation: SANTANA, Arthur Teixeira Lima de. *Diabetes in Deaths and Hospital Admissions — Brazil ({a0}–{a1})* [dataset]. Kaggle, 2026. Compiled from DATASUS/SIM and DATASUS/SIH-SUS microdata.

---

## Resumo em português

Microdados do **SIM** (declarações de óbito, organizadas por UF de residência) e do **SIH/SUS** (AIH reduzida, organizadas por UF do estabelecimento) das **27 unidades da federação**, de **{a0} a {a1}**: {n(S)} óbitos e {n(H)} internações, em um arquivo Parquet por sistema e ano, com o mesmo esquema em todos os anos. As bases contêm a população inteira de registros, com colunas de sinalização de diabetes mellitus (CID-10 E10–E14) por critério. As colunas foram tipadas, a idade foi decodificada em `IDADE_ANOS`, foi acrescentada a coluna `UF_ARQUIVO` e os campos que identificam pessoas (`CRM`, `GESTOR_CPF`, `INSC_PN`) e os textos livres foram retirados desta edição pública. O dicionário (`data_dictionary.csv`) descreve cada coluna em inglês e em português. Versão apenas de Sergipe: <https://www.kaggle.com/datasets/tucoteixeira/diabetes-deaths-admissions-sergipe-2015-2024>.
"""
    (pasta / "README.md").write_text(readme, encoding="utf-8")

    recursos = []
    for a in anos:
        r = sim_ano[(a,)]
        recursos.append({"path": f"sim_obitos_brasil_{a}.parquet",
                         "description": f"SIM death certificates, all states, {a}, typed, with diabetes flags ({n(r['linhas'])} rows x {ncol_sim} columns)",
                         "schema": {"fields": campos(pasta, f"sim_obitos_brasil_{a}.parquet", dicionario)}})
    for a in anos:
        r = sih_ano[(a,)]
        recursos.append({"path": f"sih_internacoes_brasil_{a}.parquet",
                         "description": f"SIH/SUS hospital admission bills (AIH), all states, {a}, typed, with diabetes flags ({n(r['linhas'])} rows x {ncol_sih} columns)",
                         "schema": {"fields": campos(pasta, f"sih_internacoes_brasil_{a}.parquet", dicionario)}})
    recursos += [
        {"path": "data_dictionary.csv", "description": "Column dictionary (English and Portuguese) for all Parquet files"},
        {"path": "arquivos.csv", "description": "Rows, columns and size of each yearly file"},
        {"path": "README.md", "description": "Dataset documentation"},
    ] + [{"path": k, "description": v} for k, v in SCRIPTS.items()]

    meta = {
        "title": TITULO, "subtitle": SUBTITULO, "id": ID_KAGGLE,
        "isPrivate": not PUBLICO,  # metadata --update sem este campo torna o dataset PÚBLICO
        "licenses": [{"name": LICENCA}],
        "expectedUpdateFrequency": "never",
        "userSpecifiedSources": FONTES,
        "keywords": ["health", "public health", "healthcare", "diabetes"],
        "description": readme, "resources": recursos,
    }
    assert 6 <= len(TITULO) <= 50, len(TITULO)
    assert 20 <= len(SUBTITULO) <= 80, len(SUBTITULO)
    (pasta / "dataset-metadata.json").write_text(json.dumps(meta, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"ok: SIM {n(S)} ({n(Sd)} diabetes), SIH {n(H)} ({n(Hd)} diabetes), UFs {len(ufs)}")


if __name__ == "__main__":
    main(Path(sys.argv[1] if len(sys.argv) > 1 else "kaggle/dataset"))
