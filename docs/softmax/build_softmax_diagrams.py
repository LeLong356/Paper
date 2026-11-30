"""Build editable draw.io pages and matching SVG/PNG previews. No RTL changes."""
from pathlib import Path
import xml.etree.ElementTree as ET
import html
import math
from PIL import Image, ImageDraw, ImageFont

OUT=Path(__file__).resolve().parent
FONT=Path('C:/Windows/Fonts/arial.ttf')
BOLD=Path('C:/Windows/Fonts/arialbd.ttf')
COLORS={'seq':('#eaf2ff','#315d98'),'comb':('#e8f7ef','#287556'),
        'memory':('#fff3db','#996825'),'control':('#f1eafd','#7551a1'),
        'note':('#f5f7fa','#728092'),'io':('#e5f3f8','#24677b')}

class Page:
    def __init__(self,name,slug,w,h):
        self.name,self.slug,self.w,self.h=name,slug,w,h
        self.nodes=[]; self.edges=[]; self.labels=[]
    def box(self,id,x,y,w,h,title,lines,kind='seq',size=17):
        self.nodes.append(dict(id=id,x=x,y=y,w=w,h=h,title=title,lines=lines,kind=kind,size=size))
    def edge(self,source,target,points,control=False):
        self.edges.append(dict(source=source,target=target,points=points,control=control))
    def label(self,x,y,text,size=16): self.labels.append((x,y,text,size))

p=Page('01 Datapath','softmax_01_datapath',1740,1370)
p.box('title',40,25,1660,110,'SOFTMAX — DATAPATH / INT32 → INT8',[
    'Reference build: input scale = 1, MAX_LENGTH = 32, COUNT_WIDTH = 6',
    'Blue: clocked logic | Green: combinational logic | Yellow: storage and sum | Purple: control'], 'note',18)
p.box('input',40,200,300,190,'Matrix product input',[
    'in_data[31:0] — signed INT32', 'in_valid[0] → / ← in_ready[0]',
    'start[0], row_length[C−1:0]', 'One score per input handshake'], 'io')
p.box('row',450,180,300,230,'softmax_row_max',[
    'IN: in_data[31:0] INT32', 'Store row and track maximum',
    'OUT: diff_data[32:0] INT33', 'diff_valid[0], done[0]',
    'max_value[31:0] INT32', 'Subtract max after row capture'])
p.box('convert',860,200,300,190,'int33_to_bf16',[
    'IN: in_data[32:0] INT33', 'Normalize and round (RNE)',
    'OUT: out_bf16[15:0] BF16', 'Combinational logic'], 'comb')
p.box('vexp',1270,200,400,190,'VEXP in softmax_exp',[
    'bf_q → exps_stage → exps_q',
    'vexp_finish (px) → exp_data BF16',
    'Two registered valid and last stages'], 'seq')
p.edge('input','row',[(340,280),(450,280)])
p.edge('row','convert',[(750,280),(860,280)])
p.edge('convert','vexp',[(1160,280),(1270,280)])
p.label(355,255,'32 bit'); p.label(770,255,'33 bit'); p.label(1180,255,'16 bit')
p.box('sum',1270,540,400,350,'softmax_sum + exp_buffer',[
    'IN: exp_data[15:0] BF16', 'exp_valid[0], exp_last[0]',
    'exp_buffer: 32 × 16 bit', 'Accumulate after row capture',
    'BF16 → FP32 ({data,16\'b0})', 'fp32_add_positive: 6 stages',
    'accumulator[31:0] FP32', 'OUT: sum_fp32[31:0], sum_valid[0]',
    'READ: read_index[C−1:0] →', 'read_data[15:0] BF16 (sync read)'], 'memory')
p.edge('vexp','sum',[(1470,390),(1470,540)])
p.label(1490,445,'exp_data[15:0] BF16')
p.label(1490,472,'exp_valid / exp_last: 1 bit')
p.box('cast',860,540,300,170,'Numerator expansion',[
    'read_data[15:0] BF16', '→ {read_data,16\'b0}',
    'div_numerator[31:0] FP32', 'read_index = div_index'], 'comb')
p.edge('sum','cast',[(1270,610),(1160,610)])
p.label(1175,585,'16 bit')
p.box('sumreg',860,790,300,150,'sum_reg in softmax',[
    'Capture when sum_valid = 1', 'Hold the FP32 row sum',
    'Shared denominator for the row'])
p.edge('sum','sumreg',[(1270,850),(1160,850)])
p.label(1180,825,'32 bit')
p.box('div',450,680,300,230,'fp32_div_positive',[
    'IN: numerator[31:0] FP32', 'denominator[31:0] FP32',
    'in_valid[0] / in_ready[0]', 'OUT: result[31:0] FP32',
    'out_valid[0]', 'Iterative binary division'])
p.edge('cast','div',[(860,620),(600,620),(600,680)])
p.label(650,590,'FP32 numerator')
p.edge('sumreg','div',[(860,850),(750,850)])
p.label(770,815,'Denom.')
p.box('prob',40,680,300,230,'Probability register',[
    'In softmax.sv', 'probability_fp32[31:0]',
    'probability_valid[0]', 'probability_last[0]',
    'Capture the divider result'])
p.edge('div','prob',[(450,770),(340,770)])
p.label(355,740,'32 bit')
p.box('quant',40,1040,300,220,'fp32_to_int8',[
    'IN: in_data[31:0] FP32', 'in_valid[0]',
    '×127 → RNE FP32', '→ RNE integer → clamp 0…127',
    'OUT: out_data[7:0] signed INT8', 'out_valid[0], three-stage pipeline'],size=16)
p.edge('prob','quant',[(190,910),(190,1040)])
p.label(210,965,'FP32 / 32 bit + valid')
p.box('output',450,1040,300,220,'OUTPUT / softmax.sv',[
    'out_data[7:0] — signed INT8', 'Code range: 0 to 127',
    'out_valid: result available', 'out_last: final result',
    'done[0] = out_valid & out_last', 'Capture each valid output'], 'io',16)
p.edge('quant','output',[(340,1135),(450,1135)])
p.label(365,1105,'8 bit')
p.box('control',860,1030,810,240,'Top-level controller in softmax.sv',[
    'IDLE → WAIT_SUM → READ_NUMERATOR → DIV_REQUEST → DIV_WAIT',
    'More elements: return to READ_NUMERATOR. Final element: QUANTIZE_WAIT → COMPLETE.',
    'read_index selects the numerator. sum_reg holds the denominator throughout division.',
    'The last tag follows the INT8 pipeline. done marks the final valid result.',
    'ready stays low until the row completes.',
    'S = 32: routed WNS = −0.061 ns at a 5 ns target.'], 'control',17)
p.box('validnote',450,435,710,100,'Stream control',[
    'diff_valid and row_last follow the data through both VEXP stages.',
    'softmax_exp.done marks the final exponential. Top-level done marks the final INT8.'], 'note',16)

q=Page('02 Interfaces','softmax_02_interfaces',1740,1430)
q.box('title',40,25,1660,100,'Module interfaces',[
    'Reference build: C = COUNT_WIDTH = 6. Each control signal is one bit.',
    'Signal notation: name[W] denotes a bus of W bits.'],'note',18)
cards=[
('softmax','IN: clk, rst_n, start; row_length[C]\nin_data[32] INT32; in_valid\nOUT: ready; in_ready\nout_data[8] signed INT8 (0…127)\nout_valid; out_last; done\nTop FSM, front end, divider and quantizer','control'),
('softmax_exp_sum','IN: clk, rst_n, start; row_length[C]\nin_data[32] INT32; in_valid\nread_index[C]\nOUT: ready; in_ready; sum_valid\nsum_fp32[32] FP32; read_data[16] BF16\nExponential and sum wrapper','seq'),
('softmax_exp','IN: clk, rst_n, start; row_length[C]\nin_data[32] INT32; in_valid\nOUT: in_ready; done; exp_valid\nmax_value[32] INT32\nexp_data[16] BF16\nRow maximum, conversion and exponential pipeline','seq'),
('softmax_row_max','IN: clk, rst_n, start; row_length[C]\nin_data[32] INT32; in_valid\nOUT: in_ready; done; diff_valid\nmax_value[32] INT32\ndiff_data[33] INT33\nrow_buffer[32][32]','seq'),
('int33_to_bf16','IN: in_data[33] signed INT33\nOUT: out_bf16[16] BF16\nBF16: sign 1 | exponent 8 | fraction 7\nRNE: nearest, ties to even\nCombinational datapath\nValid supplied by the wrapper','comb'),
('vexp','IN: x_in[16] BF16\nOUT: exp_out[16] BF16\nexps_stage: 16-bit intermediate and three flags\npx: exps_in[7] → p_out[7]\nApproximate exponential with underflow to zero\nStandalone combinational VEXP','comb'),
('softmax_sum','IN: clk, rst_n, start; row_length[C]\nexp_data[16] BF16; exp_valid; exp_last\nread_index[C]\nOUT: ready; sum_valid\nsum_fp32[32] FP32; read_data[16] BF16\nexp_buffer[32][16] and FP32 adder','memory'),
('fp32_add_positive','IN: clk, rst_n; in_valid\na[32] FP32; b[32] FP32\nOUT: in_ready; out_valid\nresult[32] FP32\nNonnegative FP32 addition with RNE\n6 stages: accept at k, output after edge k+5','seq'),
('fp32_div_positive','IN: clk, rst_n; in_valid\nnumerator[32] FP32\ndenominator[32] FP32\nOUT: in_ready; out_valid; result[32] FP32\nIterative division: 26 quotient bits plus sticky\nNormal result 31 cycles after acceptance','seq'),
('fp32_to_int8','IN: clk, rst_n; in_valid\nin_data[32] FP32\nOUT: out_data[8] signed INT8; out_valid\nFP32_RNE(p×127) → integer_RNE\nClamp to [0, 127] in a three-stage pipeline\nAccept one input per valid cycle','seq'),
('Completion signals','softmax_exp.done marks the last exponential\nDrives softmax_sum.exp_last\nsoftmax_sum.sum_valid marks the final FP32 sum\nout_valid and out_last mark the final INT8\nsoftmax.done = out_valid && out_last\ndone pulses once per completed output row','control'),
('Numeric formats and memory','Scores: signed INT32. Differences: signed INT33.\nBF16: 16 bit; FP32: 32 bit\nBF16→FP32: {value,16\'b0}, chính xác\nread_index: C bits, synchronous read\nHold the row in exp_buffer until division completes\nSee the utilization report for physical BRAM usage','note')]
for i,(title,body,kind) in enumerate(cards):
    col=i%3; row=i//3
    q.box('card'+str(i),40+560*col,155+310*row,530,280,title,body.split('\n'),kind,17)

r=Page('03 Hierarchy and control','softmax_03_control',1740,1230)
r.box('title',40,25,1660,100,'Module hierarchy and top-level FSM',[
    'One active row at a time. Input scale = 1.',
    'State transitions below describe the top-level softmax controller.'],'note',18)
r.box('hier',40,160,760,510,'Instance hierarchy',[
    'softmax.sv',
    '  u_front : softmax_exp_sum',
    '    u_exp : softmax_exp',
    '      u_row : softmax_row_max',
    '      u_convert : int33_to_bf16',
    '      u_exps : exps_stage',
    '      u_finish : vexp_finish → u_px : px',
    '    u_sum : softmax_sum',
    '      u_add : fp32_add_positive',
    '  u_div : fp32_div_positive',
    '  u_quantize : fp32_to_int8',
    'The top holds sum_reg and probability_fp32.'], 'note',23)
r.box('protocol',40,720,760,430,'Row protocol',[
    '1. When ready is high, present start and a valid row_length.',
    '2. Transfer one INT32 on each edge with in_valid and in_ready.',
    '3. Subtract max, compute exponentials, sum and divide.',
    '4. Each out_valid carries one INT8 in input order.',
    '5. Final result: out_valid = out_last = done = 1.',
    '6. ready returns high for the next row.',
    '',
    'The receiver must accept every valid output.',
    'Setting rst_n low aborts the active row.',
    'S = 32: routed WNS = −0.061 ns at 5 ns.'], 'io',20)
r.box('idle',1000,170,520,90,'IDLE',['Accept a valid start when the front end is ready.'],'control',17)
r.box('wait',1000,300,520,82,'WAIT_SUM',['On sum_valid, capture sum_fp32 in sum_reg.'],'control',18)
r.box('read',1000,421,520,83,'READ_NUMERATOR',['Read the numerator at div_index synchronously.'],'control',18)
r.box('request',1000,541,520,83,'DIV_REQUEST',['Assert div_in_valid until div_in_ready.'],'control',18)
r.box('waitdiv',1000,678,520,110,'DIV_WAIT',['On div_out_valid, capture the quotient and last tag.',
    'More elements: increment div_index and read again.'],'control',17)
r.box('quantwait',1000,830,520,100,'QUANTIZE_WAIT',['Wait for scaled_last = 1 in the INT8 pipeline.'],'control',18)
r.box('complete',1000,1000,520,110,'COMPLETE',['Final INT8 valid: out_last = done = 1.', 'Keep ready low. Return to IDLE on the next edge.'],'control',18)
for a,b,y1,y2 in [('idle','wait',260,300),('wait','read',382,421),('read','request',504,541),('request','waitdiv',624,678),('waitdiv','quantwait',788,830),('quantwait','complete',930,1000)]:
    r.edge(a,b,[(1260,y1),(1260,y2)],True)
r.label(1280,285,'valid start'); r.label(1280,390,'sum_valid')
r.label(1280,640,'div_in_ready'); r.label(1280,795,'div_out_valid and final element')
r.edge('waitdiv','read',[(1000,735),(900,735),(900,462),(1000,462)],True)
r.label(815,600,'more',16)
r.edge('complete','idle',[(1520,1050),(1650,1050),(1650,215),(1520,215)],True)
r.label(1550,600,'to IDLE',16)

pages=[p,q,r]
mxfile=ET.Element('mxfile',host='app.diagrams.net',modified='2026-11-03T00:00:00.000Z',agent='Softmax RTL documentation',version='24.7.17',type='device')

def render(page):
    diagram=ET.SubElement(mxfile,'diagram',id=page.slug,name=page.name)
    model=ET.SubElement(diagram,'mxGraphModel',dx=str(page.w),dy=str(page.h),grid='1',gridSize='10',guides='1',tooltips='1',connect='1',arrows='1',fold='1',page='1',pageScale='1',pageWidth=str(page.w),pageHeight=str(page.h),math='0',shadow='0')
    root=ET.SubElement(model,'root'); ET.SubElement(root,'mxCell',id='0'); ET.SubElement(root,'mxCell',id='1',parent='0')
    svg=ET.Element('svg',xmlns='http://www.w3.org/2000/svg',width=str(page.w),height=str(page.h),viewBox=f'0 0 {page.w} {page.h}')
    ET.SubElement(svg,'rect',width='100%',height='100%',fill='white')
    img=Image.new('RGB',(page.w,page.h),'white'); draw=ImageDraw.Draw(img)
    nodes={n['id']:n for n in page.nodes}
    # Draw edges behind nodes; exact endpoints and bend points are shared.
    for i,e in enumerate(page.edges):
        pts=e['points']; color='#7551a1' if e['control'] else '#344a60'
        a,b=nodes[e['source']],nodes[e['target']]
        exitx=(pts[0][0]-a['x'])/a['w']; exity=(pts[0][1]-a['y'])/a['h']
        entryx=(pts[-1][0]-b['x'])/b['w']; entryy=(pts[-1][1]-b['y'])/b['h']
        style=f'edgeStyle=orthogonalEdgeStyle;rounded=0;html=1;endArrow=block;strokeWidth=2;strokeColor={color};exitX={exitx};exitY={exity};entryX={entryx};entryY={entryy};'
        cell=ET.SubElement(root,'mxCell',id='edge'+str(i),style=style,edge='1',parent='1',source=e['source'],target=e['target'])
        geo=ET.SubElement(cell,'mxGeometry',relative='1',**{'as':'geometry'})
        if len(pts)>2:
            arr=ET.SubElement(geo,'Array',**{'as':'points'})
            for x,y in pts[1:-1]: ET.SubElement(arr,'mxPoint',x=str(x),y=str(y))
        ET.SubElement(svg,'polyline',points=' '.join(f'{x},{y}' for x,y in pts),fill='none',stroke=color,**{'stroke-width':'2'})
        draw.line(pts,fill=color,width=2)
        x,y=pts[-1]; px,py=pts[-2]; ang=math.atan2(y-py,x-px)
        tri=[(x,y),(x-12*math.cos(ang)+5*math.sin(ang),y-12*math.sin(ang)-5*math.cos(ang)),(x-12*math.cos(ang)-5*math.sin(ang),y-12*math.sin(ang)+5*math.cos(ang))]
        ET.SubElement(svg,'polygon',points=' '.join(f'{xx},{yy}' for xx,yy in tri),fill=color); draw.polygon(tri,fill=color)
    for n in page.nodes:
        x,y,w,h=n['x'],n['y'],n['w'],n['h']; size=n['size']; fill,stroke=COLORS[n['kind']]
        body='<div style="font-weight:bold;font-size:21px;margin-bottom:10px">'+html.escape(n['title'])+'</div>'+'<br>'.join(html.escape(t) for t in n['lines'])
        style=f'rounded=1;whiteSpace=wrap;html=1;align=left;verticalAlign=top;spacing=16;fontFamily=Arial;fontSize={size};fillColor={fill};strokeColor={stroke};strokeWidth=2;'
        cell=ET.SubElement(root,'mxCell',id=n['id'],value=body,style=style,vertex='1',parent='1')
        ET.SubElement(cell,'mxGeometry',x=str(x),y=str(y),width=str(w),height=str(h),**{'as':'geometry'})
        ET.SubElement(svg,'rect',x=str(x),y=str(y),width=str(w),height=str(h),rx='10',fill=fill,stroke=stroke,**{'stroke-width':'2'})
        draw.rounded_rectangle((x,y,x+w,y+h),radius=10,fill=fill,outline=stroke,width=2)
        lines=[(n['title'],21,True)]+[(line,size,False) for line in n['lines']]
        top=y+16
        for j,(line,fs,bold) in enumerate(lines):
            font=ImageFont.truetype(str(BOLD if bold else FONT),fs)
            if draw.textlength(line,font=font)>w-32:
                raise ValueError(f'Text too wide: {n["id"]}: {line}')
            text=ET.SubElement(svg,'text',x=str(x+16),y=str(top+fs),fill='#172c42',**{'font-family':'Arial, sans-serif','font-size':str(fs),'font-weight':'bold' if bold else 'normal'})
            text.text=line
            draw.text((x+16,top),line,font=font,fill='#172c42')
            top+=32 if j==0 else fs+8
        if top>y+h: raise ValueError(f'Text too tall: {n["id"]}')
    for i,(x,y,line,size) in enumerate(page.labels):
        font=ImageFont.truetype(str(FONT),size); width=draw.textlength(line,font=font)+12
        cell=ET.SubElement(root,'mxCell',id='label'+str(i),value=line,style=f'text;html=0;align=left;fontFamily=Arial;fontSize={size};fillColor=#ffffff;strokeColor=none;',vertex='1',parent='1')
        ET.SubElement(cell,'mxGeometry',x=str(x),y=str(y),width=str(width),height=str(size+12),**{'as':'geometry'})
        ET.SubElement(svg,'rect',x=str(x),y=str(y),width=str(width),height=str(size+8),fill='white')
        text=ET.SubElement(svg,'text',x=str(x+4),y=str(y+size),fill='#344a60',**{'font-family':'Arial, sans-serif','font-size':str(size)})
        text.text=line; draw.rectangle((x,y,x+width,y+size+8),fill='white'); draw.text((x+4,y),line,font=font,fill='#344a60')
    ET.indent(svg); ET.ElementTree(svg).write(OUT/(page.slug+'.svg'),encoding='utf-8',xml_declaration=True)
    img.save(OUT/(page.slug+'.png'))

for page in pages: render(page)
ET.indent(mxfile); path=OUT/'softmax_architecture.drawio'
ET.ElementTree(mxfile).write(path,encoding='utf-8',xml_declaration=True)
# Verify XML structure, unique IDs and endpoint references for every page.
tree=ET.parse(path)
for diagram in tree.findall('diagram'):
    cells=diagram.findall('./mxGraphModel/root/mxCell'); ids=[c.get('id') for c in cells]
    assert len(ids)==len(set(ids))
    for cell in cells:
        if cell.get('edge')=='1': assert cell.get('source') in ids and cell.get('target') in ids
print('Created and validated 3 editable draw.io pages + 3 SVG + 3 PNG previews.')
