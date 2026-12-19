import sys, time, pickle
sys.path.insert(0, '/home/claude/antfarm/tools')
from emu import Emu
mode = int(sys.argv[1]); frames = int(sys.argv[2]); every = int(sys.argv[3]); tag = sys.argv[4]
e = Emu(seed=int(sys.argv[5]) if len(sys.argv) > 5 else 1)
e.labels()
run = e.load_xex('/home/claude/antfarm/build/ANTFARM.XEX')
e.start(run)
e.run_frames(250)
for i in range(mode):   # SELECT presses to change mode
    e.consol = 5; e.run_frames(3); e.consol = 7; e.run_frames(3)
e.consol = 6; e.run_frames(3); e.consol = 7
e.run_frames(60)
t = time.time()
done = 0
while done < frames:
    e.run_frames(every); done += every
    ants = sum(e.arr('a_act', 32))
    dug = e.peekw('dug')
    ph = e.peek('phase')
    work = e.arr('col_work', 2); food = e.arr('col_food', 2); brood = e.arr('col_brood', 2)
    nodes = e.peek('n_count')
    b = sorted(e.busy[-every:])
    print(f'f{done:6d} ants {ants:2d} dug {dug:4d} ({dug*100//2880}%) ph {ph} alive {e.arr('col_alive',2)} work {work} brood {brood} food {food} nodes {nodes} nurs {e.arr('col_nurs',2)} st {e.arr('col_stores',2)} front {e.arr('col_front',2)} busy med {b[len(b)//2]} max {b[-1]}  {time.time()-t:.0f}s', flush=True)
    e.render(f'/home/claude/antfarm/build/{tag}_{done:06d}.png')
