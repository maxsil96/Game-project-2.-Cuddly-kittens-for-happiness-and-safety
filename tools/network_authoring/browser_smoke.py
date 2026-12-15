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
            "schema_version": 2, "coverage_width": 960,
            "nodes": [{"id":"MERIDIAN","kind":"MERIDIAN","name":"Meridian Station","x":1344,"y":318,"hf":True,"vhf":True,"sat_dishes":2,"forwarding":False,"initially_known":True,"online":True,"notes":""}],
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
                    station = page.locator("#map [data-id='MERIDIAN']")
                    expect(station.locator("image")).to_have_count(2)
                    expect(station.locator("image").nth(0)).to_have_attribute("href", "/icons/meridian_backing.svg")
                    expect(station.locator("image").nth(1)).to_have_attribute("href", "/icons/meridian.svg")
                    expect(station.locator("image").nth(1)).to_have_attribute("width", "44")
                    expect(page.locator("#map")).to_have_attribute("viewBox", "0 127.5 3840 435.5")
                    expect(page.locator('#map image[href="/terrain.svg"]')).to_have_attribute("x", "0")
                    expect(station).to_have_attribute("transform", "translate(1344 318)")
                    # Native scroll panning moves only the viewport, not
                    # the draft, selection, terrain or retained glyphs.
                    page.evaluate("""() => {
                        const z=document.getElementById('zoom');
                        z.value='2';z.dispatchEvent(new Event('input'));
                        const s=document.getElementById('scroll');
                        s.scrollLeft=1500;s.scrollTop=80;
                        window.panRefs={terrain:document.querySelector('#map image[href="/terrain.svg"]'),
                            station:document.querySelector('#map [data-id="MERIDIAN"]'),
                            x:s.scrollLeft,y:s.scrollTop};
                    }""")
                    viewport = page.locator("#scroll").bounding_box()
                    px, py = viewport["x"]+100, viewport["y"]+150
                    page.mouse.move(px,py)
                    page.mouse.down()
                    page.mouse.move(px-90,py-40,steps=6)
                    page.mouse.up()
                    # Six intermediate moves deliberately produce fractional
                    # vertical pointer coordinates. Native scroll rounding
                    # must not accumulate error across the gesture.
                    movement = page.evaluate("""() => {
                        const s=document.getElementById('scroll'), r=window.panRefs;
                        return {dx:s.scrollLeft-r.x,dy:s.scrollTop-r.y,
                            terrainRetained:r.terrain===document.querySelector('#map image[href="/terrain.svg"]'),
                            stationRetained:r.station===document.querySelector('#map [data-id="MERIDIAN"]')};
                    }""")
                    assert movement == dict(dx=90,dy=40,terrainRetained=True,stationRetained=True), movement
                    expect(page.locator("#dirty")).to_have_text("Saved")
                    expect(page.locator("#undo")).to_be_disabled()
                    # Middle-drag while placement is armed cannot create an
                    # installation or cancel the tool.
                    page.locator("#kind").select_option("RLY")
                    page.locator("#add").click()
                    page.mouse.move(px,py)
                    page.mouse.down(button="middle")
                    page.mouse.move(px+50,py+20,steps=5)
                    page.mouse.up(button="middle")
                    assert page.evaluate("document.getElementById('scroll').scrollLeft === window.panRefs.x+40")
                    expect(page.locator("#map [data-group='nodes']")).to_have_count(1)
                    expect(page.locator("#add")).to_have_class("active")
                    expect(page.locator("#dirty")).to_have_text("Saved")
                    page.locator("#cancel").click()
                    # Reverse immediately after a native scroll limit.
                    page.evaluate("document.getElementById('scroll').scrollLeft=10")
                    page.mouse.move(px,py)
                    page.mouse.down()
                    page.mouse.move(px+100,py)
                    assert page.evaluate("document.getElementById('scroll').scrollLeft===0")
                    page.mouse.move(px+70,py)
                    page.mouse.up()
                    assert page.evaluate("document.getElementById('scroll').scrollLeft===30")
                    page.locator("#fit").click()
                    page.locator("#kind").select_option("RLY")
                    page.locator("#add").click()
                    # Place directly in the new western and lower terrain.
                    page.locator("#map").click(position={"x":60,"y":115})
                    expect(page.locator("#map [data-id='RLY-01']")).to_have_count(1)
                    relay = page.locator("#map [data-id='RLY-01']")
                    expect(relay.locator("image")).to_have_count(2)
                    expect(relay.locator("image").nth(1)).to_have_attribute("href", "/icons/relay.svg")
                    expect(relay.locator("image").nth(1)).to_have_attribute("width", "32")
                    page.locator("#connect").click()
                    page.locator("#map [data-id='MERIDIAN']").click()
                    page.locator("#map [data-id='RLY-01']").click()
                    expect(page.locator("#map [data-id='T-01']")).to_have_count(1)
                    # Retain exact terrain, glyph and connection objects during motion.
                    page.evaluate("""() => {
                        window.dragRefs = {
                            terrain: document.querySelector('#map image[href="/terrain.svg"]'),
                            glyph: document.querySelector('#map [data-id="RLY-01"]'),
                            edge: document.querySelector('#map [data-id="T-01"]')
                        };
                        window.dragRefs.original = window.dragRefs.glyph.getAttribute("transform");
                        window.dragRefs.line = window.dragRefs.edge.querySelector("line").getAttribute("x2");
                    }""")
                    box = page.locator("#map [data-id='RLY-01']").bounding_box()
                    x, y = box["x"] + box["width"]/2, box["y"] + box["height"]/2
                    page.mouse.move(x, y)
                    page.mouse.down()
                    # Selection redraw occurs once at drag start; capture the retained objects after it.
                    page.evaluate("""() => {
                        window.dragRefs.glyph = document.querySelector('#map [data-id="RLY-01"]');
                        window.dragRefs.edge = document.querySelector('#map [data-id="T-01"]');
                    }""")
                    page.mouse.move(x+55,y-15,steps=8)
                    page.wait_for_function("""() => window.dragRefs.glyph.getAttribute("transform") !== window.dragRefs.original""")
                    assert page.evaluate("""() => window.dragRefs.terrain === document.querySelector('#map image[href="/terrain.svg"]')
                        && window.dragRefs.glyph === document.querySelector('#map [data-id="RLY-01"]')
                        && window.dragRefs.edge === document.querySelector('#map [data-id="T-01"]')
                        && window.dragRefs.edge.querySelector("line").getAttribute("x2") !== window.dragRefs.line""")
                    page.mouse.up()
                    page.locator("#undo").click()
                    assert page.locator("#map [data-id='RLY-01']").get_attribute("transform") == page.evaluate("window.dragRefs.original")
                    page.locator("#redo").click()
                    assert page.locator("#map [data-id='RLY-01']").get_attribute("transform") != page.evaluate("window.dragRefs.original")
                    page.locator("#validate").click()
                    expect(page.locator("#status")).to_contain_text("Validation passed")
                    page.locator("#save").click()
                    expect(page.locator("#status")).to_contain_text("Saved tools/network_authoring/network.json")
                    saved = json.loads(server.DATA.read_text())
                    assert len(saved["edges"]) == 1
                    placed = next(n for n in saved["nodes"] if n["id"] == "RLY-01")
                    assert 0 <= placed["x"] < 480 and 127.5 <= placed["y"] <= 563
                    page.reload()
                    expect(page.locator("#startup")).to_be_hidden()
                    expect(page.locator("#map [data-id='RLY-01']")).to_have_count(1)
                    expect(page.locator("#map [data-id='T-01']")).to_have_count(1)
                    # All editor categories consume the same source assets as
                    # the game. Exercise installed-dish masking and author-only
                    # colors independently of the placement/drag/save test.
                    draft = json.loads(server.DATA.read_text())
                    families = {"GTE":"gateway", "WX":"weather", "OBS":"observatory",
                                "RES":"research", "LOG":"logistics", "CTL":"control", "MIL":"military", "DAT":"repository"}
                    for i, (kind, stem) in enumerate(families.items()):
                        draft["nodes"].append(dict(id=kind+"-01", kind=kind, name="", x=1100+i*200,
                            y=300, hf=True, vhf=True, sat_dishes=1, forwarding=kind in ("GTE","DAT"),
                            initially_known=kind!="MIL", online=kind!="MIL", notes=""))
                    draft["posts"]=[dict(id="WX-01-P-01", parent="WX-01", name="Test post", x=1500, y=400, online=True, notes="")]
                    draft["coverage_width"]=1200
                    server.DATA.write_text(json.dumps(draft), encoding="utf-8")
                    page.reload()
                    expect(page.locator("#startup")).to_be_hidden()
                    for kind, stem in families.items():
                        images = page.locator(f"#map [data-id='{kind}-01'] image")
                        expect(images).to_have_count(4)
                        expected = [stem+"_backing", "sat_modifier_backing", stem, "sat_modifier"]
                        assert images.evaluate_all("(els) => els.map(el => el.getAttribute('href'))") == [
                            f"/icons/{name}.svg" for name in expected]
                        rotation = "-6.9998113" if kind in ("RES", "LOG") else "0"
                        expect(images.nth(1)).to_have_attribute("transform", f"rotate({rotation}) scale(0.8)")
                        expect(images.nth(3)).to_have_attribute("x", "-32")
                        expect(images.nth(3)).to_have_attribute("y", "-36")
                        expect(images.nth(2)).to_have_attribute("filter", "url(#icon-hidden)" if kind=="MIL" else "url(#icon-known)")
                    expect(page.locator("#map [data-id='MIL-01'] .offline")).to_have_text("OFFLINE")
                    for route, (path, mime) in server.ICON_ROUTES.items():
                        response = page.request.get(url.rstrip("/") + route)
                        assert response.ok and response.headers["content-type"] == mime
                        assert response.body() == path.read_bytes()
                    assert page.request.get(url+"icons/not-approved.svg").status == 404
                    # Clear is one local transaction, not a file write.
                    before_clear = server.DATA.read_bytes()
                    node_count, edge_count, post_count = (len(draft[k]) for k in ("nodes","edges","posts"))
                    expect(page.locator("#map [data-group='posts']")).to_have_count(post_count)
                    clear = page.locator("#clear-all")
                    expect(clear).to_be_enabled()
                    page.once("dialog", lambda dialog: dialog.dismiss())
                    clear.click()
                    expect(page.locator("#map [data-group='nodes']")).to_have_count(node_count)
                    expect(page.locator("#map [data-group='edges']")).to_have_count(edge_count)
                    expect(page.locator("#map [data-group='posts']")).to_have_count(post_count)
                    expect(page.locator("#dirty")).to_have_text("Saved")
                    assert server.DATA.read_bytes() == before_clear
                    # Clear while a connection tool is armed; clear must also
                    # invalidate its first endpoint and restore select mode.
                    page.locator("#connect").click()
                    page.locator("#map [data-id='MERIDIAN']").click()
                    page.once("dialog", lambda dialog: dialog.accept())
                    clear.click()
                    expect(page.locator("#map [data-group='nodes']")).to_have_count(1)
                    expect(page.locator("#map [data-id='MERIDIAN']")).to_have_count(1)
                    expect(page.locator("#map [data-group='edges']")).to_have_count(0)
                    expect(page.locator("#map [data-group='posts']")).to_have_count(0)
                    expect(page.locator("#width")).to_have_value("1200")
                    expect(page.locator("#hint")).to_contain_text("Drag empty terrain to pan")
                    expect(page.locator("#dirty")).to_have_text("Unsaved changes")
                    expect(clear).to_be_disabled()
                    assert server.DATA.read_bytes() == before_clear
                    page.locator("#undo").click()
                    expect(page.locator("#map [data-group='nodes']")).to_have_count(node_count)
                    expect(page.locator("#map [data-group='edges']")).to_have_count(edge_count)
                    expect(page.locator("#map [data-group='posts']")).to_have_count(post_count)
                    expect(page.locator("#dirty")).to_have_text("Saved")
                    page.locator("#redo").click()
                    expect(page.locator("#map [data-group='nodes']")).to_have_count(1)
                    expect(page.locator("#map [data-group='edges']")).to_have_count(0)
                    expect(page.locator("#map [data-group='posts']")).to_have_count(0)
                    page.locator("#validate").click()
                    expect(page.locator("#status")).to_contain_text("Validation passed")
                    page.locator("#save").click()
                    expect(page.locator("#status")).to_contain_text("Saved tools/network_authoring/network.json")
                    cleared = json.loads(server.DATA.read_text())
                    assert cleared == dict(schema_version=2, coverage_width=1200,
                        nodes=[next(n for n in draft["nodes"] if n["id"]=="MERIDIAN")], edges=[], posts=[])
                    page.reload()
                    expect(page.locator("#startup")).to_be_hidden()
                    expect(page.locator("#map [data-group='nodes']")).to_have_count(1)
                    expect(page.locator("#clear-all")).to_be_disabled()
                    # Create a fresh repository through the authoring tool.
                    page.locator("#fit").click()
                    page.locator("#kind").select_option("DAT")
                    page.locator("#add").click()
                    page.locator("#map").click(position={"x":60,"y":115})
                    repo_glyph = page.locator("#map [data-id='DAT-01']")
                    expect(repo_glyph.locator("image")).to_have_count(2)
                    expect(repo_glyph.locator("image").nth(1)).to_have_attribute("href","/icons/repository.svg")
                    expect(page.get_by_label("HF",exact=True)).to_be_checked()
                    expect(page.get_by_label("VHF",exact=True)).to_be_checked()
                    expect(page.get_by_label("Forwarding",exact=True)).to_be_checked()
                    dishes = page.get_by_label("SAT dishes",exact=True)
                    expect(dishes).to_have_value("0")
                    expect(dishes).to_be_enabled()
                    dishes.fill("2")
                    dishes.press("Tab")
                    expect(repo_glyph.locator("image")).to_have_count(4)
                    expect(repo_glyph.locator("image").nth(3)).to_have_attribute("href","/icons/sat_modifier.svg")
                    page.get_by_label("Forwarding",exact=True).uncheck()
                    expect(page.get_by_label("Forwarding",exact=True)).not_to_be_checked()
                    page.locator("#save").click()
                    expect(page.locator("#status")).to_contain_text("Saved tools/network_authoring/network.json")
                    repository = next(n for n in json.loads(server.DATA.read_text())["nodes"] if n["id"]=="DAT-01")
                    assert repository["kind"]=="DAT" and repository["sat_dishes"]==2 and not repository["forwarding"]
                    assert not failures, failures
                    browser.close()
            finally:
                http.shutdown()
                thread.join()
    print("Network editor browser smoke passed")

if __name__ == "__main__":
    main()
