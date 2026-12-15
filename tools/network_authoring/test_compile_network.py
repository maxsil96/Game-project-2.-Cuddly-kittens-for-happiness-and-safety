import copy
import unittest
from compile_network import compile_network

def node(ident, name="", **kw):
    d = dict(id=ident,kind="RLY",name=name,x=1000,y=300,hf=True,vhf=True,sat_dishes=0,forwarding=True,initially_known=True,online=True,notes="author secret")
    d.update(kw)
    return d

def link(ident,a,b,hf=True,vhf=True):
    return dict(id=ident,a=a,b=b,hf=hf,vhf=vhf,notes="secret")

class CompilerTests(unittest.TestCase):
    def setUp(self):
        self.d = dict(schema_version=2,coverage_width=960,nodes=[node("MERIDIAN","Meridian Station",kind="MERIDIAN",x=1344,y=318,sat_dishes=2,forwarding=False),node("RLY-01","Aster"),node("RLY-02","Boreal")],edges=[link("T-01","MERIDIAN","RLY-01"),link("T-02","RLY-01","RLY-02")],posts=[])
        self.r = dict(schema_version=1,installations=[dict(id="RLY-01",name="Aster",aliases=["Aster Relay"])])
    def test_move_recreate_preserves_identity(self):
        before,_=compile_network(self.d,self.r)
        self.d["nodes"][1].update(id="RLY-08",x=1300,name="  aster relay ")
        self.d["edges"][0]["b"]="RLY-08"
        self.d["edges"][1]["a"]="RLY-08"
        self.d["edges"][1]["id"]="T-99"
        after,_=compile_network(self.d,self.r)
        self.assertEqual(before["actual"]["edges"],after["actual"]["edges"])
        self.assertEqual(after["layout_to_identity"]["RLY-08"],"RLY-01")
        self.assertEqual(after["actual"]["nodes"]["RLY-01"]["anchor"],[1300,300])
    def test_deleted_identity_retained(self):
        self.d["nodes"].pop(1)
        self.d["edges"]=[]
        result,warnings=compile_network(self.d,self.r)
        self.assertEqual(result["absent_registered"],["RLY-01"])
        self.assertEqual(self.r["installations"][0]["name"],"Aster")
        self.assertTrue(any("retained" in w for w in warnings))
    def test_reused_id_rejected(self):
        self.d["nodes"][1]["name"]="Unrelated"
        with self.assertRaisesRegex(ValueError,"reserved"):
            compile_network(self.d,self.r)
    def test_duplicate_name_rejected(self):
        self.d["nodes"][2]["name"]="ASTER"
        with self.assertRaisesRegex(ValueError,"Duplicate installation name"):
            compile_network(self.d,self.r)
    def test_hidden_and_actual(self):
        self.d["nodes"][2].update(initially_known=False,online=False)
        result,_=compile_network(self.d,self.r)
        self.assertEqual(len(result["actual"]["edges"]),2)
        self.assertEqual(len(result["actual"]["local_links"]),2)
        self.assertFalse(result["actual"]["nodes"]["RLY-02"]["online"])
        self.assertNotIn("RLY-02",result["initial_known"]["nodes"])
        self.assertEqual(result["initial_known"]["edges"],{})
        self.assertNotIn("online",result["initial_known"]["nodes"]["RLY-01"])
        self.assertNotIn("notes",result["actual"]["nodes"]["RLY-01"])
        self.assertNotIn("MERIDIAN",result["actual"]["nodes"])
    def test_post_reparent_after_recreate(self):
        self.d["nodes"][1].update(id="WX-07",kind="WX",forwarding=False,name="Aster")
        self.d["edges"]=[]
        self.d["posts"]=[dict(id="WX-07-P-01",parent="WX-07",name="",x=1400,y=300,online=True,notes="secret")]
        result,_=compile_network(self.d,self.r)
        self.assertEqual(result["actual"]["posts"]["WX-07-P-01"]["parent"],"RLY-01")
        self.assertEqual(result["initial_known"]["posts"]["WX-07-P-01"]["parent"],"RLY-01")
        self.assertNotIn("online",result["initial_known"]["posts"]["WX-07-P-01"])
        self.d["nodes"][1]["initially_known"] = False
        result,_=compile_network(self.d,self.r)
        self.assertEqual(result["initial_known"]["posts"], {})
    def test_post_cannot_reuse_remapped_or_absent_installation_identity(self):
        self.d["nodes"][1].update(id="WX-07",kind="WX",forwarding=False,name="Aster")
        self.d["edges"]=[]
        self.d["posts"]=[dict(id="RLY-01",parent="WX-07",name="",x=1400,y=300,online=True,notes="")]
        with self.assertRaisesRegex(ValueError,"runtime monitoring post identity"):
            compile_network(self.d,self.r)
        self.d["nodes"][1]["name"]="New weather centre"
        with self.assertRaisesRegex(ValueError,"runtime monitoring post identity"):
            compile_network(self.d,self.r)
    def test_post_cannot_use_orbital_protocol_identity(self):
        self.d["nodes"][1].update(kind="WX",forwarding=False)
        self.d["posts"]=[dict(id="LEO-017",parent="RLY-01",name="",x=1400,y=300,online=True,notes="")]
        with self.assertRaisesRegex(ValueError,"runtime monitoring post identity"):
            compile_network(self.d,self.r)
    def test_registry_schema_requires_integer(self):
        self.r["schema_version"]=True
        with self.assertRaisesRegex(ValueError,"registry schema"):
            compile_network(self.d,self.r)
    def test_v09_extensions_compile(self):
        self.d["nodes"][1].update(x=20,y=550)
        self.d["nodes"][2].update(x=3800,y=140)
        result,_=compile_network(self.d,self.r)
        self.assertEqual(result["schema_version"],2)
        self.assertEqual(result["actual"]["nodes"]["RLY-01"]["anchor"],[20,550])
        self.assertEqual(result["initial_known"]["nodes"]["RLY-02"]["anchor"],[3800,140])
    def test_data_repository(self):
        self.d["nodes"][1].update(kind="DAT",sat_dishes=2)
        self.d["nodes"][2].update(kind="DAT",sat_dishes=0,forwarding=False)
        result,_=compile_network(self.d,self.r)
        for directory in ("actual","initial_known"):
            records=result[directory]["nodes"]
            self.assertEqual(records["RLY-01"]["kind"],"REPOSITORY")
            self.assertEqual(records["RLY-01"]["dishes"],2)
            self.assertTrue(records["RLY-01"]["forward"])
            self.assertEqual(records["RLY-02"]["kind"],"REPOSITORY")
            self.assertEqual(records["RLY-02"]["dishes"],0)
            self.assertFalse(records["RLY-02"]["forward"])
        self.assertTrue(result["actual"]["local_links"])
        self.assertTrue(result["actual"]["edges"])
    def test_direction_and_order(self):
        before,_=compile_network(self.d,self.r)
        self.assertEqual(before["coverage_width"], 960)
        self.d["nodes"].reverse()
        self.d["edges"].reverse()
        for e in self.d["edges"]:
            e["a"],e["b"]=e["b"],e["a"]
        after,_=compile_network(self.d,self.r)
        self.assertEqual(before,after)

if __name__ == "__main__":
    unittest.main()
