import sys
from pathlib import Path
dev=Path(__file__).resolve().parents[2]/'.dev'
sys.path.insert(0,str(dev/'lm'))
import litert_lm as lm

def load():
    return lm.Engine(str(dev/'gemma.litertlm'),backend=lm.Backend.CPU(thread_count=2),max_num_tokens=1024,cache_dir=str(dev))

def ask(engine,text):
    with engine.create_conversation() as c:
        return str(c.send_message(text,max_output_tokens=128))

if __name__=='__main__':
    with load() as engine:
        print(ask(engine,'Translate into Chinese only: Where can I buy a train ticket?'))
