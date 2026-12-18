from backend import *
def plan(k):
    # Every model also sees all 36 scenarios once at a width of four.
    sizes={"g4":[1,2,4,6,8,12,16,30],"g2":[1,4,8,16,30],"g12":[1,2,4,8],"ibm":[1,4,8,16]}[k]
    for n in range(9):
        for kind in ('fast','command'):yield 'common',kind,4,n,IDS[n*4:n*4+4]
    for j in range(5 if k=='g4' else 3):
        seq=sizes[j:]+sizes[:j]
        for b in seq:
            subset=[IDS[(j*7+t*5)%36] for t in range(b)]
            for kind in (('fast','command') if j%2==0 else ('command','fast')):
                yield 'burst',kind,b,j,subset
if __name__=="__main__":
    k,path=sys.argv[1:]
    model=Engine(k,path)
    for kind in ('command','fast'):
        test=model.wave(kind,IDS[:2])
        print(k,kind,test,flush=True)
        if kind=='fast':assert all(r['valid'] for r in test['rows'])
    folder=OUT/k
    save(folder/'environment.json',dict(model.info,script=digest(Path(__file__))))
    with (folder/'burst.jsonl').open('x') as out:
        for label,kind,size,trial,ids in plan(k):
            z=model.wave(kind,ids)
            log(out,dict(key=k,test=label,kind=kind,n=size,trial=trial,**z))
            print(k,label,trial,kind,size,z['ms'],z['peak'],flush=True)
    print("complete",k)
