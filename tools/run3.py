import sys
sys.path.insert(0, '/home/claude/antfarm/tools')
from emu import Emu
e = Emu(seed=int(sys.argv[1])); e.labels()
run = e.load_xex('/home/claude/antfarm/build/ANTFARM.XEX'); e.start(run)
e.run_frames(250)
for i in range(2):
    e.consol=5; e.run_frames(3); e.consol=7; e.run_frames(3)
e.consol=6; e.run_frames(3); e.consol=7
while e.peek('phase')==0: e.run_frames(20)
print('battle at frame', e.frame)
n=0; last=None
while n < 60:
    e.run_frames(25); n+=1
    ph=e.peek('phase'); al=e.arr('col_alive',2)
    jobs=[e.peek('a_job',i) for i in range(32) if e.peek('a_act',i)]
    print(e.frame, 'phase',ph,'alive',al,'jobs',{j:jobs.count(j) for j in set(jobs)})
    if n%4==0 or ph!=last: e.render(f'/home/claude/antfarm/build/bt_{n:03d}.png')
    last=ph
    if ph==0 and n>3: break
