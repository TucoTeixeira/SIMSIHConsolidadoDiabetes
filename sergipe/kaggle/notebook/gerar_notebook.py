import nbformat as nbf
import sys

nb = nbf.v4.new_notebook()
md, code = nbf.v4.new_markdown_cell, nbf.v4.new_code_cell

nb.cells = [
    md("""# Diabetes in deaths and hospital admissions — Sergipe, Brazil (2015–2024)

Getting-started notebook for the dataset. It shows how to:

1. load the two Parquet files (death certificates from **SIM** and hospital admissions from **SIH/SUS**);
2. select diabetes cases with the precomputed flag columns (ICD-10 **E10–E14**);
3. compute the yearly share of deaths and admissions that mention diabetes;
4. see how much the case definition matters (underlying cause vs. any mention).

Each file holds the **whole population** of records, not only diabetes cases, so proportions over the total can be computed directly."""),
    code("""import glob
import os

import matplotlib.pyplot as plt
import pandas as pd

def find(name):
    # Works on Kaggle (/kaggle/input/<dataset>/) and locally (same folder or ../dataset)
    for pattern in (f"/kaggle/input/**/{name}", name, f"../dataset/{name}"):
        hits = glob.glob(pattern, recursive=True)
        if hits:
            return hits[0]
    raise FileNotFoundError(name)

SIM_PATH = find("sim_obitos_sergipe_2015_2024.parquet")
SIH_PATH = find("sih_internacoes_sergipe_2015_2024.parquet")
print(SIM_PATH, SIH_PATH, sep="\\n")"""),
    md("""## Load

Only the columns needed here are read; the full files have 91 (SIM) and 111 (SIH) columns — see `data_dictionary.csv`. Date columns are stored as Parquet `date32`; pandas returns them as Python `date` objects, so convert with `pd.to_datetime` when you need datetime arithmetic."""),
    code("""sim = pd.read_parquet(SIM_PATH, columns=[
    "ANO_ARQUIVO", "DTOBITO", "SEXO", "IDADE_ANOS", "CAUSABAS",
    "DIABETES_CAUSA_BASICA", "DIABETES_PARTE1_LINHAS", "DIABETES_PARTE2_ASSOCIADA", "DIABETES_QUALQUER",
])
sih = pd.read_parquet(SIH_PATH, columns=[
    "ANO_ARQUIVO", "DT_INTER", "SEXO", "IDADE_ANOS", "DIAG_PRINC", "DIAS_PERM", "VAL_TOT", "MORTE",
    "DIABETES_DIAG_PRINC", "DIABETES_DIAG_SEC", "DIABETES_QUALQUER",
])
sim["DTOBITO"] = pd.to_datetime(sim["DTOBITO"])
sih["DT_INTER"] = pd.to_datetime(sih["DT_INTER"])
print(f"SIM: {len(sim):,} deaths | SIH: {len(sih):,} admissions")
sim.dtypes"""),
    md("""## Select diabetes cases

`DIABETES_QUALQUER` is TRUE when diabetes (E10–E14) appears in *any* cause field: underlying cause or Parts I/II of the death certificate (SIM), main or any secondary diagnosis (SIH)."""),
    code("""sim_diabetes = sim[sim["DIABETES_QUALQUER"]]
sih_diabetes = sih[sih["DIABETES_QUALQUER"]]
print(f"Deaths mentioning diabetes: {len(sim_diabetes):,} ({len(sim_diabetes)/len(sim):.1%})")
print(f"Admissions mentioning diabetes: {len(sih_diabetes):,} ({len(sih_diabetes)/len(sih):.1%})")"""),
    md("## Yearly share"),
    code("""def yearly(df):
    out = df.groupby("ANO_ARQUIVO").agg(total=("DIABETES_QUALQUER", "size"),
                                         diabetes=("DIABETES_QUALQUER", "sum"))
    out["share_%"] = (out["diabetes"] / out["total"] * 100).round(1)
    return out

yearly_sim, yearly_sih = yearly(sim), yearly(sih)
pd.concat({"SIM (deaths)": yearly_sim, "SIH (admissions)": yearly_sih}, axis=1)"""),
    code("""from matplotlib.ticker import MultipleLocator

fig, axes = plt.subplots(1, 2, figsize=(12, 4))
for ax, data, color, step, title in [
    (axes[0], yearly_sim, "#2a78d6", 0.5, "Deaths mentioning diabetes (% of all deaths)"),
    (axes[1], yearly_sih, "#eb6834", 0.1, "Admissions mentioning diabetes (% of all admissions)"),
]:
    ax.axvspan(2019.5, 2022.5, color="#f0efec", zorder=0)
    ax.plot(data.index, data["diabetes"] / data["total"] * 100, color=color, marker="o", linewidth=2)
    ax.yaxis.set_major_locator(MultipleLocator(step))
    ax.set_title(title, fontsize=11)
    ax.set_xticks(data.index)
    ax.yaxis.set_major_formatter(lambda v, _: f"{v:.1f}%")
    ax.spines[["top", "right"]].set_visible(False)
    ax.grid(axis="y", color="#e1e0d9")
fig.text(0.5, -0.02, "Shaded: COVID-19 pandemic years (2020–2022)", ha="center", color="#52514e")
plt.tight_layout()
plt.show()"""),
    md("""## The case definition matters

On death certificates, restricting to the **underlying cause** captures well under half of the deaths in which diabetes is mentioned. In hospital admissions the main diagnosis already captures almost all cases."""),
    code("""criteria_sim = pd.Series({
    "Underlying cause only": sim["DIABETES_CAUSA_BASICA"].sum(),
    "Underlying cause or Part I": (sim["DIABETES_CAUSA_BASICA"] | sim["DIABETES_PARTE1_LINHAS"]).sum(),
    "Any mention (adds Part II)": sim["DIABETES_QUALQUER"].sum(),
}, name="deaths").to_frame()
criteria_sim["% of any mention"] = (criteria_sim["deaths"] / criteria_sim["deaths"].iloc[-1] * 100).round(1)

criteria_sih = pd.Series({
    "Main diagnosis only": sih["DIABETES_DIAG_PRINC"].sum(),
    "Any mention (adds secondary diagnoses)": sih["DIABETES_QUALQUER"].sum(),
}, name="admissions").to_frame()
criteria_sih["% of any mention"] = (criteria_sih["admissions"] / criteria_sih["admissions"].iloc[-1] * 100).round(1)

display(criteria_sim)
display(criteria_sih)"""),
    md("## Age at death and hospital outcomes"),
    code("""age = pd.DataFrame({
    "All deaths": sim["IDADE_ANOS"].describe(),
    "Deaths mentioning diabetes": sim_diabetes["IDADE_ANOS"].describe(),
}).round(1)
display(age)

outcomes = pd.DataFrame({
    "All admissions": [sih["DIAS_PERM"].mean(), sih["VAL_TOT"].mean(), sih["MORTE"].mean() * 100],
    "Admissions mentioning diabetes": [sih_diabetes["DIAS_PERM"].mean(), sih_diabetes["VAL_TOT"].mean(), sih_diabetes["MORTE"].mean() * 100],
}, index=["Mean length of stay (days)", "Mean AIH amount (BRL)", "In-hospital death (%)"]).round(1)
outcomes"""),
    md("""## Notes

* **Age:** use `IDADE_ANOS`. The raw `IDADE` field is a composite code in SIM and depends on `COD_IDADE` in SIH.
* **Units of analysis in SIH:** a row is an AIH (admission bill), not a patient. Long stays generate one AIH per month (`CONTINUACAO_INTERNACAO_LONGA`). `CHAVE_PACIENTE` is an *approximate* patient key (birth date + sex + municipality) because public SIH data has no patient identifier.
* **Coverage:** SIM rows are deaths of **residents** of Sergipe (they may have occurred in another state); SIH rows are admissions **in facilities located in** Sergipe.
* See the dataset README and `data_dictionary.csv` for every column, code list and processing step."""),
]

nb.metadata["kernelspec"] = {"name": "python3", "display_name": "Python 3", "language": "python"}
nbf.write(nb, sys.argv[1])
print("notebook escrito:", sys.argv[1])
