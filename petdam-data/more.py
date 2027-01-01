"""build.py 결과에 휴게소와 지방자치단체 공공데이터(공공데이터포털, 이용허락범위 제한 없음)를 더한다. build.py 다음에 실행한다.
사용: python3 -I more.py 지역자료폴더 저장폴더
좌표가 없는 곳은 같은 시군구·같은 도로에서 건물번호가 30 이내(약 300m)로 가까운 곳이 있을 때만 그 좌표를 쓰고 e=1로 표시한다."""
import csv,glob,json,re,sys,collections as C
src,out=sys.argv[1:3]
def rd(k):
    b=open(glob.glob(f'{src}/{k}_*')[0],'rb').read()
    try:t=b.decode('utf-8-sig')
    except UnicodeDecodeError:t=b.decode('cp949','replace')
    return [{a.strip():re.sub(r'\s+',' ',v or '').strip() for a,v in r.items() if a} for r in csv.DictReader(t.splitlines())]
load=lambda n:json.load(open(f'{out}/{n}.json',encoding='utf-8'));P,V=load('places'),load('vets')
SI=[('서울특별시','서울'),('부산광역시','부산'),('대구광역시','대구'),('인천광역시','인천'),('광주광역시','광주광역시'),('대전광역시','대전'),('울산광역시','울산'),('세종특별자치시','세종'),('경기도','경기'),('강원도','강원'),('충청북도','충북|충청북'),('충청남도','충남|충청남'),('전라북도','전북|전라북'),('전라남도','전남'),('경상북도','경북|경상북'),('경상남도','경남|경상남'),('제주특별자치도','제주')]
def addr(a,si,gu=''):
    a=a.strip('? ,');pat=dict(SI)[si];a=re.sub(rf'^(?:{si}|(?:{pat})\S*)\s+','',a) if re.match(rf'^(?:{pat})\S*\s',a) else a
    return ' '.join(f'{si} {gu if gu and not a.startswith(gu) else ""} {a}'.split())
tel=lambda t:t if re.match(r'^[01][\d-]{6,}$',t) else ''
web=lambda u:u if re.match(r'https?://[^\s"<>]+$',u) else ''
def gu(a):w=a.split();return ' '.join(w[:2])
nm=lambda n:re.sub(r'\(.*?\)|[\s·,.&-]','',n).lower()
def road(a):
    m=re.search(r'(\S+(?:로|길))\s*(?:(\d+번길)\s*)?(\d+)(?:-\d+)?(?![\d번])',a);return m and (gu(a),m[1]+(m[2] or ''),int(m[3]))
N=[];NV=[]
def add(L,n,a,d,**k):L.append({**dict(n=n,a=a,d=d),**{x:y for x,y in k.items() if y not in('',None)}})
# 1. 고속도로 휴게소 반려견 놀이터: (이름, 시도 시군, 노선, 좌표)
R={'용인(강릉)':('경기도 용인시','영동선',37.246,127.2426),'덕평':('경기도 이천시','영동선',37.2413,127.3899),'충주(양평)':('충청북도 충주시','중부내륙선',37.0232,127.8392),'단양팔경(부산)':('충청북도 단양군','중앙선',36.9953,128.2874),'금왕(제천)':('충청북도 음성군','평택제천선',36.9691,127.5905),'화서(영덕)':('경상북도 상주시','당진영덕선',36.4443,127.925),'죽암(서울)':('충청북도 청주시','경부선',36.4968,127.4305),'서산(목포)':('충청남도 서산시','서해안선',36.7425,126.5655),'군산(서울)':('전라북도 군산시','서해안선',36.0189,126.797),'오수(완주)':('전라북도 임실군','순천완주선',35.5407,127.3104),'진주(부산)':('경상남도 진주시','남해선',35.16,128.1224),'신탄진(서울)':('대전광역시 대덕구','경부선',36.4255,127.4181),'매송(목포)':('경기도 화성시','서해안선',37.2646,126.8893),'매송(서울)':('경기도 화성시','서해안선',37.2653,126.8914),'마장':('경기도 이천시','중부선',37.2643,127.4065),'언양(서울)':('울산광역시 울주군','경부선',35.5983,129.1416),'천안삼거리(서울)':('충청남도 천안시','경부선',36.788,127.1729),'남한강':('경기도 양평군','중부내륙선',37.4828,127.4666),'평택':('경기도 평택시','평택제천선',37.0603,127.1052),'내린천':('강원도 인제군','서울양양선',37.9162,128.2875),'문경(창원)':('경상북도 문경시','중부내륙선',36.6204,128.1501),'치악(춘천)':('강원도 원주시','중앙선',37.2538,128.0488),'정읍(순천)':('전라북도 정읍시','호남선',35.6008,126.8625),'영천(포항)':('경상북도 영천시','대구포항선',36.0517,129.0429),'군위(부산)':('대구광역시 군위군','중앙선',36.2664,128.5753),'군위(춘천)':('대구광역시 군위군','중앙선',36.2658,128.5766),'진영(부산)':('경상남도 김해시','남해선',35.2778,128.7155)}
seen={}
for x in rd('15064250'):
    k=x['휴게소명'];c,l,la,lo=R[k];m=re.match(r'([^(]+)(?:\((.+)\))?',k);rule='놀이터: '+x['위치']
    if k in seen:seen[k]['r']+=f" / {x['위치']}({x['운영시간']})";continue
    add(N,m[1]+'휴게소'+(f' ({m[2]} 방향)' if m[2] else ''),f'{c} · {l}','2026-07',la=la,lo=lo,c='rest',k='휴게소 반려견 놀이터',h=x['운영시간'].replace('10시~21시','10:00~21:00'),o='' if x['휴장일']=='연중무휴' else x['휴장일'],r=rule);seen[k]=N[-1]
assert len(seen)==len(R)==27
# 2. 반려견 놀이터
for x in rd('15084468'):
    a=x['도로명주소'] or x['지번주소'];a=re.sub(r'^경기도 (?!고양시)','경기도 고양시 ',a);add(N,x['시설명'],a,'2026-05',la=float(x['위도']),lo=float(x['경도']),t=tel(x['전화번호']),c='play',k='반려견 놀이터')
for x in rd('15142285'):add(N,x['설치장소']+' 반려견 놀이터',x['소재지주소'],'2026-03',la=float(x['위도']),lo=float(x['경도']),t=tel(x['연락처']),c='play',k='반려견 놀이터',s=x['대상'].replace('+','·'),r=x['상세위치'],b=1 if '대형견' in x['대상'].replace('중소형견','') else '')
for x in rd('15143812'):add(N,x['시설명'].replace('공릉천반려견','공릉천 반려견').replace('조리읍캠프','조리읍 캠프'),x['소재지도로명주소'] or x['소재지지번주소'],'2026-05',la=float(x['위도']),lo=float(x['경도']),t=tel(x['관리부서전화번호']),c='play',k='반려견 놀이터',s='대형견·중소형견 공간 나뉨',r='맹견, 동물등록을 하지 않은 반려견은 입장 불가',b=1)
for x in rd('15160268'):add(N,x['공원명'],'서울특별시 동대문구 '+x['주소'],'2026-07',t=tel(x['전화번호']),c='play',k='반려견 놀이터',h=x['운영시간'],s='대형견·중소형견 공간 나뉨' if '대형견용' in x['면적'] else '',b=1 if '대형견용' in x['면적'] else '')
add(N,'미추홀구 반려동물 놀이터','인천광역시 미추홀구 학익동 산58-1','2026-11',c='play',k='반려견 놀이터',h='09:00~18:00 (입장 17:30까지)',s='중·대형견, 소형견 공간 나뉨',r='3월~11월에만 운영',b=1)
# 3. 시도·시군 동반 시설
G={'숙박':'stay','식음료':'eat','관광지':'trip','체험':'trip'}
for x in rd('15107763'):
    a=addr(x['주소'],'강원도')
    if x['구분']=='동물병원':add(NV,x['장소'],a,'2026-12',t=tel(x['전화번호']))
    elif x['구분'] in G:add(N,x['장소'],a,'2026-12',t=tel(x['전화번호']),c=G[x['구분']],k=x['구분'])
for x in rd('15121775'):
    z=x['소구분'];lim=x['입장 가능 반려동물 제한사항'];sp=x['반려동물 동행시 이용 가능 공간(실내_실외)'];c='play' if re.search('운동장',z) else {'식음료장':'eat','숙소':'stay'}.get(x['구분'],'trip')
    if re.search('스쿨|유치원|사진관',z) and '카페' not in z:continue
    w=re.search(r'\d+\s*kg\s*(?:이하|미만)',lim);al=re.search(r'모든 반려동물 입장 가능|제한\s?없음',lim) or lim=='없음'
    add(N,x['상호'],addr(x['주소'],'인천광역시',x['지역']),'2026-01',t=tel(x['전화번호']),c=c,k=z or x['구분'],h=x['이용시간'],o='' if x['휴무'] in('연중무휴','') else x['휴무'],s=w[0] if w else '모두 가능' if al else '',r=' / '.join(y for y in('' if al or w and len(lim)<12 else lim,sp and '이용 공간: '+sp) if y)[:120],u=web(x['웹사이트']),b=1 if al and not re.search('안거나|안고|케이지|유모차',lim+sp) else '')
G={'동반카페':'eat','전문 카페':'eat','동반음식점':'eat','숙박시설':'stay','동반공원(광장)':'trip','여가 인프라(산책길, 편의시설, 놀이터)':'trip'}
for x in rd('15144453'):
    if x['사업유형'] in G and '휴게소(서울' not in x['업체명']:add(N,x['업체명'],addr(x['주소'],'대전광역시',x['지역']),'2025-07',c='play' if '놀이터' in x['업체명'] else G[x['사업유형']],k=re.sub(r'\(.*','',x['사업유형']))
for x in rd('15143394'):
    n=x['시설명'];a=addr(x['도로명주소'],'전라남도')
    if '약국' in n:continue
    if '동물병원' in n:add(NV,n,a,'2025-05',t=tel(x['전화번호']),h=x['운영시간'],o=x['휴무일'])
    elif '놀이터' in n:add(N,n,a,'2025-05',t=tel(x['전화번호']),c='play',k='반려견 놀이터',h=x['운영시간'],o=x['휴무일'])
    else:add(N,n,a,'2025-05',t=tel(x['전화번호']),c='trip' if re.search('자연팜|정원$|나인투',n) else 'stay',k='반려동물 동반 시설')
for x in rd('15160393'):
    r=x['비고'];add(N,x['관광지명'],addr(x['주소'],'전라북도',x['구분']),'2026-07',t=tel(x['연락처']),c='trip',k='관광지',r=r if len(r)<90 and '선정' not in r and '열린관광' not in r else '')
for x in rd('15131816'):
    s=x['수용가능 반려동물'];add(N,x['상호명'],addr(x['소재지'],'충청남도'),'2026-08',t=tel(x['전화번호']),c={'숙박':'stay'}.get(x['구분'],'eat' if x['상세구분'] in('카페','한식','양식') else 'stay' if x['상세구분'] in('펜션','모텔') else 'trip'),k=x['상세구분'],s=s,u=web(x['홈페이지']),b=1 if '대형견' in s and '30kg' not in s else '')
for x in rd('15101152'):
    r=x['내방조건'];z=x['구분']
    if r=='불가능':continue
    add(N,x['장소'],addr(x['주소'],'경상남도'),'2026-09',c={'펜션':'stay','야영장/캠핑장':'stay','카페':'eat'}.get(z,'trip'),k=z,r=r)
for x in rd('15103199'):add(N,x['업체명'],x['주소'],'2022-08',t=tel(x['전화번호']),c='play' if re.search('놀이터|반려동물공원|테마파크',x['업체명']) else 'trip',k='반려동물 동반 관광지',h=x['이용시간'],u=web(x['홈페이지']))
# 4. 동물병원
for x in rd('15027997'):add(NV,x['업소명'],x['사업장소재지(도로명)'] or x['사업장소재지(지번)'],'2026-08',t=tel(x['전화번호']),la=float(x['위도']),lo=float(x['경도']))
for x in rd('15010715'):add(NV,x['상호'],x['소재지'],'2026-05')
for x in rd('15083129'):add(NV,x['업체명'],addr(x['소재지'],'울산광역시',x['시군구명']),'2026-11',t=tel(x['전화번호']))
# 합치기
idx=C.defaultdict(list)
for x in P+V+N+NV:
    r=road(x['a'])
    if r and 'la' in x:idx[r[:2]].append((r[2],x['la'],x['lo']))
def merge(L,new):
    have={(nm(x['n']),gu(x['a'])) for x in L};st=C.Counter()
    for x in new:
        k=(nm(x['n']),gu(x['a']))
        if k in have or not x['n']:st['이미 있음']+=1;continue
        have.add(k)
        if 'la' not in x:
            r=road(x['a']);c=r and sorted((abs(n-r[2]),la,lo) for n,la,lo in idx[r[:2]] if abs(n-r[2])<=30)
            if c:x.update(la=c[0][1],lo=c[0][2],e=1)
        else:x.update(la=round(x['la'],5),lo=round(x['lo'],5))
        if 'la' in x:assert 33<=x['la']<=39 and 124<=x['lo']<=132,x
        st['정확' if 'la' in x and 'e' not in x else '가까운 번지' if 'e' in x else '주소만']+=1;L.append(x)
    return st
print('장소',merge(P,N),'병원',merge(V,NV))
# 옛 자료의 고속도로 휴게소 놀이터: 도로공사 최신 명단과 겹치거나(명단 쪽을 씀) 명단에 없는 곳은 뺀다. 가평은 도로공사가 아닌 민자 구간이라 남긴다.
old=[x for x in P if x['c']!='rest' and re.search(r'휴게소.*(놀이터|운동장)',x['n'])];print('옛 휴게소',[x['n'] for x in old])
P=[x for x in P if x not in old or x['n'].startswith('가평')]
for x in P:
    if x in old:x['c']='rest'
    if x['c']=='trip' and re.search('(반려|애견|강아지).*(놀이터|운동장)',x['n']):x['c']='play'
for n,L in(('places',P),('vets',V)):
    L.sort(key=lambda r:(r['a'],r['n']));bad=[x['a'] for x in L if not any(x['a'].startswith(s) for s,_ in SI)];print(n,len(L),C.Counter(x.get('c','') for x in L),'대형견',sum('b' in x for x in L),'주소이상',bad[:5])
    open(f'{out}/{n}.json','w',encoding='utf-8').write('[\n'+',\n'.join(json.dumps(r,ensure_ascii=False,separators=(',',':')) for r in L)+'\n]\n')
