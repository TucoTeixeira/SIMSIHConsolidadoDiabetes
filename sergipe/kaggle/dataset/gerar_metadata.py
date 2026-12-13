"""Gera dataset-metadata.json do dataset de Sergipe no Kaggle.

Inclui descrição de arquivos e de colunas (a partir de data_dictionary.csv, na
ordem do esquema Parquet), fontes, frequência de atualização e licença.

ATENÇÃO: `kaggle datasets metadata --update` substitui TODOS os campos; sem
"isPrivate" o dataset fica público. A capa não é enviada (nenhum campo "image"
nem arquivo dataset-cover-image.*), então a capa definida no site é mantida.
"""
import csv
import json
from pathlib import Path

import pyarrow.parquet as pq

PUBLICO = True  # decidido por Arthur em 12/12/2026
pasta = Path(__file__).resolve().parent
readme = (pasta / "README.md").read_text(encoding="utf-8")

TIPO_KAGGLE = {"string": "string", "integer": "numeric", "float": "numeric",
               "date": "datetime", "boolean": "boolean"}

FONTES = """- Brazil. Ministry of Health. DATASUS — Mortality Information System (SIM), files `SIM/CID10/DORES/DOSE<year>.dbc`, 2015–2024.
- Brazil. Ministry of Health. DATASUS — Hospital Information System (SIH/SUS), files `SIHSUS/200801_/Dados/RDSE<yymm>.dbc`, 2015–2024.
- Downloaded from the DATASUS FTP (ftp.datasus.gov.br) or its public HTTPS mirror maintained by Raphael Saldanha (Fiocruz) on 10 Dec 2026; MD5 of every file logged.
- Code: https://github.com/TucoTeixeira/simsihconsolidadodiabetes"""


def colunas(arquivo, dicionario):
    """Campos do esquema na ordem do Parquet, com descrição do dicionário."""
    por_nome = {r["column"]: r for r in dicionario if r["file"] == arquivo}
    campos = []
    for nome in pq.read_schema(pasta / arquivo).names:
        r = por_nome[nome]  # falha se o dicionário não cobrir a coluna
        desc = r["description_en"]
        if r["values_notes"]:
            desc += f". Values: {r['values_notes']}"
        campos.append({"name": nome, "description": desc[:1000],
                       "type": TIPO_KAGGLE[r["type"]]})
    return campos


with open(pasta / "data_dictionary.csv", encoding="utf-8") as fh:
    dicionario = list(csv.DictReader(fh))

SIM = "sim_obitos_sergipe_2015_2024.parquet"
SIH = "sih_internacoes_sergipe_2015_2024.parquet"
meta = {
    "title": "Diabetes Deaths & Admissions - Sergipe 2015-2024",
    "subtitle": "SIM death certificates and SIH/SUS hospital admissions with diabetes flags",
    "id": "tucoteixeira/diabetes-deaths-admissions-sergipe-2015-2024",
    "isPrivate": not PUBLICO,  # metadata --update sem este campo torna o dataset PÚBLICO
    "licenses": [{"name": "Attribution 4.0 International (CC BY 4.0)"}],
    "keywords": ["health", "public health", "healthcare", "diabetes"],
    "expectedUpdateFrequency": "never",
    "userSpecifiedSources": FONTES,
    "description": readme,
    "resources": [
        {"path": SIM, "description": "SIM death certificates of Sergipe residents, 2015-2024, typed, with diabetes flags (142,586 rows x 91 columns)",
         "schema": {"fields": colunas(SIM, dicionario)}},
        {"path": SIH, "description": "SIH/SUS hospital admission bills (AIH) in Sergipe facilities, 2015-2024, typed, with diabetes flags (1,000,143 rows x 111 columns)",
         "schema": {"fields": colunas(SIH, dicionario)}},
        {"path": "data_dictionary.csv", "description": "Column dictionary (English and Portuguese) for both Parquet files"},
        {"path": "README.md", "description": "Dataset documentation"},
        {"path": "baixar_datasus.py", "description": "Download script (DATASUS FTP, with an HTTPS mirror as fallback)"},
        {"path": "tratamento_consolidacao.R", "description": "Consolidation, typing and flag script (R)"},
    ],
}
assert 6 <= len(meta["title"]) <= 50, len(meta["title"])
assert 20 <= len(meta["subtitle"]) <= 80, len(meta["subtitle"])
(pasta / "dataset-metadata.json").write_text(json.dumps(meta, ensure_ascii=False, indent=2), encoding="utf-8")
print("ok", len(meta["resources"][0]["schema"]["fields"]), len(meta["resources"][1]["schema"]["fields"]))
