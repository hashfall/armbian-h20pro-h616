#!/usr/bin/env python3
"""Wake-on-LAN da H20 Pro: CLI e servidor HTTP minimo (so stdlib).

  wol-pc                 lista os alvos
  wol-pc acordar NOME    manda o magic packet
  wol-pc estado NOME     diz se o alvo responde na rede (ARP)
  wol-pc desligar NOME   desliga o alvo por SSH (Windows com OpenSSH Server)
  wol-pc servir          servidor HTTP (h20pro-wol.service)

Configuracao: wol.conf (mesma pasta). Linhas "chave = valor"; alvos em
"alvo NOME = MAC [IP]". Desligar: "desligar NOME = usuario@host"; a chave
SSH e o known_hosts ficam na mesma pasta (setup-desligar.sh). No Windows a
chave so pode rodar o shutdown (command= no administrators_authorized_keys).
"""
import html
import ipaddress
import json
import os
import socket
import subprocess
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, quote, urlsplit

AQUI = os.path.dirname(os.path.realpath(__file__))
CONF = os.environ.get("WOL_CONF", os.path.join(AQUI, "wol.conf"))


def ler_conf():
    c = {"porta": "8099", "broadcast": "255.255.255.255",
         "permitidos": "127.0.0.0/8 100.64.0.0/10", "alvos": {},
         "chave_desligar": os.path.join(AQUI, "desligar.key"),
         "known_hosts": os.path.join(AQUI, "known_hosts")}
    desligar = {}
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
            elif k.startswith("desligar "):
                desligar[k[9:].strip()] = v
            else:
                c[k] = v
    for nome, destino in desligar.items():
        if nome not in c["alvos"]:
            raise SystemExit(f"{CONF}: desligar {nome}: alvo desconhecido")
        if destino.startswith("-") or "@" not in destino:
            raise SystemExit(f"{CONF}: desligar {nome}: use usuario@host")
        c["alvos"][nome]["desligar"] = destino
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


def desligar(c, nome):
    """Desliga o alvo por SSH. O comando real e forcado no Windows."""
    destino = c["alvos"][nome].get("desligar")
    if not destino:
        raise ValueError(f"{nome} nao tem 'desligar' no wol.conf")
    cmd = ["ssh", "-F", "/dev/null", "-i", c["chave_desligar"],
           "-o", "IdentitiesOnly=yes", "-o", "BatchMode=yes",
           "-o", "StrictHostKeyChecking=yes",
           "-o", "UserKnownHostsFile=" + c["known_hosts"],
           "-o", "GlobalKnownHostsFile=/dev/null",
           "-o", "ConnectTimeout=5", "-T", "--", destino, "desligar"]
    try:
        r = subprocess.run(cmd, stdin=subprocess.DEVNULL, capture_output=True,
                           text=True, timeout=20)
    except subprocess.TimeoutExpired:
        raise RuntimeError(f"{nome}: SSH sem resposta (ja desligado?)")
    if r.returncode != 0:
        erro = (r.stderr or r.stdout).strip().splitlines()
        raise RuntimeError(f"{nome}: falhou ({r.returncode}): {erro[-1] if erro else '?'}")
    return f"pedido de desligar enviado para {nome} ({destino})"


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
form{{display:inline-block;margin:.5rem .5rem 0 0}}.d{{color:#a00}}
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
            n = html.escape(nome)
            desl = ""
            if a.get("desligar"):
                desl = (f'<form method="post" action="desligar/{n}" onsubmit='
                        f'"return confirm(\'Desligar {n}?\')">'
                        f'<button class="d">Desligar</button></form>')
            blocos.append(
                f'<div class="a"><b>{n}</b> <code>{a["mac"]}</code>'
                f'<br>{txt}<br><form method="post" action="acordar/{n}">'
                f'<button>Ligar</button></form>{desl}</div>')
        m = f"<p><b>{html.escape(msg)}</b></p>" if msg else ""
        return PAGINA.format(msg=m, alvos="".join(blocos) or "<p>Nenhum alvo.</p>")

    def do_GET(self):
        if not self.permitido():
            return self.responder(403, "proibido\n", "text/plain")
        c = self.server.conf
        url = urlsplit(self.path)
        if url.path == "/":
            q = parse_qs(url.query)
            enviado = q.get("enviado", [""])[0]
            desligado = q.get("desligado", [""])[0]
            erro = q.get("erro", [""])[0]
            msg = ""
            if enviado in c["alvos"]:
                msg = f"magic packet enviado para {enviado}"
            elif desligado in c["alvos"]:
                msg = f"{desligado} vai desligar em alguns segundos"
            elif erro:
                msg = "erro: " + erro[:200]
            return self.responder(200, self.pagina(msg))
        if url.path == "/api/alvos":
            return self.responder(200, json.dumps(
                {n: {**a, "acordado": estado(c, n)} for n, a in c["alvos"].items()}),
                "application/json")
        self.responder(404, "nao encontrado\n", "text/plain")

    def do_POST(self):
        if not self.permitido():
            return self.responder(403, "proibido\n", "text/plain")
        # Outro site aberto no navegador nao pode disparar POST aqui (CSRF).
        if self.headers.get("Sec-Fetch-Site", "same-origin") not in ("same-origin", "none"):
            return self.responder(403, "proibido (origem)\n", "text/plain")
        c = self.server.conf
        partes = self.path.split("?", 1)[0].strip("/").split("/")
        api = partes[0] == "api"
        if api:
            partes = partes[1:]
        if len(partes) != 2 or partes[0] not in ("acordar", "desligar"):
            return self.responder(404, "nao encontrado\n", "text/plain")
        acao, nome = partes
        if nome not in c["alvos"]:
            return self.responder(404, "alvo desconhecido\n", "text/plain")
        ok, msg = True, ""
        try:
            msg = acordar(c, nome) if acao == "acordar" else desligar(c, nome)
        except (ValueError, RuntimeError, OSError) as e:
            ok, msg = False, str(e)
        self.log_message("%s", msg)
        if api:
            return self.responder(200 if ok else 502, json.dumps({"ok": ok, "msg": msg}),
                                  "application/json")
        # POST -> redirect -> GET. Location relativa ("../") funciona
        # tanto em / quanto atras de um proxy em /desktop/.
        if not ok:
            destino = "../?erro=" + quote(msg)
        elif acao == "acordar":
            destino = "../?enviado=" + quote(nome)
        else:
            destino = "../?desligado=" + quote(nome)
        self.send_response(303)
        self.send_header("Location", destino)
        self.send_header("Content-Length", "0")
        self.end_headers()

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
    elif cmd in ("acordar", "estado", "desligar") and len(argv) == 3:
        if argv[2] not in c["alvos"]:
            raise SystemExit(f"alvo desconhecido: {argv[2]}")
        if cmd == "acordar":
            print(acordar(c, argv[2]))
        elif cmd == "desligar":
            try:
                print(desligar(c, argv[2]))
            except (ValueError, RuntimeError, OSError) as e:
                raise SystemExit(str(e))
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
