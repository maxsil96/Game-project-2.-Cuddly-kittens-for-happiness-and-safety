"""Real Chromium smoke test. Uses a disposable draft, never the tracked file."""
import json
from pathlib import Path
import tempfile
import threading
import server
from playwright.sync_api import sync_playwright, expect

def main():
    with tempfile.TemporaryDirectory() as temp:
        server.DATA = Path(temp) / "network.json"
        server.DATA.write_text(json.dumps({
            "schema_version": 1, "coverage_width": 960,
            "nodes": [{"id":"MERIDIAN","kind":"MERIDIAN","name":"Meridian Station","x":864,"y":318,"hf":True,"vhf":True,"sat_dishes":2,"forwarding":False,"initially_known":True,"online":True,"notes":""}],
            "edges": [], "posts": []
        }), encoding="utf-8")
        with server.ThreadingHTTPServer(("127.0.0.1", 0), server.Handler) as http:
            http.draft_lock = threading.Lock()
            thread = threading.Thread(target=http.serve_forever, daemon=True)
            thread.start()
            try:
                url = f"http://127.0.0.1:{http.server_port}/"
                with sync_playwright() as p:
                    browser = p.chromium.launch()
                    page = browser.new_page(viewport={"width":1440,"height":900})
                    failures = []
                    page.on("pageerror", lambda error: failures.append(str(error)))
                    page.goto((server.HERE/"editor.html").as_uri())
                    expect(page.locator("#startup")).to_contain_text("opened directly from disk")
                    assert page.locator("main").evaluate("(el) => el.inert")
                    page.goto(url)
                    expect(page.locator("#startup")).to_be_hidden(timeout=15000)
                    expect(page.locator("#status")).to_contain_text("Draft loaded")
                    expect(page.locator("#map image[href='/terrain.svg']")).to_have_count(1)
                    expect(page.locator("#map [data-id='MERIDIAN']")).to_have_count(1)
                    page.locator("#fit").click()
                    page.locator("#kind").select_option("RLY")
                    page.locator("#add").click()
                    page.locator("#map").click(position={"x":260,"y":100})
                    expect(page.locator("#map [data-id='RLY-01']")).to_have_count(1)
                    page.locator("#connect").click()
                    page.locator("#map [data-id='MERIDIAN']").click()
                    page.locator("#map [data-id='RLY-01']").click()
                    expect(page.locator("#map [data-id='T-01']")).to_have_count(1)
                    page.locator("#validate").click()
                    expect(page.locator("#status")).to_contain_text("Validation passed")
                    page.locator("#save").click()
                    expect(page.locator("#status")).to_contain_text("Saved tools/network_authoring/network.json")
                    assert len(json.loads(server.DATA.read_text())["edges"]) == 1
                    page.reload()
                    expect(page.locator("#startup")).to_be_hidden()
                    expect(page.locator("#map [data-id='RLY-01']")).to_have_count(1)
                    expect(page.locator("#map [data-id='T-01']")).to_have_count(1)
                    assert not failures, failures
                    browser.close()
            finally:
                http.shutdown()
                thread.join()
    print("Network editor browser smoke passed")

if __name__ == "__main__":
    main()
