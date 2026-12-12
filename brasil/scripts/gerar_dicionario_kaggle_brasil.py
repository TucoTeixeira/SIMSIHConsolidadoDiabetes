"""Gera data_dictionary.csv da edicao publica nacional (Kaggle).

Copia de sergipe/scripts/gerar_dicionario_kaggle.py, ajustada para os
arquivos anuais da base nacional e para a coluna UF_ARQUIVO.

Descricoes extraidas dos dicionarios oficiais do DATASUS
(Estrutura_do_SIM_2025.pdf; IT_SIHSUS_1603.pdf) e das verificacoes
empiricas documentadas em docs/dicionario-variaveis-sim-sih.md.
Uso: python gerar_dicionario.py <pasta_dataset>
"""
import csv
import sys
from pathlib import Path

import pyarrow.parquet as pq

U = "Not described in the official layout"
U_PT = "Não descrito no leiaute oficial"
YN9 = "1 yes; 2 no; 9 unknown"
ZERADO = ("Zeroed field in the public files (always 0)", "Campo zerado nos arquivos públicos (sempre 0)", "")
ESC_ANOS = "1 none; 2 1-3 years; 3 4-7 years; 4 8-11 years; 5 12+ years; 9 unknown"
ESC_2010 = "0 none; 1 elementary I (1st-4th grade); 2 elementary II (5th-8th grade); 3 high school; 4 incomplete higher education; 5 complete higher education; 9 unknown"
ESC_AGR = ("00 none; 01 elementary I incomplete; 02 elementary I complete; 03 elementary II incomplete; "
           "04 elementary II complete; 05 high school incomplete; 06 high school complete; 07 higher education incomplete; "
           "08 higher education complete; 09 unknown; 10 elementary I incomplete or unspecified; "
           "11 elementary II incomplete or unspecified; 12 high school incomplete or unspecified")

SIM = {
    "ANO_ARQUIVO": ("Year of the source file (DO<UF><year>), derived from the file name", "Ano do arquivo de origem, derivado do nome do arquivo", ""),
    "UF_ARQUIVO": ("Derived. State of the source file = state of RESIDENCE of the deceased (SIM files are organised by state of residence)", "Derivada. UF do arquivo de origem = UF de residência do falecido", ""),
    "CONTADOR": ("Record counter in the source file", "Contador do registro no arquivo de origem", U),
    "ORIGEM": ("Origin of the record", "Origem do registro", "1 Oracle; 2 state database via FTP; 3 SEADE; 9 unknown"),
    "TIPOBITO": ("Type of death", "Tipo do óbito", "1 fetal; 2 non-fetal"),
    "DTOBITO": ("Date of death", "Data do óbito", ""),
    "HORAOBITO": ("Time of death (hhmm, 24 h)", "Horário do óbito (hhmm, 24 h)", ""),
    "NATURAL": ("Place of birth (country/state code)", "Naturalidade (código de país/UF)", ""),
    "CODMUNNATU": ("Municipality of birth (IBGE code)", "Município de naturalidade (código IBGE)", ""),
    "DTNASC": ("Date of birth", "Data de nascimento", ""),
    "IDADE": ("Age, composite code: first digit = unit, last two digits = quantity. Use IDADE_ANOS for age in years",
              "Idade em código composto: 1º dígito = unidade, 2 últimos = quantidade. Usar IDADE_ANOS para idade em anos",
              "Unit (verified against DTNASC/DTOBITO; the official PDF differs): 0 minutes; 1 hours; 2 days; 3 months; 4 years; 5 = 100 + quantity years; 9 unknown"),
    "SEXO": ("Sex", "Sexo", "1 male; 2 female; 0 or 9 unknown"),
    "RACACOR": ("Race/skin colour", "Raça/cor", "1 White; 2 Black; 3 Asian (amarela); 4 Brown (parda); 5 Indigenous"),
    "ESTCIV": ("Marital status", "Situação conjugal", "1 single; 2 married; 3 widowed; 4 legally separated/divorced; 5 stable union; 9 unknown"),
    "ESC": ("Schooling in years", "Escolaridade em anos", ESC_ANOS),
    "ESC2010": ("Schooling level (2010 form)", "Escolaridade, nível (formulário 2010)", ESC_2010),
    "SERIESCFAL": ("Last school grade completed", "Última série escolar concluída", "1 to 8"),
    "OCUP": ("Usual occupation (CBO 2002 code)", "Ocupação habitual (código CBO 2002)", ""),
    "CODMUNRES": ("Municipality of residence (IBGE code)", "Município de residência (código IBGE)", ""),
    "LOCOCOR": ("Place of death", "Local de ocorrência do óbito", "1 hospital; 2 other health facility; 3 home; 4 public road; 5 other; 6 indigenous village; 9 unknown"),
    "CODESTAB": ("Health facility where death occurred (CNES code)", "Estabelecimento de saúde (código CNES)", ""),
    "CODMUNOCOR": ("Municipality where death occurred (IBGE code)", "Município de ocorrência (código IBGE)", ""),
    "IDADEMAE": ("Mother's age in years (fetal/infant deaths)", "Idade da mãe em anos (óbitos fetais/infantis)", ""),
    "ESCMAE": ("Mother's schooling in years", "Escolaridade da mãe em anos", ESC_ANOS),
    "ESCMAE2010": ("Mother's schooling level (2010 form)", "Escolaridade da mãe, nível (formulário 2010)", ESC_2010),
    "SERIESCMAE": ("Mother's last school grade completed", "Última série escolar concluída pela mãe", "1 to 8"),
    "OCUPMAE": ("Mother's usual occupation (CBO 2002 code)", "Ocupação habitual da mãe (código CBO 2002)", ""),
    "QTDFILVIVO": ("Mother's number of live-born children", "Número de filhos nascidos vivos", "99 (unknown) converted to null"),
    "QTDFILMORT": ("Mother's number of dead children (fetal losses/abortions)", "Número de filhos mortos (perdas fetais/abortos)", "99 (unknown) converted to null"),
    "GRAVIDEZ": ("Type of pregnancy", "Tipo de gravidez", "1 single; 2 twin; 3 triplet or more; 9 unknown"),
    "SEMAGESTAC": ("Weeks of gestation", "Semanas de gestação", "99 (unknown) converted to null"),
    "GESTACAO": ("Gestation band (old form)", "Faixa de semanas de gestação (formulário antigo)", "1 <22 weeks; 2 22-27; 3 28-31; 4 32-36; 5 37-41; 6 42+"),
    "PARTO": ("Type of delivery", "Tipo de parto", "1 vaginal; 2 caesarean; 9 unknown"),
    "OBITOPARTO": ("Death relative to delivery", "Morte em relação ao parto", "1 before; 2 during; 3 after; 9 unknown"),
    "PESO": ("Birth weight in grams", "Peso ao nascer em gramas", ""),
    "TPMORTEOCO": ("When the death occurred (women of childbearing age)", "Momento do óbito (mulheres em idade fértil)",
                   "1 pregnancy; 2 delivery; 3 abortion; 4 up to 42 days after delivery; 5 43 days to 1 year after; 8 none of these; 9 unknown"),
    "OBITOGRAV": ("Death during pregnancy", "Óbito na gravidez", YN9),
    "OBITOPUERP": ("Death in the puerperium", "Óbito no puerpério", "1 yes, up to 42 days after delivery; 2 yes, 43 days to 1 year; 3 no; 9 unknown"),
    "ASSISTMED": ("Received medical care during the illness that caused death", "Recebeu assistência médica durante a doença", YN9),
    "EXAME": ("Examination performed", "Realização de exame", YN9),
    "CIRURGIA": ("Surgery performed", "Realização de cirurgia", YN9),
    "NECROPSIA": ("Autopsy performed", "Necropsia", YN9),
    "LINHAA": ("Death certificate Part I, line A (immediate cause); ICD-10 codes, each preceded by '*'", "Parte I, linha A (causa terminal); códigos CID-10 precedidos de '*'", ""),
    "LINHAB": ("Death certificate Part I, line B (antecedent cause); ICD-10 codes, each preceded by '*'", "Parte I, linha B (causa antecedente)", ""),
    "LINHAC": ("Death certificate Part I, line C (antecedent cause); ICD-10 codes, each preceded by '*'", "Parte I, linha C (causa antecedente)", ""),
    "LINHAD": ("Death certificate Part I, line D (underlying cause as reported); ICD-10 codes, each preceded by '*'", "Parte I, linha D (causa básica informada)", ""),
    "LINHAII": ("Death certificate Part II (contributing causes); ICD-10 codes, each preceded by '*'", "Parte II (causas contribuintes); códigos CID-10 precedidos de '*'", ""),
    "CAUSABAS": ("Underlying cause of death (ICD-10, no dot: E149 = E14.9)", "Causa básica do óbito (CID-10, sem ponto)", ""),
    "COMUNSVOIM": ("Municipality of the death verification service (SVO) or forensic institute (IML)", "Município do SVO ou do IML", ""),
    "DTATESTADO": ("Date the death certificate was signed", "Data do atestado", ""),
    "CIRCOBITO": ("Type of violent death", "Tipo de morte violenta", "1 accident; 2 suicide; 3 homicide; 4 other; 9 unknown"),
    "ACIDTRAB": ("Work-related accident", "Acidente do trabalho", YN9),
    "FONTE": ("Information source for CIRCOBITO and ACIDTRAB", "Fonte da informação sobre o tipo de morte violenta", "1 police report; 2 hospital; 3 family; 4 other; 9 unknown"),
    "NUMEROLOTE": ("Batch number", "Número do lote", ""),
    "TPPOS": ("Death investigated", "Óbito investigado", "S yes; N no (the official PDF lists 1/2, the data uses S/N)"),
    "DTINVESTIG": ("Date of the death investigation", "Data da investigação do óbito", ""),
    "CAUSABAS_O": ("Underlying cause before automatic reselection", "Causa básica antes da resseleção automática", ""),
    "DTCADASTRO": ("Date the record was entered", "Data do cadastro do óbito", ""),
    "ATESTANTE": ("Certifying physician", "Condição do médico atestante", "1 attending; 2 substitute; 3 IML; 4 SVO; 5 other"),
    "STCODIFICA": ("Coding installation status", "Status de instalação codificadora", "S yes; N no"),
    "CODIFICADO": ("Form coded", "Formulário codificado", "S yes; N no"),
    "VERSAOSIST": ("System version", "Versão do sistema", ""),
    "VERSAOSCB": ("Underlying-cause selector version", "Versão do seletor de causa básica", ""),
    "FONTEINV": ("Investigation source", "Fonte de investigação",
                 "1 maternal/infant death committee; 2 home visit/family interview; 3 health facility/medical record; 4 linked databases; 5 SVO; 6 IML; 7 other; 8 multiple; 9 unknown"),
    "DTRECEBIM": ("Date received", "Data do recebimento", ""),
    "ATESTADO": ("ICD-10 codes as written on the certificate", "CIDs informados no atestado", ""),
    "DTRECORIGA": ("Original date received", "Data do recebimento original", ""),
    "CAUSAMAT": ("ICD-10 of the external cause associated with a maternal cause", "CID da causa externa associada a causa materna", ""),
    "ESCMAEAGR1": ("Mother's aggregated schooling (2010 form)", "Escolaridade da mãe agregada (formulário 2010)", ESC_AGR),
    "ESCFALAGR1": ("Deceased's aggregated schooling (2010 form)", "Escolaridade do falecido agregada (formulário 2010)", ESC_AGR),
    "STDOEPIDEM": ("Epidemiological death certificate status", "Status de DO epidemiológica", "1 yes; 0 no"),
    "STDONOVA": ("New death certificate form status", "Status de DO nova", "1 yes; 0 no"),
    "DIFDATA": ("Days between the date of death and the original receipt date", "Dias entre a data do óbito e o recebimento original", ""),
    "NUDIASOBCO": ("Days between death and conclusion of the investigation", "Dias entre o óbito e a conclusão da investigação", ""),
    "NUDIASOBIN": ("Number of days (investigation-related)", "Número de dias (relativo à investigação)", U),
    "DTCADINV": ("Date the investigation was entered", "Data do cadastro da investigação", ""),
    "TPOBITOCOR": ("Timing of death after investigation", "Momento do óbito após investigação",
                   "1 pregnancy; 2 abortion; 3 after abortion; 4 delivery or up to 1 h after; 5 puerperium up to 42 days; 6 43 days to 1 year after delivery; 7 not identified; 8 more than 1 year after delivery; 9 none of these; empty = not investigated"),
    "DTCONINV": ("Date the investigation was concluded", "Data da conclusão da investigação", ""),
    "FONTES": ("Sources used in the investigation (6 flags: S filled, X empty)", "Fontes da investigação (6 indicadores: S preenchido, X vazio)", ""),
    "TPRESGINFO": ("Whether the investigation recovered or corrected information", "Resgate ou correção de informação na investigação",
                   "01 no change; 02 new information recovered; 03 original causes corrected"),
    "TPNIVELINV": ("Investigating level", "Nível investigador", "E state; R regional; M municipal"),
    "DTCADINF": ("Date of the investigation record (when filled, the investigation took place)", "Data do registro da investigação", ""),
    "MORTEPARTO": ("Death relative to delivery, after investigation", "Momento do óbito em relação ao parto após investigação", "1 before; 2 during; 3 after; 9 unknown"),
    "DTCONCASO": ("Case conclusion date", "Data de conclusão do caso", ""),
    "ALTCAUSA": ("Cause of death changed after investigation", "Alteração da causa após investigação", "1 yes; 2 no"),
    "DIABETES_CAUSA_BASICA": ("Derived. TRUE if CAUSABAS is ICD-10 E10-E14", "Derivada. TRUE se CAUSABAS em E10-E14", ""),
    "DIABETES_PARTE1_LINHAS": ("Derived. TRUE if any of LINHAA-LINHAD contains ICD-10 E10-E14", "Derivada. TRUE se alguma das LINHAA-LINHAD contém E10-E14", ""),
    "DIABETES_PARTE2_ASSOCIADA": ("Derived. TRUE if LINHAII contains ICD-10 E10-E14", "Derivada. TRUE se LINHAII contém E10-E14", ""),
    "DIABETES_QUALQUER": ("Derived. TRUE if any of the three flags above is TRUE (any mention of diabetes)", "Derivada. TRUE se qualquer menção a diabetes", ""),
    "CAUSA_ASSOCIADA_1": ("Derived. First ICD-10 code in LINHAII", "Derivada. 1º código CID-10 de LINHAII", ""),
    "CAUSA_ASSOCIADA_2": ("Derived. Second ICD-10 code in LINHAII", "Derivada. 2º código CID-10 de LINHAII", ""),
    "IDADE_ANOS": ("Derived. Age in completed years decoded from IDADE (0 under one year; null if unknown)", "Derivada. Idade em anos completos (0 se menor de 1 ano; nulo se ignorada)", ""),
}

SIH = {
    "UF_ZI": ("Managing municipality", "Município gestor", ""),
    "ANO_CMPT": ("Processing (competence) year of the AIH", "Ano de processamento da AIH", ""),
    "MES_CMPT": ("Processing (competence) month of the AIH", "Mês de processamento da AIH", ""),
    "ESPEC": ("Bed specialty", "Especialidade do leito", ""),
    "CGC_HOSP": ("Facility CNPJ (company registry number)", "CNPJ do estabelecimento", ""),
    "N_AIH": ("AIH (hospital admission authorisation) number. Identifies the admission bill, not the patient", "Número da AIH (identifica a internação, não o paciente)", ""),
    "IDENT": ("AIH type", "Identificação do tipo da AIH", "1 regular; 5 long stay (one AIH per month while the patient remains admitted)"),
    "CEP": ("Patient's postal code", "CEP do paciente", ""),
    "MUNIC_RES": ("Patient's municipality of residence (IBGE code)", "Município de residência do paciente (código IBGE)", ""),
    "NASC": ("Patient's date of birth", "Data de nascimento do paciente", ""),
    "SEXO": ("Patient's sex", "Sexo do paciente", "1 male; 3 female"),
    "UTI_MES_IN": ZERADO, "UTI_MES_AN": ZERADO, "UTI_MES_AL": ZERADO,
    "UTI_MES_TO": ("ICU days in the month", "Dias de UTI no mês", ""),
    "MARCA_UTI": ("Type of ICU used", "Tipo de UTI utilizada", ""),
    "UTI_INT_IN": ZERADO, "UTI_INT_AN": ZERADO, "UTI_INT_AL": ZERADO,
    "UTI_INT_TO": ("Intermediate care unit daily stays", "Diárias em unidade intermediária", ""),
    "DIAR_ACOM": ("Companion daily stays", "Diárias de acompanhante", ""),
    "QT_DIARIAS": ("Number of daily stays", "Quantidade de diárias", ""),
    "PROC_SOLIC": ("Requested procedure (SUS procedure table code)", "Procedimento solicitado", ""),
    "PROC_REA": ("Performed procedure (SUS procedure table code)", "Procedimento realizado", ""),
    "VAL_SH": ("Hospital services amount (BRL)", "Valor de serviços hospitalares (R$)", ""),
    "VAL_SP": ("Professional services amount (BRL)", "Valor de serviços profissionais (R$)", ""),
    "VAL_SADT": ZERADO, "VAL_RN": ZERADO, "VAL_ACOMP": ZERADO, "VAL_ORTP": ZERADO, "VAL_SANGUE": ZERADO,
    "VAL_SADTSR": ZERADO, "VAL_TRANSP": ZERADO, "VAL_OBSANG": ZERADO, "VAL_PED1AC": ZERADO,
    "VAL_TOT": ("Total AIH amount (BRL)", "Valor total da AIH (R$)", ""),
    "VAL_UTI": ("ICU amount (BRL)", "Valor de UTI (R$)", ""),
    "US_TOT": ("Total amount in US dollars", "Valor total em dólar", ""),
    "DT_INTER": ("Admission date", "Data de internação", ""),
    "DT_SAIDA": ("Discharge date", "Data de saída", ""),
    "DIAG_PRINC": ("Main diagnosis (ICD-10, no dot)", "Diagnóstico principal (CID-10)", ""),
    "DIAG_SECUN": ("Legacy secondary diagnosis; filled with zeros since Jan 2015. Use DIAGSEC1-DIAGSEC7", "Diagnóstico secundário legado; zerado desde 2015. Usar DIAGSEC1-7", ""),
    "COBRANCA": ("Reason for discharge or stay", "Motivo de saída/permanência", ""),
    "NATUREZA": ("Hospital legal nature (content only until May 2012)", "Natureza jurídica do hospital (conteúdo até maio/2012)", ""),
    "NAT_JUR": ("Facility legal nature (CONCLA classification)", "Natureza jurídica do estabelecimento (CONCLA)", ""),
    "GESTAO": ("Hospital management type", "Tipo de gestão do hospital", ""),
    "RUBRICA": ZERADO,
    "IND_VDRL": ("VDRL test indicator", "Indica exame VDRL", ""),
    "MUNIC_MOV": ("Municipality of the facility (IBGE code)", "Município do estabelecimento (código IBGE)", ""),
    "COD_IDADE": ("Unit of IDADE", "Unidade de medida da idade", "2 days; 3 months; 4 years; 5 = 100 + IDADE years"),
    "IDADE": ("Age quantity (unit in COD_IDADE). Use IDADE_ANOS for age in years", "Idade (unidade em COD_IDADE)", ""),
    "DIAS_PERM": ("Length of stay in days", "Dias de permanência", ""),
    "MORTE": ("Death during the admission", "Indica óbito", "TRUE / FALSE (source: 1 / 0)"),
    "NACIONAL": ("Patient's nationality code", "Código da nacionalidade do paciente", ""),
    "CAR_INT": ("Admission character (elective/urgency etc.)", "Caráter da internação", ""),
    "TOT_PT_SP": ZERADO,
    "HOMONIMO": ("Indicates the patient may be a namesake of another AIH's patient", "Indicador de homônimo", ""),
    "NUM_FILHOS": ("Patient's number of children", "Número de filhos do paciente", ""),
    "INSTRU": ("Patient's education level", "Grau de instrução do paciente", ""),
    "CID_NOTIF": ("Notification ICD-10", "CID de notificação", ""),
    "CONTRACEP1": ("Contraceptive type used", "Tipo de contraceptivo utilizado", ""),
    "CONTRACEP2": ("Second contraceptive type used", "Segundo tipo de contraceptivo", ""),
    "GESTRISCO": ("High-risk pregnancy indicator", "Indicador de gestante de risco", ""),
    "SEQ_AIH5": ("Long-stay (AIH type 5) sequence", "Sequencial de longa permanência", ""),
    "CBOR": ("Patient's occupation (CBO)", "Ocupação do paciente (CBO)", ""),
    "CNAER": ("Work-accident code", "Código de acidente de trabalho", ""),
    "VINCPREV": ("Social security link", "Vínculo com a Previdência", ""),
    "GESTOR_COD": ("Reason the health manager authorised the AIH", "Motivo de autorização da AIH pelo gestor", ""),
    "GESTOR_TP": ("Health manager type", "Tipo de gestor", ""),
    "CNES": ("Hospital CNES code", "Código CNES do hospital", ""),
    "CNPJ_MANT": ("Maintaining entity CNPJ", "CNPJ da mantenedora", ""),
    "CID_ASSO": ("Cause ICD-10 (zeros in the public files)", "CID causa (zerado nos arquivos públicos)", ""),
    "CID_MORTE": ("Death ICD-10 (zeros in this period)", "CID da morte (zerado neste período)", ""),
    "COMPLEX": ("Complexity", "Complexidade", ""),
    "FINANC": ("Funding type", "Tipo de financiamento", ""),
    "FAEC_TP": ("FAEC funding subtype", "Subtipo de financiamento FAEC", ""),
    "REGCT": ("Contractual rule", "Regra contratual", ""),
    "RACA_COR": ("Patient's race/skin colour", "Raça/cor do paciente", "Codes not listed in the official layout document"),
    "ETNIA": ("Patient's ethnicity, if indigenous", "Etnia do paciente, se indígena", ""),
    "SEQUENCIA": ("AIH sequence number within the batch", "Sequencial da AIH na remessa", ""),
    "REMESSA": ("Batch identifier", "Número da remessa", ""),
    "VAL_SH_FED": ("Federal complement for hospital services (BRL), included in VAL_TOT", "Complemento federal de serviços hospitalares (incluído no total)", ""),
    "VAL_SP_FED": ("Federal complement for professional services (BRL), included in VAL_TOT", "Complemento federal de serviços profissionais (incluído no total)", ""),
    "VAL_SH_GES": ("State/municipal complement for hospital services (BRL), included in VAL_TOT", "Complemento do gestor, serviços hospitalares (incluído no total)", ""),
    "VAL_SP_GES": ("State/municipal complement for professional services (BRL), included in VAL_TOT", "Complemento do gestor, serviços profissionais (incluído no total)", ""),
    "VAL_UCI": ("UCI amount (BRL)", "Valor de UCI (R$)", ""),
    "MARCA_UCI": ("Type of UCI used", "Tipo de UCI utilizada", ""),
    "ANO_ARQUIVO": ("Year of the source file (RD<UF><yymm>), derived from the file name", "Ano do arquivo de origem, derivado do nome do arquivo", ""),
    "UF_ARQUIVO": ("Derived. State of the source file = state of the HOSPITAL (SIH files are organised by the state where the admission was billed); the patient's municipality of residence is MUNIC_RES", "Derivada. UF do arquivo de origem = UF do hospital; a residência do paciente está em MUNIC_RES", ""),
    "MES_ARQUIVO": ("Month of the source file, derived from the file name", "Mês do arquivo de origem, derivado do nome do arquivo", ""),
    "DIABETES_DIAG_PRINC": ("Derived. TRUE if DIAG_PRINC is ICD-10 E10-E14", "Derivada. TRUE se DIAG_PRINC em E10-E14", ""),
    "DIABETES_DIAG_SEC": ("Derived. TRUE if any DIAGSEC1-DIAGSEC9 is ICD-10 E10-E14", "Derivada. TRUE se algum DIAGSEC em E10-E14", ""),
    "DIABETES_QUALQUER": ("Derived. TRUE if either flag above is TRUE (any mention of diabetes)", "Derivada. TRUE se qualquer menção a diabetes", ""),
    "CHAVE_PACIENTE": ("Derived. Approximate patient key NASC_SEXO_MUNIC_RES (birth date yyyymmdd, sex, municipality). Public SIH has no patient identifier; collisions are possible",
                       "Derivada. Chave aproximada de paciente (nascimento, sexo, município); sujeita a colisões", ""),
    "CONTINUACAO_INTERNACAO_LONGA": ("Derived. TRUE when IDENT = 5 (continuation of a long-stay admission, not a readmission)", "Derivada. TRUE quando IDENT = 5 (continuação de internação longa)", ""),
    "IDADE_ANOS": ("Derived. Age in completed years decoded from COD_IDADE and IDADE (0 under one year)", "Derivada. Idade em anos completos (0 se menor de 1 ano)", ""),
}
for i in range(1, 10):
    SIH[f"DIAGSEC{i}"] = (f"Secondary diagnosis {i} (ICD-10)", f"Diagnóstico secundário {i} (CID-10)", "")
    SIH[f"TPDISEC{i}"] = (f"Type of secondary diagnosis {i}", f"Tipo de diagnóstico secundário {i}", "")

TIPOS = {"int32": "integer", "string": "string", "double": "float", "bool": "boolean", "date32[day]": "date"}

pasta = Path(sys.argv[1])
# um dicionario por sistema: o esquema e o mesmo em todos os arquivos anuais
arquivos = []
for prefixo, desc in (("sim_obitos_brasil_", SIM), ("sih_internacoes_brasil_", SIH)):
    anuais = sorted(pasta.glob(prefixo + "*.parquet"))
    if not anuais:
        raise SystemExit(f"Nenhum arquivo {prefixo}<ano>.parquet em {pasta}")
    esquemas = {str(pq.read_schema(a)) for a in anuais}
    if len(esquemas) != 1:
        raise SystemExit(f"Os arquivos {prefixo}* nao tem o mesmo esquema")
    arquivos.append((anuais[0].name, prefixo + "<ano>.parquet", desc))
faltando = []
with open(pasta / "data_dictionary.csv", "w", newline="", encoding="utf-8") as fh:
    w = csv.writer(fh)
    w.writerow(["files", "column", "type", "description_en", "description_pt", "values_notes"])
    for arquivo, rotulo, desc in arquivos:
        for campo in pq.read_schema(pasta / arquivo):
            if campo.name not in desc:
                faltando.append(f"{rotulo}:{campo.name}")
                continue
            en, pt, val = desc[campo.name]
            if val == U:
                en, pt, val = f"{en} ({U})", f"{pt} ({U_PT})", ""
            w.writerow([rotulo, campo.name, TIPOS.get(str(campo.type), str(campo.type)), en, pt, val])
if faltando:
    raise SystemExit("Colunas sem descricao: " + ", ".join(faltando))
print("data_dictionary.csv gerado")
