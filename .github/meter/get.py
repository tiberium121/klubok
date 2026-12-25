# One gigabyte with the browser, as a person does.
import glob, os, time
from selenium import webdriver
d = os.path.join(os.getcwd(), "got"); os.makedirs(d, exist_ok=True)
o = webdriver.EdgeOptions(); o.add_argument("--headless=new")
o.add_experimental_option("prefs", {"download.default_directory": d, "download.prompt_for_download": False, "safebrowsing.enabled": False})
b = webdriver.Edge(options=o); t = time.time()
try:
    b.set_page_load_timeout(60)
    try: b.get("https://fsn1-speed.hetzner.com/1GB.bin")
    except Exception as e: print("page:", type(e).__name__)
    while time.time() - t < 1200:
        done = [f for f in glob.glob(d + "/*") if not f.endswith((".crdownload", ".tmp"))]
        if done: break
        time.sleep(1)
    print("FILE", [(os.path.basename(f), os.path.getsize(f)) for f in glob.glob(d + "/*")], "in", int(time.time() - t), "s")
finally: b.quit()
