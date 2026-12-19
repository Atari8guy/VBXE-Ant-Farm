import sys
sys.path.insert(0, '/home/claude/antfarm/tools')
from emu import Emu
e = Emu(seed=int(sys.argv[1])); e.labels()
run = e.load_xex('/home/claude/antfarm/build/ANTFARM.XEX'); e.start(run)
e.run_frames(250)
for i in range(2):
    e.consol=5; e.run_frames(3); e.consol=7; e.run_frames(3)
e.consol=6; e.run_frames(3); e.consol=7
while e.peek('phase')==0: e.run_frames(50)
print('battle at', e.frame)
tunduels=0; n=0
while True:
    e.run_frames(10); n+=1
    ph=e.peek('phase'); al=e.arr('col_alive',2)
    act=[i for i in range(32) if e.peek('a_act',i) and not e.peek('a_kind',i)]
    du=[i for i in act if e.peek('a_job',i)==6]
    tu=[i for i in du if e.peek('a_where',i)==1]
    inv=[i for i in act if e.peek('a_where',i)==1 and e.peek('a_tree',i)!=e.peek('a_col',i)]
    tunduels=max(tunduels,len(tu))
    if n%6==0: print(e.frame,'alive',al,'duels',len(du),'in-tunnel duels',len(tu),'invaders',len(inv))
    if n%12==0 and inv: e.render(f'/home/claude/antfarm/build/inv_{n:03d}.png')
    if ph!=1: print('end phase',ph,'alive',al,'frame',e.frame); break
    if n>600: print('TIMEOUT'); break
