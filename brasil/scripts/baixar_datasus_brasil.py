"""
Coleta dos dados brutos do DATASUS - Brasil (27 UFs), 2015-2024
===============================================================

Versao nacional de sergipe/scripts/baixar_datasus.py, com a mesma leitura
dos arquivos (todos os campos como texto, latin1) e as mesmas fontes:
FTP oficial do DATASUS (ftp.datasus.gov.br) ou, se ele nao responder, o
espelho publico em HTTPS mantido por Raphael Saldanha (Fiocruz):
https://datasus-ftp-mirror.nyc3.cdn.digitaloceanspaces.com

O que muda em relacao a Sergipe:
  - escolha das UFs (--ufs; padrao: as 27);
  - conversao de varios arquivos ao mesmo tempo (--processos);
  - o FTP e testado uma vez no inicio, e todos os processos usam a mesma
    fonte.

Arquivos gravados (dentro de brasil/):
  dados/brutos/SIM/<ano>/DO<UF><ano>.parquet        obitos por UF de residencia
  dados/brutos/SIH/<ano>/RD<UF><aa><mm>.parquet     AIH reduzida por UF do hospital
  dicionarios/SIM/cid10_docs/TABELAS/CADMUN.DBF     tabela de municipios do DATASUS
  dicionarios/ibge_municipios.json                  lista oficial de municipios do IBGE
  logs/coleta_<data>.csv                            origem, linhas, colunas e md5

Volume esperado para as 27 UFs, 2015-2024: 10,3 GB de .dbc transferidos e
cerca de 7 GB em Parquet. Cada processo de conversao usa ate ~1,5 GB de
memoria (maior arquivo: SIH de Sao Paulo, ~250 mil linhas por mes).

Uso (na pasta brasil/):
    python scripts\\baixar_datasus_brasil.py                         # tudo
    python scripts\\baixar_datasus_brasil.py --ufs SE AC --processos 2
    python scripts\\baixar_datasus_brasil.py --ufs SP --anos 2024 --sistema SIH

Arquivos ja baixados sao pulados; o script pode ser interrompido e rodado
de novo.

Requisitos (Python 3.9 a 3.13): pip install pyreaddbc dbfread pandas pyarrow
"""

from __future__ import annotations

import argparse
import csv
import ftplib
import hashlib
import shutil
import sys
import tempfile
import time
import urllib.error
import urllib.request
import zipfile
from concurrent.futures import ProcessPoolExecutor, as_completed
from datetime import datetime
from pathlib import Path

import pyarrow as pa
import pyarrow.parquet as pq
from dbfread import DBF, FieldParser
from pyreaddbc import dbc2dbf

RAIZ = Path(__file__).resolve().parent.parent  # pasta brasil/
UFS = ["AC", "AL", "AM", "AP", "BA", "CE", "DF", "ES", "GO", "MA", "MG", "MS", "MT", "PA",
       "PB", "PE", "PI", "PR", "RJ", "RN", "RO", "RR", "RS", "SC", "SE", "SP", "TO"]
ANOS_PADRAO = list(range(2015, 2025))

FTP_HOST = "ftp.datasus.gov.br"
PREFIXO_FTP = "/dissemin/publicos"
ESPELHO = "https://datasus-ftp-mirror.nyc3.cdn.digitaloceanspaces.com"
SIM_PASTAS = ["/dissemin/publicos/SIM/CID10/DORES", "/dissemin/publicos/SIM/PRELIM/DORES"]
SIH_PASTA = "/dissemin/publicos/SIHSUS/200801_/Dados"
SIM_DOCS = "/dissemin/publicos/SIM/CID10/DOCS/Docs_Tabs_CID10.zip"
TENTATIVAS = 4
TIMEOUT = 180


class ArquivoInexistente(Exception):
    pass


class TextoBruto(FieldParser):
    """Devolve cada campo como texto, sem converter numeros ou datas."""

    def parse(self, field, data):
        texto = data.decode(self.encoding, errors="replace").strip().strip("\x00")
        return texto or None


def dbf_para_parquet(caminho_dbf: Path, destino: Path) -> tuple[int, int]:
    tabela = DBF(str(caminho_dbf), encoding="latin1", parserclass=TextoBruto,
                 char_decode_errors="replace", load=False)
    colunas = list(tabela.field_names)
    dados = {c: [] for c in colunas}
    for registro in tabela:
        for c in colunas:
            dados[c].append(registro[c])
    arrow = pa.Table.from_pydict(dados, schema=pa.schema([(c, pa.string()) for c in colunas]))
    destino.parent.mkdir(parents=True, exist_ok=True)
    temporario = destino.with_suffix(".parquet.parcial")
    pq.write_table(arrow, temporario)
    temporario.replace(destino)
    return arrow.num_rows, arrow.num_columns


# ---------------------------------------------------------------------------
# Download (FTP oficial ou espelho HTTPS)
# ---------------------------------------------------------------------------
def _com_tentativas(funcao, descricao):
    ultimo = None
    for tentativa in range(1, TENTATIVAS + 1):
        try:
            return funcao()
        except ArquivoInexistente:
            raise
        except Exception as erro:
            ultimo = erro
            if tentativa < TENTATIVAS:
                time.sleep(10 * tentativa)
    raise RuntimeError(f"{descricao}: {ultimo}")


def _via_ftp(remoto: str, destino: Path) -> None:
    def tentar():
        ftp = ftplib.FTP(FTP_HOST, timeout=TIMEOUT)
        try:
            ftp.login()
            ftp.set_pasv(True)
            with open(destino, "wb") as fh:
                ftp.retrbinary(f"RETR {remoto}", fh.write)
        except ftplib.error_perm as erro:
            raise ArquivoInexistente(str(erro))
        finally:
            try:
                ftp.quit()
            except Exception:
                ftp.close()
    _com_tentativas(tentar, "FTP")


def _via_espelho(remoto: str, destino: Path) -> None:
    url = ESPELHO + remoto.removeprefix(PREFIXO_FTP)
    def tentar():
        try:
            with urllib.request.urlopen(url, timeout=TIMEOUT) as resp, open(destino, "wb") as fh:
                shutil.copyfileobj(resp, fh)
        except urllib.error.HTTPError as erro:
            if erro.code in (403, 404):
                raise ArquivoInexistente(f"{erro.code} {url}")
            raise
    _com_tentativas(tentar, "espelho HTTPS")


def baixar_arquivo(remoto: str, destino: Path, fonte: str) -> str:
    if fonte == "ftp":
        _via_ftp(remoto, destino)
        return f"ftp://{FTP_HOST}{remoto}"
    _via_espelho(remoto, destino)
    return ESPELHO + remoto.removeprefix(PREFIXO_FTP)


def ftp_responde() -> bool:
    try:
        ftp = ftplib.FTP(FTP_HOST, timeout=20)
        ftp.login()
        ftp.quit()
        return True
    except Exception:
        return False


def md5(caminho: Path) -> str:
    h = hashlib.md5()
    with open(caminho, "rb") as fh:
        for bloco in iter(lambda: fh.read(1 << 20), b""):
            h.update(bloco)
    return h.hexdigest()


# ---------------------------------------------------------------------------
# Uma tarefa = um arquivo (roda em processo separado)
# ---------------------------------------------------------------------------
def executar_tarefa(tarefa: dict, fonte: str) -> dict:
    inicio = time.time()
    with tempfile.TemporaryDirectory(prefix="coleta_br_") as tmp_str:
        tmp = Path(tmp_str)
        for remoto in tarefa["candidatos"]:
            dbc = tmp / Path(remoto).name
            try:
                origem = baixar_arquivo(remoto, dbc, fonte)
            except ArquivoInexistente:
                continue
            dbf = dbc.with_suffix(".dbf")
            dbc2dbf(str(dbc), str(dbf))
            linhas, colunas = dbf_para_parquet(dbf, Path(tarefa["destino"]))
            return {**tarefa, "origem": origem, "linhas": linhas, "colunas": colunas,
                    "md5_dbc": md5(dbc), "bytes_dbc": dbc.stat().st_size,
                    "segundos": round(time.time() - inicio, 1)}
    raise FileNotFoundError("Nenhum dos caminhos existe: " + ", ".join(tarefa["candidatos"]))


def montar_tarefas(sistemas, ufs, anos):
    tarefas = []
    for ano in anos:
        for uf in ufs:
            if "SIM" in sistemas:
                nome = f"DO{uf}{ano}"
                tarefas.append({"sistema": "SIM", "uf": uf, "ano": ano, "mes": "",
                                "candidatos": [f"{p}/{nome}.dbc" for p in SIM_PASTAS],
                                "destino": str(RAIZ / "dados" / "brutos" / "SIM" / str(ano) / f"{nome}.parquet")})
            if "SIH" in sistemas:
                for mes in range(1, 13):
                    nome = f"RD{uf}{ano % 100:02d}{mes:02d}"
                    tarefas.append({"sistema": "SIH", "uf": uf, "ano": ano, "mes": mes,
                                    "candidatos": [f"{SIH_PASTA}/{nome}.dbc"],
                                    "destino": str(RAIZ / "dados" / "brutos" / "SIH" / str(ano) / f"{nome}.parquet")})
    return tarefas


def baixar_tabelas_sim(fonte: str) -> None:
    pasta = RAIZ / "dicionarios" / "SIM"
    alvo = pasta / "cid10_docs" / "TABELAS" / "CADMUN.DBF"
    if alvo.exists():
        return
    pasta.mkdir(parents=True, exist_ok=True)
    zip_local = pasta / "Docs_Tabs_CID10.zip"
    if not zip_local.exists():
        with tempfile.TemporaryDirectory() as tmp:
            baixar_arquivo(SIM_DOCS, Path(tmp) / zip_local.name, fonte)
            shutil.move(str(Path(tmp) / zip_local.name), zip_local)
    with zipfile.ZipFile(zip_local) as z:
        z.extractall(pasta / "cid10_docs")
    if not alvo.exists():
        achados = [p for p in (pasta / "cid10_docs").rglob("*") if p.name.upper() == "CADMUN.DBF"]
        if not achados:
            raise FileNotFoundError("CADMUN.DBF nao encontrado em Docs_Tabs_CID10.zip")
        alvo.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(achados[0], alvo)
    print(f"Tabela de municipios: {alvo.relative_to(RAIZ)}")


IBGE_MUNICIPIOS = "https://servicodados.ibge.gov.br/api/v1/localidades/municipios?view=nivelado"


def baixar_lista_ibge() -> None:
    """Lista oficial de municipios do IBGE (inclui os criados depois da ultima
    atualizacao do CADMUN). Usada pela agregacao por municipio."""
    alvo = RAIZ / "dicionarios" / "ibge_municipios.json"
    if alvo.exists():
        return
    alvo.parent.mkdir(parents=True, exist_ok=True)
    with urllib.request.urlopen(IBGE_MUNICIPIOS, timeout=TIMEOUT) as resp:
        dados = resp.read()
    temporario = alvo.with_suffix(".parcial")
    temporario.write_bytes(dados)
    temporario.replace(alvo)
    print(f"Lista de municipios do IBGE: {alvo.relative_to(RAIZ)}")


def resumo(sistemas, ufs, anos) -> None:
    print("\nRegistros por UF (soma dos anos pedidos):")
    for sistema in sistemas:
        prefixo = "DO" if sistema == "SIM" else "RD"
        esperados = len(anos) * (1 if sistema == "SIM" else 12)
        for uf in ufs:
            arquivos = [a for ano in anos
                        for a in (RAIZ / "dados" / "brutos" / sistema / str(ano)).glob(f"{prefixo}{uf}*.parquet")]
            linhas = sum(pq.ParquetFile(a).metadata.num_rows for a in arquivos)
            aviso = "" if len(arquivos) == esperados else f"  <- {len(arquivos)} de {esperados} arquivos"
            print(f"  {sistema} {uf}: {linhas:>11,} registros{aviso}".replace(",", "."))


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--sistema", choices=["SIM", "SIH", "TODOS"], default="TODOS")
    ap.add_argument("--ufs", nargs="+", default=UFS, type=str.upper)
    ap.add_argument("--anos", type=int, nargs="+", default=ANOS_PADRAO)
    ap.add_argument("--processos", type=int, default=2, help="arquivos convertidos ao mesmo tempo (~1,5 GB de RAM cada)")
    ap.add_argument("--fonte", choices=["auto", "ftp", "espelho"], default="auto")
    ap.add_argument("--forcar", action="store_true", help="baixa de novo arquivos ja existentes")
    args = ap.parse_args()

    invalidas = sorted(set(args.ufs) - set(UFS))
    if invalidas:
        ap.error("UF invalida: " + ", ".join(invalidas))
    sistemas = ["SIM", "SIH"] if args.sistema == "TODOS" else [args.sistema]

    fonte = args.fonte
    if fonte == "auto":
        fonte = "ftp" if ftp_responde() else "espelho"
    print(f"Fonte: {'FTP do DATASUS' if fonte == 'ftp' else 'espelho HTTPS (' + ESPELHO + ')'}")

    falhas = []
    if "SIM" in sistemas:
        try:
            baixar_tabelas_sim(fonte)
        except Exception as erro:
            print(f"AVISO: tabela de municipios nao baixada ({erro})")
            falhas.append("Docs_Tabs_CID10.zip")

    try:
        baixar_lista_ibge()
    except Exception as erro:
        print(f"AVISO: lista de municipios do IBGE nao baixada ({erro})")
        falhas.append("ibge_municipios.json")

    tarefas = montar_tarefas(sistemas, args.ufs, args.anos)
    pendentes = [t for t in tarefas if args.forcar or not Path(t["destino"]).exists()]
    print(f"{len(tarefas)} arquivos no pedido; {len(tarefas) - len(pendentes)} ja existem; "
          f"{len(pendentes)} a baixar com {args.processos} processo(s)")

    (RAIZ / "logs").mkdir(exist_ok=True)
    log = RAIZ / "logs" / f"coleta_{datetime.now():%Y%m%d_%H%M%S}.csv"
    campos = ["sistema", "uf", "ano", "mes", "arquivo", "origem", "linhas", "colunas",
              "bytes_dbc", "md5_dbc", "segundos", "baixado_em"]
    inicio = time.time()
    with open(log, "w", newline="", encoding="utf-8") as fh_log, \
            ProcessPoolExecutor(max_workers=args.processos) as pool:
        escritor = csv.DictWriter(fh_log, fieldnames=campos)
        escritor.writeheader()
        futuros = {pool.submit(executar_tarefa, t, fonte): t for t in pendentes}
        for i, fut in enumerate(as_completed(futuros), 1):
            t = futuros[fut]
            nome = Path(t["destino"]).name
            try:
                info = fut.result()
            except Exception as erro:
                print(f"[{i}/{len(pendentes)}] {nome}: ERRO {erro}")
                falhas.append(nome)
                continue
            prelim = " (PRELIMINAR)" if "/PRELIM/" in info["origem"] else ""
            print(f"[{i}/{len(pendentes)}] {nome}: {info['linhas']} registros, {info['colunas']} colunas, "
                  f"{info['segundos']} s{prelim}", flush=True)
            escritor.writerow({k: info.get(k, "") for k in campos if k not in ("arquivo", "baixado_em")}
                              | {"arquivo": nome, "baixado_em": datetime.now().isoformat(timespec="seconds")})
            fh_log.flush()
    print(f"\nTempo total: {(time.time() - inicio) / 60:.1f} min | log: {log.relative_to(RAIZ)}")
    resumo(sistemas, args.ufs, args.anos)
    if falhas:
        print("\nFALHARAM (rode de novo para tentar so estes):")
        for f in falhas:
            print("  -", f)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
