#!/usr/bin/env python3
"""Acesso HTTPS privado e TEMPORÁRIO do celular de testes ao backend deste Mac (ADR-0012). Só desenvolvimento.

  cert  --dir D --listen IP                gera certificado de 2 dias para o IP e o JSON público de configuração do app
  serve --dir D --listen IP --client IP    abre a porta só para o celular e fecha sozinho

O backend continua em 127.0.0.1:8080 (SERVER_ADDRESS=127.0.0.1). Só /api/v1/ é repassado. Nenhum caminho, corpo ou
endereço é registrado: a saída traz apenas contagens. D fica fora do repositório.
"""
import argparse
import base64
import collections
import http.client
import http.server
import ipaddress
import json
import os
import re
import signal
import socket
import ssl
import subprocess
import sys
import threading

BACKEND = ("127.0.0.1", 8080)
PORT = 8443
MAX_BODY = 2 * 1024 * 1024
PATH = re.compile(r"/api/v1/[A-Za-z0-9/_.~-]+(\?[^\s#]*)?")
# Cabeçalhos do salto, e os de proxy: o celular não escolhe com que IP aparece no backend.
DROP = {"connection", "keep-alive", "proxy-authorization", "proxy-connection", "te", "trailer", "transfer-encoding",
        "upgrade", "host", "content-length", "forwarded", "x-real-ip", "expect"}
counts = collections.Counter()


def private_ip(text):
    ip = ipaddress.IPv4Address(text)
    if not ip.is_private or ip.is_loopback or ip.is_unspecified or ip.is_link_local:
        raise argparse.ArgumentTypeError("use um IPv4 privado da rede local")
    return str(ip)


def reachable(host, port):
    try:
        socket.create_connection((host, port), timeout=1).close()
        return True
    except OSError:
        return False


def make_certificate(directory, ip):
    os.makedirs(directory, mode=0o700, exist_ok=True)
    os.chmod(directory, 0o700)
    os.umask(0o077)

    def path(name):
        return os.path.join(directory, name)

    def openssl(*args):
        subprocess.run(["/usr/bin/openssl", *args], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)

    with open(path("ca.cnf"), "w") as f:
        f.write("[req]\ndistinguished_name=dn\nx509_extensions=ca\nprompt=no\n[dn]\nCN=TryDrive dev local\n"
                "[ca]\nbasicConstraints=critical,CA:TRUE,pathlen:0\nkeyUsage=critical,keyCertSign\n"
                f"nameConstraints=critical,permitted;IP:{ip}/255.255.255.255\nsubjectKeyIdentifier=hash\n")
    with open(path("leaf.cnf"), "w") as f:
        f.write(f"basicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature\n"
                f"extendedKeyUsage=serverAuth\nsubjectAltName=IP:{ip}\nauthorityKeyIdentifier=keyid\n")
    for name in ("ca", "leaf"):
        openssl("ecparam", "-name", "prime256v1", "-genkey", "-noout", "-out", path(f"{name}.key"))
    openssl("req", "-x509", "-new", "-sha256", "-days", "2", "-key", path("ca.key"), "-config", path("ca.cnf"),
            "-out", path("ca.pem"))
    openssl("req", "-new", "-sha256", "-key", path("leaf.key"), "-subj", "/CN=TryDrive dev API", "-config",
            path("ca.cnf"), "-out", path("leaf.csr"))
    openssl("x509", "-req", "-sha256", "-days", "2", "-in", path("leaf.csr"), "-CA", path("ca.pem"), "-CAkey",
            path("ca.key"), "-CAcreateserial", "-extfile", path("leaf.cnf"), "-out", path("leaf.pem"))
    # Sem a chave da autoridade, ninguém emite outro certificado em que o app confie.
    os.remove(path("ca.key"))
    with open(path("ca.pem")) as f:
        der = ssl.PEM_cert_to_DER_cert(f.read())
    with open(path("app.json"), "w") as f:
        json.dump({"APP_ENV": "dev", "API_BASE_URL": f"https://{ip}:{PORT}",
                   "DEV_API_CERTIFICATE": base64.b64encode(der).decode()}, f, indent=2)
    print("certificado pronto, válido por 2 dias; chave da autoridade apagada")


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    server_version = "dev"
    sys_version = ""
    timeout = 30

    def log_message(self, *args):
        pass

    def refuse(self, status):
        counts["recusadas"] += 1
        self.close_connection = True
        self.send_response(status)
        self.send_header("Content-Length", "0")
        self.send_header("Connection", "close")
        self.end_headers()

    def forward(self):
        plain = self.path.split("?", 1)[0]
        if not PATH.fullmatch(self.path) or ".." in plain or "//" in plain:
            return self.refuse(404)
        length = self.headers.get("Content-Length", "0")
        if "Transfer-Encoding" in self.headers or not length.isdigit():
            return self.refuse(411)
        if int(length) > MAX_BODY:
            return self.refuse(413)
        body = self.rfile.read(int(length)) if int(length) else None
        headers = {k: v for k, v in self.headers.items()
                   if k.lower() not in DROP and not k.lower().startswith("x-forwarded")}
        backend = http.client.HTTPConnection(*BACKEND, timeout=30)
        try:
            backend.request(self.command, self.path, body=body, headers=headers)
            answer = backend.getresponse()
            data = answer.read()
        except (OSError, http.client.HTTPException):
            counts["backend fora"] += 1
            return self.refuse(502)
        finally:
            backend.close()
        counts["atendidas"] += 1
        self.send_response(answer.status)
        for key, value in answer.getheaders():
            if key.lower() not in DROP and key.lower() not in ("date", "server"):
                self.send_header(key, value)
        if answer.status != 204:
            self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    do_GET = do_POST = do_PUT = do_PATCH = do_DELETE = forward


class Server(http.server.ThreadingHTTPServer):
    daemon_threads = True

    def __init__(self, address, client, context):
        self.client, self.context = client, context
        super().__init__(address, Handler)

    def verify_request(self, request, client_address):
        # Antes do TLS: outro aparelho não chega nem à negociação.
        if client_address[0] == self.client:
            return True
        counts["outro aparelho"] += 1
        return False

    def finish_request(self, request, client_address):
        request.settimeout(10)
        try:
            request = self.context.wrap_socket(request, server_side=True)
        except (OSError, ssl.SSLError):
            counts["TLS recusado"] += 1
            return
        try:
            super().finish_request(request, client_address)
        finally:
            request.close()

    def handle_error(self, request, client_address):
        counts["conexões interrompidas"] += 1


def serve(args):
    if not reachable(*BACKEND):
        sys.exit("backend não responde em 127.0.0.1:8080")
    if reachable(args.listen, BACKEND[1]):
        sys.exit("RECUSADO: o backend está aberto na rede. Ligue com SERVER_ADDRESS=127.0.0.1")
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.minimum_version = ssl.TLSVersion.TLSv1_2
    context.load_cert_chain(os.path.join(args.dir, "leaf.pem"), os.path.join(args.dir, "leaf.key"))
    server = Server((args.listen, PORT), args.client, context)

    def stop(*_):
        threading.Thread(target=server.shutdown, daemon=True).start()

    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)
    timer = threading.Timer(args.minutes * 60, stop)
    timer.daemon = True
    timer.start()
    print(f"aberto para um único aparelho; fecha sozinho em {args.minutes} min", flush=True)
    server.serve_forever()
    server.server_close()
    print("fechado:", dict(counts), flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    for name in ("cert", "serve"):
        command = commands.add_parser(name)
        command.add_argument("--dir", required=True)
        command.add_argument("--listen", required=True, type=private_ip)
        if name == "serve":
            command.add_argument("--client", required=True, type=private_ip)
            command.add_argument("--minutes", type=int, default=90, choices=range(1, 181), metavar="1-180")
    args = parser.parse_args()
    make_certificate(args.dir, args.listen) if args.command == "cert" else serve(args)


if __name__ == "__main__":
    main()
