"""Refine the repeat-cycle prototype; offline geometry only, requires NumPy.
Run from tools/: python orbital_refinement.py [--search] [--windows]
All times are integer seconds. Baked windows use cycle-relative time;
opening windows use playable elapsed time with the reported geometry phase offset.
"""
import argparse
import json
from dataclasses import asdict, replace
import numpy as np
import orbital_prototype as p

DAY = p.CYCLE // 4
DT = 16
# Fictional test observers, not surveyed or approved facility locations.
SITES = {"WX-01": (-70.8, -8.2, .15), "RLY-03": (-69.4, 39.8, .2)}
BALANCED_PLANES = [
    (56, 87.21645014233933, .0036714556494722196, 25.062678031552412, 308.8929937637345, 26.118071524961284),
    (57, 82.0, 0.0, 131.80688161718444, 162.4116229215051, 15.138866026271103),
    (57, 91.5726743345243, .004323045617052847, 138.72475920639218, 81.64051970959224, 30.065067201869894),
    (58, 98.50585903630349, .015, 214.86750512367, 60.66155063192603, 88.75694631610706),
    (58, 83.90733234651927, .010251959566514477, 291.2607115285402, 87.62550340722817, 7.547631786119762),
]
PHASE_OFFSETS = [4.763751814480467,-1.319810469854338,1.7453264013259768,4.0981278267812025,
    2.807634910740571,1.1205858510424642,3.982586140495915,-1.5917809743166442,
    -1.3420488594622473,4.058969057368044,-2.0470755532864935,-2.4237327891780893,
    -2.6637468391806625,1.9669319096978382,3.1938229460441954,1.6536608512742688,
    -1.1292371070615959,1.696131742607979,3.934742502688158,1.5444003159621698]


def balance_score(c):
    gaps = p.runs(c == 0, DT) / 60
    if not len(gaps):
        return 100.
    return (15*np.mean(c == 0) + 1.2*np.mean(np.maximum(gaps-10,0)**2)
            + .25*max(0,gaps.max()-11)**2 + 2.5*abs(np.median(gaps)-5.5)
            - 3*np.mean((gaps>=5)&(gaps<=10)) + .5*np.mean(np.maximum(3-gaps,0)**2))


def refine_planes():
    t = np.arange(0,p.CYCLE,DT)
    rng = np.random.default_rng(20261202)
    params = list(p.CANDIDATE_PLANES)
    def contribution(q):
        return sum(p.visible(o,t).astype(np.int16) for o in p.constellation([q]))
    parts = [contribution(q) for q in params]
    count = sum(parts)
    best = balance_score(count)
    for j in range(240):
        i = j % 5
        q = list(params[i])
        q[1] = float(np.clip(q[1]+rng.normal(0,2.4),82,99))
        q[2] = float(np.clip(q[2]+rng.normal(0,.003),0,.015))
        q[3] = (q[3]+rng.normal(0,12))%360
        q[4] = (q[4]+rng.normal(0,25))%360
        q[5] = (q[5]+rng.normal(0,10))%90
        new = contribution(q)
        changed = count-parts[i]+new
        value = balance_score(changed)
        if value < best:
            params[i],parts[i],count,best = tuple(q),new,changed,value
    return params


def refine_phases(leo):
    t = np.arange(0,p.CYCLE,DT)
    rng = np.random.default_rng(20261203)
    offsets = rng.uniform(1,5,20)*rng.choice([-1,1],20)
    def contribution(i,j):
        return p.visible(replace(leo[i],phase=leo[i].phase+j),t).astype(np.int16)
    parts = [contribution(i,j) for i,j in enumerate(offsets)]
    count = sum(parts)
    best = balance_score(count)
    for j in range(160):
        i = j % 20
        v = float(rng.uniform(1,5)*rng.choice([-1,1]))
        new = contribution(i,v)
        changed = count-parts[i]+new
        value = balance_score(changed)
        if value < best:
            offsets[i],parts[i],count,best = v,new,changed,value
    return offsets.tolist()


def link_cost(c):
    gaps = p.runs(c==0,DT)/60
    if not len(gaps):
        return 0.
    return 30*np.mean(c==0)+.03*gaps.max()**2+.03*np.quantile(gaps,.95)**2


def choose_compatibility(overlap):
    """Test 15 compatible satellites per site, at least one site per satellite.
    Optimizes a provisional sparse topology, not actual installed capabilities.
    """
    coarse = [a[:,::DT].astype(np.int16) for a in overlap]
    keep = np.ones((2,20),bool)
    counts = [b.sum(0) for b in coarse]
    for j in range(10):
        site = j%2
        _,i = min((link_cost(counts[site]-coarse[site][i]),i)
                  for i in np.flatnonzero(keep[site]&keep[1-site]))
        keep[site,i] = False
        counts[site] -= coarse[site][i]
    for _ in range(4):
        improved = False
        for site in range(2):
            best,pair = link_cost(counts[site]),None
            for add in np.flatnonzero(~keep[site]):
                for remove in np.flatnonzero(keep[site]&keep[1-site]):
                    new = counts[site]+coarse[site][add]-coarse[site][remove]
                    value = link_cost(new)
                    if value < best:
                        best,pair = value,(add,remove,new)
            if pair is not None:
                a,b,new = pair
                keep[site,a],keep[site,b],counts[site] = True,False,new
                improved = True
        if not improved:
            break
    assert np.all(keep.sum(1)==15) and np.all(keep.any(0))
    return keep


def linear_runs(mask):
    """Non-circular intervals within a finite report horizon."""
    starts = np.flatnonzero(mask & ~np.r_[False,mask[:-1]])
    ends = np.flatnonzero(mask & ~np.r_[mask[1:],False])+1
    return [(int(a),int(b)) for a,b in zip(starts,ends)]


def named_windows(masks, offset, duration):
    ix = (offset+np.arange(duration))%p.CYCLE
    return sorted((a,b,i+1) for i,row in enumerate(masks[:,ix]) for a,b in linear_runs(row))


def choose_opening(local, routes):
    """First AOS +45s; >=5 min local continuity; two distinct useful paths.
    The +180s threshold is a geometry test budget, not modeled readiness.
    """
    count = local.sum(0)
    starts = np.flatnonzero((count>0)&(np.roll(count,1)==0))
    best = None
    for first in starts:
        start = (int(first)-45)%p.CYCLE
        ix = (start+np.arange(900))%p.CYCLE
        if np.any(count[ix[:45]]) or np.any(count[ix[45:345]]==0):
            continue
        windows = []
        for route in routes:
            candidates = []
            for a,b,i in named_windows(route,start,900):
                a,b = max(a,180),min(b,900)
                if b-a>=180:
                    candidates.append((a,b,i))
            windows.append(candidates)
        for x in windows[0]:
            for y in windows[1]:
                if x[2]==y[2] or min(x[1],y[1])-max(x[0],y[0])<120:
                    continue
                score = (abs(x[0]-240)+abs(y[0]-330)+max(0,480-(x[1]-x[0]))*.4
                         -20*np.mean(count[ix[180:900]]>=2))
                candidate = (float(score),start,x,y)
                if best is None or candidate < best:
                    best = candidate
    if best is None:
        raise ValueError('No opening matches the declared geometry criteria')
    return best[1]


def daily_metrics(count, offset):
    result = []
    for day in range(4):
        ix = (offset+np.arange(day*DAY,(day+1)*DAY))%p.CYCLE
        x = count[ix]
        # Clip day-boundary gaps, rather than wrapping each day independently.
        gaps = np.array([b-a for a,b in linear_runs(x==0)])/60
        result.append(dict(day=day+1,coverage_pct=float(100*np.mean(x>0)),
                           overlap_pct=float(100*np.mean(x>=2)),
                           max_clipped_gap_min=float(gaps.max()) if len(gaps) else 0.))
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--search',action='store_true',help='Repeat deterministic coarse refinement')
    parser.add_argument('--windows',action='store_true',help='Emit local and remote contact windows')
    args = parser.parse_args()
    planes = refine_planes() if args.search else BALANCED_PLANES
    symmetric = p.constellation(planes)
    offsets = refine_phases(symmetric) if args.search else PHASE_OFFSETS
    leo = [replace(o,phase=o.phase+j) for o,j in zip(symmetric,offsets)]
    heo = p.CANDIDATE_HEO
    t = np.arange(p.CYCLE)
    local = np.array([p.visible(o,t) for o in leo])
    count = local.sum(0)
    remote = [np.array([p.visible(o,t,False,observer) for o in leo]) for observer in SITES.values()]
    overlap = [local&r for r in remote]
    keep = choose_compatibility(overlap)
    routes = [a&keep[i,:,None] for i,a in enumerate(overlap)]
    start = choose_opening(local,routes)
    # Confirm the day-to-day aggregate differs, but the complete cycle repeats.
    assert not np.array_equal(count[:DAY],count[DAY:2*DAY])
    assert all(np.array_equal(p.visible(o,np.array([0,1,p.CYCLE-1])),
                              p.visible(o,np.array([0,1,p.CYCLE-1])+10000*p.CYCLE)) for o in leo+heo)
    # Verify both orbit identities and inter-orbit separation persist; don't reset simulation time.
    assert heo[0].rev==heo[1].rev and (heo[1].phase-heo[0].phase)%360==180
    heo_masks = np.array([p.visible(o,t) for o in heo])
    assert heo_masks.any(0).all()
    # Verify baked windows reproduce exactly the discrete geometric masks.
    window_count = 0
    for mask in [*local,*heo_masks,*(m for site in remote for m in site),*(m for site in routes for m in site)]:
        decoded = np.zeros(p.CYCLE,dtype=bool)
        windows = p.baked_windows(mask)
        for a,b in windows:
            decoded[np.arange(a,b)%p.CYCLE]=True
        assert np.array_equal(mask,decoded)
        window_count += len(windows)
    both = routes[0].any(0)&routes[1].any(0)
    distinct = both & ((routes[0]|routes[1]).sum(0)>=2)
    result = dict(cycle_seconds=p.CYCLE,station=[p.LAT,p.LON,p.HEIGHT],
                  remote_horizon_deg=p.FLOOR,opening_report_horizon_s=1800,
                  either_remote=p.metrics((routes[0]|routes[1]).sum(0),1),
                  distinct_remote_paths_pct=float(100*np.mean(distinct)),
                  geometry_phase_at_playable_start_s=start,phase_offsets_deg=offsets,
                  leo=[dict(asdict(o),altitude_km=o.axis-p.R) for o in leo],
                  original=p.metrics(sum(p.visible(o,t).astype(np.int16) for o in p.constellation(p.CANDIDATE_PLANES)),1),
                  symmetric=p.metrics(sum(p.visible(o,t).astype(np.int16) for o in symmetric),1),
                  refined=p.metrics(count,1),daily=daily_metrics(count,start),
                  clear_horizon=p.metrics(sum(p.visible(o,t,False).astype(np.int16) for o in leo),1),
                  heo=p.metrics(heo_masks.sum(0),1),heo_orbits=[dict(asdict(o),altitude_km=o.axis-p.R) for o in heo],
                  verified_window_count=window_count,
                  opening_local=named_windows(local,start,1800),sites={})
    for i,(name,observer) in enumerate(SITES.items()):
        result['sites'][name]=dict(observer=observer,
            compatible_leo_ids=(np.flatnonzero(keep[i])+1).tolist(),
            all_compatible_upper_bound=p.metrics(overlap[i].sum(0),1),
            selective_routes=p.metrics(routes[i].sum(0),1),
            daily=daily_metrics(routes[i].sum(0),start),
            opening_routes=named_windows(routes[i],start,1800))
    if args.windows:
        ids = [f'LEO-{i+1:03d}' for i in range(20)]
        result['local_windows'] = {name:p.baked_windows(mask) for name,mask in zip(ids+['HEO-001','HEO-002'],[*local,*heo_masks])}
        result['remote_windows'] = {site:{name:p.baked_windows(mask) for name,mask in zip(ids,remote[i])} for i,site in enumerate(SITES)}
        result['route_windows'] = {site:{name:p.baked_windows(mask) for j,(name,mask) in enumerate(zip(ids,routes[i])) if keep[i,j]} for i,site in enumerate(SITES)}
    print(json.dumps(result,indent=2))


if __name__ == '__main__':
    main()
