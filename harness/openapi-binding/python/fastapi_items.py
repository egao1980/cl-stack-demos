"""The demo's Items API in FastAPI, on loopback, driven by the same requests.

Run (from harness/openapi-binding):
  uv run --with fastapi --with uvicorn --with httpx python -I python/fastapi_items.py \
    cases.json > python/fastapi-output.json

Same schemas as src/api.lisp, in Pydantic's default mode (no extra="forbid"),
so unknown body fields are a known difference. For each case in cases.json:
the status, the sorted 422 error locations, and the JSON body of a 2xx.
"""
import json
import sys
import threading
import time
from importlib.metadata import version
from typing import Optional

import httpx
import uvicorn
from fastapi import FastAPI, HTTPException, Query
from pydantic import BaseModel, Field

PORT = 18632
app = FastAPI(title="Items", version="1.0.0")


class Item(BaseModel):
    name: str = Field(min_length=1)
    price: float = Field(ge=0)
    tags: list[str] = []


class ItemOut(Item):
    id: int
    version: int


class ItemPage(BaseModel):
    total: int
    items: list[ItemOut]


STORE: dict[int, dict] = {}
LOCK = threading.Lock()


@app.post("/items", status_code=201, operation_id="createItem")
def create_item(item: Item) -> ItemOut:
    with LOCK:
        new_id = len(STORE) + 1
        STORE[new_id] = {"id": new_id, "version": 1, **item.model_dump()}
        return ItemOut(**STORE[new_id])


@app.get("/items", operation_id="listItems")
def list_items(q: Optional[str] = None, limit: int = Query(10, ge=1, le=100),
               tag: Optional[list[str]] = Query(None)) -> ItemPage:
    with LOCK:
        hits = [i for i in STORE.values()
                if (q is None or q in i["name"])
                and (not tag or set(tag) & set(i["tags"]))]
    return ItemPage(total=len(hits), items=[ItemOut(**i) for i in hits[:limit]])


@app.get("/items/{item_id}", operation_id="getItem")
def get_item(item_id: int) -> ItemOut:
    if item_id not in STORE:
        raise HTTPException(404, "no such item")
    return ItemOut(**STORE[item_id])


@app.put("/items/{item_id}", operation_id="updateItem")
def update_item(item_id: int, item: Item,
                version: Optional[int] = Query(None, ge=1)) -> ItemOut:
    with LOCK:
        old = STORE.get(item_id)
        if old is None:
            raise HTTPException(404, "no such item")
        if version is not None and version != old["version"]:
            raise HTTPException(409, "version mismatch")
        STORE[item_id] = {"id": item_id, "version": old["version"] + 1, **item.model_dump()}
        return ItemOut(**STORE[item_id])


def send(client, case):
    url = f"http://127.0.0.1:{PORT}{case['path']}"
    headers = {}
    content = None
    if "json" in case:
        content = json.dumps(case["json"]).encode()
        headers["content-type"] = case.get("content_type", "application/json")
    elif "raw" in case:
        content = case["raw"].encode()
        headers["content-type"] = case["content_type"]
    elif "big" in case:
        content = json.dumps({"name": "x" * case["big"], "price": 1}).encode()
        headers["content-type"] = "application/json"
    return client.request(case["method"], url, content=content, headers=headers)


def main():
    cases = json.load(open(sys.argv[1]))
    server = uvicorn.Server(uvicorn.Config(app, host="127.0.0.1", port=PORT, log_level="warning"))
    threading.Thread(target=server.run, daemon=True).start()
    while not server.started:
        time.sleep(0.05)
    results = []
    with httpx.Client(timeout=30) as client:
        for case in cases:
            r = send(client, case)
            res = {"name": case["name"], "status": r.status_code, "locs": []}
            if r.status_code == 422:
                detail = r.json()["detail"]
                res["locs"] = sorted({".".join(str(x) for x in e["loc"]) for e in detail})
                if case["name"] == "all-three-wrong":
                    res["detail"] = detail
            elif 200 <= r.status_code < 300:
                res["body"] = r.json()
            results.append(res)
    server.should_exit = True
    print(json.dumps({"fastapi": version("fastapi"), "pydantic": version("pydantic"),
                      "uvicorn": version("uvicorn"), "cases": results}, indent=1))


if __name__ == "__main__":
    main()
