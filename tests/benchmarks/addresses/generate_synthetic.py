#!/usr/bin/env python3
"""Gera o dataset sintético rotulado de endereços (US-403).

Dados 100% fictícios: combinações aleatórias de nomes de logradouro comuns, bairros, cidades e CEPs dentro da
faixa da UF. Nenhuma pessoa, nenhum endereço real de cliente. Determinístico (seed fixa).

Uso: python3 tests/benchmarks/addresses/generate_synthetic.py > services/backend/src/test/resources/addresses/synthetic-100.tsv

Colunas: line, street, number, complement, district, city, state, cep, parcel_id, issues (separadas por vírgula).
Campos vazios = ausentes na verdade rotulada. Rua sempre com o tipo por extenso (o teste normaliza abreviações).
"""
import random

random.seed(20261212)

CITIES = [  # cidade, UF, prefixo de CEP (5 dígitos) dentro da faixa da UF
    ("Campinas", "SP", "13010"), ("São Paulo", "SP", "01310"), ("Rio de Janeiro", "RJ", "20040"),
    ("Belo Horizonte", "MG", "30130"), ("Curitiba", "PR", "80010"), ("Porto Alegre", "RS", "90010"),
    ("Salvador", "BA", "40010"), ("Recife", "PE", "50010"), ("Fortaleza", "CE", "60010"),
    ("Goiânia", "GO", "74000"), ("Brasília", "DF", "70040"), ("Florianópolis", "SC", "88010"),
    ("Manaus", "AM", "69005"), ("Belém", "PA", "66010"), ("Vitória", "ES", "29010"),
]
STREETS = [
    ("Rua", "das Palmeiras"), ("Rua", "Sete de Setembro"), ("Avenida", "Brasil"), ("Rua", "São Bento"),
    ("Alameda", "dos Ipês"), ("Travessa", "do Comércio"), ("Rua", "Quinze de Novembro"), ("Estrada", "Velha"),
    ("Rua", "José Bonifácio"), ("Avenida", "Getúlio Vargas"), ("Rua", "Barão de Itapura"), ("Rua", "das Acácias"),
    ("Avenida", "das Nações"), ("Rua", "Tiradentes"), ("Rua", "Dom Pedro II"), ("Rua", "Santa Luzia"),
]
DIGIT_STREETS = [("Rua", "7 de Abril"), ("Rua", "25 de Março"), ("Avenida", "9 de Julho"), ("Rua", "13 de Maio")]
DISTRICTS = ["Centro", "Jardim América", "Vila Nova", "Boa Vista", "Santa Cecília", "Bela Vista", "Cambuí",
             "Liberdade", "Parque das Flores", "Jardim Paulista"]
COMPLEMENTS = [None, None, None, "Apto 45", "Apto 12", "Bloco B Apto 34", "Casa 2", "Sala 1203", "Fundos", "Loja 3"]
ABBR = {"Rua": ["R.", "R", "Rua"], "Avenida": ["Av.", "Av", "Avenida"], "Alameda": ["Al.", "Alameda"],
        "Travessa": ["Tv.", "Travessa"], "Estrada": ["Estr.", "Estrada"]}

used = set()
rows = []


def pick(streets=STREETS):
    while True:
        t, n = random.choice(streets)
        number = str(random.randint(1, 2999))
        city, uf, pre = random.choice(CITIES)
        if (t, n, number, city) not in used:
            used.add((t, n, number, city))
            return dict(type=t, name=n, street=f"{t} {n}", number=number, city=city, state=uf,
                        cep=f"{pre}{random.randint(0, 999):03d}", district=random.choice(DISTRICTS),
                        complement=random.choice(COMPLEMENTS), parcel="")


def st(a, abbreviate=True):
    return f"{random.choice(ABBR[a['type']]) if abbreviate else a['type']} {a['name']}"


def cep_fmt(c, style):
    return {0: f"{c[:5]}-{c[5:]}", 1: c, 2: f"{c[:2]}.{c[2:5]}-{c[5:]}"}[style]


def add(line, a, issues=(), **override):
    a = {**a, **override}
    rows.append([line, a["street"], a["number"], a["complement"] or "", a["district"] or "", a["city"] or "",
                 a["state"] or "", a["cep"] or "", a["parcel"] or "", ",".join(issues)])


def comp(a, sep=" - "):
    return f"{sep}{a['complement']}" if a["complement"] else ""


def tracking():
    return random.choice([f"BR{random.randint(10**8, 10**9 - 1)}BR", str(random.randint(10**9, 10**10 - 1)),
                          f"MLB{random.randint(10**7, 10**8 - 1)}"])


# 26 limpos, com vírgulas
for i in range(26):
    a = pick()
    style = i % 3
    if style == 0:
        line = f"{st(a)}, {a['number']}{comp(a)} - {a['district']}, {a['city']} - {a['state']}, {cep_fmt(a['cep'], 0)}"
    elif style == 1:
        line = f"{st(a)}, nº {a['number']}{comp(a, ', ')}, {a['district']}, {a['city']}/{a['state']}, CEP {cep_fmt(a['cep'], 0)}"
    else:
        line = f"{a['street']}, {a['number']}, {a['district']}, {a['city']} - {a['state']} {cep_fmt(a['cep'], 1)}"
        a["complement"] = None
    add(line, a)

# 12 sem vírgulas / caixa baixa / espaços extras
for i in range(12):
    a = pick()
    a["complement"] = None if i % 2 else a["complement"]
    line = f"{st(a)} {a['number']}{(' ' + a['complement']) if a['complement'] else ''} {a['district']} {a['city']}/{a['state']} {cep_fmt(a['cep'], 0)}"
    if i % 3 == 0:
        line = "  " + line.lower().replace(" ", "  ", 2) + "  "
    add(line, a)

# 8 rotulados (formato de planilha/app de plataforma)
for i in range(8):
    a = pick()
    a["parcel"] = tracking() if i % 2 == 0 else ""
    parts = [f"Endereço: {st(a)}, {a['number']}"]
    if a["complement"]:
        parts.append(f"Complemento: {a['complement']}")
    parts += [f"Bairro: {a['district']}", f"Cidade: {a['city']}/{a['state']}", f"CEP: {cep_fmt(a['cep'], 0)}"]
    if a["parcel"]:
        parts.append(f"Pedido: {a['parcel']}")
    add(" | ".join(parts), a)

# 14 com id de encomenda no início
for i in range(14):
    a = pick()
    a["parcel"] = tracking()
    if i % 2 == 0:
        line = f"#{a['parcel']} {st(a)}, {a['number']}{comp(a, ', ')}, {a['district']}, {a['city']}/{a['state']} {cep_fmt(a['cep'], 0)}"
    else:
        line = f"Pedido {a['parcel']} - {st(a)} {a['number']}{comp(a)} - {a['district']} - {a['city']} {a['state']} - CEP: {cep_fmt(a['cep'], 2)}"
    add(line, a)

# 4 sem número (S/N)
for i in range(4):
    a = pick()
    a["number"], a["complement"] = "S/N", None
    add(f"{st(a)}, {random.choice(['S/N', 's/n', 'sn', 'S/N'])}, {a['district']}, {a['city']} - {a['state']}, {cep_fmt(a['cep'], 0)}",
        a, ["NO_NUMBER"])

# 6 número ausente
for i in range(6):
    a = pick()
    a["number"], a["complement"] = "", None
    add(f"{st(a)}, {a['district']}, {a['city']} - {a['state']}, {cep_fmt(a['cep'], 0)}", a, ["MISSING_NUMBER"])

# 4 sem cidade e sem CEP
for i in range(4):
    a = pick()
    a.update(city="", state="", cep="", complement=None)
    add(f"{st(a)}, {a['number']} - {a['district']}", a, ["MISSING_LOCALITY"])

# 4 com cidade, sem CEP
for i in range(4):
    a = pick()
    a.update(cep="", complement=None)
    add(f"{st(a)}, {a['number']}, {a['district']}, {a['city']} - {a['state']}", a, ["MISSING_CEP"])

# 5 CEP de outra UF
for i in range(5):
    a = pick()
    a["complement"] = None
    others = [c for c in CITIES if c[1] != a["state"] and c[1] not in ("RR",)]
    wrong = random.choice(others)[2] + f"{random.randint(0, 999):03d}"
    a["cep"] = wrong
    add(f"{st(a)}, {a['number']}, {a['district']}, {a['city']} - {a['state']}, {cep_fmt(wrong, 0)}", a, ["CEP_STATE_MISMATCH"])

# 4 CEP malformado (rotulado sem CEP: o valor não é aproveitável)
for bad in ["0131-000", "130100", "1301-0000", "CEP 2004"]:
    a = pick()
    a["complement"] = None
    label = bad if bad.startswith("CEP") else f"CEP {bad}"
    add(f"{st(a)}, {a['number']}, {a['district']}, {a['city']} - {a['state']}, {label}", a, ["INVALID_CEP"], cep="")

# 2 pares de encomenda repetida (mesmo id duas vezes)
for i in range(2):
    a = pick()
    a["parcel"], a["complement"] = tracking(), None
    line = f"#{a['parcel']} {st(a)}, {a['number']}, {a['district']}, {a['city']}/{a['state']} {cep_fmt(a['cep'], 0)}"
    add(line, a, ["DUPLICATE_PARCEL"])
    add(line, a, ["DUPLICATE_PARCEL"])

# 1 par de endereço repetido sem id de encomenda
a = pick()
a["complement"] = None
line = f"{st(a)}, {a['number']}, {a['district']}, {a['city']} - {a['state']}, {cep_fmt(a['cep'], 0)}"
add(line, a, ["POSSIBLE_DUPLICATE"])
add(line, a, ["POSSIBLE_DUPLICATE"])

# 3 encomendas no mesmo prédio, apartamentos diferentes (viram 1 parada; não é problema)
a = pick()
for apt in ["Apto 11", "Apto 52", "Apto 103"]:
    b = {**a, "complement": apt, "parcel": tracking()}
    add(f"#{b['parcel']} {st(b)}, {b['number']} - {apt} - {b['district']}, {b['city']} - {b['state']}, {cep_fmt(b['cep'], 0)}", b)

# 4 logradouros com números no nome
for i in range(4):
    a = pick(DIGIT_STREETS)
    a["complement"] = None
    add(f"{st(a)}, {a['number']} - {a['district']}, {a['city']} - {a['state']}, {cep_fmt(a['cep'], 0)}", a)

assert len(rows) == 100, len(rows)
print("line\tstreet\tnumber\tcomplement\tdistrict\tcity\tstate\tcep\tparcel_id\tissues")
for r in rows:
    assert not any("\t" in c for c in r)
    print("\t".join(r))
