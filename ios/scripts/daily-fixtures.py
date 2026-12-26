"""The calendar of the verse of the day, worked out a second time and apart from the phone's
code (Daily/DailyCalendar.swift), which must give what this gives: every day of 2026 to 2100
in eleven regions. When the calendar changes, change both and run

    python3 ios/scripts/daily-fixtures.py

which writes BibleAtlasTests/daily-fixtures.json for DailyTests. Python alone is enough."""
import hashlib, json, os
from datetime import date, timedelta as T
SOUTH=set("AU NZ ZA LS SZ NA BW AR CL UY PY".split())
MIDDLE=set("AO BF BI BJ BN BO BR CD CF CG CI CM CO CR CU DO EC ET FJ GA GF GH GM GN GP GQ GT GW GY HN HT ID JM KE KH KI KM LA LK LR MG MH ML MM MQ MR MU MV MW MY MZ NE NG NI NR PA PE PG PH PR PW RE RW SB SC SD SG SL SN SO SR SS ST SV TD TG TH TL TO TT TV TZ UG VE VN VU WS YE YT ZM ZW HK MO TW GU AS VI KY AW CW BB BS BZ DM GD LC VC AG KN".split())
# name: places a year, verses
LISTS={
 'advent':(20,61),'bethlehem':(7,36),'christmas-eve':(1,12),'christmas-day':(1,12),'after-christmas':(9,37),
 'new-years-eve':(1,12),'new-years-day':(1,12),'epiphany':(1,12),
 'ash-wednesday':(1,12),'lent':(5,26),'palm-sunday':(1,12),'holy-week':(3,16),'maundy-thursday':(1,12),'good-friday':(1,12),
 'holy-saturday':(1,12),'easter':(1,12),'easter-week':(6,25),'ascension':(1,12),'pentecost':(1,12),'trinity':(1,12),
 'thanksgiving':(1,12),'thanks-days':(5,21),'mothers-day':(1,12),'fathers-day':(1,12),'love':(1,12),'justice':(2,21),
 'country':(1,12),'remembrance':(3,31),'work':(1,12),'beginnings':(3,31),'endings':(1,12),
 'spring':(2,13),'summer':(2,13),'autumn':(2,13),'winter':(2,13)}
def easter(y):
    a=y%19;b=y//100;c=y%100;d=b//4;e=b%4;f=(b+8)//25;g=(b-f+1)//3;h=(19*a+b-d-g+15)%30;i=c//4;k=c%4;l=(32+2*e+2*i-h-k)%7;m=(a+11*h+22*l)//451;n=h+l-7*m+114
    return date(y,n//31,n%31+1)
def nth(y,m,wd,n):            # wd: Monday 0. n from 1; -1 is the last
    if n<0:
        e=(date(y+(m==12),m%12+1,1)-T(1));return e-T((e.weekday()-wd)%7)
    f=date(y,m,1);return f+T((wd-f.weekday())%7+7*(n-1))
def advent(y): return next(date(y,11,27)+T(i) for i in range(7) if (date(y,11,27)+T(i)).weekday()==6)
ORD=['First','Second','Third','Fourth']
def marked(y,r):
    """All marked days that begin in year y, strongest first: (date, list, place, name, year counted)"""
    E=easter(y);A=advent(y);o=[]
    add=lambda d,l,p=0,n=None:o.append((d,l,p,n,y))
    # 1 the great days
    add(date(y,12,24),'christmas-eve',0,'Christmas Eve');add(date(y,12,25),'christmas-day',0,'Christmas Day')
    add(E-T(7),'palm-sunday',0,'Palm Sunday')
    for i in range(3): add(E-T(6-i),'holy-week',i)
    add(E-T(3),'maundy-thursday',0,'Maundy Thursday');add(E-T(2),'good-friday',0,'Good Friday');add(E-T(1),'holy-saturday',0,'Holy Saturday');add(E,'easter',0,'Easter')
    # 2 single days of the church, the year and thanks
    add(E-T(46),'ash-wednesday',0,'Ash Wednesday');add(E+T(39),'ascension',0,'Ascension Day');add(E+T(49),'pentecost',0,'Pentecost')
    add(date(y,1,1),'new-years-day',0,'New Year’s Day');add(date(y,1,6),'epiphany',0,'Epiphany');add(date(y,12,31),'new-years-eve',0,'New Year’s Eve')
    G={'US':nth(y,11,3,4),'CA':nth(y,10,0,2)}.get(r)
    if G: add(G,'thanksgiving',0,'Thanksgiving')
    # 3 family, then country
    if r in('US','CA','AU','NZ'): add(nth(y,5,6,2),'mothers-day')
    if r in('GB','IE'): add(E-T(21),'mothers-day')
    if r in('US','CA','GB','IE'): add(nth(y,6,6,3),'fathers-day')
    if r in('AU','NZ'): add(nth(y,9,6,1),'fathers-day')
    if r in('US','CA','GB','IE','AU','NZ'): add(date(y,2,14),'love',0,'Valentine’s Day')
    if r=='US':
        add(nth(y,1,0,3),'justice',0,'Martin Luther King Jr. Day');add(date(y,6,19),'justice',1,'Juneteenth');add(date(y,7,4),'country',0,'Independence Day');add(nth(y,5,0,-1),'remembrance',0);add(date(y,9,11),'remembrance',1);add(date(y,11,11),'remembrance',2)
    if r=='CA': add(date(y,7,1),'country',0,'Canada Day');add(date(y,11,11),'remembrance',2)
    if r=='GB': add(nth(y,11,6,2),'remembrance',2)
    if r in('AU','NZ'): add(date(y,4,25),'remembrance',0);add(date(y,11,11),'remembrance',2)
    if r in('US','CA'): add(nth(y,9,0,1),'work',0,'Labor Day' if r=='US' else 'Labour Day')
    add(E+T(56),'trinity',0,'Trinity Sunday')
    # 4 the seasons of the church, and the days round Thanksgiving
    if G:
        for i,k in enumerate((-3,-2,-1,1,2)): add(G+T(k),'thanks-days',i)
    d=A
    while d<date(y,12,17):
        i=(d-A).days;add(d,'advent',i,ORD[i//7]+' Sunday of Advent' if i%7==0 else None);d+=T(1)
    for i in range(7):
        d=date(y,12,17+i);j=(d-A).days;add(d,'bethlehem',i,ORD[j//7]+' Sunday of Advent' if j%7==0 else None)
    for i,(m,q) in enumerate([(12,26),(12,27),(12,28),(12,29),(12,30),(1,2),(1,3),(1,4),(1,5)]): add(date(y+(m==1),m,q),'after-christmas',i)
    for k in range(5): add(E+T(7*k-42),'lent',k)   # the five Sundays before Palm Sunday
    for i in range(6): add(E+T(1+i),'easter-week',i)
    # 5 beginnings and ends
    add(date(y,1,7)+T((0-date(y,1,7).weekday())%7),'beginnings',0)      # the first Monday from January 7
    if r=='US': add(nth(y,8,0,3),'beginnings',1)
    if r in('US','CA','GB','IE'): add(nth(y,9,0,1)+T(1),'beginnings',2)
    if r in('AU','NZ'): add(nth(y,2,0,1),'beginnings',1)
    if r=='US': add(nth(y,6,4,1),'endings')
    if r in('CA','GB','IE'): add(nth(y,6,4,-1),'endings')
    # 6 the four seasons
    if r and r not in MIDDLE:
        for name,m in (('spring',3),('summer',6),('autumn',9),('winter',12)):
            if r in SOUTH: m=(m+5)%12+1
            for k in range(2): add(date(y,m,1)+T(42*k+(11*y+17*k+5*m)%42),name,k)
    return o
_c={}
def occasion(d,r):
    if (d.year,r) not in _c:
        t={}
        for y in (d.year-1,d.year):
            for rank,x in enumerate(marked(y,r)):
                if x[0].year==d.year: t.setdefault(x[0],[]).append((rank,x))
        _c[d.year,r]={k:min(v,key=lambda z:z[0])[1] for k,v in t.items()}
    return _c[d.year,r].get(d)
def place(d,r):
    """(list, number in it, name) or None on an ordinary day"""
    o=occasion(d,r)
    if not o: return None
    _,l,p,n,y=o;P,N=LISTS[l]
    return l,(y*P+p)%N,n


def line(y,r):
    """Every marked day of a year: MMDD:list:number:name, set apart by |. The rest are ordinary."""
    o=[]
    for i in range((date(y+1,1,1)-date(y,1,1)).days):
        d=date(y,1,1)+T(i);p=place(d,r)
        if p: o.append(f"{d:%m%d}:{p[0]}:{p[1]}:{p[2] or ''}")
    return '|'.join(o)


if __name__=='__main__':
    regions=['US','CA','GB','IE','AU','NZ','ZA','AR','DE','SG','']
    out={'counts':{l:n for l,(p,n) in LISTS.items()},
         # In full where a person may want to read them, and the rest as sums.
         'read':{f'US {y}':line(y,'US') for y in range(2026,2032)},
         'sums':{r:[hashlib.sha256(line(y,r).encode()).hexdigest()[:16] for y in range(2026,2101)] for r in regions}}
    to=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','BibleAtlasTests','daily-fixtures.json')
    with open(to,'w') as f: json.dump(out,f,ensure_ascii=False,indent=1);f.write('\n')
