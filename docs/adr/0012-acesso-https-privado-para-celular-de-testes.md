# ADR-0012 — Acesso HTTPS privado e temporário do celular de testes ao backend local

- **Status:** **Aceita** — opção C proposta pelo CTO e autorizada pelo PO em 2026-12-26. Só desenvolvimento.
- **Data:** 2026-12-26
- **Origem:** US-1206, 014-B.2 (validação física no iPhone do PO)
- **Evidência:** `dev_certificate_test.dart`, `app_config_test.dart`, `docs/handoff/SESSION_2026-12-28_VALIDACAO_IPHONE.md`

## Contexto

O iPhone não alcança o `localhost` do Mac, e o app só aceita HTTP em host local. Não havia endpoint HTTPS privado, proxy ou
autoridade certificadora instalados. A API não pode ser publicada, e as regras de transporte do iOS não podem ser relaxadas.

## Decisão

1. O backend continua em `127.0.0.1:8080`. `scripts/dev-https-proxy.py` abre `IP privado do Mac:8443` durante o teste.
2. **Só um IP entra**, o do celular; os demais são desligados antes do TLS. Só `/api/v1/` passa. Sem log de caminho, corpo ou
   endereço. O proxy não abre se o backend estiver exposto na rede e fecha sozinho (90 min por padrão, 180 no máximo).
3. Certificado de 2 dias com o IP no SAN, emitido por uma autoridade criada na hora e **limitada a esse IP**; a chave dela é
   apagada em seguida. Nada é instalado na confiança do iPhone ou do Mac.
4. O app recebe o certificado público por `DEV_API_CERTIFICATE`. Só os dois clientes da API (principal e renovação de sessão)
   o usam, e passam a confiar **apenas** nele. Nome, cadeia e validade são conferidos. Fora de `dev`, de build de depuração ou
   de um IP privado, o app não abre com essa configuração.
5. O texto de acesso à rede local entra no Info.plist só na configuração Debug. A equipe Apple fica em
   `ios/Flutter/Local.xcconfig`, ignorado pelo Git.

## Consequências

- Risco residual: outro aparelho da mesma rede que assuma o IP do celular passa pelo filtro. Ainda assim precisa de sessão
  válida, e os dados são sintéticos. Usar só em rede doméstica de confiança, pelo tempo do teste.
- Se o IP do Mac mudar ou passarem 2 dias, é preciso gerar outro certificado e reinstalar o app.
- A documentação do Dart pede DER no iOS; o Flutter 3.50.3 recusa DER e aceita PEM (medido no simulador).

## Alternativas descartadas

Túnel público, HTTP na rede com exceção de ATS, autoridade instalada no iPhone e `badCertificateCallback` permissivo.
