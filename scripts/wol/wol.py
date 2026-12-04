#!/usr/bin/env python3
"""Wake-on-LAN da H20 Pro: CLI e servidor HTTP minimo (so stdlib).

  wol-pc                 lista os alvos
  wol-pc acordar NOME    manda o magic packet
  wol-pc estado NOME     diz se o alvo responde na rede (ARP)
  wol-pc servir          servidor HTTP (h20pro-wol.service)

Configuracao: wol.conf (mesma pasta). Linhas "chave = valor"; alvos em
"alvo NOME = MAC [IP]".
"""
import html
import ipaddress
import json
import os
import socket
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, quote, urlsplit

AQUI = os.path.dirname(os.path.realpath(__file__))
CONF = os.environ.get("WOL_CONF", os.path.join(AQUI, "wol.conf"))


def ler_conf():
    c = {"porta": "8099", "broadcast": "255.255.255.255",
         "permitidos": "127.0.0.0/8 100.64.0.0/10", "alvos": {}}
    with open(CONF, encoding="utf-8") as f:
        for n, linha in enumerate(f, 1):
            linha = linha.split("#", 1)[0].strip()
            if not linha:
                continue
            if "=" not in linha:
                raise SystemExit(f"{CONF}:{n}: linha sem '='")
            k, v = (x.strip() for x in linha.split("=", 1))
            if k.startswith("alvo "):
                nome = k[5:].strip()
                partes = v.split()
                c["alvos"][nome] = {"mac": mac_bytes(partes[0]).hex(":"),
                                    "ip": partes[1] if len(partes) > 1 else None}
            else:
                c[k] = v
    c["redes"] = [ipaddress.ip_network(r, strict=False) for r in c["permitidos"].split()]
    return c


def mac_bytes(mac):
    h = mac.replace(":", "").replace("-", "").lower()
    if len(h) != 12 or any(ch not in "0123456789abcdef" for ch in h):
        raise SystemExit(f"MAC invalido: {mac}")
    return bytes.fromhex(h)


def acordar(c, nome):
    alvo = c["alvos"][nome]
    pacote = b"\xff" * 6 + mac_bytes(alvo["mac"]) * 16
    destinos = c["broadcast"].split()
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        s.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
        for _ in range(3):
            for d in destinos:
                for porta in (9, 7):
                    s.sendto(pacote, (d, porta))
            time.sleep(0.1)
    return f"magic packet enviado para {nome} ({alvo['mac']}) via {', '.join(destinos)}"


def estado(c, nome):
    """True/False se o IP aparece completo na tabela ARP; None sem IP."""
    ip = c["alvos"][nome]["ip"]
    if not ip:
        return None
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        try:
            s.sendto(b"", (ip, 9))  # forca uma consulta ARP
        except OSError:
            pass
    for _ in range(10):
        time.sleep(0.1)
        with open("/proc/net/arp") as f:
            for linha in f.readlines()[1:]:
                campos = linha.split()
                if campos[0] == ip and int(campos[2], 16) & 0x2:
                    return True
    return False


PAGINA = """<!DOCTYPE html><html lang="pt-BR"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Wake-on-LAN H20 Pro</title><style>
body{{font-family:system-ui,sans-serif;max-width:32rem;margin:2rem auto;padding:0 1rem}}
.a{{border:1px solid #ccc;border-radius:8px;padding:1rem;margin:1rem 0}}
button{{font-size:1.1rem;padding:.5rem 1.2rem}}code{{font-size:.9rem}}
</style></head><body><h1>Wake-on-LAN</h1>{msg}{alvos}</body></html>"""


class Handler(BaseHTTPRequestHandler):
    server_version = "h20pro-wol"

    def permitido(self):
        ip = ipaddress.ip_address(self.client_address[0])
        if ip.version == 6 and ip.ipv4_mapped:
            ip = ip.ipv4_mapped
        return any(ip in r for r in self.server.conf["redes"])

    def responder(self, codigo, corpo, tipo="text/html; charset=utf-8"):
        dados = corpo.encode()
        self.send_response(codigo)
        self.send_header("Content-Type", tipo)
        self.send_header("Content-Length", str(len(dados)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(dados)

    def pagina(self, msg=""):
        c = self.server.conf
        blocos = []
        for nome, a in c["alvos"].items():
            st = estado(c, nome)
            txt = {True: "responde na rede", False: "nao responde (desligado?)",
                   None: "sem IP para checar"}[st]
            blocos.append(
                f'<div class="a"><b>{html.escape(nome)}</b> <code>{a["mac"]}</code>'
                f'<br>{txt}<form method="post" action="acordar/{html.escape(nome)}">'
                f'<button>Ligar</button></form></div>')
        m = f"<p><b>{html.escape(msg)}</b></p>" if msg else ""
        return PAGINA.format(msg=m, alvos="".join(blocos) or "<p>Nenhum alvo.</p>")

    def do_GET(self):
        if not self.permitido():
            return self.responder(403, "proibido\n", "text/plain")
        c = self.server.conf
        url = urlsplit(self.path)
        if url.path == "/":
            enviado = parse_qs(url.query).get("enviado", [""])[0]
            msg = f"magic packet enviado para {enviado}" if enviado in c["alvos"] else ""
            return self.responder(200, self.pagina(msg))
        if url.path == "/api/alvos":
            return self.responder(200, json.dumps(
                {n: {**a, "acordado": estado(c, n)} for n, a in c["alvos"].items()}),
                "application/json")
        self.responder(404, "nao encontrado\n", "text/plain")

    def do_POST(self):
        if not self.permitido():
            return self.responder(403, "proibido\n", "text/plain")
        c = self.server.conf
        partes = self.path.strip("/").split("/")
        if (len(partes) == 2 and partes[0] == "acordar") or \
                (len(partes) == 3 and partes[:2] == ["api", "acordar"]):
            nome = partes[-1]
            if nome not in c["alvos"]:
                return self.responder(404, "alvo desconhecido\n", "text/plain")
            msg = acordar(c, nome)
            self.log_message("%s", msg)
            if partes[0] == "api":
                return self.responder(200, json.dumps({"ok": True, "msg": msg}),
                                      "application/json")
            # POST -> redirect -> GET. Location relativa ("../") funciona
            # tanto em / quanto atras de um proxy em /wol/.
            self.send_response(303)
            self.send_header("Location", "../?enviado=" + quote(nome))
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        self.responder(404, "nao encontrado\n", "text/plain")

    def log_message(self, fmt, *args):
        sys.stderr.write("%s %s\n" % (self.client_address[0], fmt % args))


class Servidor(ThreadingHTTPServer):
    address_family = socket.AF_INET6

    def server_bind(self):
        self.socket.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 0)
        super().server_bind()


def main(argv):
    c = ler_conf()
    cmd = argv[1] if len(argv) > 1 else "listar"
    if cmd == "listar":
        for nome, a in c["alvos"].items():
            print(f"{nome}\t{a['mac']}\t{a['ip'] or '-'}")
    elif cmd in ("acordar", "estado") and len(argv) == 3:
        if argv[2] not in c["alvos"]:
            raise SystemExit(f"alvo desconhecido: {argv[2]}")
        if cmd == "acordar":
            print(acordar(c, argv[2]))
        else:
            st = estado(c, argv[2])
            print({True: "responde", False: "nao responde", None: "sem IP"}[st])
            return 0 if st else 1
    elif cmd == "servir":
        srv = Servidor(("::", int(c["porta"])), Handler)
        srv.conf = c
        print(f"h20pro-wol ouvindo na porta {c['porta']}; alvos: {', '.join(c['alvos'])}",
              file=sys.stderr, flush=True)
        srv.serve_forever()
    else:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
