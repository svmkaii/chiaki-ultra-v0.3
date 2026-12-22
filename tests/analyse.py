"""Aggregate local Chiaki Ultra metrics. Negative values are unavailable."""
import csv,math,statistics,sys
from collections import defaultdict
from pathlib import Path
def groups(path,columns):
    data=defaultdict(list)
    with path.open(encoding="utf-8-sig") as f:
        for row in csv.DictReader(f):
            data[tuple(row[c] for c in columns.split())].append(row)
    return data
def stats(rows,field):
    v=sorted(float(r[field]) for r in rows if float(r[field])>=0)
    if not v: return ["N/A"]*6
    def pct(p): return v[math.ceil(p*len(v)/100)-1]
    return [round(x,2) for x in (statistics.mean(v),statistics.median(v),pct(95),pct(99),max(v),statistics.pstdev(v))]
def summarize(root):
    with (root/'summary.csv').open('w',encoding='utf-8',newline='') as f:
        out=csv.writer(f)
        out.writerow(['scenario','metric','mean','median','p95','p99','max','stddev'])
        for name,keys,fields in [
                ('gpu','stream pixfmt dst_h preset algo','decode_us map_us render_wait_us total_us gpu_us fsr_us'),
                ('decode','version format','wall_us working_bytes')]:
            if not (root/(name+'.csv')).exists(): continue
            for key,rows in groups(root/(name+'.csv'),keys).items():
                label=' '.join(key)
                for field in fields.split():
                    out.writerow([label,field]+stats(rows,field))
                if name=='gpu':
                    assert len(rows)==100 and rows[-1]['hash']!='-',key
                    if key[4]=='6':
                        assert all(r['easu']==r['rcas']=='1' for r in rows),key
                    if key[0]=='hdr':
                        assert all(r['trc']=='16' for r in rows),rows[0]
                    print(label,stats(rows,'total_us')[:4],stats(rows,'gpu_us')[1],stats(rows,'fsr_us')[1])
                else:
                    assert len(rows)==300 and not any(int(r['lost']) for r in rows)
                    times=[int(r['cpu_us']) for r in rows if int(r['index'])==120]
                    print(label,stats(rows,'wall_us'),times,round(stats(rows,'working_bytes')[4]/1048576,1))
if __name__=='__main__':
    summarize(Path(sys.argv[1]))
