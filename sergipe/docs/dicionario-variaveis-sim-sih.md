# Coleta de dados SIM e SIH — Diabetes (CID-10 E10–E14), Sergipe 2015–2024

> **Entrega final (R + Quarto):** as duas bases brutas (10 anos cada,
> população inteira com colunas de sinalização de diabetes) foram
> consolidadas em R, com todo o tratamento necessário, em dois arquivos
> parquet únicos: `SIM\SIM_consolidado_2015_2024.parquet` e
> `SIH\SIH_consolidado_2015_2024.parquet`. O código desse tratamento está
> em `scripts\tratamento_consolidacao.R` (testado de ponta a ponta — os
> totais batem exatamente com os já documentados por ano em §3.5/§4.4). Os
> resultados e conclusões (sem a narrativa metodológica, que fica neste
> dicionário) estão em `apresentacoes\resultados_diabetes.qmd` (renderizado
> para `.html`), que lê as duas bases consolidadas e filtra os casos de
> diabetes via código — não números fixos. Ver §8 para o detalhe de cada
> um dos quatro arquivos finais.

**Status: série completa.** Os 10 anos (2015–2024) do SIM e do SIH para Sergipe já estão coletados, organizados por ano em `C:\ColetaDiabetes\SIM\<ano>\` e `C:\ColetaDiabetes\SIH\<ano>\`. O piloto original cobriu 2015; a ponta 2024 foi coletada logo em seguida para checar estabilidade estrutural; os anos intermediários (2016–2023) foram coletados depois, com o mesmo script de automação (ver §2.1 e §5).

> **Atualização (filtro de diabetes do SIH, novo script, rodado para os 10 anos):** criado `scripts\filtrar_diabetes_sih.py` (não existia antes — até aqui o filtro do SIH só tinha sido calculado manualmente para 2015/2024, sem script nem arquivo salvo). Rodado para 2015–2024, gerando `SIH_diabetes_<ano>.parquet` em cada pasta de ano (ver tabela completa em §4.4). No caminho, encontrado e corrigido um problema de dados: **36 colunas numéricas do SIH (idade, valores de AIH, diárias de UTI etc.) vêm com tipo inconsistente entre os meses de um mesmo ano** — ora `int64`/`float64`, ora string — o que impedia concatenar os 12 meses em um parquet só. O script detecta e harmoniza isso automaticamente (convertendo para string sem perder dado nenhum); ver §4.4 para a lista completa de colunas afetadas e o porquê. Isso é relevante para quem for consolidar os 10 anos depois (passo 5, §6): os campos dessa lista (inclusive `IDADE`) precisam de `.astype(int)` explícito antes de contas numéricas.

> **Atualização (filtro de diabetes do SIM rodado para 2016–2023):** `scripts\filtrar_diabetes_sim.py` rodado para os 8 anos intermediários — todos os 10 anos do SIM (2015–2024) agora têm o subconjunto `SIM_diabetes_<ano>.parquet` (ver tabela completa em §3.5). Achado: a proporção de óbitos com qualquer menção a diabetes sobe de ~13,7% (2015–2019) para **~16%** em 2020–2022, caindo um pouco em 2023 (14,9%) — compatível com o período de pandemia de COVID-19 (diabetes é comorbidade de risco frequentemente citada em atestados de óbito desse período).

> **Atualização (2016–2023 coletados):** rodado `scripts\baixar_datasus.py` para SIM e SIH, 2016–2023, Sergipe. Antes de rodar, dois problemas foram encontrados e corrigidos no próprio script — ver §2.1. A verificação de colunas (§5) foi refeita cobrindo a série inteira, não só as duas pontas, e revelou que a coluna `CRM` do SIM não foi removida só em 2024: ela desaparece a partir de **2019** (presente 2015–2018, ausente 2019–2024). O SIH manteve as 113 colunas idênticas em todos os 10 anos, sem exceção. A coleta bruta da década está completa.

> **Atualização anterior:** a §3.4 foi corrigida — a primeira versão deste documento só havia verificado a presença de E10–E14 em `CAUSABAS` e `LINHAII`, deixando de fora os campos `LINHAA`–`LINHAD` (Parte I do atestado). O número correto de óbitos com qualquer menção a diabetes é **1.855**, não 1.796. Também foi adicionado um script que gera a base já filtrada (`SIM_diabetes_2015.parquet`).

## 1. Organização dos arquivos entregues

```
C:\ColetaDiabetes\
├── SIM\<ano>\DO SE<ano>.parquet           -> Declarações de Óbito, SE, <ano> (um arquivo por ano)
│     anos disponíveis: 2015, 2016, 2017, 2018, 2019, 2020, 2021, 2022, 2023, 2024 (série completa)
├── SIM\<ano>\SIM_diabetes_<ano>.parquet   -> Subconjunto já filtrado (qualquer menção a E10–E14), todos os 10 anos (2015–2024) — ver tabela completa em §3.5
├── SIH\<ano>\RDSE<aa><mm>.parquet         -> AIH Reduzida, SE, <ano>, 12 arquivos (1 por mês)
│     anos disponíveis: 2015 a 2024, todos os 10 anos, 12 meses cada (120 arquivos no total)
├── SIH\<ano>\SIH_diabetes_<ano>.parquet   -> Subconjunto já filtrado (DIAG_PRINC ou DIAGSEC1-9 em E10–E14), todos os 10 anos — ver tabela completa em §4.4
├── dicionarios\SIM\Estrutura_do_SIM_2025.pdf   -> Dicionário oficial de variáveis do SIM (CGIAE/DASNT/SVS/MS)
├── dicionarios\SIM\Docs_Tabs_CID10.zip          -> Tabelas auxiliares (municípios, ocupações, CID-10 completo)
├── dicionarios\SIH\IT_SIHSUS_1603.pdf           -> Dicionário oficial de variáveis do SIH (leiaute RD)
├── scripts\baixar_datasus.py                    -> Baixa SIM/SIH por UF e intervalo de anos (ver §2.1 — correções aplicadas)
├── scripts\filtrar_diabetes_sim.py              -> Filtra o SIM por qualquer menção a E10–E14 (ver §3.5; rodado para os 10 anos)
├── scripts\filtrar_diabetes_sih.py              -> Filtra o SIH por qualquer menção a E10–E14, concatenando os 12 meses (ver §4.4; rodado para os 10 anos)
└── apresentacoes\apresentacao_sim_sih.qmd       -> Slides (Quarto/revealjs) resumindo o piloto original (2015/2024)
```

Formato escolhido: **Parquet** (não .dbc/.dbf) — mesmo conteúdo dos arquivos oficiais, mas leitura direta em `pandas`/`polars`/R (`arrow`) sem precisar descompactar DBC.

## 2. Metodologia de coleta

- Ferramenta: pacote Python **`pysus`** (open-source, mantido pela comunidade de saúde pública brasileira), que espelha o FTP oficial do DATASUS (`ftp.datasus.gov.br`) em um catálogo Parquet.
- O ambiente de nuvem usado neste chat só tem saída HTTP(S); o download real (protocolo FTP na porta 21) só foi possível rodando no computador conectado a esta sessão (pasta `ColetaDiabetes`), que tem rede irrestrita. Por isso o script de automação (`scripts/baixar_datasus.py`) deve ser executado localmente, não em nuvem.
- **Lacuna encontrada e corrigida (recorrente todo ano, confirmada agora nos 10 anos):** o catálogo Parquet do `pysus` nunca tem todos os meses — ver tabela completa em §5.4. Em todos os casos o `.dbc` bruto foi baixado via FTP direto e convertido com `pyreaddbc` + `dbfread`. O script de automação já reproduz esse fallback automaticamente; não é uma falha pontual de um ano específico, é uma lacuna estrutural do catálogo que se repete todo ano.

### 2.1 Correções aplicadas ao script antes de rodar 2016–2023

Ao preparar a execução de `baixar_datasus.py` para os anos intermediários, dois problemas foram encontrados e corrigidos no próprio script (backup do original salvo como `baixar_datasus.py.bak`):

1. **Diretório-base errado.** O script calculava `base = Path(__file__).resolve().parent`, ou seja, a própria pasta `scripts\`. Como o script mora dentro de `scripts\`, ele salvaria os dados em `scripts\SIM\...` e `scripts\SIH\...` em vez da raiz do projeto. Corrigido para `Path(__file__).resolve().parent.parent`.
2. **Sem organização por ano.** O script salvava tudo em uma única pasta `SIM\bruto\` / `SIH\bruto\`, diferente do padrão já usado em 2015 e 2024 (`SIM\<ano>\`, `SIH\<ano>\`). Corrigido para criar uma subpasta por ano, mantendo o mesmo padrão de nomes de arquivo (`DO{UF}{ano}.parquet`, `RD{UF}{aa}{mm}.parquet`).

Nenhuma mudança foi feita na lógica de download em si (catálogo `pysus` + fallback FTP), que funcionou como esperado nos 10 anos.

## 3. SIM — Sistema de Informações sobre Mortalidade

Grupo utilizado: **DO** (Declarações de Óbito, arquivo `DOSE2015`), que é a base "geral" — já contempla os óbitos por qualquer causa, inclusive as de interesse (E10–E14).

### 3.1 Variáveis identificadas

| Variável pedida | Campo no DBF | Observações |
|---|---|---|
| Município de residência | `CODMUNRES` | Código IBGE do município (6 dígitos) |
| Município de ocorrência | `CODMUNOCOR` | Código IBGE do município (6 dígitos) |
| Ano | *(derivado)* `DTOBITO[4:8]` | Não existe campo "ano" isolado; `DTOBITO` é `ddmmaaaa` |
| Mês | *(derivado)* `DTOBITO[2:4]` | Idem |
| Sexo | `SEXO` | 1-masculino, 2-feminino, 0/9-ignorado |
| Idade | `IDADE` | Ver §3.2 — codificação composta |
| Causa básica | `CAUSABAS` | CID-10 da causa básica do óbito (a que a OMS usa oficialmente para estatística de mortalidade). Existe também `CAUSABAS_O` (causa básica *antes* da recodificação automática — os dois divergem em 128 óbitos deste arquivo) |
| Causa associada 1 e 2 | `LINHAII` (dividido) | Ver §3.3 — não são dois campos separados; é 1 campo com múltiplos códigos |

### 3.2 Codificação do campo IDADE (verificada empiricamente, não apenas pelo PDF)

O PDF oficial (`Estrutura_do_SIM_2025.pdf`) tem uma inconsistência de digitação na tabela de códigos (o texto extraído pula a categoria "dias"). Por isso o campo `IDADE` foi cruzado com `DTNASC`/`DTOBITO` nos 13.453 registros de 2015 para confirmar a codificação real (e reconfirmado em 2024, ver §5):

- `IDADE` tem 3 dígitos: 1º dígito = unidade, 2 últimos = quantidade.
- **0** = minutos (confirmado: valores 0–59, diferença de 0 dias entre nascimento e óbito)
- **1** = horas (confirmado: valores 0–23)
- **2** = dias (confirmado: diferença exata em dias bate com o valor)
- **3** = meses completos (confirmado: bate com meses completos entre as datas)
- **4** = anos (confirmado: ex. `462` = 62 anos)
- **5** = anos acima de 100 (ex. `510` ≈ 110 anos)
- **9** = ignorado

Recomenda-se usar essa tabela verificada (e não uma cópia literal do PDF) na rotina de ETL.

### 3.3 Estrutura dos códigos CID-10 e das causas associadas

**Formato do código.** Um código como `E149` é o CID-10 `E14.9` sem o ponto — o DATASUS armazena os 4 caracteres colados. O 4º caractere **não é um identificador de registro**, é parte do próprio código CID-10: indica a subcategoria/complicação daquela categoria de 3 caracteres. Isso foi conferido na tabela oficial de códigos do DATASUS (`dicionarios\SIM\Docs_Tabs_CID10.zip` → `TABELAS\CID10.DBF`), que traz a mesma estrutura de sufixo para as cinco categorias de diabetes:

| Categoria (3 car.) | Descrição |
|---|---|
| `E10` | Diabetes mellitus insulino-dependente |
| `E11` | Diabetes mellitus não-insulino-dependente |
| `E12` | Diabetes mellitus relacionado à desnutrição |
| `E13` | Outros tipos especificados de diabetes mellitus |
| `E14` | Diabetes mellitus não especificado |

| 4º caractere | Complicação |
|---|---|
| `0` | Com coma |
| `1` | Com cetoacidose |
| `2` | Com complicações renais |
| `3` | Com complicações oftálmicas |
| `4` | Com complicações neurológicas |
| `5` | Com complicações circulatórias periféricas |
| `6` | Com outras complicações especificadas |
| `7` | Com complicações múltiplas |
| `8` | Com complicações não especificadas |
| `9` | Sem complicação |

Ou seja, `E149` = "Diabetes mellitus não especificado, sem complicação". Um filtro por `^E1[0-4]` (regex) já cobre a categoria inteira independentemente do 4º caractere — é o que os scripts usam. Essa estrutura é definida pela própria OMS (não pelo DATASUS) e não muda de ano para ano.

**Causas associadas — estrutura real.** O atestado de óbito tem duas partes:
- **Parte I** (sequência causal, cada linha pode ter seu próprio código CID-10): campos `LINHAA` (causa terminal), `LINHAB`, `LINHAC`, `LINHAD` (geralmente a causa básica indicada pelo médico nessa sequência).
- **Parte II** (causas contribuintes, sem relação causal direta com a morte): campo único `LINHAII`, formato `*CID1*CID2*CID3...` (asterisco como separador), podendo ter 0 a vários códigos.

Não existem campos nativos "causa associada 1" e "causa associada 2". Para obtê-los a partir de `LINHAII`: *split* por `*`, pegar o 1º e 2º código não vazio (ex.: `*E149*I10X` → associada 1 = `E149`, associada 2 = `I10X`). O script `filtrar_diabetes_sim.py` já faz esse split e cria as colunas `CAUSA_ASSOCIADA_1` / `CAUSA_ASSOCIADA_2`.

### 3.4 Resultado do filtro E10–E14 (SE, 2015) — corrigido, cobrindo todos os campos de causa

A pergunta de pesquisa pede qualquer relação com diabetes, por menor que seja — isso exige checar `CAUSABAS` **e** as quatro linhas da Parte I (`LINHAA`–`LINHAD`) **e** a Parte II (`LINHAII`), não só a básica e a `LINHAII` isoladamente (erro da versão anterior deste documento).

| Critério | Óbitos |
|---|---|
| Causa básica (`CAUSABAS`) em E10–E14 | 903 |
| Menção em `LINHAA`–`LINHAD` (Parte I, qualquer linha) | 714 |
| Menção em `LINHAII` (Parte II, associada) | 1.163 |
| **Qualquer menção a E10–E14 (básica ou Parte I ou Parte II)** | **1.855 (13,8%)** |
| Total de óbitos SE/2015 | 13.453 |

Todo óbito com causa básica em E10–E14 também tem E10–E14 em alguma linha da Parte I ou II (0 exceções) — consistente, já que `CAUSABAS` é selecionada a partir dessa sequência. O subconjunto completo com as três colunas de sinalização (`DIABETES_CAUSA_BASICA`, `DIABETES_PARTE1_LINHAS`, `DIABETES_PARTE2_ASSOCIADA`) e as colunas derivadas `CAUSA_ASSOCIADA_1`/`CAUSA_ASSOCIADA_2` está salvo em `SIM\2015\SIM_diabetes_2015.parquet`, gerado por `scripts\filtrar_diabetes_sim.py`.

Achado relevante para o desenho da pesquisa: considerar diabetes apenas como causa básica capta metade dos óbitos em que ela está envolvida (903 de 1.855) — subnotificação conhecida na literatura de mortalidade por diabetes. Vale decidir explicitamente na metodologia se o estudo vai usar só `CAUSABAS` ou "causa múltipla" (básica + Parte I + Parte II).

### 3.5 Filtro E10–E14 — série completa (2015–2024)

`filtrar_diabetes_sim.py` rodado para os 10 anos (gera `SIM_diabetes_<ano>.parquet` em cada pasta de ano):

| Ano | Causa básica (`CAUSABAS`) | Parte I (`LINHAA`-`D`) | Parte II (`LINHAII`) | **Qualquer menção** | % do total | Total de óbitos |
|---|---|---|---|---|---|---|
| 2015 | 903 | 714 | 1.163 | **1.855** | 13,8% | 13.453 |
| 2016 | 846 | 618 | 1.268 | **1.868** | 13,8% | 13.516 |
| 2017 | 945 | 720 | 1.347 | **2.043** | 15,3% | 13.321 |
| 2018 | 761 | 537 | 1.266 | **1.786** | 13,7% | 13.024 |
| 2019 | 802 | 578 | 1.271 | **1.831** | 13,6% | 13.473 |
| 2020 | 822 | 626 | 1.988 | **2.592** | 16,4% | 15.793 |
| 2021 | 847 | 657 | 2.064 | **2.694** | 16,2% | 16.675 |
| 2022 | 958 | 706 | 1.701 | **2.388** | 16,1% | 14.791 |
| 2023 | 836 | 591 | 1.532 | **2.102** | 14,9% | 14.087 |
| 2024 | 792 | 554 | 1.610 | **2.135** | 14,8% | 14.453 |

A proporção de óbitos com qualquer menção a diabetes fica estável em torno de 13,6–15,3% em 2015–2019, sobe para ~16% em 2020–2022 e recua um pouco em 2023–2024. O salto coincide com o período de maior impacto da COVID-19 (também visto na volumetria geral, §5.3) — consistente com diabetes sendo uma comorbidade frequentemente registrada em atestados de óbito relacionados à COVID-19, mas isso é uma hipótese a verificar na análise, não uma conclusão já validada (não foi cruzado aqui com `CAUSABAS` de COVID, por exemplo `U071`/`B342`/`B972`).

## 4. SIH — Sistema de Informações Hospitalares

Grupo utilizado: **RD** (AIH Reduzida) — é a base de internações propriamente dita. Existem outros grupos no SIH (`RJ`=AIH rejeitadas, `ER`=rejeitadas com erro, `SP`=serviços profissionais) que não interessam à pergunta de pesquisa.

### 4.1 Variáveis identificadas

| Variável pedida | Campo no DBF | Observações |
|---|---|---|
| Município de residência | `MUNIC_RES` | Código IBGE (6 dígitos) |
| Município de ocorrência | `MUNIC_MOV` | Código IBGE do município **do estabelecimento** onde ocorreu a internação |
| Ano | `ANO_CMPT` | Ano de competência (processamento) da AIH |
| Mês | `MES_CMPT` | Mês de competência |
| Sexo | `SEXO` | 1-masculino, 3-feminino (codificação própria do SIH, diferente do SIM) |
| Idade | `IDADE` + `COD_IDADE` | Dois campos separados (diferente do SIM): `COD_IDADE` = unidade (confirmado: 2=dias, 3=meses, 4=anos, 5=>100 anos), `IDADE` = quantidade, já numérica |
| Unidade de registro | `CNES` | Código CNES (7 dígitos) do estabelecimento que registrou a AIH. Existe também `CGC_HOSP` (CNPJ), mas `CNES` é o identificador padrão hoje |
| Diagnóstico principal | `DIAG_PRINC` | CID-10 (mesma estrutura de 4 caracteres descrita em §3.3) |
| Causas associadas | `DIAGSEC1` a `DIAGSEC9` | Até 9 diagnósticos secundários em CID-10. **Atenção:** o campo legado `DIAG_SECUN` e o campo `CID_ASSO` existem no leiaute mas estão sempre vazios (`0000`) nos dados de 2015 — foram substituídos por `DIAGSEC1..9` |

### 4.2 Uma mesma pessoa pode aparecer várias vezes? Sim — e não há identificador de paciente

Verificação feita nos dados reais (12 meses de 2015, 95.858 registros):

- **`N_AIH` não identifica o paciente**, identifica a internação (a "conta"). O mesmo paciente gera uma `N_AIH` nova a cada internação.
- **`CPF_AUT`** (que poderia servir de identificador único) está **sempre zerado** nos arquivos públicos — confirmado tanto nos dados (100% vazio, em todos os 10 anos 2015–2024) quanto no próprio dicionário oficial (campo documentado como "Zerado", por anonimização/LGPD). **Não há CPF, CNS nem qualquer ID direto de paciente no SIH público.**
- Foram encontrados 647 `N_AIH` duplicados dentro do próprio ano de 2015, todos com `IDENT = 5` (internações de longa permanência, fatiadas em uma AIH por mês de competência enquanto o paciente permanece internado). Isso **não** é o mesmo paciente reinternado — é a mesma internação continuada. Para contar "internações" corretamente, recomenda-se agrupar por `N_AIH` e tratar `IDENT=5` como continuação da mesma internação, não como evento novo.
- **Estratégia usada na literatura (e recomendada aqui) para aproximar "mesmo paciente" nas bases públicas do SIH**, já que não há CPF/CNS: chave composta por `NASC` (data de nascimento) + `SEXO` + `MUNIC_RES` (+ eventualmente `CNES` se quiser restringir a reinternações no mesmo hospital). É uma aproximação (probabilística, sujeita a colisões em nascimentos/nomes comuns), não uma chave perfeita — o próprio DATASUS reconhece isso ao manter o campo `HOMONIMO`, que sinaliza quando dois registros de nomes iguais podem ser confundidos. Nos dados de teste de 2015, essa chave reduziu 95.858 registros a 77.057 combinações únicas.
- Em 2024 foram encontrados 228 números de `N_AIH` duplicados (968 registros), mas nem todos são `IDENT=5` — 182 registros duplicados têm `IDENT=1` (internação eletiva/de urgência comum). Essa checagem ainda não foi refeita para os anos intermediários (2016–2023) — ver §6.

### 4.3 Resultado do filtro E10–E14 (SE, 2015, 12 meses)

| Critério | Internações |
|---|---|
| `DIAG_PRINC` em E10–E14 | 1.001 |
| E10–E14 em `DIAG_PRINC` ou em qualquer `DIAGSEC1..9` | **1.057** |
| Total de internações SE/2015 | 95.858 |

Diferente do SIM, no SIH olhar os diagnósticos secundários muda pouco a contagem — diabetes tende a já aparecer como diagnóstico principal quando é o motivo da internação.

### 4.4 Filtro E10–E14 — série completa (2015–2024) e achado sobre tipos de dado

`filtrar_diabetes_sih.py` rodado para os 10 anos (lê os 12 meses de cada pasta de ano, filtra e concatena em `SIH_diabetes_<ano>.parquet`):

| Ano | `DIAG_PRINC` em E10–E14 | + `DIAGSEC1-9` (associado) | **Qualquer menção** | % do total | Total de internações |
|---|---|---|---|---|---|
| 2015 | 1.001 | 59 | **1.057** | 1,1% | 95.858 |
| 2016 | 1.076 | 75 | **1.148** | 1,2% | 95.004 |
| 2017 | 1.158 | 38 | **1.194** | 1,3% | 92.607 |
| 2018 | 1.216 | 39 | **1.255** | 1,3% | 94.777 |
| 2019 | 977 | 55 | **1.032** | 1,1% | 94.923 |
| 2020 | 1.119 | 134 | **1.252** | 1,4% | 86.664 |
| 2021 | 1.172 | 18 | **1.187** | 1,2% | 95.533 |
| 2022 | 1.048 | 13 | **1.060** | 1,0% | 107.788 |
| 2023 | 1.124 | 10 | **1.134** | 1,0% | 116.500 |
| 2024 | 1.387 | 7 | **1.394** | 1,2% | 120.489 |

A proporção de internações com diabetes fica estável em 1,0–1,4% ao longo da década, sem o salto que aparece na mortalidade (SIM, §3.5) durante 2020–2022 — compatível com a leitura de que internações eletivas (onde diabetes mais aparece como diagnóstico secundário) caíram durante a pandemia, compensando o efeito. Note também que o peso de `DIAGSEC1-9` cai de forma constante a partir de 2020 (de 134 em 2020 para só 7 em 2024) — vale investigar se isso é um padrão real de registro ou uma mudança de preenchimento do campo; não foi apurado aqui.

**Achado de qualidade de dado (novo):** ao concatenar os 12 meses de um mesmo ano, 36 colunas numéricas vêm com **tipo inconsistente entre os meses** — em alguns meses `int64`/`float64`, em outros string (o mesmo valor, só representado diferente). Isso quebra a concatenação direta (pyarrow não aceita int64 e string na mesma coluna) e foi corrigido no script convertendo essas colunas para string em todos os meses antes de concatenar (sem perda de dado — só achata o tipo). As 36 colunas afetadas (mesma lista em todos os anos testados):

```
DIAR_ACOM, DIAS_PERM, IDADE, MORTE, NUM_FILHOS, QT_DIARIAS, RUBRICA, SEQUENCIA,
TOT_PT_SP, US_TOT, UTI_INT_AL, UTI_INT_AN, UTI_INT_IN, UTI_INT_TO, UTI_MES_AL,
UTI_MES_AN, UTI_MES_IN, UTI_MES_TO, VAL_ACOMP, VAL_OBSANG, VAL_ORTP, VAL_PED1AC,
VAL_RN, VAL_SADT, VAL_SADTSR, VAL_SANGUE, VAL_SH, VAL_SH_FED, VAL_SH_GES, VAL_SP,
VAL_SP_FED, VAL_SP_GES, VAL_TOT, VAL_TRANSP, VAL_UCI, VAL_UTI
```

**Atenção especial para `IDADE`** — é uma das variáveis de interesse da pesquisa (§4.1). Conferido em 2015: os meses que vieram pelo catálogo `pysus` trazem `IDADE` como string (ex. `'18'`, `'33'`); os meses que precisaram do fallback FTP (conversão `.dbc`→`.dbf` via `pyreaddbc`/`dbfread`) trazem `IDADE` como `int64`. Os valores batem (é só representação), mas **qualquer código que use `IDADE` numericamente no SIH precisa de um `.astype(int)` explícito antes de somar/comparar** — não dá para assumir que a coluna já vem numérica, nem que isso é uniforme entre os 12 meses de um mesmo ano. Isso ainda não tinha sido verificado no piloto (que olhou IDADE só agregado, não por mês) e é diferente do SIM, onde `IDADE` sempre veio como inteiro em todos os 10 anos.

## 5. Verificação de consistência estrutural — série completa (2015–2024)

A verificação inicial (piloto) comparou só as duas pontas da série, 2015 e 2024, e concluiu que a estrutura se mantinha estável. Depois de coletar os anos intermediários (2016–2023), a comparação de colunas foi refeita ano a ano contra a referência de 2015, para os dois sistemas — isso refina (e corrige, no caso do SIM) a conclusão do piloto.

### 5.1 SIM — colunas por ano (referência: 2015, 88 colunas)

| Ano | Colunas | Diferença vs. 2015 |
|---|---|---|
| 2015 | 88 | — (referência) |
| 2016 | 88 | igual |
| 2017 | 88 | igual |
| 2018 | 88 | igual |
| 2019 | 87 | **`CRM` removida** |
| 2020 | 87 | `CRM` ausente |
| 2021 | 87 | `CRM` ausente |
| 2022 | 87 | `CRM` ausente |
| 2023 | 87 | `CRM` ausente |
| 2024 | 87 | `CRM` ausente |

**Correção em relação à versão anterior deste documento:** a verificação piloto (só 2015 vs. 2024) havia concluído apenas que o `CRM` foi removido "entre as duas pontas", sem saber quando. Com a série completa, confirma-se que o campo **some a partir de 2019**, não apenas em 2024. Como não é uma variável usada nesta pesquisa, não afeta o ETL — mas é o único ponto de atenção de leiaute em toda a década.

Todas as demais variáveis de interesse (`CODMUNRES`, `CODMUNOCOR`, `DTOBITO`, `SEXO`, `IDADE`, `CAUSABAS`, `CAUSABAS_O`, `LINHAA`–`LINHAD`, `LINHAII`) existem, com mesmo nome e tipo, em todos os 10 anos — nenhum `rename` necessário no ETL além de tratar a ausência do `CRM` a partir de 2019.

### 5.2 SIH — colunas por ano (referência: 2015, 113 colunas)

Nenhuma diferença de leiaute em nenhum dos 10 anos — as 113 colunas são idênticas (mesmos nomes e tipos) de 2015 a 2024. `CPF_AUT` continua 100% zerado em todos os anos verificados.

### 5.3 Volumetria da série completa

| Ano | Óbitos (SIM, DOSE) | Internações (SIH, RD, 12 meses) |
|---|---|---|
| 2015 | 13.453 | 95.858 |
| 2016 | 13.516 | 95.004 |
| 2017 | 13.321 | 92.607 |
| 2018 | 13.024 | 94.777 |
| 2019 | 13.473 | 94.923 |
| 2020 | 15.793 | 86.664 |
| 2021 | 16.675 | 95.533 |
| 2022 | 14.791 | 107.788 |
| 2023 | 14.087 | 116.500 |
| 2024 | 14.453 | 120.489 |

O salto de óbitos em 2020–2021 é consistente com a pandemia de COVID-19; a queda de internações em 2020 e a alta sustentada a partir de 2022 também são compatíveis com o padrão nacional (represamento de procedimentos eletivos durante a pandemia, seguido de retomada). **Nenhum desses números ainda passou pelo filtro de diabetes (E10–E14)** — isso é o próximo passo (§6); os totais filtrados por diabetes hoje só existem para 2015 e 2024 (§3.4 e §4.3).

### 5.4 Lacunas do catálogo `pysus` por ano (meses do SIH que precisaram do fallback FTP)

| Ano | Meses com fallback FTP |
|---|---|
| 2015 | 01, 06 |
| 2016 | 08, 10, 12 |
| 2017 | 01, 02, 04, 06, 08, 11, 12 |
| 2018 | 01, 03, 11, 12 |
| 2019 | 01, 02, 03, 04, 08, 09, 12 |
| 2020 | 06, 08, 09, 12 |
| 2021 | 01, 03, 04, 08, 09, 10 |
| 2022 | 02, 03, 05, 12 |
| 2023 | 02, 04, 09, 10, 12 |
| 2024 | 01, 04, 10 |

Confirma a observação do piloto: a lacuna no catálogo Parquet do `pysus` é estrutural e recorrente todo ano (nunca zero meses faltando), não uma falha pontual de um ano específico. O fallback automático via FTP + `pyreaddbc` resolveu 100% dos casos nos 10 anos, sem nenhuma falha.

### 5.5 Conclusão da verificação (série completa)

A estrutura dos dados se manteve estável em toda a década de 2015 a 2024, com uma única mudança de leiaute confirmada (remoção do `CRM` no SIM, a partir de 2019) e nenhuma mudança de leiaute no SIH. O script de coleta e o script de filtro funcionaram sem adaptação em todos os 10 anos. O ponto de atenção levantado no piloto (duplicidade de `N_AIH` com `IDENT≠5`, vista em 2024) ainda não foi re-checado para os anos intermediários — ver §6.

## 6. Próximos passos sugeridos

1. ~~Rodar `scripts\baixar_datasus.py` para os anos de 2016 a 2023 (SIM e SIH)~~ — **concluído.** Os 10 anos (2015–2024) estão coletados e organizados por ano (§5).
2. ~~Ao baixar cada ano, checar colunas contra 2015~~ — **concluído** (§5.1/§5.2). Achado: `CRM` do SIM cai a partir de 2019, SIH sem nenhuma mudança.
3. ~~Rodar o filtro de diabetes nos 10 anos, SIM e SIH~~ — **concluído.** SIM: §3.5 (`filtrar_diabetes_sim.py`, já existia). SIH: §4.4 (`filtrar_diabetes_sih.py`, script novo — antes só existia o cálculo manual de 2015/2024). Achado no caminho: 36 colunas do SIH (inclusive `IDADE`) têm tipo inconsistente entre meses — ver §4.4, relevante para o passo 5 abaixo.
4. Decidir e documentar na metodologia da pesquisa: (a) causa básica vs. causa múltipla no SIM; (b) unidade de análise no SIH — "internações" (linha a linha) vs. "pacientes" (via chave substituta NASC+SEXO+MUNIC_RES), tratando `IDENT=5` como continuação — e re-checar essa regra nos anos intermediários à luz dos duplicados com `IDENT=1` encontrados em 2024 (§4.2).
5. Consolidar os 10 anos em uma única base por sistema (parquet particionado por ano facilita isso em `pandas`/`polars`/`duckdb`/R `arrow`); ao empilhar: (a) no SIM, tratar o `CRM` como ausente a partir de 2019 (presente só em 2015–2018); (b) no SIH, harmonizar as 36 colunas com tipo inconsistente entre meses/anos (§4.4) — em especial fazer `.astype(int)` em `IDADE` depois de garantir que não há lixo nos valores string.

## 7. Limitações e observações

- O ambiente de nuvem usado nesta análise não teve acesso ao FTP do DATASUS (só HTTP/HTTPS); toda a coleta foi executada no computador conectado à sessão.
- A pasta `_to_delete\_pysus_cache` ficou com um cache temporário de uma tentativa inicial malsucedida (o cache do `pysus` não funciona bem dentro de pasta sincronizada) — pode ser apagada manualmente. O mesmo vale para `_to_delete\sih_2024_temp` (arquivos `.dbc`/`.dbf` intermediários da coleta de 2024).
- Os totais do SIM (§3.5) e do SIH (§4.4) filtrados por diabetes agora cobrem a série completa 2015–2024, para os dois sistemas.

## 8. Entrega final: bases consolidadas, script R e relatório Quarto

Os quatro arquivos finais do projeto, todos em `C:\ColetaDiabetes`:

| Arquivo | O que é |
|---|---|
| `SIM\SIM_consolidado_2015_2024.parquet` | Base SIM tratada e consolidada — **população inteira** dos 10 anos (142.586 óbitos), não só diabetes, com as colunas de sinalização `DIABETES_CAUSA_BASICA`, `DIABETES_PARTE1_LINHAS`, `DIABETES_PARTE2_ASSOCIADA`, `DIABETES_QUALQUER`, `CAUSA_ASSOCIADA_1/2` e `ANO_ARQUIVO` |
| `SIH\SIH_consolidado_2015_2024.parquet` | Base SIH tratada e consolidada — população inteira dos 10 anos × 12 meses (1.000.143 internações), com `DIABETES_DIAG_PRINC`, `DIABETES_DIAG_SEC`, `DIABETES_QUALQUER`, `CHAVE_PACIENTE`, `CONTINUACAO_INTERNACAO_LONGA`, `ANO_ARQUIVO`, `MES_ARQUIVO` |
| `scripts\tratamento_consolidacao.R` | Script R com todo o tratamento: leitura dos arquivos brutos, harmonização de tipos (SIM entre anos, SIH entre os 120 arquivos — ver §5.1 e §4.4), cálculo das flags de diabetes, colunas derivadas, e gravação dos dois parquets acima |
| `apresentacoes\resultados_diabetes.qmd` (+ `.html`) | Relatório Quarto **só com resultados e conclusões** (a narrativa metodológica fica neste dicionário). Lê as duas bases consolidadas e filtra os casos de diabetes via código R visível (`filter(DIABETES_QUALQUER)`), não por números fixos — gráficos de prevalência SIM/SIH, tabela comparando critérios de diabetes, e as conclusões/decisões em aberto |

**Por que população inteira + flags, e não só os casos de diabetes:** permite calcular prevalência (% sobre o total, como já vínhamos fazendo) e comparar diabéticos vs. não diabéticos depois, sem precisar baixar nada de novo — decisão tomada explicitamente com o usuário.

**Decisões metodológicas que ficaram em aberto (de propósito):** em vez de forçar uma escolha agora, o script de tratamento calcula os dois lados de cada decisão do §6 (causa básica vs. qualquer menção no SIM; `CHAVE_PACIENTE` e `CONTINUACAO_INTERNACAO_LONGA` no SIH) como colunas, e o relatório Quarto mostra o efeito de cada critério (§"SIM × SIH — o que muda com o critério de diabetes") sem fechar a decisão — ela fica para a próxima etapa da análise, apoiada pelos dados já prontos.

**Achado novo do relatório de resultados:** a prevalência de diabetes no SIH não segue o mesmo padrão do SIM durante a pandemia — em vez de alta sustentada, há um pico isolado em 2020 (1,4%, o maior da década) seguido de queda abaixo da faixa pré-pandemia em 2021–2023, recuperando só em 2024. Ver o relatório para a leitura completa.

## 9. Tipagem das bases e edição pública (Kaggle)

As bases consolidadas foram tipadas numa etapa nova de `scripts\tratamento_consolidacao.R`. Antes, quase todas as colunas eram texto (90 de 95 no SIM, 114 de 120 no SIH): estavam consistentes entre os arquivos, mas inadequadas para reuso.

**Regras de tipagem**
- Datas viram `Date`: no SIM, 11 colunas no formato `ddmmaaaa` (`DTOBITO`, `DTNASC` etc.); no SIH, `NASC`, `DT_INTER`, `DT_SAIDA` e `GESTOR_DT` no formato `aaaammdd`.
- Contagens viram `integer` (por exemplo `PESO`, `DIAS_PERM`, `QT_DIARIAS`, `UTI_MES_TO`); valores monetários viram `double` (`VAL_*`, `US_TOT`); `MORTE` (SIH) vira lógico.
- Códigos (sexo, município, CID-10, CNES, procedimentos, CEP, `N_AIH`) continuam texto, porque são rótulos e vários têm zeros à esquerda.
- Texto vazio vira `NA`. O valor 99 ("ignorado") vira `NA` em `QTDFILVIVO`, `QTDFILMORT` e `SEMAGESTAC` (24 valores no total).
- A conversão é estrita: se algum valor preenchido não puder ser convertido, o script para com erro. Nenhum valor foi convertido em `NA` silenciosamente.

**Coluna nova `IDADE_ANOS`** (nas duas bases): idade em anos completos, decodificada dos campos compostos de idade. Na validação contra as datas, coincidiu em 100% dos registros do SIM (`DTNASC`/`DTOBITO`) e em 99,74% dos do SIH (`NASC`/`DT_INTER`; 99,93% com diferença de até 1 ano). No SIH, `COD_IDADE = 5` significa 100 + `IDADE`, o que também foi verificado contra as datas.

**Codificação corrigida:** `AUD_JUST` e `SIS_JUST` (SIH) estavam gravados em CP850 e tinham sido lidos como latin1, tanto no catálogo do PySUS quanto no fallback FTP. A rotina corrige a codificação (exemplo: "MéDIA" em vez de "M\x82DIA").

**Memória:** o SIH é tratado mês a mês e acumulado em tabelas Arrow. O pico de memória caiu de cerca de 3,8 GB, que estourava num ambiente de 4 GB, para cerca de 1,5 GB.

**Edição pública** (`kaggle\dataset\`): 142.586 × 91 no SIM e 1.000.143 × 111 no SIH. Foram retiradas:
- as colunas inteiramente vazias;
- os identificadores de pessoas: `CRM` (SIM), `GESTOR_CPF` e `INSC_PN` (SIH);
- os textos livres `AUD_JUST` e `SIS_JUST`.

As bases internas (`SIM\` e `SIH\`) mantêm todas as colunas.

**Pacote do Kaggle**
- Pasta `kaggle\dataset\`: os dois Parquet, `data_dictionary.csv` (202 colunas, descrições em inglês e português extraídas dos dicionários oficiais e gerado por `scripts\gerar_dicionario_kaggle.py`), `README.md` (*data card* em inglês com resumo em português), `dataset-metadata.json` (o campo `id` precisa receber o usuário do Kaggle) e cópias dos scripts de coleta e tratamento.
- Pasta `kaggle\notebook\`: `diabetes_sergipe_getting_started.ipynb`, já executado com saídas.

## 10. Seleção de colunas para análise (exploratória, 18/10/2026)

Os critérios foram definidos em `scripts\exploratória.R` e ficam centralizados em `scripts\selecao_colunas.R`, que também é usado pelo relatório `resultados_diabetes.qmd`. Assim, as duas rotinas trabalham exatamente com as mesmas colunas.

- **SIM:** saem as colunas inteiramente vazias e as com mais de 85% de NA, exceto as de causa do óbito (`LINHAA`–`LINHAD`, `LINHAII`, `CAUSABAS`, `CAUSABAS_O`, `CAUSA_ASSOCIADA_1/2`). São 39 colunas excluídas e ficam 57: saem os blocos materno-infantil, de mulher em idade fértil, de investigação e de morte violenta, além de `CAUSAMAT`, `EXAME` e `CIRURGIA`.
- **SIH:** saem as colunas inteiramente vazias, `SIS_JUST`, `AUD_JUST`, `FAEC_TP` e `CID_NOTIF`. São 10 colunas excluídas e ficam 111.

Nenhuma coluna excluída alimenta as flags de diabetes; o script verifica isso com `stopifnot`. As bases consolidadas em disco e a edição do Kaggle não foram alteradas: a seleção vale para os objetos carregados no R. Os totais do relatório não mudaram.

## 11. Óbitos por município de residência (02/11/2026)

A agregação fica em `scripts\agregacao_municipios.R`. Com `source()`, o script só define as funções, usadas pela exploratória (seção 5) e pelo relatório. Com `Rscript scripts\agregacao_municipios.R`, gera os arquivos de saída.

- **Município considerado:** o de residência (`CODMUNRES`). Os nomes e os códigos IBGE de 7 dígitos vêm da tabela oficial `dicionarios\SIM\cid10_docs\TABELAS\CADMUN.DBF` (texto em CP850, convertido para UTF-8).
- **Critérios lado a lado:** qualquer menção (`DIABETES_QUALQUER`) e causa básica (`DIABETES_CAUSA_BASICA`).
- **Saída:** `SIM\SIM_diabetes_municipio_ano_2015_2024.csv` e `.parquet`, com 760 linhas (75 municípios + "ignorado", × 10 anos). Os anos sem óbito entram com zero.
- **Colunas da saída:** `CODMUNRES`, `COD_IBGE`, `MUNICIPIO`, `REGIAO_SAUDE`, `IGNORADO`, `ANO`, `OBITOS_TOTAL`, `OBITOS_DIABETES_QUALQUER`, `OBITOS_DIABETES_CAUSA_BASICA`, `PROP_DIABETES_QUALQUER` e `PROP_DIABETES_CAUSA_BASICA` (% dos óbitos do município).
- **Conferência:** o script verifica que os totais da agregação batem com a base (142.586 óbitos; 21.294 com qualquer menção; 8.512 com causa básica). Os 110 óbitos com município ignorado não têm menção a diabetes e ficam fora da comparação.
- **Malha:** `dicionarios\malha\sergipe_municipios_ibge.geojson` (API de malhas v3 do IBGE, 75 municípios, propriedade `codarea`). É usada no mapa do relatório.

**Taxas por 100 mil habitantes:** dependem da base de população municipal, que está a cargo de um colega. A integração será feita por `adicionar_populacao(anual, populacao)`, que espera um data.frame com 750 linhas (75 municípios × 2015–2024) e estas colunas:
- `COD_IBGE`: texto com 7 dígitos;
- `ANO`: inteiro;
- `POPULACAO`: numérico.

A função valida duplicidades e lacunas e cria `TAXA_DIABETES_QUALQUER_100MIL` e `TAXA_DIABETES_CAUSA_BASICA_100MIL` (nas internações, `TAXA_INTERNACAO_DIABETES_QUALQUER_100MIL` e `TAXA_INTERNACAO_DIABETES_DIAG_PRINC_100MIL`; ver §12). `resumir_periodo()` passa a calcular a taxa média do período (pessoas-ano) quando há `POPULACAO`. A padronização por idade também fica para essa etapa.

**Resultado principal (qualquer menção, 2015–2024):**
- A proporção estadual é de 14,9%. Nos municípios, vai de 8,6% em Feira Nova a 22,1% em Amparo de São Francisco.
- Aracaju concentra 6.433 casos (30,2%).
- Pelo intervalo de confiança de 95% de Wilson, 11 municípios ficam acima da proporção estadual, 18 abaixo e 46 não diferem dela.
- No relatório, a seção 3 traz o Mapa 1 e as Tabelas 2 e 3, e o Apêndice B traz a tabela completa.

## 12. Internações por município de residência (06/11/2026)

O script `scripts\agregacao_municipios.R` foi generalizado para as duas bases. A saída do SIM continua idêntica à anterior (conferido byte a byte). A exploratória ganhou a seção 6.

- **Município considerado:** o de residência do paciente (`MUNIC_RES`), com a mesma tabela `CADMUN.DBF` do SIM.
- **Recorte:** só residentes de Sergipe (`MUNIC_RES` começando por 28). Ficam de fora 30.074 internações de residentes de outros estados, das quais 323 com diabetes; a função `resumir_nao_residentes_sih()` dá esses números. Os sergipanos internados em outros estados não estão na base, porque só foi baixado o SIH de Sergipe.
- **Critérios lado a lado:** qualquer menção (`DIABETES_QUALQUER`) e diagnóstico principal (`DIABETES_DIAG_PRINC`).
- **Unidade:** a internação (AIH), como no resto do relatório. As 11.390 internações com diabetes de residentes correspondem a 8.575 pacientes distintos pela `CHAVE_PACIENTE` (chave aproximada).
- **Ano:** `ANO_ARQUIVO` (competência), o mesmo da série anual do relatório.
- **Saída:** `SIH\SIH_diabetes_municipio_ano_2015_2024.csv` e `.parquet`, com 760 linhas e as colunas `INTERNACOES_TOTAL`, `INTERNACOES_DIABETES_QUALQUER`, `INTERNACOES_DIABETES_DIAG_PRINC`, `PROP_DIABETES_QUALQUER` e `PROP_DIABETES_DIAG_PRINC`, além das colunas de identificação do município. O script confere os totais (970.069 internações de residentes; 11.390 com qualquer menção; 10.993 com diagnóstico principal).
- **População:** a mesma função `adicionar_populacao()` serve para as duas bases.

**Resultado principal (qualquer menção, 2015–2024):**
- A proporção estadual é de 1,17%. Nos municípios, vai de 0,26% em Monte Alegre de Sergipe a 6,13% em Aquidabã.
- Aracaju tem 2.017 internações com diabetes (17,7% do estado), abaixo da sua participação no total de internações de residentes (24,4%).
- Pelo intervalo de confiança de 95% de Wilson, 18 municípios ficam acima da proporção estadual, 32 abaixo e 25 não diferem dela.
- Aquidabã fica alto em todos os anos (3,7% a 7,5%). Das 1.196 internações com diabetes de seus residentes, 93% foram no mesmo estabelecimento do município (CNES 2421488), 93% com diagnóstico principal E14.8 ou E14.9 e quase todas com o procedimento 0303030038 (tratamento de diabetes mellitus), com permanência mediana de 2 dias. Riachuelo repete o padrão (CNES 2477947, predomínio de E14.8), e esse hospital também atende a maior parte das internações com diabetes de Santa Rosa de Lima. Isso sugere efeito da prática de internação e de codificação dos hospitais locais, não só da carga da doença.
- Por região de saúde, a proporção é mais alta no baixo São Francisco (região 2805: 2,72%) e no sul (2801: 1,70%) e mais baixa no sertão (2804: 0,64%) e no agreste central (2802: 0,65%).
- A correlação de Spearman entre a proporção municipal de internações e a de óbitos é de 0,35 (p = 0,002): os dois indicadores não ordenam os municípios da mesma forma.
- No relatório, a seção 5 traz o Mapa 2 (escala logarítmica) e as Tabelas 5 e 6, e o Apêndice C traz a tabela completa.

## 13. Reconstrução do projeto (10/12/2026)

Os arquivos locais do projeto foram perdidos, e o projeto foi reconstruído do zero, com a mesma estrutura de pastas.

- **Código:** os scripts de tratamento, seleção de colunas, agregação, exploratória, relatório e Kaggle foram restaurados a partir das últimas versões entregues. Eles não mudaram.
- **Coleta reescrita:** o `scripts\baixar_datasus.py` antigo (PySUS 2.3.0 com fallback FTP) foi perdido e substituído por uma versão nova, mais simples:
  - baixa cada `.dbc` direto do FTP do DATASUS;
  - se o FTP não responder (ele só aceita conexões do Brasil), usa o espelho público em HTTPS mantido por Raphael Saldanha (Fiocruz), que replica a mesma estrutura de pastas: <https://datasus-ftp-mirror.nyc3.cdn.digitaloceanspaces.com>;
  - lê todos os campos como texto (`pyreaddbc` + `dbfread`, latin1) e grava os mesmos nomes de arquivo de antes;
  - também baixa o `Docs_Tabs_CID10.zip` (de onde vem o `CADMUN.DBF`);
  - registra em `logs\coleta_*.csv` a origem e o md5 de cada arquivo;
  - no fim, compara os registros por ano com os totais da §5.3.
- **Origem e conferência dos dados:** nesta reconstrução, todos os 130 arquivos vieram do espelho HTTPS. O número de registros e de colunas bateu exatamente com a coleta original em todos os anos, nos dois sistemas.
- **Resultados reproduzidos sem diferença:**
  - SIM: 142.586 óbitos, 21.294 com diabetes;
  - SIH: 1.000.143 internações, 11.713 com diabetes;
  - validação de `IDADE_ANOS`: 100% no SIM e 99,74% no SIH;
  - edição pública: 91 e 111 colunas;
  - agregações municipais e exploratória com os mesmos totais (970.069 internações de residentes; correlação de Spearman de 0,35).
- **Diferença de tipos na origem:** como agora todos os campos chegam como texto, a lista de "colunas que vieram numéricas em algum mês" do tratamento fica vazia. As 36 colunas da §4.4 continuam sendo tipadas explicitamente, com o mesmo resultado.
- **Relatório:** o texto de método e as referências foram atualizados. Sai a menção ao PySUS e entra o espelho (Saldanha, [2026]), com acesso em 10 dez. 2026.
- **Malha municipal:** baixada de novo da API v3 do IBGE, com qualidade intermediária e os mesmos 75 municípios.
- **Não recriados**, por não serem usados pelo pipeline atual:
  - `filtrar_diabetes_sim.py` e `filtrar_diabetes_sih.py`, com os subconjuntos `SIM_diabetes_<ano>` e `SIH_diabetes_<ano>`; as flags das bases consolidadas substituem esses arquivos;
  - os slides antigos `apresentacao_sim_sih.qmd`;
  - os PDFs oficiais de dicionário em `dicionarios\`. O `Docs_Tabs_CID10.zip` traz `Estrutura_SIM_para_CD.pdf`.
- **Ordem de execução:** ver `sergipe\LEIA-ME.md` (desde a reorganização da seção 14).

## 14. Reorganização das pastas e extensão para o Brasil (12/12/2026)

O projeto passou a ter duas partes independentes dentro de `C:\ColetaDiabetes`, com um `README.md` na raiz e um `LEIA-ME.md` em cada parte:

- **`sergipe\`:** tudo o que foi descrito nas seções 1 a 13. Os arquivos não mudaram, só a pasta padrão dos scripts R e do relatório, que agora é `C:\ColetaDiabetes\sergipe`.
- **`brasil\`:** extensão para as 27 UFs, pedida pelo professor para um relatório nacional, com scripts, dados, logs e relatório próprios. As regras de tratamento são as mesmas de Sergipe (flags, tipagem estrita, `IDADE_ANOS`, sentinela 99, CP850, chave de paciente). Por causa do volume (cerca de 13,9 milhões de óbitos e 127 milhões de internações), muda a organização:
  - **Tratamento arquivo a arquivo:** a base consolidada é um conjunto de arquivos Parquet (UF × ano no SIM; UF × mês no SIH), todos com o mesmo esquema e lidos juntos com `arrow::open_dataset()`.
  - **Agregação em disco:** a agregação por município e por UF é feita direto nos arquivos, sem carregar a base na memória.
  - **Coluna nova `UF_ARQUIVO`:** UF de residência no SIM; UF do hospital no SIH.
  - **Lista de municípios do IBGE:** passa a ser a referência (5.571), porque o CADMUN não tem os municípios criados em 2013. Os códigos de regiões administrativas do DF são somados a Brasília.
  - **SIH com hospitais de todo o país:** inclui os residentes internados fora do próprio estado. Na agregação nacional não há exclusão de não residentes.
- **Teste com Sergipe, Acre e São Paulo (2024):**
  - **Tratamento:** o nacional reproduz a base de Sergipe célula a célula (`brasil\scripts\testes\conferir_sergipe.R`).
  - **Óbitos por município:** idênticos aos da agregação de Sergipe.
  - **Internações por município:** as de residentes de Sergipe são as da parte de Sergipe mais as feitas em hospitais de outras UFs (270 em São Paulo em 2024, no teste).
  - **Desempenho:** o tratamento de São Paulo 2024 (3,2 milhões de registros) levou 88 s, com 2 processos e 3,2 GB de memória no pico.

## 15. Base nacional completa e publicação (12–13/12/2026)

- **Coleta:** 3.510 arquivos (270 do SIM e 3.240 do SIH), sem erros. São 14.484.496 óbitos e 121.564.255 internações, ocupando 6,3 GB em Parquet bruto. As estimativas anteriores (≈13,9 e ≈127 milhões) foram substituídas pelos valores reais.
- **Tratamento:** 7,3 GB em `brasil\dados\consolidado`. A conferência com Sergipe passou: a base nacional reproduz célula a célula as bases de Sergipe; os óbitos por município são idênticos; as internações de residentes de Sergipe são as da parte de Sergipe mais 14.458 feitas em hospitais de outras UFs (BA 5.829, SP 2.791, AL 2.128, PE 1.543 e outras).
- **Validação da idade no SIH:** `IDADE_ANOS` coincide com a idade calculada pelas datas em 99,35% dos 88,8 milhões de registros comparáveis da última rodada, e difere em até 1 ano em 99,53%.
- **Diabetes (2015–2024):**
  - Óbitos: 1.679.700 (11,6%) mencionam diabetes; 688.529 (41,0% destes) têm diabetes como causa básica.
  - Internações: 1.975.234 (1,6%) mencionam diabetes; o diagnóstico principal capta 67,7% delas.
- **Diagnósticos secundários desiguais entre UFs:** entre as internações com menção a diabetes, a parcela com diabetes no diagnóstico principal vai de 29,9% (SP) e 58,6% (PE) a 99,6% (PA). Para comparar UFs ou a evolução no tempo, o critério do diagnóstico principal é mais robusto.
- **Edição pública:**
  - 20 arquivos anuais, comprimidos com zstd, somando 5,9 GB.
  - Os arquivos anuais são escritos em fluxo, arquivo de origem por arquivo de origem: `write_dataset()` sobre um ano inteiro do SIH esgotou os 8 GB de RAM.
  - Também foi retirada `ESTABDESCR` (SIM): texto livre com o nome do estabelecimento, preenchido em só 638 óbitos de 2015 e redundante com `CODESTAB`.
- **Publicação no Kaggle (13/12/2026):** os dois datasets são públicos, com licença CC BY 4.0 (escolha do Arthur), frequência de atualização "Never" (recorte fechado), fontes e descrições de arquivos e colunas enviadas no metadata (a exibição das descrições no site ainda precisa ser conferida).
  - Sergipe: https://www.kaggle.com/datasets/tucoteixeira/diabetes-deaths-admissions-sergipe-2015-2024 (capa escolhida pelo Arthur no site).
  - Brasil: https://www.kaggle.com/datasets/tucoteixeira/diabetes-deaths-admissions-brazil-2015-2024
  - **Cuidado:** `kaggle datasets metadata --update` substitui todos os campos, e sem `"isPrivate"` o dataset fica público. Os geradores (`gerar_metadata.py` e `gerar_readme_kaggle_brasil.py`) já definem esse campo. Na API, o nome da licença é "Attribution 4.0 International (CC BY 4.0)"; "CC-BY-4.0" é recusado.
- **Código:** https://github.com/TucoTeixeira/simsihconsolidadodiabetes (código, documentação, relatório de Sergipe e agregados; sem microdados).

## 16. Relatório nacional e descrição das colunas no Kaggle (13/12/2026)

- **Relatório nacional:** está em `brasil\apresentacoes\resultados_diabetes_brasil.qmd` (gera `.pdf` e `.html`, 16 páginas, no mesmo padrão ABNT do relatório de Sergipe). Usa os agregados por município e UF, as malhas do IBGE (`brasil\dicionarios\malha`) e as bases consolidadas para três cálculos.
- **Principais resultados:**
  - Óbitos com menção ao diabetes: de 9,7% em 2015 a 13,7% em 2020 (máximo) e 12,2% em 2024. Com a causa básica, ficou estável entre 4,3% e 4,9%, de modo que a alta veio da menção como causa associada.
  - Por UF de residência, a proporção vai de 9,2% (CE) a 15,9% (AL). As cinco maiores são AL, SE, PE, DF e TO. Por região, a maior é a do Nordeste (12,6%) e a menor a do Sudeste (11,0%).
  - Internações com diabetes no diagnóstico principal: caíram de 1,19% em 2015 para 0,99% em 2024.
  - **Diagnósticos secundários:** a parcela de internações com diabetes no diagnóstico principal vai de 29,9% (SP) a 99,6% (PA). São Paulo responde por 79,5% das internações do país em que o diabetes aparece só como diagnóstico secundário. Por isso, as análises territoriais do SIH usam o diagnóstico principal.
  - Só 0,9% das internações com diabetes no diagnóstico principal ocorreram fora da UF de residência; a maior parcela é a de GO, com 8,1%.
  - Sergipe é a 2ª UF na proporção de óbitos com menção ao diabetes (14,9%). Nas internações, fica próximo da média nacional.
  - Correlação de Spearman entre a proporção municipal de óbitos e a de internações (municípios com ≥ 1.000 óbitos): 0,04.
- **Descrição das colunas no Kaggle:**
  - Pela API pública (`dataset-metadata.json`, tanto no `create` quanto no `metadata --update`), as descrições de arquivos e de colunas não são gravadas.
  - Foram gravadas pelo navegador do app, com a sessão do Arthur, chamando o mesmo serviço interno que o site usa ao salvar (`UpdateDatabundleMetadataExternal`).
  - Resultado: 208 colunas em Sergipe e 2.072 no Brasil, todas com descrição.
  - Os dois datasets ficaram com usabilidade 10.
