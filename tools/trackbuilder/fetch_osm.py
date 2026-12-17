"""Step 1: download the road centreline from OpenStreetMap (Overpass API).

Usage: python fetch_osm.py <out.json> <south> <west> <north> <east> <ref-regex>
Data (c) OpenStreetMap contributors, ODbL 1.0.
"""
import json, sys, requests

def main():
    out, s, w, n, e, ref = sys.argv[1], *map(float, sys.argv[2:6]), sys.argv[6]
    q = f'[out:json][timeout:120];way["highway"]["ref"~"{ref}"]({s},{w},{n},{e});out tags geom;'
    for url in ("https://overpass-api.de/api/interpreter", "https://overpass.kumi.systems/api/interpreter"):
        try:
            r = requests.post(url, data={"data": q}, headers={"User-Agent": "trackbuilder/0.1"}, timeout=180)
            r.raise_for_status()
            data = r.json()
            break
        except Exception as ex:  # try the next mirror
            print("failed:", url, ex)
    else:
        sys.exit(1)
    with open(out, "w", encoding="utf-8") as f:
        json.dump(data, f)
    print(len(data["elements"]), "ways saved to", out)

if __name__ == "__main__":
    main()
