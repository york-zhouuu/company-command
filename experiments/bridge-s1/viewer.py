"""Portable review file, self-contained, no telemetry or dependencies."""
import json
from freeze import ROOT

def build(table,details):
    page=(ROOT/'review.template').read_text()
    payload=json.dumps([table,details],ensure_ascii=False,separators=(',',':')).replace('<','\\u003c')
    (ROOT/'评测复盘.html').write_text(page.replace('/*payload*/',payload))
