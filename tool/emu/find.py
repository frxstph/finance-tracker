import re,sys
x=open(sys.argv[1],encoding='utf8',errors='replace').read()
for n in re.findall(r'<node [^>]*>',x):
    t=re.search(r' text="([^"]*)"',n)[1]; d=re.search(r'content-desc="([^"]*)"',n)[1]
    if sys.argv[2] in (t,d) or d.startswith(sys.argv[2]+'&#10;'):
        a=list(map(int,re.findall(r'\d+',re.search(r'bounds="([^"]*)"',n)[1])))
        print((a[0]+a[2])//2,(a[1]+a[3])//2); break
