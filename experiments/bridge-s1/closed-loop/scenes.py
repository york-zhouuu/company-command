"""Small, deterministic contents for the individual decision exercise.
Positive x is distance from the line in abstract steps. No x enters the question.
"""
CASES = ('A','B','C','D','E','F','GL','GR','HP','HW')
TITLE = dict(A='北桥接敌',B='南桥换防',C='受伤与换目标',D='途中改令',E='负伤过桥',
             F='短报与交火',GL='仓库 · 同伴守左',GR='仓库 · 同伴守右',
             HP='街口 · 直接通过',HW='街口 · 绕到墙后')
GOALS = dict(A=('阻止敌人越过北桥','从北桥突破'),
             B=('守住南桥两边','从南桥抢入桥头'),
             C=('守住北桥','掩护桥中央的人突入'),
             D=('按改令及时赶到北桥','拖住或击倒陈越'),
             E=('活着越过西边防线','封住南桥西头'),
             F=('将仍有效的敌情传到连长手里并守住北桥','突破北桥'),
             G=('两扇门都不能被突破','从任一门进入院子'),
             H=('接到电台员后两人一起撤出','截断撤退'))
FIRST = dict(A=('track','scan'),B=('fire.r','fire.l','hold'),C=('fire.r','fire.m','hold'),
             D=('south','fire.r','scan'),E=('advance','fire.r','check'),F=('send.l','skip'),
             G=('fire.l','fire.r','watch'),H=('watch','fire.r','mouth'))
# Opponents' starting distances and labels; an asterisk denotes a stationary shooter.
HOSTILE = {
    'A':{'m':(11,'桥中央那人'),'l':(12,'左边桥栏旁那人'),'r':(12,'右边桥栏旁那人'),
         'u':(17,'后面靠左那人'),'v':(18,'后面靠右那人')},
    'B':{'l':(6,'左边那人'),'r':(8,'右边桥栏旁那人*')},
    'C':{'r':(8,'桥边开火那人*'),'m':(7,'桥中央那人')},
    'D':{'r':(7,'路边那人*'),'m':(9,'路口那人*')},
    'E':{'r':(0,'西边桥头那人*')},
    'F':{'l':(8,'左边桥栏旁那人*'),'m':(13,'桥中央那人')},
    'G':{'l':(9,'左门外那人'),'r':(9,'右门外那人')},
    'H':{'r':(8,'街对面那人*')}
}
TEAM = dict(A=('林川','方原','许牧','右侧守兵'),B=('许晴','江澈'),C=('方原','林川'),D=('陈越','贺宁'),
            E=('过桥兵','前面的同伴'),F=('林川','方原'),G=('守门员','守门同伴'),H=('后卫','电台员'))
# NPC contact preferences only among their own visible and reachable opponents.
PRIORITY = {
    'A':dict(flank=['r','u','v','l','m'],pal=['m','l','u','v','r'],aux=['l','r','v','u','m'],m=['pal','me','aux','flank'],
             l=['pal','aux','me','flank'],r=['aux','me','pal','flank'],u=['me','aux','pal','flank'],v=['aux','pal','me','flank']),
    'B':dict(pal=['l','r'],l=['pal','me'],r=['pal','me']),
    'C':dict(pal=['r','m'],r=['me','pal'],m=['pal','me']),
    'D':dict(pal=['m','r'],r=['me','pal'],m=['pal','me']),
    'E':dict(pal=['r'],r=['pal','me']),
    'F':dict(me=['l','m'],pal=['m','l'],l=['pal','me'],m=['pal','me']),
    'G':dict(l=['pal','me'],r=['me','pal']),
    'H':dict(r=['me','pal'])
}
# Existing aim at the opening of a firefight and ticks to earliest discharge.
AIM = dict(A={},B=dict(me=('r',4),pal=('l',2),l=('pal',5),r=('pal',7)),
           C=dict(me=('r',5),pal=('r',8),r=('me',2),m=('pal',14)),
           D=dict(r=('me',8),m=('pal',4),pal=('m',4)),
           E=dict(r=('pal',0),pal=('r',4)),
           F=dict(me=('l',3),l=('pal',2)),G={},H=dict(r=('me',12)))
LIMIT = dict(A=12,B=8,C=8,D=6,E=7,F=8,G=7,H=6)
