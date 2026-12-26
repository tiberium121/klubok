# A key whose date moves when someone "pays", on this machine only. Writes down every reading of the key.
import http.server, sys, time, threading, urllib.parse
body = open("key.json", "rb").read()
end = [int(time.time()) + 3 * 86400 + 3600]
def pay(lag):
    time.sleep(lag); end[0] += 30 * 86400; print(f"{time.time():.1f} DATE MOVED", flush=True)
class Shop(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        u = urllib.parse.urlparse(self.path)
        if u.path == "/paid":
            threading.Thread(target=pay, args=(float(u.query or 0),)).start(); out = b"ok"
        elif u.path.startswith("/key"):
            out = body
        else:
            out = b"<title>shop</title><h1>shop</h1>"
        print(f"{time.time():.1f} {u.path} end={end[0]}", flush=True)
        self.send_response(200)
        if u.path.startswith("/key"):
            self.send_header("subscription-userinfo", f"upload=0; download=1000000000; total=107374182400; expire={end[0]}")
            self.send_header("profile-web-page-url", "http://127.0.0.1:8088/cabinet")
        self.send_header("Content-Length", str(len(out))); self.end_headers(); self.wfile.write(out)
    def log_message(self, *a): pass
http.server.ThreadingHTTPServer(("127.0.0.1", 8088), Shop).serve_forever()
