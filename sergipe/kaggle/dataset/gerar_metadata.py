import json
from pathlib import Path
pasta = Path(".")
readme = (pasta / "README.md").read_text(encoding="utf-8")
meta = {
    "title": "Diabetes Deaths & Admissions - Sergipe 2015-2024",
    "subtitle": "SIM death certificates and SIH/SUS hospital admissions with diabetes flags",
    "id": "tucoteixeira/diabetes-deaths-admissions-sergipe-2015-2024",
    "licenses": [{"name": "other"}],
    "keywords": ["health", "public health", "healthcare", "diabetes"],
    "description": readme,
    "resources": [
        {"path": "sim_obitos_sergipe_2015_2024.parquet", "description": "SIM death certificates of Sergipe residents, 2015-2024, typed, with diabetes flags (142,586 rows x 91 columns)"},
        {"path": "sih_internacoes_sergipe_2015_2024.parquet", "description": "SIH/SUS hospital admission bills (AIH) in Sergipe facilities, 2015-2024, typed, with diabetes flags (1,000,143 rows x 111 columns)"},
        {"path": "data_dictionary.csv", "description": "Column dictionary (English and Portuguese) for both Parquet files"},
        {"path": "README.md", "description": "Dataset documentation"},
        {"path": "baixar_datasus.py", "description": "Download script (DATASUS FTP, with an HTTPS mirror as fallback)"},
        {"path": "tratamento_consolidacao.R", "description": "Consolidation, typing and flag script (R)"},
    ],
}
assert 6 <= len(meta["title"]) <= 50, len(meta["title"])
assert 20 <= len(meta["subtitle"]) <= 80, len(meta["subtitle"])
(pasta / "dataset-metadata.json").write_text(json.dumps(meta, ensure_ascii=False, indent=2), encoding="utf-8")
print("ok", len(meta["title"]), len(meta["subtitle"]))
