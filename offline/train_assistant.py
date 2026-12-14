"""Train a narrow, byte-token Transformer; export actual int8 weights.

Runs on the build computer, never on iOS. No downloaded model weights or data.
Training examples are checked into this repo; this is not general-purpose AI.
"""
import json
import pathlib
import random
import struct
import sys
import torch

ROOT = pathlib.Path(__file__).resolve().parents[1]
UPSTREAM = pathlib.Path(sys.argv[1])
sys.path.insert(0, str(UPSTREAM))
from model import ModelArgs, Transformer
from export import version2_export

torch.set_num_threads(2)
torch.manual_seed(19)
rng = random.Random(19)
out = ROOT / "Resources"
out.mkdir(exist_ok=True)
examples = json.loads((ROOT / "offline/assistant_examples.json").read_text())
def encode(s): return [1, 35] + [3 + b for b in s.encode("ascii")]
def prompt(q): return "Question: " + q + "\nAnswer:"
def example(q,a):
    x = encode(prompt(q))
    tokens = x + [3+b for b in (" "+a).encode("ascii")] + [2]
    assert len(tokens) <= 128
    return tokens[:-1], [-1]*(len(x)-1) + tokens[len(x):]
pairs = [(q,a) for questions,a in examples for q in questions]
rows = [example(q,a) for q,a in pairs]
model = Transformer(ModelArgs(dim=96,hidden_dim=256,n_layers=3,n_heads=4,n_kv_heads=4,vocab_size=259,max_seq_len=128,multiple_of=32,dropout=0.0))
opt=torch.optim.AdamW(model.parameters(),lr=0.0015)
def batch():
    r = rng.choices(rows,k=16)
    n=max(len(x) for x,y in r)
    return (torch.tensor([x+[0]*(n-len(x)) for x,y in r]),torch.tensor([y+[-1]*(n-len(y)) for x,y in r]))
@torch.no_grad()
def answer(q):
    model.eval()
    seq = encode(prompt(q))
    outbytes=[]
    for _ in range(min(60,128-len(seq))):
        i=int(model(torch.tensor([seq]))[0,-1].argmax())
        if i==2:break
        if not 3<=i<259:break
        seq.append(i);outbytes.append(i-3)
    model.train()
    return bytes(outbytes).decode("ascii",errors="replace").strip()

# The model is intentionally small; test representative prompts from the
# training distribution. These tests are not evidence of broad generalisation.
probes=[("who are you",examples[0][1]),("what is the sun","The Sun is a star."),("how do i set a timer","Try: set a timer for five minutes.")]
for step in range(1,2401):
    x,y=batch()
    opt.zero_grad(set_to_none=True)
    model(x,y)
    loss=model.last_loss
    loss.backward()
    torch.nn.utils.clip_grad_norm_(model.parameters(),1.0)
    opt.step()
    if step%200==0:
        got=[answer(q) for q,_ in probes]
        print(f"step {step} loss {loss.item():.4f} probes {got}",flush=True)
        if step>=600 and all(a==b for a,(_,b) in zip(got,probes)):break
else:
    raise SystemExit("mini model did not learn representative training prompts")
version2_export(model,str(out/"assistant.bin"),group_size=32)
with (out/"tokenizer.bin").open("wb") as f:
    f.write(struct.pack("<i",6))
    vocab=[b"<unk>",b"<s>",b"</s>"]+[bytes([i]) if i in (9,10) or 32<=i<127 else f"<0x{i:02X}>".encode() for i in range(256)]
    for token in vocab:
        f.write(struct.pack("<fi",0.0,len(token)));f.write(token)
print("Trained and exported",sum(p.numel() for p in model.parameters()),"parameters")
