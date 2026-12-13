# SIM e SIH/SUS consolidados para o estudo de diabetes mellitus — Sergipe e Brasil, 2015–2024

Coleta, tratamento e consolidação dos microdados do **Sistema de Informações sobre Mortalidade (SIM)** e do **Sistema de Informações Hospitalares do SUS (SIH/SUS)**, publicados pelo DATASUS, com sinalização de diabetes mellitus (CID-10 E10–E14). Código em Python (coleta) e R (tratamento, agregação e relatórios em Quarto).

*English summary: pipeline to collect, clean and consolidate Brazil's DATASUS mortality (SIM) and hospital admission (SIH/SUS) microdata for 2015–2024, flagging diabetes mellitus (ICD-10 E10–E14), for the state of Sergipe and for the whole country. The consolidated microdata are on Kaggle (links below); this repository holds the code, documentation, municipal aggregates and reports.*

## Partes do projeto

| Pasta | Conteúdo |
|---|---|
| [`sergipe/`](sergipe/LEIA-ME.md) | Consolidação de Sergipe: 142.586 óbitos de residentes e 1.000.143 internações em hospitais do estado. Agregação por município, análise exploratória, relatório (ABNT) e pacote do Kaggle. |
| [`brasil/`](brasil/LEIA-ME.md) | Extensão para as 27 UFs, com as mesmas regras de tratamento e organização própria por causa do volume (14.484.496 óbitos e 121.564.255 internações). |

Cada parte tem o próprio `LEIA-ME.md`, com estrutura, requisitos e ordem de execução. O teste [`brasil/scripts/testes/conferir_sergipe.R`](brasil/scripts/testes/conferir_sergipe.R) confirma que o tratamento nacional reproduz, célula a célula, a base de Sergipe.

## Dados

Os microdados consolidados não ficam neste repositório, por causa do tamanho. Estão no Kaggle:

- Sergipe: https://www.kaggle.com/datasets/tucoteixeira/diabetes-deaths-admissions-sergipe-2015-2024
- Brasil: https://www.kaggle.com/datasets/tucoteixeira/diabetes-deaths-admissions-brazil-2015-2024

Aqui ficam as tabelas agregadas por município e ano (`sergipe/SIM`, `sergipe/SIH` e `brasil/dados/agregados`) e os logs de coleta, com a origem e o md5 de cada arquivo baixado.

Para refazer tudo do zero, rode os scripts na ordem descrita no `LEIA-ME.md` de cada parte. A coleta usa o FTP do DATASUS ou, se ele não responder, o espelho público em HTTPS mantido por Raphael Saldanha (Fiocruz).

## Fonte

BRASIL. Ministério da Saúde. DATASUS. Sistema de Informações sobre Mortalidade e Sistema de Informações Hospitalares do SUS. Dados públicos, sem identificação de pacientes. As versões públicas no Kaggle omitem ainda o registro profissional do médico (CRM), o CPF do gestor, o número da gestante no pré-natal e os campos de texto livre.

Os dados compilados no Kaggle estão sob a licença [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/): podem ser usados e adaptados para qualquer fim, com crédito ao autor e à fonte original.

## Uso de ferramentas de inteligência artificial

Ferramentas de IA (Claude, da Anthropic) foram usadas como apoio na escrita do código e na revisão do texto. As decisões metodológicas, a conferência dos resultados e a responsabilidade pelo conteúdo são do autor.
