"""Gera o notebook de introdução do dataset nacional (Kaggle).

Uso: python gerar_notebook_brasil.py  -> diabetes_brazil_getting_started.ipynb
"""
from pathlib import Path

import nbformat as nbf

md, code = nbf.v4.new_markdown_cell, nbf.v4.new_code_cell
cells = [
    md("""# Diabetes in deaths and hospital admissions — Brazil (2015–2024)

Getting-started notebook for the national dataset. It shows how to:

1. open all yearly Parquet files of each system as **one table**, without loading everything into memory;
2. compute the share of deaths and admissions that mention diabetes (ICD-10 **E10–E14**), by year and by state;
3. pull the diabetes cases into pandas for record-level analysis;
4. check a caveat that matters when comparing states: secondary diagnoses are filled unevenly in SIH.

The SIH files hold about 120 million rows. The pattern used here — select a few columns, filter and aggregate with `pyarrow`, then convert the small result to pandas — runs comfortably on a standard Kaggle notebook."""),
    code("""from glob import glob

import matplotlib.pyplot as plt
import pandas as pd
import pyarrow.compute as pc
import pyarrow.dataset as ds


def files(pattern):
    # Works on Kaggle (/kaggle/input/...) and locally (../dataset)
    for root in ("/kaggle/input/**/", "../dataset/", "./"):
        hits = sorted(glob(root + pattern, recursive=True))
        if hits:
            return hits
    raise FileNotFoundError(pattern)


sim = ds.dataset(files("sim_obitos_brasil_*.parquet"), format="parquet")
sih = ds.dataset(files("sih_internacoes_brasil_*.parquet"), format="parquet")
print(f"SIM: {sim.count_rows():,} deaths, {len(sim.schema)} columns")
print(f"SIH: {sih.count_rows():,} admissions, {len(sih.schema)} columns")"""),
    md("""## Share of deaths and admissions mentioning diabetes, by year

`DIABETES_QUALQUER` is TRUE when diabetes appears in any cause field: the underlying cause or Parts I/II of the death certificate (SIM), or the main or any secondary diagnosis (SIH). Aggregation happens in Arrow; only the yearly totals reach pandas."""),
    code("""def share(dataset, by, flags):
    table = dataset.to_table(columns=by + flags)
    aggs = [(f, "sum") for f in flags] + [([], "count_all")]
    out = table.group_by(by).aggregate(aggs).to_pandas()
    out = out.rename(columns={f"{f}_sum": f for f in flags} | {"count_all": "total"})
    return out.sort_values(by).set_index(by)


sim_year = share(sim, ["ANO_ARQUIVO"], ["DIABETES_QUALQUER", "DIABETES_CAUSA_BASICA"])
sih_year = share(sih, ["ANO_ARQUIVO"], ["DIABETES_QUALQUER", "DIABETES_DIAG_PRINC"])
for t in (sim_year, sih_year):
    t["% any mention"] = (t["DIABETES_QUALQUER"] / t["total"] * 100).round(2)
pd.concat({"SIM (deaths)": sim_year, "SIH (admissions)": sih_year}, axis=1)"""),
    code("""fig, axes = plt.subplots(1, 2, figsize=(12, 4))
for ax, t, color, title in [
    (axes[0], sim_year, "#2a78d6", "Deaths mentioning diabetes (% of all deaths)"),
    (axes[1], sih_year, "#eb6834", "Admissions mentioning diabetes (% of all admissions)"),
]:
    ax.axvspan(2019.5, 2022.5, color="#f0efec", zorder=0)
    ax.plot(t.index, t["% any mention"], color=color, marker="o", linewidth=2)
    ax.set_title(title, fontsize=11)
    ax.set_xticks(t.index)
    ax.spines[["top", "right"]].set_visible(False)
    ax.grid(axis="y", alpha=0.3)
fig.text(0.5, -0.02, "Shaded: 2020–2022 (COVID-19 pandemic years)", ha="center", fontsize=9, color="gray")
plt.tight_layout()
plt.show()"""),
    md("""## By state

Deaths are filed by state of **residence** and admissions by state of the **hospital** (`UF_ARQUIVO` in both systems)."""),
    code("""sim_uf = share(sim, ["UF_ARQUIVO"], ["DIABETES_QUALQUER", "DIABETES_CAUSA_BASICA"])
sim_uf["% any mention"] = sim_uf["DIABETES_QUALQUER"] / sim_uf["total"] * 100
sim_uf["% underlying cause"] = sim_uf["DIABETES_CAUSA_BASICA"] / sim_uf["total"] * 100

order = sim_uf.sort_values("% any mention").index
fig, ax = plt.subplots(figsize=(8, 7))
ax.barh(order, sim_uf.loc[order, "% any mention"], color="#2a78d6", label="any mention")
ax.barh(order, sim_uf.loc[order, "% underlying cause"], color="#9cc3ef", label="underlying cause")
ax.set_xlabel("% of all deaths, 2015–2024")
ax.set_title("Deaths with diabetes on the certificate, by state of residence", fontsize=11)
ax.legend(frameon=False, loc="lower right")
ax.spines[["top", "right"]].set_visible(False)
plt.tight_layout()
plt.show()"""),
    md("""## Caveat: secondary diagnoses differ between states

Among admissions that mention diabetes, the share where diabetes is the **main** diagnosis varies a lot between states. Where it is low, the hospital records secondary diagnoses much more often, which inflates `DIABETES_QUALQUER`. For comparisons between states or over time, `DIABETES_DIAG_PRINC` is the more consistent criterion."""),
    code("""sih_uf = share(sih, ["UF_ARQUIVO"], ["DIABETES_QUALQUER", "DIABETES_DIAG_PRINC"])
sih_uf["% any mention"] = (sih_uf["DIABETES_QUALQUER"] / sih_uf["total"] * 100).round(2)
sih_uf["% main diagnosis"] = (sih_uf["DIABETES_DIAG_PRINC"] / sih_uf["total"] * 100).round(2)
sih_uf["main / any (%)"] = (sih_uf["DIABETES_DIAG_PRINC"] / sih_uf["DIABETES_QUALQUER"] * 100).round(1)
sih_uf.sort_values("main / any (%)")"""),
    md("""## Record-level analysis of diabetes deaths

Filters are pushed down to the Parquet files, so only matching rows and the selected columns are read."""),
    code("""deaths = sim.to_table(
    filter=ds.field("DIABETES_QUALQUER"),
    columns=["ANO_ARQUIVO", "UF_ARQUIVO", "CODMUNRES", "DTOBITO", "SEXO", "IDADE_ANOS",
             "CAUSABAS", "DIABETES_CAUSA_BASICA"],
).to_pandas()
print(f"{len(deaths):,} deaths mentioning diabetes")

sex = {"1": "male", "2": "female"}
summary = (deaths.assign(sex=deaths["SEXO"].map(sex).fillna("unknown"))
                 .groupby("sex")["IDADE_ANOS"].describe().round(1))
summary"""),
    code("""top_causes = (deaths.loc[~deaths["DIABETES_CAUSA_BASICA"], "CAUSABAS"].str[:3]
                    .value_counts().head(10).rename("deaths").to_frame())
top_causes["% of these deaths"] = (top_causes["deaths"] / (~deaths["DIABETES_CAUSA_BASICA"]).sum() * 100).round(1)
print("Underlying cause (ICD-10, 3 characters) when diabetes is mentioned but is NOT the underlying cause:")
top_causes"""),
    md("""## Notes

* **Age:** use `IDADE_ANOS`; the raw `IDADE` fields are composite codes.
* **Sex codes differ:** SIM uses 1 male / 2 female; SIH uses 1 male / 3 female.
* **SIH rows are bills, not patients:** long stays generate one AIH per month (`CONTINUACAO_INTERNACAO_LONGA`), and `CHAVE_PACIENTE` is only an approximate patient key.
* **Rates per population** need population estimates by municipality and year (IBGE), which are not part of this dataset.
* Full documentation, caveats and column dictionary: see the dataset page and `data_dictionary.csv`."""),
]

nb = nbf.v4.new_notebook(cells=cells, metadata={
    "kernelspec": {"display_name": "Python 3", "language": "python", "name": "python3"},
    "language_info": {"name": "python"},
})
saida = Path(__file__).with_name("diabetes_brazil_getting_started.ipynb")
nbf.write(nb, saida)
print(saida)
