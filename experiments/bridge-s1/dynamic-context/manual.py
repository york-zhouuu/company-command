"""Play the same dynamic menus by hand, using the frozen live exchange."""
import sys
from experiment import CASES,play,game,referee
from publish import event_text
if __name__=='__main__':
    case=sys.argv[1] if len(sys.argv)>1 else 'B'
    if case not in CASES:
        raise SystemExit('可用开局　'+' '.join(CASES))
    with referee() as fire:
        r=game('dynamic',case,fire,play.manual,False)
    print('终局　',r['end'],'己方及敌方阵亡',*r['deaths'])
    for s in r['log']:
        print('开局前' if s['turn']==0 else '第 %d 轮'%s['turn'],event_text(r,s))
