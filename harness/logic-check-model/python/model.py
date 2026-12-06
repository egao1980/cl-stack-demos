"""The section 1 policy in clingo: print the derived relations in the demo's format.

uv run --with clingo python python/model.py
"""
import clingo

PROGRAM = """
link(gw,web). link(web,app). link(app,db). link(app,web). link(app,logs).
link(gw,vpn). link(vpn,admin). link(admin,logs).
sensitivity(gw,0). sensitivity(web,1). sensitivity(app,2). sensitivity(db,3).
sensitivity(vpn,1). sensitivity(admin,3). sensitivity(logs,2).
grants(dev,web). grants(ops,vpn). grants(contractor,web).
member(alice,dev). clearance(alice,3).
member(bob,dev). clearance(bob,2).
member(carol,ops). clearance(carol,2).
member(dave,contractor). clearance(dave,1).
member(erin,ops). clearance(erin,3). suspended(erin).

reach(X,Y) :- link(X,Y).
reach(X,Z) :- link(X,Y), reach(Y,Z).
entry(U,H) :- member(U,G), grants(G,H).
can_reach(U,H) :- entry(U,H).
can_reach(U,H) :- entry(U,E), reach(E,H).
allowed(U,H) :- can_reach(U,H), clearance(U,C), sensitivity(H,S), C >= S, not suspended(U).
denied(U,H) :- can_reach(U,H), not allowed(U,H).
"""

ctl = clingo.Control(["--models=0"])
ctl.add("base", [], PROGRAM)
ctl.ground([("base", [])])
models = []
ctl.solve(on_model=lambda m: models.append([str(s) for s in m.symbols(atoms=True)]))
assert len(models) == 1, f"{len(models)} stable models"
atoms = [clingo.parse_term(a) for a in models[0]]
print(f"clingo {clingo.__version__}: 1 stable model, {len(atoms)} atoms")
for rel in ["reach", "can_reach", "allowed", "denied"]:
    rows = sorted((str(a.arguments[0]), str(a.arguments[1])) for a in atoms if a.name == rel)
    groups = {}
    for x, y in rows:
        groups.setdefault(x, []).append(y)
    lines = [f"{x}: {' '.join(ys)}" for x, ys in groups.items()]
    print(f"  {rel.replace('_', '-')} ({len(rows)})")
    print("      " + "\n      ".join(lines))
