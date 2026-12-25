# One gigabyte with the browser, as a person does.
import glob, os, time
from selenium import webdriver
PLACES = ["https://ash-speed.hetzner.com/1GB.bin", "https://fsn1-speed.hetzner.com/1GB.bin", "https://proof.ovh.net/files/1Gb.dat"]
d = os.path.join(os.getcwd(), "got"); os.makedirs(d, exist_ok=True)
o = webdriver.EdgeOptions(); o.add_argument("--headless=new")
b = webdriver.Edge(options=o)
def files(): return {os.path.basename(f): os.path.getsize(f) for f in glob.glob(d + "/*")}
ok = False
try:
    b.execute_cdp_cmd("Browser.setDownloadBehavior", {"behavior": "allow", "downloadPath": d, "eventsEnabled": True})
    b.set_page_load_timeout(40)
    for place in PLACES:
        t = time.time()
        try: b.get(place)
        except Exception as e: print("page:", type(e).__name__, str(e).splitlines()[0][:120])
        while time.time() - t < 900:
            f = files()
            if not f and time.time() - t > 30: print("nothing from", place, "|", b.title, "|", b.current_url); break
            if f and not any(n.endswith((".crdownload", ".tmp")) for n in f): ok = True; break
            time.sleep(1)
        print("FILE", files(), "in", int(time.time() - t), "s from", place)
        if ok: break
finally: b.quit()
raise SystemExit(0 if ok else 1)
