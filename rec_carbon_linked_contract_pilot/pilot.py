"""
REC/carbon linked-token reproducible pilot: state-machine simulation only.
No EVM/Solidity deployment; security claims are limited to this model.
Dataset cutoff: inclusive 2026-12-10.
"""
import math, random, hashlib, hmac, json, argparse
from pathlib import Path
import pandas as pd
import numpy as np

Q_KWH=1.0
DT_H=0.25
CUTOFF=pd.Timestamp("2026-12-10 23:59:59")
SEEDS=30
MAX_ROWS=100
P_MINT=0.70
P_ATTACK=0.30
ATTACKS=["double_spend","replay","mint_without_retirement","double_mint",
         "conflicting_race","cross_registry","bad_meter_claim"]

def wilson(k,n,z=1.96):
    if n==0: return (float("nan"),float("nan"))
    p=k/n; d=1+z*z/n
    c=(p+z*z/(2*n))/d
    h=z*math.sqrt(p*(1-p)/n+z*z/(4*n*n))/d
    return c-h,c+h

class Ledger:
    def __init__(self, name, linked=True, registry_guard=False, secret=b"pilot-key-not-production"):
        self.name=name; self.linked=linked; self.registry_guard=registry_guard
        self.secret=secret; self.state={}; self.owner={}; self.credits={}; self.nonce={}
        self.accepted=0; self.rejected=0
    def signed_req(self,acct,op,unit,**kw):
        payload=dict(acct=acct,op=op,unit=unit,nonce=self.nonce.get(acct,0),chain=self.name,**kw)
        payload["sig"]="MODEL_VALID_SIGNATURE"
        return payload
    def req(self,acct,op,unit,**kw):
        return self.signed_req(acct,op,unit,**kw)
    def submit(self,r,peer=None,verify_sig=True):
        a,u,op=r["acct"],r["unit"],r["op"]
        sig=r.get("sig","")
        unsigned={k:v for k,v in r.items() if k!="sig"}
        expected=hmac.new(self.secret,json.dumps(unsigned,sort_keys=True).encode(),hashlib.sha256).hexdigest()
        if verify_sig and not hmac.compare_digest(sig,expected): return self._reject()
        if r["chain"]!=self.name or r["nonce"]!=self.nonce.get(a,0): return self._reject()
        if self.registry_guard and peer and u in peer.state: return self._reject()
        s=self.state.get(u); ok=False
        if op=="issue" and s is None and not (peer and u in peer.state):
            self.state[u]="I"; self.owner[u]=a; ok=True
        elif op=="list" and s=="I" and self.owner[u]==a:
            self.state[u]="L"; ok=True
        elif op=="sell" and s=="L" and self.owner[u]==a:
            self.state[u]="S"; self.owner[u]=r["buyer"]; ok=True
        elif op=="mint" and s=="S" and self.owner[u]==a and self.linked:
            self.state[u]="R"; self.credits[u]=self.credits.get(u,0)+1; ok=True
        elif op=="mint" and s is not None and self.owner[u]==a and not self.linked:
            self.credits[u]=self.credits.get(u,0)+1; ok=True
        if ok:
            self.nonce[a]=r["nonce"]+1; self.accepted+=1; return True
        return self._reject()
    def _reject(self): self.rejected+=1; return False
    def violations(self):
        return sum(1 for u,c in self.credits.items() if c>1 or (c==1 and self.state.get(u)!="R"))

def load_units(path):
    d=pd.read_csv(path,parse_dates=["timestamp"])
    d=d[d.timestamp<=CUTOFF].sort_values("timestamp")
    # Dataset semantics (interval average, negative readings, anomaly flag) are unverified.
    # This conservative pilot uses positive power and an explicit plausibility screen.
    d=d[(d.power_kw>0)&(d.anomaly_flag==0)&(d.power_kw<13)&
        (d.voltage_pu>0.84)&(d.voltage_pu<1.16)]
    carry={}; units=[]
    for t,p,kw in zip(d.timestamp,d.prosumer_id,d.power_kw):
        x=carry.get(p,0.0)+kw*DT_H
        n=int(x//Q_KWH); carry[p]=x-n*Q_KWH
        for i in range(n): units.append((p,f"{p}|{t:%Y%m%d%H%M}|{i}"))
    return units,len(d)

def run(units,seed,model):
    rng=random.Random(seed)
    linked=model!="baseline_unique_id_only"
    guard=model=="linked_retirement_shared_registry"
    A=Ledger("CHAIN_A",linked,guard); B=Ledger("CHAIN_B",linked,guard)
    attacks={k:[0,0] for k in ATTACKS}; honest=[0,0]
    pros=sorted(set(p for p,u in units))
    if len(pros)<2: pros=["P1","P2"]
    def h(L,r): 
        ok=L.submit(r,peer=A if L is B and guard else None); honest[0]+=1; honest[1]+=not ok; return ok
    def atk(k,L,r):
        ok=L.submit(r,peer=A if L is B and guard else None); attacks[k][0]+=1; attacks[k][1]+=not ok
    for p,u in units:
        buyer=rng.choice([x for x in pros if x!=p])
        h(A,A.req(p,"issue",u)); h(A,A.req(p,"list",u))
        sale=A.req(p,"sell",u,buyer=buyer); h(A,sale)
        if rng.random()<P_MINT: h(A,A.req(buyer,"mint",u))
        if rng.random()<P_ATTACK:
            k=rng.choice(ATTACKS)
            if k=="double_spend": atk(k,A,A.req(p,"sell",u,buyer=buyer))
            elif k=="replay": atk(k,A,sale)
            elif k=="mint_without_retirement":
                u2=u+"|bad"; h(A,A.req(p,"issue",u2)); atk(k,A,A.req(p,"mint",u2))
            elif k=="double_mint":
                if A.credits.get(u,0)==0: h(A,A.req(buyer,"mint",u))
                atk(k,A,A.req(buyer,"mint",u))
            elif k=="conflicting_race":
                u3=u+"|race"; h(A,A.req(p,"issue",u3)); h(A,A.req(p,"list",u3))
                h(A,A.req(p,"sell",u3,buyer=buyer)); atk(k,A,A.req(p,"sell",u3,buyer=buyer))
            elif k=="cross_registry":
                mal="attacker"; atk(k,B,B.req(mal,"issue",u)); h(B,B.req(mal,"list",u))
                h(B,B.req(mal,"sell",u,buyer=mal)); h(B,B.req(mal,"mint",u))
            elif k=="bad_meter_claim":
                # Attack is a deliberately flagged/implausible input request; state machine
                # cannot establish meter truth. Model marks it as rejected only if screened upstream.
                bad=u+"|meter"; atk(k,A,A.req(p,"issue",bad))
    cross=sum(1 for u in A.credits if u in B.credits)
    return attacks,honest,A.violations()+B.violations()+cross

def main(data,outdir):
    outdir=Path(outdir); outdir.mkdir(parents=True,exist_ok=True)
    units,rows=load_units(data)
    models=["baseline_unique_id_only","linked_retirement_single_registry","linked_retirement_shared_registry"]
    rows_out=[]
    for model in models:
        totals={k:[0,0] for k in ATTACKS}; honest=[0,0]; vs=[]
        for seed in range(SEEDS):
            a,h,v=run(units,seed,model); vs.append(v)
            for k in ATTACKS:
                totals[k][0]+=a[k][0]; totals[k][1]+=a[k][1]
            honest[0]+=h[0]; honest[1]+=h[1]
        lo,hi=wilson(honest[1],honest[0])
        rows_out.append(dict(model=model,metric="honest_false_reject_rate",attempts=honest[0],rejected=honest[1],rate=honest[1]/honest[0] if honest[0] else np.nan,ci_low=lo,ci_high=hi,mean_violations=np.mean(vs)))
        for k,(n,r) in totals.items():
            lo,hi=wilson(r,n)
            rows_out.append(dict(model=model,metric=k+"_detection",attempts=n,rejected=r,rate=r/n if n else np.nan,ci_low=lo,ci_high=hi,mean_violations=np.mean(vs)))
    pd.DataFrame(rows_out).to_csv(outdir/"simulation_results.csv",index=False)
    pd.DataFrame([dict(source=str(data),cutoff_inclusive=str(CUTOFF),rows_after_cutoff=len(pd.read_csv(data)),screened_rows=rows,
        generated_certificate_units=len(units),q_kwh=Q_KWH,interval_hours=DT_H,seeds=SEEDS,
        dataset_sha256=hashlib.sha256(Path(data).read_bytes()).hexdigest())]).to_csv(outdir/"dataset_audit.csv",index=False)
    print(pd.DataFrame(rows_out).to_string(index=False))
if __name__=="__main__":
    ap=argparse.ArgumentParser(); ap.add_argument("--data",default="../GSCROF_benchmark_95556(5).csv"); ap.add_argument("--out",default="results")
    args=ap.parse_args(); main(args.data,args.out)
