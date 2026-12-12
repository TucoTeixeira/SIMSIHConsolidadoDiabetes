"""
Coleta dos dados brutos do DATASUS - Sergipe, 2015-2024
=======================================================

Baixa do FTP oficial do DATASUS (ftp.datasus.gov.br) ou, se ele nao
responder (o FTP so aceita conexoes do Brasil e as vezes fica fora do ar),
do espelho publico em HTTPS mantido por Raphael Saldanha (Fiocruz), que
replica a mesma estrutura de pastas:
https://datasus-ftp-mirror.nyc3.cdn.digitaloceanspaces.com
A origem de cada arquivo fica registrada no log de coleta (logs/).

Arquivos baixados:
  - SIM: declaracoes de obito (DO) de residentes em Sergipe, um arquivo por ano
        -> SIM/<ano>/DOSE<ano>.parquet
  - SIH/SUS: AIH reduzida (RD) de estabelecimentos de Sergipe, um arquivo por mes
        -> SIH/<ano>/RDSE<aa><mm>.parquet
  - Tabelas auxiliares do SIM (Docs_Tabs_CID10.zip), de onde vem a tabela de
    municipios usada na agregacao municipal
        -> dicionarios/SIM/cid10_docs/TABELAS/CADMUN.DBF

Cada .dbc e descompactado (pyreaddbc) e lido (dbfread) com TODOS os campos
como texto, exatamente como gravados no arquivo (sem espacos nas pontas;
campo vazio vira nulo). A tipagem e feita depois, em R, por
scripts/tratamento_consolidacao.R. O texto e decodificado como latin1, que
e o que o tratamento espera (ele corrige AUD_JUST/SIS_JUST, gravados em
CP850).

Os arquivos temporarios (.dbc/.dbf) ficam na pasta temporaria do sistema,
fora da pasta do projeto (pastas sincronizadas atrapalham o download).

Uso (na raiz do projeto, ex.: C:\\ColetaDiabetes):
    python scripts\\baixar_datasus.py                 # tudo, 2015-2024
    python scripts\\baixar_datasus.py --sistema SIH --anos 2019 2020
    python scripts\\baixar_datasus.py --forcar        # baixa de novo o que ja existe
    python scripts\\baixar_datasus.py --fonte espelho # usa so o espelho HTTPS

Arquivos ja baixados sao pulados, entao o script pode ser interrompido e
rodado de novo. Ao final, compara o numero de registros de cada ano com os
totais documentados em docs/dicionario-variaveis-sim-sih.md (secao 5.3).

Requisitos (Python 3.9 a 3.13; o pyreaddbc ainda nao tem versao para 3.14):
    pip install pyreaddbc dbfread pandas pyarrow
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
from datetime import datetime
from pathlib import Path

import pandas as pd
import pyarrow as pa
import pyarrow.parquet as pq
from dbfread import DBF, FieldParser
from pyreaddbc import dbc2dbf

RAIZ = Path(__file__).resolve().parent.parent
UF = "SE"
ANOS_PADRAO = list(range(2015, 2025))

FTP_HOST = "ftp.datasus.gov.br"
PREFIXO_FTP = "/dissemin/publicos"
ESPELHO = "https://datasus-ftp-mirror.nyc3.cdn.digitaloceanspaces.com"
# SIM: dados definitivos primeiro; os preliminares so sao usados se o ano
# ainda nao tiver sido fechado (fica registrado no log de coleta)
SIM_PASTAS = ["/dissemin/publicos/SIM/CID10/DORES", "/dissemin/publicos/SIM/PRELIM/DORES"]
SIH_PASTA = "/dissemin/publicos/SIHSUS/200801_/Dados"
SIM_DOCS = "/dissemin/publicos/SIM/CID10/DOCS/Docs_Tabs_CID10.zip"

# Totais da coleta original (out/2026), docs/dicionario-variaveis-sim-sih.md, secao 5.3
TOTAIS_REFERENCIA = {
    "SIM": {2015: 13453, 2016: 13516, 2017: 13321, 2018: 13024, 2019: 13473,
            2020: 15793, 2021: 16675, 2022: 14791, 2023: 14087, 2024: 14453},
    "SIH": {2015: 95858, 2016: 95004, 2017: 92607, 2018: 94777, 2019: 94923,
            2020: 86664, 2021: 95533, 2022: 107788, 2023: 116500, 2024: 120489},
}
COLUNAS_REFERENCIA = {"SIM": {a: (88 if a <= 2018 else 87) for a in ANOS_PADRAO},
                      "SIH": {a: 113 for a in ANOS_PADRAO}}

TENTATIVAS = 4
TIMEOUT_FTP = 180


# ---------------------------------------------------------------------------
# Leitura do DBF com todos os campos como texto bruto
# ---------------------------------------------------------------------------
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
    esquema = pa.schema([(c, pa.string()) for c in colunas])
    arrow = pa.Table.from_pydict(dados, schema=esquema)
    destino.parent.mkdir(parents=True, exist_ok=True)
    temporario = destino.with_suffix(".parquet.parcial")
    pq.write_table(arrow, temporario)
    temporario.replace(destino)  # so aparece com o nome final se gravou inteiro
    return arrow.num_rows, arrow.num_columns


# ---------------------------------------------------------------------------
# FTP
# ---------------------------------------------------------------------------
def conectar() -> ftplib.FTP:
    ftp = ftplib.FTP(FTP_HOST, timeout=TIMEOUT_FTP)
    ftp.login()
    ftp.set_pasv(True)
    return ftp


class ArquivoInexistente(Exception):
    pass


FONTE = "auto"          # auto | ftp | espelho (definido em main)
_ftp_disponivel = True  # vira False na primeira falha de conexao com o FTP


def _com_tentativas(funcao, descricao):
    ultimo_erro = None
    for tentativa in range(1, TENTATIVAS + 1):
        try:
            return funcao()
        except ArquivoInexistente:
            raise
        except Exception as erro:  # queda de rede, timeout
            ultimo_erro = erro
            if tentativa < TENTATIVAS:
                espera = 10 * tentativa
                print(f"    falha em {descricao} ({erro}); nova tentativa em {espera}s ({tentativa}/{TENTATIVAS})")
                time.sleep(espera)
    raise RuntimeError(f"{descricao}: {ultimo_erro}")


def _via_ftp(caminho_remoto: str, destino: Path) -> None:
    def tentar():
        try:
            ftp = conectar()
        except OSError as erro:
            raise ConnectionError(f"sem conexao com {FTP_HOST}: {erro}")
        try:
            with open(destino, "wb") as fh:
                ftp.retrbinary(f"RETR {caminho_remoto}", fh.write)
        except ftplib.error_perm as erro:
            raise ArquivoInexistente(str(erro))
        finally:
            try:
                ftp.quit()
            except Exception:
                ftp.close()
    _com_tentativas(tentar, "FTP")


def _via_espelho(caminho_remoto: str, destino: Path) -> None:
    url = ESPELHO + caminho_remoto.removeprefix(PREFIXO_FTP)
    def tentar():
        try:
            with urllib.request.urlopen(url, timeout=TIMEOUT_FTP) as resposta, open(destino, "wb") as fh:
                shutil.copyfileobj(resposta, fh)
        except urllib.error.HTTPError as erro:
            if erro.code in (403, 404):
                raise ArquivoInexistente(f"{erro.code} {url}")
            raise
    _com_tentativas(tentar, "espelho HTTPS")


def baixar_arquivo(caminho_remoto: str, destino: Path) -> str:
    """Baixa do FTP oficial; se o FTP estiver inacessivel, do espelho HTTPS.
    Devolve a origem usada. ArquivoInexistente se o arquivo nao existe."""
    global _ftp_disponivel
    if FONTE in ("auto", "ftp") and _ftp_disponivel:
        try:
            _via_ftp(caminho_remoto, destino)
            return f"ftp://{FTP_HOST}{caminho_remoto}"
        except ArquivoInexistente:
            raise
        except RuntimeError as erro:
            if FONTE == "ftp":
                raise
            if "sem conexao" in str(erro):
                _ftp_disponivel = False
                print(f"  FTP do DATASUS inacessivel; usando o espelho HTTPS daqui em diante ({ESPELHO})")
            else:
                print(f"  FTP falhou para este arquivo; tentando o espelho HTTPS")
    _via_espelho(caminho_remoto, destino)
    return ESPELHO + caminho_remoto.removeprefix(PREFIXO_FTP)


def md5(caminho: Path) -> str:
    h = hashlib.md5()
    with open(caminho, "rb") as fh:
        for bloco in iter(lambda: fh.read(1 << 20), b""):
            h.update(bloco)
    return h.hexdigest()


def baixar_converter(candidatos: list[str], destino: Path, tmp: Path) -> dict:
    """Tenta cada caminho remoto em ordem; converte o primeiro que existir."""
    for remoto in candidatos:
        dbc = tmp / Path(remoto).name
        try:
            origem = baixar_arquivo(remoto, dbc)
        except ArquivoInexistente:
            continue
        dbf = dbc.with_suffix(".dbf")
        dbc2dbf(str(dbc), str(dbf))
        linhas, colunas = dbf_para_parquet(dbf, destino)
        info = {"origem": origem, "linhas": linhas, "colunas": colunas, "md5_dbc": md5(dbc)}
        dbc.unlink(missing_ok=True)
        dbf.unlink(missing_ok=True)
        return info
    raise FileNotFoundError("Nenhum dos caminhos existe no FTP: " + ", ".join(candidatos))


# ---------------------------------------------------------------------------
# Tarefas
# ---------------------------------------------------------------------------
def tarefas_sim(anos):
    for ano in anos:
        nome = f"DO{UF}{ano}"
        yield ("SIM", ano, None, [f"{p}/{nome}.dbc" for p in SIM_PASTAS],
               RAIZ / "SIM" / str(ano) / f"{nome}.parquet")


def tarefas_sih(anos):
    for ano in anos:
        for mes in range(1, 13):
            nome = f"RD{UF}{ano % 100:02d}{mes:02d}"
            yield ("SIH", ano, mes, [f"{SIH_PASTA}/{nome}.dbc"],
                   RAIZ / "SIH" / str(ano) / f"{nome}.parquet")


def baixar_tabelas_sim(tmp: Path) -> None:
    pasta = RAIZ / "dicionarios" / "SIM"
    alvo = pasta / "cid10_docs" / "TABELAS" / "CADMUN.DBF"
    if alvo.exists():
        print("Tabelas auxiliares do SIM: ja existem")
        return
    pasta.mkdir(parents=True, exist_ok=True)
    zip_local = pasta / "Docs_Tabs_CID10.zip"
    if not zip_local.exists():
        print("Tabelas auxiliares do SIM: baixando Docs_Tabs_CID10.zip")
        baixar_arquivo(SIM_DOCS, tmp / zip_local.name)
        shutil.move(str(tmp / zip_local.name), zip_local)
    with zipfile.ZipFile(zip_local) as z:
        z.extractall(pasta / "cid10_docs")
    # garante o caminho esperado por agregacao_municipios.R, qualquer que
    # seja a estrutura interna do zip
    if not alvo.exists():
        achados = [p for p in (pasta / "cid10_docs").rglob("*") if p.name.upper() == "CADMUN.DBF"]
        if not achados:
            raise FileNotFoundError("CADMUN.DBF nao encontrado em Docs_Tabs_CID10.zip")
        alvo.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(achados[0], alvo)
    print(f"Tabelas auxiliares do SIM: {alvo.relative_to(RAIZ)}")


def conferir(anos, sistemas) -> None:
    print("\nConferencia com a coleta original (registros por ano):")
    print(f"  {'sistema':<8}{'ano':<6}{'agora':>10}{'original':>10}{'diferenca':>11}  colunas")
    for sistema in sistemas:
        for ano in anos:
            arquivos = sorted((RAIZ / sistema / str(ano)).glob(f"{'DO' if sistema == 'SIM' else 'RD'}{UF}*.parquet"))
            esperados = 1 if sistema == "SIM" else 12
            if len(arquivos) < esperados:
                print(f"  {sistema:<8}{ano:<6}{'incompleto':>10}  ({len(arquivos)} de {esperados} arquivos)")
                continue
            linhas = sum(pq.ParquetFile(a).metadata.num_rows for a in arquivos)
            colunas = sorted({pq.ParquetFile(a).metadata.num_columns for a in arquivos})
            ref = TOTAIS_REFERENCIA[sistema].get(ano)
            dif = "" if ref is None else f"{linhas - ref:+d}"
            aviso = "" if colunas == [COLUNAS_REFERENCIA[sistema][ano]] else "  <- leiaute diferente do original"
            print(f"  {sistema:<8}{ano:<6}{linhas:>10}{ref or '':>10}{dif:>11}  {colunas}{aviso}")
    print("Diferencas pequenas sao esperadas quando o DATASUS republica arquivos "
          "(SIM preliminar que virou definitivo, reprocessamentos).")


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--sistema", choices=["SIM", "SIH", "TODOS"], default="TODOS")
    ap.add_argument("--anos", type=int, nargs="+", default=ANOS_PADRAO)
    ap.add_argument("--forcar", action="store_true", help="baixa de novo arquivos ja existentes")
    ap.add_argument("--fonte", choices=["auto", "ftp", "espelho"], default="auto",
                    help="auto: FTP oficial e, se inacessivel, o espelho HTTPS (padrao)")
    args = ap.parse_args()
    global FONTE
    FONTE = args.fonte

    sistemas = ["SIM", "SIH"] if args.sistema == "TODOS" else [args.sistema]
    tarefas = []
    if "SIM" in sistemas:
        tarefas += list(tarefas_sim(args.anos))
    if "SIH" in sistemas:
        tarefas += list(tarefas_sih(args.anos))

    (RAIZ / "logs").mkdir(exist_ok=True)
    log = RAIZ / "logs" / f"coleta_{datetime.now():%Y%m%d_%H%M%S}.csv"
    falhas = []

    with tempfile.TemporaryDirectory(prefix="coleta_datasus_") as tmp_str, \
            open(log, "w", newline="", encoding="utf-8") as fh_log:
        tmp = Path(tmp_str)
        escritor = csv.writer(fh_log)
        escritor.writerow(["sistema", "ano", "mes", "arquivo", "origem", "linhas", "colunas", "md5_dbc", "baixado_em"])

        if "SIM" in sistemas:
            try:
                baixar_tabelas_sim(tmp)
            except Exception as erro:
                print(f"AVISO: tabelas auxiliares do SIM nao baixadas ({erro})")
                falhas.append("Docs_Tabs_CID10.zip")

        inicio = time.time()
        for i, (sistema, ano, mes, candidatos, destino) in enumerate(tarefas, 1):
            rotulo = f"[{i}/{len(tarefas)}] {destino.relative_to(RAIZ)}"
            if destino.exists() and not args.forcar:
                print(f"{rotulo}: ja existe, pulando")
                continue
            print(f"{rotulo}: baixando...", flush=True)
            try:
                info = baixar_converter(candidatos, destino, tmp)
            except Exception as erro:
                print(f"  ERRO: {erro}")
                falhas.append(str(destino.relative_to(RAIZ)))
                continue
            preliminar = " (PRELIMINAR)" if "/PRELIM/" in info["origem"] else ""
            if not info["origem"].startswith("ftp://"):
                preliminar += " [espelho]"
            print(f"  {info['linhas']} registros, {info['colunas']} colunas{preliminar}")
            escritor.writerow([sistema, ano, mes or "", destino.name, info["origem"], info["linhas"],
                               info["colunas"], info["md5_dbc"], datetime.now().isoformat(timespec="seconds")])
            fh_log.flush()
        print(f"\nTempo total: {(time.time() - inicio) / 60:.1f} min | log: {log.relative_to(RAIZ)}")

    conferir(args.anos, sistemas)
    if falhas:
        print("\nFALHARAM (rode o script de novo para tentar so estes):")
        for f in falhas:
            print("  -", f)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
