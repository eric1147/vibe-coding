"""공공데이터포털 15111389(한국문화정보원, 이용허락범위 제한 없음) CSV에서 동물병원과 동반 가능한 장소만 뽑는다.
사용: python3 -I build.py 받은파일.csv 저장폴더"""
import csv,json,sys,re,collections
src,out=sys.argv[1:3];V=lambda s:'' if s.strip() in('정보없음','해당없음','없음','') else s.strip()
def one(x):
    try:la,lo=round(float(x['위도']),5),round(float(x['경도']),5)
    except ValueError:return None
    if not(33<=la<=39 and 124<=lo<=132):return None
    return la,lo
def big(s,r):
    """대형견이 걸어서 들어갈 수 있는 곳: 크기 제한이 없거나 대형견이 된다고 적혀 있고, 안거나 태워야 하거나 몸무게 제한이 있는 곳은 뺀다"""
    ok=s.startswith('모두 가능') or '대형' in s or s in('15kg 이상','35kg 미만','45kg 이하')
    return ok and not re.search(r'안고|안아|안거|안기|케이지|이동장|유모차|가방|캐리어|kg|대형견 입장 불가|초대형견 입실 불가',r,re.I)
CAT={'카페':'eat','식당':'eat','여행지':'trip','펜션':'stay','호텔':'stay','박물관':'show','미술관':'show','문예회관':'show'}
vet={};plc={}
for x in csv.DictReader(open(src,encoding='utf-8-sig')):
    c=x['카테고리3'];p=one(x)
    if not p or c!='동물병원' and(c not in CAT or x['반려동물 동반 가능정보']!='Y'):continue
    ad=(x['도로명주소'] or x['지번주소']).strip();k=(re.sub(r'\s','',x['시설명']),ad);tel=x['전화번호'].strip();tel=tel if re.match(r'^[01][\d-]{6,}$',tel) else ''
    r=dict(n=x['시설명'].strip(),a=ad,la=p[0],lo=p[1],t=tel,h=V(x['운영시간']),o=V(x['휴무일']),d=x['최종작성일'])
    if c!='동물병원':
        url=V(x['홈페이지']);rule=x['반려동물 제한사항'].strip()
        r.update(c=CAT[c],k=V(x['기본 정보_장소설명']) or c,s=V(x['입장 가능 동물 크기']),r='' if rule in('해당없음','제한사항 없음') else rule,f=V(x['애견 동반 추가 요금']),u=url if re.match(r'https?://[^\s"<>]+$',url) else '',b=1 if big(x['입장 가능 동물 크기'].strip(),rule) else '')
    T=vet if c=='동물병원' else plc
    if k not in T or r['d']>T[k]['d']:T[k]=r
for n,T in(('vets',vet),('places',plc)):
    l=[{k:v for k,v in r.items() if v!=''} for r in sorted(T.values(),key=lambda r:(r['a'],r['n']))];assert len(l)>1000
    open(f'{out}/{n}.json','w',encoding='utf-8').write('[\n'+',\n'.join(json.dumps(r,ensure_ascii=False,separators=(',',':')) for r in l)+'\n]\n');print(n,len(l),collections.Counter(r.get('c','') for r in l),sum('t' in r for r in l),'대형견',sum('b' in r for r in l))
