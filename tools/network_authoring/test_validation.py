import copy
import json
import unittest
from pathlib import Path
from server import validate

class ValidationTests(unittest.TestCase):
    def setUp(self):
        self.d = json.loads((Path(__file__).parent / "network.json").read_text(encoding="utf-8"))
        self.d["nodes"] = [n for n in self.d["nodes"] if n["id"] == "MERIDIAN"]
        self.d["edges"], self.d["posts"] = [], []
    def add(self, ident="RLY-01", kind="RLY", **kw):
        n = dict(id=ident,kind=kind,name="",x=1000,y=300,hf=True,vhf=True,sat_dishes=0,forwarding=True,initially_known=True,online=True,notes="")
        n.update(kw)
        self.d["nodes"].append(n)
    def test_seed(self):
        errors,warnings=validate(self.d)
        self.assertFalse(errors)
        self.assertTrue(warnings)
    def test_direct_neighbours(self):
        self.add()
        self.add("RLY-02")
        self.d["edges"]=[dict(id="T-01",a="MERIDIAN",b="RLY-01",hf=True,vhf=True,notes=""),dict(id="T-02",a="MERIDIAN",b="RLY-02",hf=True,vhf=False,notes="")]
        self.assertEqual(validate(self.d),([],[]))
        self.d["nodes"][1]["vhf"]=False
        self.assertTrue(validate(self.d)[0])
    def test_posts(self):
        self.add("WX-01","WX",forwarding=False)
        self.d["posts"]=[dict(id="WX-01-P-01",parent="WX-01",name="",x=1200,y=280,online=False,notes="")]
        self.assertFalse(validate(self.d)[0])
        self.d["posts"][0]["parent"]="MERIDIAN"
        self.assertTrue(validate(self.d)[0])
    def test_duplicate_and_category(self):
        self.add()
        self.add()
        self.assertTrue(validate(self.d)[0])
        self.d["nodes"].pop()
        self.d["nodes"][1]["sat_dishes"]=1
        self.assertTrue(validate(self.d)[0])
    def test_data_repository(self):
        self.add("DAT-01","DAT",sat_dishes=0)
        self.add("DAT-02","DAT",sat_dishes=2,forwarding=False)
        self.assertFalse(validate(self.d)[0])
        self.d["nodes"][2]["sat_dishes"]=16
        self.assertFalse(validate(self.d)[0])
        self.d["nodes"][2]["sat_dishes"]=17
        self.assertTrue(validate(self.d)[0])
    def test_fixed(self):
        self.d["nodes"][0]["x"]=0
        self.assertTrue(validate(self.d)[0])
    def test_v09_full_ground(self):
        self.add("RLY-WEST", x=1, y=127.5)
        self.add("RLY-EAST", x=3839, y=563)
        self.add("WX-01","WX",x=3500,y=550,forwarding=False)
        self.d["posts"]=[dict(id="WX-01-P-01",parent="WX-01",name="",x=3840,y=563,online=True,notes="")]
        self.d["coverage_width"]=3840
        self.assertFalse(validate(self.d)[0])
        self.d["nodes"][2]["x"]=3840.1
        self.assertTrue(validate(self.d)[0])
        self.d["nodes"][2]["x"]=3839
        self.d["posts"][0]["y"]=563.1
        self.assertTrue(validate(self.d)[0])
        self.d["posts"][0]["y"]=563
        self.d["nodes"][1]["y"]=127.4
        self.assertTrue(validate(self.d)[0])
        self.d["nodes"][1]["y"]=127.5
        self.d["posts"][0]["y"]=127.4
        self.assertTrue(validate(self.d)[0])
        self.d["posts"][0]["y"]=563
        self.d["schema_version"]=1
        self.assertTrue(validate(self.d)[0])
    def test_bad_types(self):
        self.d["nodes"][0]["kind"]=[]
        self.assertTrue(validate(self.d)[0])
        self.d["nodes"][0]["x"]=float("nan")
        self.assertTrue(validate(self.d)[0])

if __name__ == "__main__":
    unittest.main()
