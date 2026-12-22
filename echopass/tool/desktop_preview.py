"""Small Windows interaction preview. Local LiteRT inference."""
import ast
import json
import re
import sqlite3
import tkinter as tk
from pathlib import Path
from build_city_pack import build, sql

root = Path(__file__).resolve().parents[1]
presets = json.loads((root/'assets/data/presets.json').read_text('utf8'))['en']
source = (root/'packages/echo_ui/lib/dialogue.dart').read_text('utf8')
cards = ast.literal_eval(source.split('const cards = ',1)[1].split('};',1)[0]+'}')
pack = root/'build/samples/tokyo.sqlite'
if not pack.exists():
    build(root/'tool/fixtures/tokyo.json',pack)
bg, panel, mint, white, dim = '#10171c','#1e2c32','#80eac9','#f2f8f6','#afbfbe'
app = tk.Tk()
app.title('EchoPass   ·   Windows 交互预览')
app.configure(bg=bg)
app.geometry('820x650')
app.minsize(750,590)
font = 'Microsoft YaHei UI'

def label(parent,text,size=11,color=white,bold=False):
    w = tk.Label(parent,text=text,bg=parent['bg'],fg=color,anchor='w',
                 font=(font,size,'bold' if bold else 'normal'),justify='left',wraplength=490)
    w.pack(fill='x',pady=5)
    return w

def button(parent,title,action,active=False,side='top'):
    w = tk.Button(parent,text=title,command=action,relief='flat',bd=0,
                  bg=mint if active else panel,fg=bg if active else white,
                  activebackground='#5dd1b0',activeforeground=bg,cursor='hand2',
                  font=(font,11,'bold'),padx=13,pady=8)
    w.pack(side=side,fill='x',pady=4,padx=3,expand=side=='left')
    return w

def frame(parent,color=bg,pad=0):
    w=tk.Frame(parent,bg=color,padx=pad,pady=pad)
    w.pack(fill='x',pady=5)
    return w

def clear(w):
    for child in w.winfo_children():
        child.destroy()

nav=tk.Frame(app,bg='#152126',padx=15,pady=22,width=185)
nav.pack(side='left',fill='y')
nav.pack_propagate(False)
label(nav,'EchoPass',17,mint,True)
label(nav,'旅行沟通助手',10,dim)
menu=frame(nav,nav['bg'])
state=label(nav,'Gemma 4 E2B',9,dim)
body=tk.Frame(app,bg=bg,padx=26,pady=16)
body.pack(fill='both',expand=True)

def page(title):
    clear(body)
    for name,b in buttons.items():
        b.configure(bg=mint if name==title else panel,fg=bg if name==title else white)
    label(body,title,21,white,True)

def show(text):
    top=tk.Toplevel(app,bg=bg)
    top.title('大字展示')
    top.geometry('710x390')
    top.bind('<Escape>',lambda _:top.destroy())
    tk.Label(top,text=text,font=(font,25,'bold'),wraplength=650,bg=bg,fg=white).pack(expand=True)
    button(top,'返回   Esc',top.destroy,True)

def adjust(key='nights'):
    page('面对面对话')
    label(body,'选择示例场景   /   更改数值后可点击大字展示',10,dim)
    row=frame(body)
    for k,title in [('nights','酒店'),('people','人数'),('steak_doneness','熟度'),('time','时间')]:
        button(row,title,lambda k=k:adjust(k),key==k,'left')
    box=frame(body,panel,14)
    question,translation={
        'nights':('How many nights will you stay?','您准备住几晚？'),
        'people':('How many people?','请问几位？'),
        'steak_doneness':('How would you like your steak?','牛排您要几分熟？'),
        'time':('What time works for you?','您几点方便？')}[key]
    label(box,question,11,dim)
    label(box,translation,16,white,True)
    d=presets[key]
    opts=d.get('options')
    v=d.get('default_index',d.get('default'))
    row=frame(body)
    def change(delta):
        nonlocal v
        v=max(d.get('min',0),min(len(opts)-1 if opts else d['max'],v+delta*d.get('step',1)))
        if opts:
            zh,en=opts[v]['zh'],opts[v]['target']
        else:
            value=f'{v//60:02}:{v%60:02}' if key=='time' else str(v)
            zh=value if key=='time' else value+d['unit_zh']
            en=d['template_singular' if v==1 else 'template_plural'].replace('{value}',value)
        current.configure(text=zh)
        target.configure(text=en)
    button(row,'−',lambda:change(-1),False,'left')
    current=tk.Label(row,width=12,bg=bg,fg=mint,font=(font,15,'bold'))
    current.pack(side='left')
    button(row,'＋',lambda:change(1),False,'left')
    target=label(body,'',15,mint,True)
    change(0)
    button(body,'大字展示',lambda:show(target['text']),True)
    label(body,'快捷回复',10,dim)
    row=frame(body)
    button(row,'请再说一遍',lambda:show('Could you repeat that?'),False,'left')
    button(row,'请说慢一点',lambda:show('Could you speak more slowly?'),False,'left')

def phrases():
    page('旅行快说')
    label(body,'选择场景，双击任意短句查看英文大字。',10,dim)
    choice=tk.StringVar(value=next(iter(cards)))
    picker=tk.OptionMenu(body,choice,*cards,command=lambda _:refresh())
    picker.configure(bg=panel,fg=white,font=(font,12),highlightthickness=0)
    picker.pack(fill='x')
    lst=tk.Listbox(body,bg=panel,fg=white,font=(font,12),bd=0,highlightthickness=0,
                   selectbackground=mint,selectforeground=bg,height=11)
    lst.pack(fill='x',pady=10)
    def refresh():
        lst.delete(0,'end')
        for zh,en in cards[choice.get()]:
            lst.insert('end','  '+zh)
        lst.selection_set(0)
        update()
    def update(*_):
        if lst.curselection():
            target.configure(text=cards[choice.get()][lst.curselection()[0]][1])
    target=label(body,'',12,mint)
    lst.bind('<<ListboxSelect>>',update)
    lst.bind('<Double-1>',lambda _:show(target['text']))
    button(body,'大字展示',lambda:show(target['text']),True)
    refresh()

def guide():
    page('离线随身导游')
    label(body,'东京   /   测试知识包   ·   仅展示本地检索原文',10,mint)
    query=tk.Entry(body,font=(font,13),bg=panel,fg=white,insertbackground=mint,relief='flat')
    query.pack(fill='x',ipady=10,pady=10)
    def search(q=None):
        if q:
            query.delete(0,'end')
            query.insert(0,q)
        db=sqlite3.connect(pack.as_uri()+'?mode=ro',uri=True)
        try:
            terms=[t for t, in db.execute('SELECT term FROM city_terms') if t in query.get()]
            match=' OR '.join('"'+t+'"' for t in terms)
            hits=db.execute(sql('search'),(match,'jp-tokyo',3)).fetchall() if terms else []
            result.configure(text='\n\n'.join(h[1]+'\n'+h[2] for h in hits) or '样包没有匹配资料，请尝试下方示例。')
        finally:
            db.close()
    query.bind('<Return>',lambda _:search())
    button(body,'搜索东京样包',search,True)
    row=frame(body)
    for term in ['羽田机场进城','新宿拉面','购物退税']:
        button(row,term,lambda t=term:search(t),False,'left')
    result=label(frame(body,panel,14),'',12)
    search('羽田机场进城')

def profile():
    page('随身资料卡')
    label(body,'酒店地址   ·   虚构示例，编辑仅在当前页有效',10,mint)
    fields=[]
    for name,value in [('酒店名称','Example Hotel'),('详细地址','123 Sample Street, Tokyo')]:
        label(body,name,11,dim)
        e=tk.Entry(body,font=(font,13),bg=panel,fg=white,insertbackground=mint,relief='flat')
        e.insert(0,value)
        e.pack(fill='x',ipady=9)
        fields.append(e)
    button(body,'给对方看',lambda:show('Please take me to this address.\n\n'+'\n'.join(e.get() for e in fields)),True)

from concurrent.futures import ThreadPoolExecutor
pool=ThreadPoolExecutor(max_workers=1)
engine=None
idle=None
pending=None

def release():
    global engine
    if engine is not None:
        engine.close()
        engine=None

def infer(prompt):
    global engine
    import local_ai
    if engine is None:
        engine=local_ai.load()
    return local_ai.ask(engine,prompt) if prompt else ''

def sleep_model():
    pool.submit(release)
    state.configure(text='模型休眠 · 按需加载')

def request(prompt,output):
    global pending,idle
    if pending is not None:
        output.configure(text='请等待上一条推理完成')
        return
    if idle:
        app.after_cancel(idle)
    state.configure(text='Gemma · 推理中' if prompt else 'Gemma · 加载中')
    pending=pool.submit(infer,prompt)
    def poll():
        global pending,idle
        if not pending.done():
            app.after(100,poll)
            return
        try:
            answer=pending.result()
            state.configure(text='Gemma 4 E2B · 就绪')
        except Exception as exc:
            state.configure(text='推理失败')
            answer=str(exc)[:160]
        pending=None
        if output.winfo_exists():
            output.configure(text=answer or '模型已加载，请输入问题。')
        idle=app.after(120000,sleep_model)
    poll()

def ai():
    page('本地 AI')
    label(body,'Gemma 4 E2B   /   离线文字推理',11,mint)
    entry=tk.Text(body,height=3,font=(font,13),bg=panel,fg=white,insertbackground=mint,relief='flat',wrap='word')
    entry.pack(fill='x',pady=12)
    entry.insert('1.0','Where can I buy a train ticket?')
    row=frame(body)
    out=label(frame(body,panel,14),'',12)
    def submit(task):
        text=entry.get('1.0','end').strip()
        if not text or len(text)>400:
            out.configure(text='请输入 1 至 400 字')
            return
        out.configure(text='正在本机生成…')
        request(task+'\n'+text,out)
    for name,task in [('中英互译','中英互译，只输出译文：'),('建议回复','给出两条简短的中英双语回复建议：'),('问答','用中文简短回答，不编造实时数据：')]:
        button(row,name,lambda t=task:submit(t),name=='中英互译','left')
    button(body,'大字展示',lambda:show(out['text']))
    if pending is None:
        request('',out)

buttons={name:button(menu,name,fn) for name,fn in [('本地 AI',ai),('面对面对话',adjust),('旅行快说',phrases),('随身资料卡',profile),('离线随身导游',guide)]}
if __name__=='__main__':
    import sys
    if '--test' in sys.argv:
        app.withdraw()
        for fn in (adjust,phrases,profile,guide):
            fn()
            app.update_idletasks()
        print(sum(map(len,cards.values())), 'phrases; four pages rendered')
        app.destroy()
    else:
        ai()
        app.mainloop()
        pool.submit(release)
        pool.shutdown()
