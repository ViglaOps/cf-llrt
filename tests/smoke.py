"""Exercise a release binary against a loopback HTTPS API using disposable credentials."""

import json
import ssl
import subprocess
import sys
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path


class Fixture(BaseHTTPRequestHandler):
    def do_POST(self):
        body = self.rfile.read(int(self.headers["Content-Length"]))
        self.server.requests.append((self.path, self.headers["Authorization"], json.loads(body)))
        self.respond(200, {"success": True, "result": {"events": ["from fixture"]}})

    def do_GET(self):
        self.server.requests.append(self.path)
        self.respond(403, {"success": False, "errors": [{"code": 10000, "message": "fixture denied"}]})

    def respond(self, status, payload):
        body = json.dumps(payload).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


def smoke(binary, temp):
    ca_dir = temp / "ca"
    ca_dir.mkdir()
    cert = ca_dir / "cert.pem"
    key = temp / "key.pem"
    subprocess.run([
        "openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "1",
        "-subj", "/CN=localhost", "-addext", "subjectAltName=IP:127.0.0.1",
        "-addext", "basicConstraints=critical,CA:FALSE", "-keyout", key, "-out", cert,
    ], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
    subprocess.run(["openssl", "rehash", ca_dir], check=True)
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(cert, key)

    with ThreadingHTTPServer(("127.0.0.1", 0), Fixture) as api:
        api.requests = []
        api.socket = context.wrap_socket(api.socket, server_side=True)
        threading.Thread(target=api.serve_forever, daemon=True).start()
        account = "0123456789abcdef0123456789abcdef"
        env = {
            "CLOUDFLARE_API_TOKEN": "fixture-token",
            "CLOUDFLARE_ACCOUNT_ID": account,
            "CLOUDFLARE_API_BASE_URL": f"https://127.0.0.1:{api.server_port}/client/v4",
            "SSL_CERT_FILE": str(cert),
        }

        def cf(*args, error=None):
            result = subprocess.run([binary, *args], env=env, cwd=temp, timeout=20,
                                    capture_output=True, text=True)
            if error is None:
                assert result.returncode == 0, result
            else:
                assert result.returncode != 0 and error in result.stderr, result
                assert not result.stdout, result
            return result.stdout

        try:
            assert cf("--version").strip()
            assert "--body" in cf("o11y", "telemetry", "query", "--help")
            assert "cf auth login\thand-written workflow" in cf("--list-excluded")
            preview = json.loads(cf("dns", "records", "get", "0012", "--zone", account, "--dry-run"))
            assert preview["url"].endswith(f"/zones/{account}/dns_records/0012"), preview
            cf("dns", "records", "delete", "0012", "--zone", account, "--quiet", error="--force")
            assert not api.requests

            query = {"queryId": "fixture", "view": "events", "timeframe": {"from": 0, "to": 1000}}
            (temp / "query.json").write_text(json.dumps(query))
            result = json.loads(cf("o11y", "telemetry", "query", "--body", "@query.json"))
            assert result == {"events": ["from fixture"]}, result
            assert api.requests == [
                (f"/client/v4/accounts/{account}/workers/observability/telemetry/query",
                 "Bearer fixture-token", query)
            ], api.requests
            del env["SSL_CERT_FILE"]
            env["SSL_CERT_DIR"] = str(ca_dir)
            cf("zones", "list", "--name", "example.test", error="fixture denied")
            assert api.requests[1:] == ["/client/v4/zones?name=example.test"], api.requests

            del env["SSL_CERT_DIR"]
            cf("zones", "list", "--name", "example.test", error="")
            assert len(api.requests) == 2, "Untrusted TLS connection reached the HTTP handler"
        finally:
            api.shutdown()


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as directory:
        smoke(Path(sys.argv[1]).resolve(strict=True), Path(directory))
    print("Passed CLI, dry-run, confirmation, HTTPS request and API error checks")
