"""Offline geometric coverage experiment; no game state or radio simulation.
Requires NumPy. Run: python orbital_prototype.py
"""
import argparse
import json
from dataclasses import asdict, dataclass
import numpy as np

CYCLE = 344656  # 4 rotations of 86164 s; rounded sidereal day
R = 6371.0  # km, spherical Earth
MU = 398600.4418  # km^3/s^2
LAT, LON, HEIGHT = -72.2, 21.5, 1.4
FLOOR = 10.0

@dataclass(frozen=True)
class Orbit:
    rev: int
    inclination: float
    eccentricity: float
    raan: float
    periapsis: float
    phase: float

    @property
    def axis(self):
        return (MU * (CYCLE / self.rev / (2*np.pi))**2)**(1/3)


def terrain(az):
    # Wider southern ridge, 100 deg full width at half relief.
    d = (az - 180 + 180) % 360 - 180
    east = (az - 90 + 180) % 360 - 180
    return 6 + 20*np.exp(-0.69*(d/50)**4) + 2*np.exp(-(east/35)**2)


def pointing(orbit, time, observer=(LAT, LON, HEIGHT)):
    latitude, longitude, height = observer
    t = np.remainder(np.asarray(time, dtype=float), CYCLE)
    m = np.remainder(2*np.pi*orbit.rev*t/CYCLE + np.deg2rad(orbit.phase), 2*np.pi)
    e = orbit.eccentricity
    E = m.copy()
    for _ in range(10):
        E -= (E-e*np.sin(E)-m)/(1-e*np.cos(E))
    x = orbit.axis*(np.cos(E)-e)
    y = orbit.axis*np.sqrt(1-e*e)*np.sin(E)
    inc, node, arg = np.deg2rad([orbit.inclination, orbit.raan, orbit.periapsis])
    u = x*np.cos(arg)-y*np.sin(arg)
    v = x*np.sin(arg)+y*np.cos(arg)
    # Earth-fixed observer basis in inertial coordinates.
    lon = np.deg2rad(longitude)+2*np.pi*4*t/CYCLE
    lat = np.deg2rad(latitude)
    X = u*np.cos(node)-v*np.cos(inc)*np.sin(node)
    Y = u*np.sin(node)+v*np.cos(inc)*np.cos(node)
    Z = v*np.sin(inc)
    east = -np.sin(lon)*X+np.cos(lon)*Y
    north = -np.sin(lat)*(np.cos(lon)*X+np.sin(lon)*Y)+np.cos(lat)*Z
    up = np.cos(lat)*(np.cos(lon)*X+np.sin(lon)*Y)+np.sin(lat)*Z-R-height
    az = np.degrees(np.arctan2(east,north)) % 360
    el = np.degrees(np.arctan2(up,np.hypot(east,north)))
    return az,el,np.sqrt(east*east+north*north+up*up)


def visible(orbit, t, masked=True, observer=(LAT, LON, HEIGHT)):
    az,el,_ = pointing(orbit,t,observer)
    return el >= (np.maximum(FLOOR,terrain(az)) if masked else FLOOR)


def runs(mask, dt):
    # Circular runs, including contact/blackout spanning the cycle seam.
    mask = np.asarray(mask,dtype=bool)
    if np.all(mask):
        return np.array([len(mask)*dt])
    starts = np.flatnonzero(mask & ~np.roll(mask,1))
    ends = np.flatnonzero(~mask & np.roll(mask,1))
    if not len(starts):
        return np.array([],dtype=int)
    ends = np.sort(np.r_[ends,ends+len(mask)])
    return (ends[np.searchsorted(ends,starts,side='right')]-starts)*dt


def metrics(count,dt):
    gaps = runs(count==0,dt)/60
    passes = runs(count>0,dt)/60
    return dict(coverage_pct=float(100*np.mean(count>0)),overlap_pct=float(100*np.mean(count>=2)),
                blackouts=len(gaps),median_gap_min=float(np.median(gaps)) if len(gaps) else 0.,
                p95_gap_min=float(np.quantile(gaps,.95)) if len(gaps) else 0.,
                max_gap_min=float(np.max(gaps)) if len(gaps) else 0.,
                gap_5_10_pct=float(100*np.mean((gaps>=5)&(gaps<=10))) if len(gaps) else 0.,
                median_window_min=float(np.median(passes)) if len(passes) else 0.,max_simultaneous=int(count.max()))


def constellation(params):
    # Five planes with four equally spaced satellites apiece; each plane has a fixed period.
    return [Orbit(rev,inc,e,node,arg,phase+90*k) for rev,inc,e,node,arg,phase in params for k in range(4)]


def search():
    dt=16
    t=np.arange(0,CYCLE,dt)
    rng=np.random.default_rng(20261130)
    def plane(rev, i):
        return (rev,float(rng.uniform(83,98)),float(rng.uniform(0,.012)),float((i*72+rng.uniform(-22,22))%360),float(rng.uniform(0,360)),float(rng.uniform(0,90)))
    def contribution(p):
        return sum(visible(o,t).astype(np.int16) for o in constellation([p]))
    def score(c):
        gaps=runs(c==0,dt)/60
        if not len(gaps): return 100.
        # Aim for high availability with meaningful gaps, penalize long interruptions.
        return (np.mean(c==0)*40 + np.mean(np.maximum(gaps-10,0)**2)*.5
                + max(0,np.max(gaps)-15)**2*.08 + abs(np.median(gaps)-5)*.8)
    params=[plane(r,i) for i,r in enumerate([56,57,57,58,58])]
    parts=[contribution(p) for p in params]; c=sum(parts); initial=metrics(c,dt)
    best=score(c)
    for j in range(80):
        i=j%5; p=plane(params[i][0],i); new=contribution(p); cc=c-parts[i]+new; val=score(cc)
        if val<best:
            params[i]=p; parts[i]=new; c=cc; best=val
    return constellation(params), initial


def heo_search():
    t=np.arange(0,CYCLE,16)
    best=None
    # Same period, fixed 180-degree mean anomaly separation. Try different planes.
    for node in range(0,360,45):
        a=Orbit(8,63.4,.73,node,90,0)
        va=visible(a,t)
        for delta in range(0,360,90):
            b=Orbit(8,63.4,.73,(node+delta)%360,90,180)
            vb=visible(b,t); c=va.astype(int)+vb
            # Maximize the weakest instant's elevation margin, not just sampled coverage.
            if np.all(c>0):
                az1,el1,_=pointing(a,t);az2,el2,_=pointing(b,t)
                margin=np.min(np.maximum(el1-np.maximum(FLOOR,terrain(az1)),el2-np.maximum(FLOOR,terrain(az2))))
            else: margin=-100*np.mean(c==0)
            if best is None or margin>best[0]: best=(margin,a,b)
    return list(best[1:])


# Candidate selected by the seeded 16-second search, retained for fast validation.
CANDIDATE_PLANES = [
    (56, 85.44822735649433, 0.0046872927730429595, 9.417260926641916, 305.9333370273675, 47.9027560388641),
    (57, 83.11874754063467, 0.00010392038715213436, 90.64154434098579, 186.23690515720716, 80.83400236337978),
    (57, 93.88800605688324, 0.0016473114084024365, 154.30072296265368, 75.52465190330439, 33.43711858401473),
    (58, 96.1979392843839, 0.009758925400264904, 227.37338843809712, 101.04814295576934, 1.3597594496852994),
    (58, 83.90733234651927, 0.010251959566514477, 291.2607115285402, 87.62550340722817, 7.547631786119762),
]
CANDIDATE_HEO = [Orbit(8,63.4,.73,90,90,0),Orbit(8,63.4,.73,180,90,180)]


def baked_windows(mask):
    """Half-open integer-second contact intervals; a wrapped end exceeds CYCLE."""
    if np.all(mask):
        return [[0,CYCLE]]
    starts = np.flatnonzero(mask & ~np.roll(mask,1))
    ends = np.flatnonzero(~mask & np.roll(mask,1))
    ends = np.sort(np.r_[ends,ends+len(mask)])
    return [[int(a),int(ends[np.searchsorted(ends,a,side='right')])] for a in starts]


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--search',action='store_true',help='Repeat the seeded candidate search (slower)')
    parser.add_argument('--windows',action='store_true',help='Include per-satellite baked local contact windows')
    args=parser.parse_args()
    if args.search:
        leo,initial=search(); heo=heo_search()
    else:
        leo,initial=constellation(CANDIDATE_PLANES),None; heo=CANDIDATE_HEO
    # Validate selected candidates at one-second resolution over the full repeat cycle.
    t=np.arange(CYCLE)
    local_masks=[visible(o,t) for o in leo+heo]
    counts=lambda sats,masked:sum(visible(o,t,masked).astype(np.int16) for o in sats)
    # Verify encoding, including no-contact, continuous and seam-spanning masks.
    for mask in local_masks:
        windows=baked_windows(mask)
        decoded=np.zeros(CYCLE,dtype=bool)
        for start,end in windows:
            decoded[np.arange(start,end)%CYCLE]=True
        assert np.array_equal(mask,decoded)
    assert baked_windows(np.zeros(CYCLE,dtype=bool)) == []
    assert baked_windows(np.ones(CYCLE,dtype=bool)) == [[0,CYCLE]]
    result=dict(cycle_seconds=CYCLE,station=[LAT,LON,HEIGHT],search_initial_16s=initial,
                leo_clear=metrics(counts(leo,False),1),leo_terrain=metrics(sum(m.astype(np.int16) for m in local_masks[:20]),1),
                heo_terrain=metrics(sum(m.astype(np.int16) for m in local_masks[20:]),1),
                leo=[dict(asdict(o),altitude_km=o.axis-R) for o in leo],heo=[dict(asdict(o),altitude_km=o.axis-R) for o in heo])
    for orbit in leo+heo:
        for offset in (0,12345,CYCLE-1):
            az,el,r=pointing(orbit,np.array([offset,offset+CYCLE,offset+10000*CYCLE]))
            assert np.allclose(az,az[0]) and np.allclose(el,el[0]) and np.allclose(r,r[0])
    assert (heo[1].phase-heo[0].phase)%360==180 and heo[0].rev==heo[1].rev
    result['heo_min_best_margin_deg']=float(np.min(np.maximum(*[pointing(o,t)[1]-np.maximum(FLOOR,terrain(pointing(o,t)[0])) for o in heo])))
    if args.windows:
        result['local_windows']={f'{"LEO" if i<20 else "HEO"}-{i+1 if i<20 else i-19:03d}':baked_windows(mask) for i,mask in enumerate(local_masks)}
    print(json.dumps(result,indent=2))

if __name__=='__main__': main()
